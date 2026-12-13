import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/sledzik.dart';
import '../utils/mime_decoder.dart';
import '../utils/sledzik_parser.dart';

/// Result of a read-only IMAP connectivity test (`EXAMINE`).
class ImapConnectionTestResult {
  const ImapConnectionTestResult({
    required this.folder,
    required this.existsCount,
  });

  final String folder;
  final int existsCount;
}

/// Result of a bounded progressive IMAP search (`today` -> `-1d` -> `-2d`).
class ImapFetchResult {
  const ImapFetchResult({
    required this.messages,
    required this.usedDaysBack,
    required this.scannedEmailCount,
  });

  final List<SledzikEmailMessage> messages;

  /// `0` = today's emails, `1` = yesterday's emails, `2` = 2 days back, `-1` = none found.
  final int usedDaysBack;
  final int scannedEmailCount;
}

/// Abstract read-only IMAP client for Śledzik (injectable for widget/unit tests).
abstract class SledzikImapClient {
  Future<ImapConnectionTestResult> testConnection(SledzikImapConfig config);

  Future<ImapFetchResult> fetchLatestMatchingEmails({
    required SledzikImapConfig config,
    required List<SledzikSenderRule> rules,
    required bool Function(SledzikEmailMessage message) hasTrackableLines,
    DateTime? now,
  });
}

/// Pure-Dart read-only IMAP4rev1 client (`EXAMINE` + `BODY.PEEK[]`).
/// Never modifies `\Seen` flags on the mail server.
class DartImapClient implements SledzikImapClient {
  const DartImapClient();

  static const Duration _timeout = Duration(seconds: 15);
  static const int _maxUidsPerDayPass = 30;

  static const List<String> _imapMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static final RegExp _literalMarkerRegex = RegExp(r'\{(\d+)\}$');
  static final RegExp _existsLineRegex = RegExp(r'^\*\s+(\d+)\s+EXISTS\b', caseSensitive: false);
  static final RegExp _uidSearchRegex = RegExp(r'^\*\s+SEARCH(?:\s+(.*))?$', caseSensitive: false);
  static final RegExp _uidAttrRegex = RegExp(r'\bUID\s+(\d+)\b', caseSensitive: false);
  static final RegExp _internalDateRegex = RegExp(
    r'INTERNALDATE\s+"([^"]+)"',
    caseSensitive: false,
  );

  @override
  Future<ImapConnectionTestResult> testConnection(
    SledzikImapConfig config,
  ) async {
    _validateConfig(config);
    final session = await _ImapSession.connect(config, timeout: _timeout);
    try {
      await session.login(config.username.trim(), config.password);
      final folder = config.folder.trim().isEmpty
          ? SledzikImapConfig.defaultFolder
          : config.folder.trim();
      final existsCount = await session.examine(folder);
      return ImapConnectionTestResult(folder: folder, existsCount: existsCount);
    } finally {
      await session.close();
    }
  }

  @override
  Future<ImapFetchResult> fetchLatestMatchingEmails({
    required SledzikImapConfig config,
    required List<SledzikSenderRule> rules,
    required bool Function(SledzikEmailMessage message) hasTrackableLines,
    DateTime? now,
  }) async {
    _validateConfig(config);
    final enabledRules = rules.where((r) => r.enabled).toList(growable: false);
    if (enabledRules.isEmpty) {
      throw StateError(
        'Brak aktywnych reguł nadawców. Włącz przynajmniej jednego nadawcę w ustawieniach Śledzika.',
      );
    }

    final session = await _ImapSession.connect(config, timeout: _timeout);
    try {
      await session.login(config.username.trim(), config.password);
      final folder = config.folder.trim().isEmpty
          ? SledzikImapConfig.defaultFolder
          : config.folder.trim();
      await session.examine(folder);

      final referenceNow = (now ?? DateTime.now()).toLocal();
      final today = DateTime(
        referenceNow.year,
        referenceNow.month,
        referenceNow.day,
      );
      final maxDays = config.maxLookbackDays.clamp(1, 7);
      var scannedEmailCount = 0;

      // Progressive bounded lookup: check today (offset=0), and ONLY if nothing
      // trackable is found, step back 1 day at a time up to maxLookbackDays.
      for (var offset = 0; offset <= maxDays; offset++) {
        final dayStart = today.subtract(Duration(days: offset));
        final nextDay = dayStart.add(const Duration(days: 1));
        final sinceStr = formatImapDate(dayStart);
        final beforeStr = formatImapDate(nextDay);

        final uidRules = <int, List<SledzikSenderRule>>{};
        for (final rule in enabledRules) {
          final sender = rule.senderEmail.trim();
          final criteriaParts = <String>[
            'SINCE $sinceStr',
            if (offset > 0) 'BEFORE $beforeStr',
            if (sender.isNotEmpty) 'FROM ${_quoteImapString(sender)}',
          ];
          final uids = await session.uidSearch(criteriaParts.join(' '));
          for (final uid in uids) {
            uidRules.putIfAbsent(uid, () => []).add(rule);
          }
        }

        if (uidRules.isEmpty) continue;

        final sortedUids = uidRules.keys.toList()..sort();
        final boundedUids = sortedUids.length > _maxUidsPerDayPass
            ? sortedUids.sublist(sortedUids.length - _maxUidsPerDayPass)
            : sortedUids;

        final fetchedBlocks = await session.uidFetchMessages(boundedUids);
        final matchingMessages = <SledzikEmailMessage>[];

        for (final block in fetchedBlocks) {
          scannedEmailCount++;
          final decoded = MimeDecoder.decodeRawMessage(
            block.rawBytes,
            fallbackDate: block.internalDate ?? dayStart,
          );
          final candidate = SledzikEmailMessage(
            uid: block.uid,
            sender: decoded.from,
            subject: decoded.subject,
            sentAt: decoded.date ?? block.internalDate ?? dayStart,
            bodyText: decoded.bodyText,
          );

          final matchingSenderRules = uidRules[block.uid] ?? enabledRules;
          final subjectOk = _matchesAnyRuleSubject(
            candidate.subject,
            matchingSenderRules,
          );
          if (!subjectOk) continue;

          if (hasTrackableLines(candidate)) {
            matchingMessages.add(candidate);
          }
        }

        if (matchingMessages.isNotEmpty) {
          matchingMessages.sort((a, b) => b.sentAt.compareTo(a.sentAt));
          return ImapFetchResult(
            messages: matchingMessages,
            usedDaysBack: offset,
            scannedEmailCount: scannedEmailCount,
          );
        }
      }

      return ImapFetchResult(
        messages: const [],
        usedDaysBack: -1,
        scannedEmailCount: scannedEmailCount,
      );
    } finally {
      await session.close();
    }
  }

  static bool _matchesAnyRuleSubject(
    String subject,
    List<SledzikSenderRule> rules,
  ) {
    final normSubject = SledzikParser.normalizeSearchText(subject);
    for (final rule in rules) {
      final filter = SledzikParser.normalizeSearchText(rule.subjectContains);
      if (filter.isEmpty || normSubject.contains(filter)) {
        return true;
      }
    }
    return false;
  }

  static void _validateConfig(SledzikImapConfig config) {
    if (!config.isConfigured) {
      throw StateError(
        'Brak pełnej konfiguracji IMAP. Uzupełnij serwer, login i hasło w ustawieniach Śledzika.',
      );
    }
  }

  /// Formats a local calendar date in RFC 3501 IMAP format (`13-Dec-2026`).
  @visibleForTesting
  static String formatImapDate(DateTime date) {
    final month = _imapMonths[date.month - 1];
    return '${date.day}-$month-${date.year}';
  }

  /// Parses an IMAP `INTERNALDATE` string (e.g. `13-Dec-2026 14:20:00 +0100`).
  @visibleForTesting
  static DateTime? parseImapInternalDate(String raw) {
    final match = RegExp(
      r'^(\d{1,2})-([A-Za-z]{3})-(\d{4})\s+(\d{2}):(\d{2}):(\d{2})(?:\s+([+-]\d{4}))?$',
    ).firstMatch(raw.trim());
    if (match == null) return null;

    final day = int.tryParse(match.group(1)!);
    final monthIdx = _imapMonths.indexWhere(
      (m) => m.toLowerCase() == match.group(2)!.toLowerCase(),
    );
    final year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final min = int.tryParse(match.group(5)!);
    final sec = int.tryParse(match.group(6)!);
    if (day == null ||
        monthIdx < 0 ||
        year == null ||
        hour == null ||
        min == null ||
        sec == null) {
      return null;
    }

    final tz = match.group(7);
    if (tz != null) {
      final sign = tz.startsWith('-') ? -1 : 1;
      final tzH = int.parse(tz.substring(1, 3));
      final tzM = int.parse(tz.substring(3, 5));
      final offsetMins = sign * (tzH * 60 + tzM);
      final utcMillis =
          DateTime.utc(year, monthIdx + 1, day, hour, min, sec)
                  .millisecondsSinceEpoch -
              offsetMins * 60 * 1000;
      return DateTime.fromMillisecondsSinceEpoch(utcMillis, isUtc: true)
          .toLocal();
    }
    return DateTime(year, monthIdx + 1, day, hour, min, sec);
  }

  /// Parses `* SEARCH 101 105 209` untagged lines into integer UIDs.
  @visibleForTesting
  static List<int> parseUidSearchResponse(List<String> untaggedLines) {
    final result = <int>[];
    for (final line in untaggedLines) {
      final match = _uidSearchRegex.firstMatch(line.trim());
      if (match == null) continue;
      final rawIds = match.group(1)?.trim() ?? '';
      if (rawIds.isEmpty) continue;
      for (final token in rawIds.split(RegExp(r'\s+'))) {
        final uid = int.tryParse(token);
        if (uid != null && uid > 0) {
          result.add(uid);
        }
      }
    }
    return result;
  }

  static String _quoteImapString(String input) {
    final escaped = input.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    return '"$escaped"';
  }
}

class _FetchedImapMessage {
  const _FetchedImapMessage({
    required this.uid,
    required this.internalDate,
    required this.rawBytes,
  });

  final int uid;
  final DateTime? internalDate;
  final Uint8List rawBytes;
}

class _ImapResponse {
  const _ImapResponse({
    required this.status,
    required this.statusMessage,
    required this.lines,
    required this.fetchedMessages,
  });

  final String status;
  final String statusMessage;
  final List<String> lines;
  final List<_FetchedImapMessage> fetchedMessages;
}

class _ImapSession {
  _ImapSession._(this._socket, this._reader, this._timeout);

  Socket _socket;
  _ImapByteReader _reader;
  final Duration _timeout;
  int _tagSeq = 0;

  static Future<_ImapSession> connect(
    SledzikImapConfig config, {
    required Duration timeout,
  }) async {
    final host = config.host.trim();
    final port = config.port;

    final Socket initialSocket;
    try {
      if (config.security == ImapSecurityMode.sslTls) {
        initialSocket = await SecureSocket.connect(
          host,
          port,
          timeout: timeout,
        );
      } else {
        initialSocket = await Socket.connect(
          host,
          port,
          timeout: timeout,
        );
      }
    } on SocketException catch (e) {
      throw StateError(
        'Nie udało się połączyć z serwerem IMAP ($host:$port): ${e.message}',
      );
    } on HandshakeException catch (e) {
      throw StateError(
        'Błąd szyfrowania SSL/TLS podczas połączenia z IMAP ($host:$port): ${e.message}',
      );
    } on TimeoutException {
      throw StateError(
        'Przekroczono czas oczekiwania na odpowiedź serwera IMAP ($host:$port).',
      );
    }

    final session = _ImapSession._(
      initialSocket,
      _ImapByteReader(initialSocket, timeout),
      timeout,
    );

    final greeting = await session._reader.readLine();
    if (!greeting.startsWith('* ')) {
      await session.close();
      throw StateError('Nieprawidłowe powitanie serwera IMAP: $greeting');
    }

    if (config.security == ImapSecurityMode.startTls) {
      await session._sendSimpleCommand('STARTTLS');
      await session._reader.detach();
      final secure = await SecureSocket.secure(
        session._socket,
        host: host,
      ).timeout(timeout);
      session._socket = secure;
      session._reader = _ImapByteReader(secure, timeout);
    }

    return session;
  }

  String _nextTag() {
    _tagSeq++;
    return 'A${_tagSeq.toString().padLeft(4, '0')}';
  }

  Future<void> login(String username, String password) async {
    final tag = _nextTag();
    final userSafe = _isPlainQuotedSafe(username);
    final passSafe = _isPlainQuotedSafe(password);

    if (userSafe && passSafe) {
      _socket.write(
        '$tag LOGIN ${DartImapClient._quoteImapString(username)} ${DartImapClient._quoteImapString(password)}\r\n',
      );
      await _socket.flush().timeout(_timeout);
      final resp = await _readResponseUntilTag(tag);
      _assertOk(resp, action: 'logowania do skrzynki IMAP (sprawdź login i hasło lub hasło aplikacji)');
      return;
    }

    // Use IMAP synchronizing literals for passwords/usernames with special or non-ASCII characters.
    final userBytes = utf8.encode(username);
    final passBytes = utf8.encode(password);
    _socket.write('$tag LOGIN {${userBytes.length}}\r\n');
    await _socket.flush().timeout(_timeout);
    await _expectContinuation();

    _socket.add(userBytes);
    _socket.write(' {${passBytes.length}}\r\n');
    await _socket.flush().timeout(_timeout);
    await _expectContinuation();

    _socket.add(passBytes);
    _socket.write('\r\n');
    await _socket.flush().timeout(_timeout);
    final resp = await _readResponseUntilTag(tag);
    _assertOk(resp, action: 'logowania do skrzynki IMAP (sprawdź login i hasło lub hasło aplikacji)');
  }

  Future<int> examine(String folder) async {
    final resp = await _sendSimpleCommand(
      'EXAMINE ${DartImapClient._quoteImapString(folder)}',
      errorContext: 'otwierania folderu „$folder”',
    );
    var exists = 0;
    for (final line in resp.lines) {
      final m = DartImapClient._existsLineRegex.firstMatch(line);
      if (m != null) {
        exists = int.tryParse(m.group(1)!) ?? exists;
      }
    }
    return exists;
  }

  Future<List<int>> uidSearch(String criteria) async {
    final resp = await _sendSimpleCommand(
      'UID SEARCH $criteria',
      errorContext: 'wyszukiwania wiadomości',
    );
    return DartImapClient.parseUidSearchResponse(resp.lines);
  }

  Future<List<_FetchedImapMessage>> uidFetchMessages(List<int> uids) async {
    if (uids.isEmpty) return const [];
    final uidSet = uids.join(',');
    final resp = await _sendSimpleCommand(
      'UID FETCH $uidSet (UID INTERNALDATE BODY.PEEK[])',
      errorContext: 'pobierania treści wiadomości',
    );
    return resp.fetchedMessages;
  }

  Future<_ImapResponse> _sendSimpleCommand(
    String command, {
    String? errorContext,
  }) async {
    final tag = _nextTag();
    _socket.write('$tag $command\r\n');
    await _socket.flush().timeout(_timeout);
    final resp = await _readResponseUntilTag(tag);
    _assertOk(resp, action: errorContext ?? command);
    return resp;
  }

  Future<void> _expectContinuation() async {
    while (true) {
      final line = await _reader.readLine();
      if (line.startsWith('+')) return;
      if (!line.startsWith('*')) {
        throw StateError('Odrzucone uwierzytelnianie IMAP: $line');
      }
    }
  }

  Future<_ImapResponse> _readResponseUntilTag(String tag) async {
    final lines = <String>[];
    final fetched = <_FetchedImapMessage>[];

    while (true) {
      final line = await _reader.readLine();
      if (line.startsWith('$tag ')) {
        final rest = line.substring(tag.length + 1).trim();
        final spaceIdx = rest.indexOf(' ');
        final status =
            (spaceIdx >= 0 ? rest.substring(0, spaceIdx) : rest).toUpperCase();
        final message = spaceIdx >= 0 ? rest.substring(spaceIdx + 1).trim() : '';
        return _ImapResponse(
          status: status,
          statusMessage: message,
          lines: lines,
          fetchedMessages: fetched,
        );
      }

      final litMatch = DartImapClient._literalMarkerRegex.firstMatch(line);
      if (litMatch != null) {
        final byteCount = int.parse(litMatch.group(1)!);
        final rawBytes = await _reader.readExactBytes(byteCount);
        final tail = await _reader.readLine();
        final combinedMeta = '$line $tail';

        if (combinedMeta.toUpperCase().contains('FETCH')) {
          final uidMatch = DartImapClient._uidAttrRegex.firstMatch(combinedMeta);
          final uid = uidMatch != null ? int.tryParse(uidMatch.group(1)!) ?? 0 : 0;
          final dateMatch =
              DartImapClient._internalDateRegex.firstMatch(combinedMeta);
          final internalDate = dateMatch != null
              ? DartImapClient.parseImapInternalDate(dateMatch.group(1)!)
              : null;
          fetched.add(
            _FetchedImapMessage(
              uid: uid,
              internalDate: internalDate,
              rawBytes: rawBytes,
            ),
          );
        } else {
          lines.add(combinedMeta);
        }
        continue;
      }

      lines.add(line);
    }
  }

  void _assertOk(_ImapResponse resp, {required String action}) {
    if (resp.status == 'OK') return;
    throw StateError('Błąd $action: ${resp.status} ${resp.statusMessage}'.trim());
  }

  static bool _isPlainQuotedSafe(String value) {
    for (final rune in value.runes) {
      if (rune < 0x20 || rune > 0x7E) return false;
      if (rune == 34 || rune == 92) return false; // '"' or '\'
    }
    return true;
  }

  Future<void> close() async {
    try {
      final tag = _nextTag();
      _socket.write('$tag LOGOUT\r\n');
      await _socket.flush().timeout(const Duration(seconds: 2));
    } catch (_) {
    } finally {
      try {
        await _reader.detach();
      } catch (_) {}
      try {
        await _socket.close();
      } catch (_) {
        _socket.destroy();
      }
    }
  }
}

class _ImapByteReader {
  _ImapByteReader(Socket socket, this._timeout)
      : _iterator = StreamIterator<Uint8List>(socket);

  final StreamIterator<Uint8List> _iterator;
  final Duration _timeout;
  final List<int> _buf = <int>[];
  int _cursor = 0;
  bool _eof = false;

  Future<void> _fillMore() async {
    if (_eof) {
      throw StateError('Połączenie z serwerem IMAP zostało niespodziewanie przerwane.');
    }
    final hasNext = await _iterator.moveNext().timeout(
      _timeout,
      onTimeout: () => throw StateError(
        'Przekroczono czas oczekiwania podczas odczytu z serwera IMAP.',
      ),
    );
    if (!hasNext) {
      _eof = true;
      throw StateError('Serwer IMAP zamknął połączenie.');
    }
    final chunk = _iterator.current;
    if (chunk.isNotEmpty) {
      if (_cursor > 4096) {
        _buf.removeRange(0, _cursor);
        _cursor = 0;
      }
      _buf.addAll(chunk);
    }
  }

  Future<String> readLine() async {
    while (true) {
      for (var i = _cursor; i < _buf.length; i++) {
        if (_buf[i] == 10 /* '\n' */) {
          var end = i;
          if (end > _cursor && _buf[end - 1] == 13 /* '\r' */) {
            end--;
          }
          final lineBytes = _buf.sublist(_cursor, end);
          _cursor = i + 1;
          return latin1.decode(lineBytes, allowInvalid: true);
        }
      }
      await _fillMore();
    }
  }

  Future<Uint8List> readExactBytes(int count) async {
    if (count <= 0) return Uint8List(0);
    while (_buf.length - _cursor < count) {
      await _fillMore();
    }
    final out = Uint8List.fromList(_buf.sublist(_cursor, _cursor + count));
    _cursor += count;
    return out;
  }

  Future<void> detach() => _iterator.cancel();
}
