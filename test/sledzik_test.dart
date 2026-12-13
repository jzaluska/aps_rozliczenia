import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:aps_rozliczenia/dialogs/sledzik_settings_dialog.dart';
import 'package:aps_rozliczenia/models/sledzik.dart';
import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/sledzik_page.dart';
import 'package:aps_rozliczenia/services/database_config_store.dart';
import 'package:aps_rozliczenia/services/imap_client.dart';
import 'package:aps_rozliczenia/services/settings_bundle_service.dart';
import 'package:aps_rozliczenia/services/sledzik_store.dart';
import 'package:aps_rozliczenia/services/symfonia_pz_service.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/utils/mime_decoder.dart';
import 'package:aps_rozliczenia/utils/sledzik_parser.dart';

class _FakeImapClient implements SledzikImapClient {
  _FakeImapClient({required this.fetchResult});

  final ImapFetchResult fetchResult;
  final ImapConnectionTestResult testResult = const ImapConnectionTestResult(
    folder: 'INBOX',
    existsCount: 12,
  );
  int fetchCalls = 0;
  int testCalls = 0;

  @override
  Future<ImapConnectionTestResult> testConnection(
    SledzikImapConfig config,
  ) async {
    testCalls++;
    return testResult;
  }

  @override
  Future<ImapFetchResult> fetchLatestMatchingEmails({
    required SledzikImapConfig config,
    required List<SledzikSenderRule> rules,
    required bool Function(SledzikEmailMessage message) hasTrackableLines,
    DateTime? now,
  }) async {
    fetchCalls++;
    return fetchResult;
  }
}

class _MockImapEmail {
  const _MockImapEmail({
    required this.uid,
    required this.dayOffsetFromNow,
    required this.sender,
    required this.internalDateHeader,
    required this.rawRfc2822,
  });

  final int uid;
  final int dayOffsetFromNow;
  final String sender;
  final String internalDateHeader;
  final String rawRfc2822;
}

class _MockImapServer {
  _MockImapServer._(this._server);

  final ServerSocket _server;
  final List<String> commands = [];
  List<_MockImapEmail> emails = const [];
  DateTime referenceNow = DateTime(2026, 12, 13, 12, 0);

  int get port => _server.port;

  static Future<_MockImapServer> start() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final mock = _MockImapServer._(server);
    server.listen(mock._handleClient);
    return mock;
  }

  void _handleClient(Socket socket) {
    socket.write('* OK Mock IMAP4rev1 ready\r\n');
    final buf = <int>[];
    socket.listen((chunk) {
      buf.addAll(chunk);
      while (true) {
        final crlf = _indexOfCrlf(buf);
        if (crlf < 0) break;
        final line = latin1.decode(buf.sublist(0, crlf));
        buf.removeRange(0, crlf + 2);
        _dispatchLine(socket, line);
      }
    });
  }

  static int _indexOfCrlf(List<int> bytes) {
    for (var i = 0; i < bytes.length - 1; i++) {
      if (bytes[i] == 13 && bytes[i + 1] == 10) return i;
    }
    return -1;
  }

  void _dispatchLine(Socket socket, String line) {
    commands.add(line);
    final spaceIdx = line.indexOf(' ');
    if (spaceIdx <= 0) return;
    final tag = line.substring(0, spaceIdx);
    final rest = line.substring(spaceIdx + 1).trim();
    final upper = rest.toUpperCase();

    if (upper.startsWith('LOGIN ')) {
      socket.write('$tag OK LOGIN completed\r\n');
    } else if (upper.startsWith('EXAMINE ')) {
      socket.write('* ${emails.length} EXISTS\r\n');
      socket.write('$tag OK [READ-ONLY] EXAMINE completed\r\n');
    } else if (upper.startsWith('UID SEARCH ')) {
      final sinceMatch =
          RegExp(r'SINCE\s+(\S+)', caseSensitive: false).firstMatch(rest);
      final beforeMatch =
          RegExp(r'BEFORE\s+(\S+)', caseSensitive: false).firstMatch(rest);
      final fromMatch =
          RegExp(r'FROM\s+"([^"]*)"', caseSensitive: false).firstMatch(rest);

      final sinceDate = _parseSearchDate(sinceMatch?.group(1));
      final beforeDate = _parseSearchDate(beforeMatch?.group(1));
      final fromFilter = (fromMatch?.group(1) ?? '').toLowerCase();

      final today = DateTime(
        referenceNow.year,
        referenceNow.month,
        referenceNow.day,
      );
      final matchedUids = <int>[];
      for (final msg in emails) {
        final msgDay = today.subtract(Duration(days: msg.dayOffsetFromNow));
        if (sinceDate != null && msgDay.isBefore(sinceDate)) continue;
        if (beforeDate != null && !msgDay.isBefore(beforeDate)) continue;
        if (fromFilter.isNotEmpty &&
            !msg.sender.toLowerCase().contains(fromFilter)) {
          continue;
        }
        matchedUids.add(msg.uid);
      }
      if (matchedUids.isEmpty) {
        socket.write('* SEARCH\r\n');
      } else {
        socket.write('* SEARCH ${matchedUids.join(' ')}\r\n');
      }
      socket.write('$tag OK SEARCH completed\r\n');
    } else if (upper.startsWith('UID FETCH ')) {
      final uidsPart = rest.split(' ')[2];
      final requested = uidsPart
          .split(',')
          .map((e) => int.tryParse(e.trim()))
          .whereType<int>()
          .toSet();
      var seq = 1;
      for (final msg in emails) {
        if (!requested.contains(msg.uid)) continue;
        final rawBytes = utf8.encode(msg.rawRfc2822);
        socket.write(
          '* $seq FETCH (UID ${msg.uid} INTERNALDATE "${msg.internalDateHeader}" BODY[] {${rawBytes.length}}\r\n',
        );
        socket.add(rawBytes);
        socket.write(')\r\n');
        seq++;
      }
      socket.write('$tag OK FETCH completed\r\n');
    } else if (upper == 'LOGOUT') {
      socket.write('* BYE Mock IMAP logging out\r\n');
      socket.write('$tag OK LOGOUT completed\r\n');
      socket.close();
    } else {
      socket.write('$tag BAD Unsupported command\r\n');
    }
  }

  static DateTime? _parseSearchDate(String? raw) {
    if (raw == null) return null;
    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };
    final m = RegExp(r'^(\d{1,2})-([A-Za-z]{3})-(\d{4})$').firstMatch(raw);
    if (m == null) return null;
    final day = int.parse(m.group(1)!);
    final month = months[m.group(2)!.toLowerCase()];
    final year = int.parse(m.group(3)!);
    if (month == null) return null;
    return DateTime(year, month, day);
  }

  Future<void> close() => _server.close();
}

void main() {
  group('MimeDecoder', () {
    test('decodes RFC 2047 headers, Windows-1254 Turkish text and quoted-printable', () {
      const subjectB64 = 'dHJ1Y2sgbG9jYXRpb24gQ2h5xbxuZQ=='; // "truck location Chyżne"
      final turkishLineBytes = <int>[
        ...latin1.encode('31 HG 398 / 31 HG 399 -  B'),
        0xDD, // İ in ISO-8859-9 / Windows-1254
        ...latin1.encode('BERC'),
        0xDD,
        ...latin1.encode('LER / APS =96  Turkey\r\n'),
      ];
      final rawBytes = Uint8List.fromList([
        ...latin1.encode(
          'From: "Onur Gul" <onurgul@gulsantr.com>\r\n'
          'Subject: =?UTF-8?B?$subjectB64?=\r\n'
          'Date: Sun, 13 Dec 2026 09:45:00 +0100\r\n'
          'Content-Type: text/plain; charset=windows-1254\r\n'
          'Content-Transfer-Encoding: quoted-printable\r\n'
          '\r\n',
        ),
        ...turkishLineBytes,
      ]);

      final decoded = MimeDecoder.decodeRawMessage(rawBytes);
      expect(decoded.from, contains('onurgul@gulsantr.com'));
      expect(decoded.subject, 'truck location Chyżne');
      expect(decoded.date, isNotNull);
      expect(decoded.bodyText, contains('31 HG 398 / 31 HG 399'));
      expect(decoded.bodyText, contains('BİBERCİLER / APS'));
      expect(decoded.bodyText, contains('Turkey'));
    });

    test('decodes multipart/alternative with base64 HTML fallback', () {
      const html = '<html><body><p>Hi,</p><p>Truck location,</p>'
          '<p>31 FH 383 / 31 FH 384 - AKAN / APS &ndash; SK Sahy</p>'
          '</body></html>';
      final b64 = base64.encode(utf8.encode(html));
      final raw = 'From: onurgul@gulsantr.com\r\n'
          'Subject: Locations\r\n'
          'Content-Type: multipart/alternative; boundary="bnd-42"\r\n'
          '\r\n'
          '--bnd-42\r\n'
          'Content-Type: text/html; charset=utf-8\r\n'
          'Content-Transfer-Encoding: base64\r\n'
          '\r\n'
          '$b64\r\n'
          '--bnd-42--\r\n';

      final decoded = MimeDecoder.decodeRawMessage(
        Uint8List.fromList(utf8.encode(raw)),
      );
      expect(decoded.bodyText, contains('31 FH 383 / 31 FH 384 - AKAN / APS – SK Sahy'));
    });
  });

  group('SledzikParser & ETA rules', () {
    final config = SledzikConfig.defaults();

    test('parses sample truck location lines and handles NBSP/dashes', () {
      const sampleBody = '''
Hi,

\u00A0

Truck location,

\u00A0

31 FH 383 / 31 FH 384 -  AKAN / APS –  Turkey BORDER

\u00A0

31 HG 992 / 31 HG 993 -  AKAN / APS –  Turkey

\u00A0

31 HG 398 / 31 HG 399 -  BİBERCİLER / APS –  Turkey

\u00A0

31 HG 894 / 31 HG 895 -  GLOBUS / APS –  Waiting for load.
''';

      final lines = SledzikParser.parseEmailBody(sampleBody);
      expect(lines.length, 4);

      expect(lines[0].plateTokens, ['31FH383', '31FH384']);
      expect(lines[0].emailSupplier, 'AKAN');
      expect(lines[0].emailReceiver, 'APS');
      expect(lines[0].rawLocation, 'Turkey BORDER');

      expect(lines[2].emailSupplier, 'BİBERCİLER');
      expect(lines[2].rawLocation, 'Turkey');

      expect(lines[3].emailSupplier, 'GLOBUS');
      expect(lines[3].rawLocation, 'Waiting for load');
    });

    test('word boundary RO never matches inside Turkey BORDER or Crossroad', () {
      final rules = SledzikLocationRule.defaults();
      expect(
        SledzikParser.matchLocationRule('Turkey BORDER', rules)?.id,
        'turkey_border',
      );
      expect(
        SledzikParser.matchLocationRule('Crossroad', rules),
        isNull,
      );
      expect(
        SledzikParser.matchLocationRule('RO Arad', rules)?.id,
        'ro',
      );
      expect(
        SledzikParser.matchLocationRule('Romania', rules)?.id,
        'ro',
      );
    });

    test('applies Akan -1 day offset only after Turkey Border and clamps to 1', () {
      final rules = SledzikLocationRule.defaults();
      final offsets = SledzikSupplierOffsetRule.defaults();
      final reportDate = DateTime(2026, 12, 13);

      // Akan in Turkey Border -> NO offset (5-6 stays 5-6).
      final borderRule = rules.firstWhere((r) => r.id == 'turkey_border');
      final borderEta = SledzikParser.computeEta(
        rule: borderRule,
        supplierText: 'AKAN',
        reportDate: reportDate,
        offsetRules: offsets,
      );
      expect(borderEta.etaMinDays, 5);
      expect(borderEta.etaMaxDays, 6);
      expect(borderEta.supplierOffsetDays, 0);

      // Akan in Turkey -> NO offset (6-7 stays 6-7).
      final turkeyRule = rules.firstWhere((r) => r.id == 'turkey');
      final turkeyEta = SledzikParser.computeEta(
        rule: turkeyRule,
        supplierText: 'AKAN',
        reportDate: reportDate,
        offsetRules: offsets,
      );
      expect(turkeyEta.etaMinDays, 6);
      expect(turkeyEta.etaMaxDays, 7);
      expect(turkeyEta.supplierOffsetDays, 0);

      // Akan in BG Fito -> -1 day (4-5 -> 3-4).
      final fitoRule = rules.firstWhere((r) => r.id == 'bg_fito');
      final fitoAkanEta = SledzikParser.computeEta(
        rule: fitoRule,
        supplierText: 'AKAN TARIM',
        reportDate: reportDate,
        offsetRules: offsets,
      );
      expect(fitoAkanEta.etaMinDays, 3);
      expect(fitoAkanEta.etaMaxDays, 4);
      expect(fitoAkanEta.supplierOffsetDays, -1);

      // Non-Akan in BG Fito -> stays 4-5.
      final fitoBiberEta = SledzikParser.computeEta(
        rule: fitoRule,
        supplierText: 'BİBERCİLER',
        reportDate: reportDate,
        offsetRules: offsets,
      );
      expect(fitoBiberEta.etaMinDays, 4);
      expect(fitoBiberEta.etaMaxDays, 5);
      expect(fitoBiberEta.supplierOffsetDays, 0);

      // Akan in RO -> -1 day (2-3 -> 1-2).
      final roRule = rules.firstWhere((r) => r.id == 'ro');
      final roAkanEta = SledzikParser.computeEta(
        rule: roRule,
        supplierText: 'Akan',
        reportDate: reportDate,
        offsetRules: offsets,
      );
      expect(roAkanEta.etaMinDays, 1);
      expect(roAkanEta.etaMaxDays, 2);
      expect(roAkanEta.supplierOffsetDays, -1);

      // Akan at Chyżne -> still 1 day (min clamped to 1, offset not configured for chyzne).
      final chyzneRule = rules.firstWhere((r) => r.id == 'chyzne');
      final chyzneEta = SledzikParser.computeEta(
        rule: chyzneRule,
        supplierText: 'Akan',
        reportDate: reportDate,
        offsetRules: offsets,
      );
      expect(chyzneEta.etaMinDays, 1);
      expect(chyzneEta.etaMaxDays, 1);

      // Verify upper-bound dates used for default planned unloading date.
      expect(turkeyEta.etaDateTo, DateTime(2026, 12, 20)); // Turkey 6-7d -> +7d
      final roBiberEta = SledzikParser.computeEta(
        rule: roRule,
        supplierText: 'BİBERCİLER',
        reportDate: reportDate,
        offsetRules: offsets,
      );
      expect(roBiberEta.etaDateTo, DateTime(2026, 12, 16)); // RO 2-3d -> +3d
      expect(roAkanEta.etaDateTo, DateTime(2026, 12, 15)); // Akan RO 1-2d -> +2d
      expect(chyzneEta.etaDateTo, DateTime(2026, 12, 14)); // Chyżne 1d -> +1d
    });

    test('matches active non-arrived truck over historical/cancelled rides and flags Chyżne/SK Sahy', () {
      final trucks = [
        // Historical arrived ride with same plate -> must NOT match when active ride exists.
        Truck(
          id: '2026-10',
          nrRejAuta: '31 FH 383 / 31 FH 384',
          dostawca: 'Akan',
          dojechalo: true,
          goods: const [GoodItem(truckId: '2026-10', towar: 'Stary towar')],
        ),
        // Cancelled active ride -> must NOT match.
        Truck(
          id: '2026-15',
          nrRejAuta: '31 HG 992 / 31 HG 993',
          dostawca: 'Akan',
          anulowane: true,
          goods: const [GoodItem(truckId: '2026-15', towar: 'Anulowany')],
        ),
        // Active in-transit ride -> MUST match!
        Truck(
          id: '2026-42',
          nrRejAuta: '31FH383/31FH384',
          dostawca: 'Akan',
          dataRozladunku: DateTime(2026, 12, 14),
          goods: const [
            GoodItem(truckId: '2026-42', towar: 'Pomidory'),
            GoodItem(truckId: '2026-42', towar: 'Ogórki'),
          ],
        ),
        Truck(
          id: '2026-43',
          nrRejAuta: '31 HG 398 / 31 HG 399',
          dostawca: 'Biberciler',
          goods: const [GoodItem(truckId: '2026-43', towar: 'Mandarynka')],
        ),
        // Matched active truck with "Waiting for load" (no ETA) -> must NOT be auto-selected.
        Truck(
          id: '2026-44',
          nrRejAuta: '31 AB 100 / 31 AB 101',
          dostawca: 'Biberciler',
          goods: const [GoodItem(truckId: '2026-44', towar: 'Papryka')],
        ),
      ];

      final olderEmail = SledzikEmailMessage(
        uid: 10,
        sender: 'onurgul@gulsantr.com',
        subject: 'Truck location',
        sentAt: DateTime(2026, 12, 12, 10, 0),
        bodyText: '31 FH 383 / 31 FH 384 - AKAN / APS - BG Vidin',
      );
      final latestEmail = SledzikEmailMessage(
        uid: 11,
        sender: 'onurgul@gulsantr.com',
        subject: 'Truck location',
        sentAt: DateTime(2026, 12, 13, 9, 0),
        bodyText: '''
31 FH 383 / 31 FH 384 - AKAN / APS – Chyżne
31 HG 398 / 31 HG 399 - BİBERCİLER / APS – SK Sahy
31 AB 100 / 31 AB 101 - BİBERCİLER / APS – Waiting for load.
31 HG 992 / 31 HG 993 - AKAN / APS – Turkey
31 HG 894 / 31 HG 895 - GLOBUS / APS – Waiting for load.
''',
      );

      final snapshot = SledzikParser.buildSnapshot(
        emails: [latestEmail, olderEmail],
        trucks: trucks,
        config: config,
        usedDaysBack: 0,
        now: DateTime(2026, 12, 13, 10, 30),
      );

      expect(snapshot.matchedEntries.length, 3);
      // Only trucks with computed ETA are selected by default (2026-44 Waiting for load excluded).
      expect(snapshot.selectedTruckIds, ['2026-43', '2026-42']);

      final fh = snapshot.matchedEntries.firstWhere((e) => e.truckId == '2026-42');
      expect(fh.isImminent, isTrue);
      expect(fh.matchedRuleId, 'chyzne');
      expect(fh.defaultPlannedUnloadingDate, DateTime(2026, 12, 14));
      expect(fh.effectivePlannedUnloadingDate, DateTime(2026, 12, 14));
      expect(fh.towarySummary, 'Pomidory, Ogórki');
      expect(fh.previousSightings.length, 1);
      expect(fh.previousSightings.first.rawLocation, 'BG Vidin');

      final ab = snapshot.matchedEntries.firstWhere((e) => e.truckId == '2026-44');
      expect(ab.defaultPlannedUnloadingDate, isNull);
      expect(ab.effectivePlannedUnloadingDate, isNull);

      final hg398 =
          snapshot.matchedEntries.firstWhere((e) => e.truckId == '2026-43');
      expect(hg398.isImminent, isTrue);
      expect(hg398.matchedRuleId, 'sk_sahy');

      // Cancelled 31 HG 992 and GLOBUS Waiting for load should be unmatched.
      expect(snapshot.unmatchedEntries.length, 2);
      expect(
        snapshot.unmatchedEntries.any((e) => e.rawLocation == 'Waiting for load'),
        isTrue,
      );
    });
  });

  group('DartImapClient protocol & progressive bounded lookup', () {
    test('formatImapDate, parseImapInternalDate and parseUidSearchResponse work', () {
      expect(DartImapClient.formatImapDate(DateTime(2026, 12, 5)), '5-Dec-2026');
      final parsedDate =
          DartImapClient.parseImapInternalDate('13-Dec-2026 14:20:00 +0100');
      expect(parsedDate, isNotNull);
      expect(parsedDate!.toUtc().hour, 13);
      expect(
        DartImapClient.parseUidSearchResponse([
          '* SEARCH 12 45 99',
          'A0003 OK SEARCH completed',
        ]),
        [12, 45, 99],
      );
    });

    test('stops at today (offset=0) in strict read-only mode when trackable mail exists', () async {
      final server = await _MockImapServer.start();
      addTearDown(server.close);

      final refNow = DateTime(2026, 12, 13, 11, 0);
      server.referenceNow = refNow;
      server.emails = [
        const _MockImapEmail(
          uid: 101,
          dayOffsetFromNow: 0,
          sender: 'onurgul@gulsantr.com',
          internalDateHeader: '13-Dec-2026 09:00:00 +0100',
          rawRfc2822: 'From: onurgul@gulsantr.com\r\n'
              'Subject: Truck location\r\n'
              'Date: Sun, 13 Dec 2026 09:00:00 +0100\r\n'
              'Content-Type: text/plain; charset=utf-8\r\n'
              '\r\n'
              '31 FH 383 / 31 FH 384 - AKAN / APS - Turkey BORDER\r\n',
        ),
        const _MockImapEmail(
          uid: 99,
          dayOffsetFromNow: 1,
          sender: 'onurgul@gulsantr.com',
          internalDateHeader: '12-Dec-2026 09:00:00 +0100',
          rawRfc2822: 'From: onurgul@gulsantr.com\r\n'
              'Subject: Old location\r\n'
              'Date: Sat, 12 Dec 2026 09:00:00 +0100\r\n'
              '\r\n'
              '31 FH 383 / 31 FH 384 - AKAN / APS - Turkey\r\n',
        ),
      ];

      final client = const DartImapClient();
      final result = await client.fetchLatestMatchingEmails(
        config: SledzikImapConfig(
          host: '127.0.0.1',
          port: server.port,
          security: ImapSecurityMode.none,
          username: 'user@example.com',
          password: 'secret',
          maxLookbackDays: 2,
        ),
        rules: SledzikSenderRule.defaults(),
        hasTrackableLines: (msg) =>
            SledzikParser.parseEmailBody(msg.bodyText).isNotEmpty,
        now: refNow,
      );

      expect(result.usedDaysBack, 0);
      expect(result.messages.length, 1);
      expect(result.messages.first.uid, 101);

      // Must only issue one UID SEARCH (today) and never SELECT/STORE/\Seen.
      final searches =
          server.commands.where((c) => c.contains('UID SEARCH')).toList();
      expect(searches.length, 1);
      expect(searches.first, contains('SINCE 13-Dec-2026'));
      expect(server.commands.any((c) => c.contains('EXAMINE')), isTrue);
      expect(server.commands.any((c) => c.contains('BODY.PEEK[]')), isTrue);
      expect(server.commands.any((c) => c.contains('SELECT ')), isFalse);
      expect(server.commands.any((c) => c.contains('STORE ')), isFalse);
    });

    test('steps back 1 -> 2 days when empty today/yesterday and stops after maxLookbackDays', () async {
      final server = await _MockImapServer.start();
      addTearDown(server.close);

      final refNow = DateTime(2026, 12, 13, 11, 0);
      server.referenceNow = refNow;
      server.emails = [
        // Non-trackable email today (newsletter without plate lines) -> must fall back.
        const _MockImapEmail(
          uid: 201,
          dayOffsetFromNow: 0,
          sender: 'onurgul@gulsantr.com',
          internalDateHeader: '13-Dec-2026 08:00:00 +0100',
          rawRfc2822: 'From: onurgul@gulsantr.com\r\n'
              'Subject: Greetings\r\n'
              'Date: Sun, 13 Dec 2026 08:00:00 +0100\r\n'
              '\r\n'
              'Good morning, no update yet.\r\n',
        ),
        // Trackable email 2 days back.
        const _MockImapEmail(
          uid: 180,
          dayOffsetFromNow: 2,
          sender: 'onurgul@gulsantr.com',
          internalDateHeader: '11-Dec-2026 10:00:00 +0100',
          rawRfc2822: 'From: onurgul@gulsantr.com\r\n'
              'Subject: Truck location\r\n'
              'Date: Fri, 11 Dec 2026 10:00:00 +0100\r\n'
              '\r\n'
              '31 HG 398 / 31 HG 399 - BİBERCİLER / APS – RO\r\n',
        ),
      ];

      final client = const DartImapClient();
      final foundAtDay2 = await client.fetchLatestMatchingEmails(
        config: SledzikImapConfig(
          host: '127.0.0.1',
          port: server.port,
          security: ImapSecurityMode.none,
          username: 'user@example.com',
          password: 'secret',
          maxLookbackDays: 2,
        ),
        rules: SledzikSenderRule.defaults(),
        hasTrackableLines: (msg) =>
            SledzikParser.parseEmailBody(msg.bodyText).isNotEmpty,
        now: refNow,
      );

      expect(foundAtDay2.usedDaysBack, 2);
      expect(foundAtDay2.messages.length, 1);
      expect(foundAtDay2.messages.first.uid, 180);

      // Now verify when email is only 3 days back (> maxLookbackDays=2), lookup stops and returns nothing.
      server.commands.clear();
      server.emails = [
        const _MockImapEmail(
          uid: 150,
          dayOffsetFromNow: 3,
          sender: 'onurgul@gulsantr.com',
          internalDateHeader: '10-Dec-2026 10:00:00 +0100',
          rawRfc2822: 'From: onurgul@gulsantr.com\r\n'
              'Subject: Old location\r\n'
              '\r\n'
              '31 HG 398 / 31 HG 399 - BİBERCİLER / APS – Turkey\r\n',
        ),
      ];

      final notFound = await client.fetchLatestMatchingEmails(
        config: SledzikImapConfig(
          host: '127.0.0.1',
          port: server.port,
          security: ImapSecurityMode.none,
          username: 'user@example.com',
          password: 'secret',
          maxLookbackDays: 2,
        ),
        rules: SledzikSenderRule.defaults(),
        hasTrackableLines: (msg) =>
            SledzikParser.parseEmailBody(msg.bodyText).isNotEmpty,
        now: refNow,
      );

      expect(notFound.usedDaysBack, -1);
      expect(notFound.messages, isEmpty);
      final searches =
          server.commands.where((c) => c.contains('UID SEARCH')).toList();
      expect(searches.length, 3); // offset 0, 1, 2 only — does NOT search offset 3!
      expect(searches[0], contains('SINCE 13-Dec-2026'));
      expect(searches[1], contains('SINCE 12-Dec-2026 BEFORE 13-Dec-2026'));
      expect(searches[2], contains('SINCE 11-Dec-2026 BEFORE 12-Dec-2026'));
    });
  });

  group('SledzikStore DPAPI & SettingsBundle round-trip', () {
    test('persists config with encrypted password and snapshot cache, plus .apsconfig bundle', () async {
      final tempDir = Directory.systemTemp.createTempSync('sledzik_store_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final store = SledzikStore(baseDirectory: tempDir, persistToDisk: true);
      final initial = SledzikConfig.defaults().copyWith(
        imap: const SledzikImapConfig(
          host: 'imap.gulsantr.com',
          port: 993,
          security: ImapSecurityMode.sslTls,
          username: 'biuro@aps.pl',
          password: 'SuperTajneHasloImap!123',
          folder: 'INBOX',
          maxLookbackDays: 2,
        ),
      );
      await store.saveConfig(initial);

      final rawFileText = store.configFile.readAsStringSync();
      expect(rawFileText, isNot(contains('SuperTajneHasloImap!123')));

      final reloadedStore =
          SledzikStore(baseDirectory: tempDir, persistToDisk: true);
      final reloaded = await reloadedStore.load();
      expect(reloaded.imap.host, 'imap.gulsantr.com');
      expect(reloaded.imap.password, 'SuperTajneHasloImap!123');
      expect(reloaded.senderRules.first.senderEmail, 'onurgul@gulsantr.com');

      // Bundle export & import round-trip (sync + async isolate codecs).
      final syncStore = SyncConfigStore(baseDirectory: tempDir);
      final dbStore = DatabaseConfigStore(baseDirectory: tempDir);
      final symService = SymfoniaPzService(baseDirectory: tempDir);
      final appSettings = AppSettingsController(persistToDisk: false);

      final bundle = await SettingsBundleService.collectCurrentBundle(
        syncStore: syncStore,
        databaseStore: dbStore,
        symfoniaService: symService,
        sledzikStore: reloadedStore,
        settingsController: appSettings,
      );
      expect(bundle.hasSledzik, isTrue);

      final encoded = SettingsBundleService.encodeBundle(bundle);
      final decoded = SettingsBundleService.decodeBundle(encoded);
      expect(decoded.sledzik?.imap.password, 'SuperTajneHasloImap!123');

      final encodedAsync = await SettingsBundleService.encodeBundleAsync(
        bundle,
        password: 'bundle-pass',
        iterations: 1000,
      );
      final decodedAsync = await SettingsBundleService.decodeBundleAsync(
        encodedAsync,
        password: 'bundle-pass',
      );
      expect(decodedAsync.hasSledzik, isTrue);
      expect(decodedAsync.sledzik?.imap.password, 'SuperTajneHasloImap!123');

      final targetDir = Directory.systemTemp.createTempSync('sledzik_import_test_');
      addTearDown(() => targetDir.deleteSync(recursive: true));
      final targetSledzikStore =
          SledzikStore(baseDirectory: targetDir, persistToDisk: true);

      final summary = await SettingsBundleService.applyBundle(
        decodedAsync,
        syncStore: SyncConfigStore(baseDirectory: targetDir),
        databaseStore: DatabaseConfigStore(baseDirectory: targetDir),
        symfoniaService: SymfoniaPzService(baseDirectory: targetDir),
        sledzikStore: targetSledzikStore,
        settingsController: AppSettingsController(persistToDisk: false),
      );
      expect(summary.importedSledzik, isTrue);
      expect(targetSledzikStore.config.imap.username, 'biuro@aps.pl');
      expect(targetSledzikStore.config.imap.password, 'SuperTajneHasloImap!123');
    });

    test('persists planned unloading override, reset, and markPlannedDatesSaved in cache', () async {
      final tempDir = Directory.systemTemp.createTempSync('sledzik_cache_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final store = SledzikStore(baseDirectory: tempDir, persistToDisk: true);
      await store.saveSnapshot(
        SledzikSnapshot(
          checkedAt: DateTime(2026, 12, 13, 10, 0),
          scannedEmailCount: 1,
          usedDaysBack: 0,
          matchedEntries: [
            SledzikTrackingEntry(
              trackingKey: '2026-60',
              truckId: '2026-60',
              nrRejAuta: '31 FH 383',
              dostawca: 'Akan',
              towarySummary: 'Pomidory',
              rawLocation: 'RO',
              matchedRuleId: 'ro',
              matchedRuleName: 'RO',
              etaMinDays: 1,
              etaMaxDays: 2,
              etaDateFrom: DateTime(2026, 12, 14),
              etaDateTo: DateTime(2026, 12, 15),
              reportDate: DateTime(2026, 12, 13),
              emailSentAt: DateTime(2026, 12, 13, 9, 0),
              emailSender: 'onurgul@gulsantr.com',
              emailSubject: 'Truck location',
            ),
            SledzikTrackingEntry(
              trackingKey: '2026-61',
              truckId: '2026-61',
              nrRejAuta: '31 AB 100',
              dostawca: 'Globus',
              towarySummary: 'Ogórki',
              rawLocation: 'Waiting for load',
              reportDate: DateTime(2026, 12, 13),
              emailSentAt: DateTime(2026, 12, 13, 9, 0),
              emailSender: 'onurgul@gulsantr.com',
              emailSubject: 'Truck location',
            ),
          ],
          unmatchedEntries: const [],
          selectedTruckIds: const ['2026-60'],
        ),
      );

      // Override date on ETA-less truck -> automatically selects it and persists.
      await store.updatePlannedUnloadingDate('2026-61', DateTime(2026, 12, 22));
      expect(store.snapshot!.selectedTruckIds, ['2026-60', '2026-61']);

      final reloaded = SledzikStore(baseDirectory: tempDir, persistToDisk: true);
      await reloaded.load();
      final e61 = reloaded.snapshot!.matchedEntries
          .firstWhere((e) => e.truckId == '2026-61');
      expect(e61.hasPlannedUnloadingOverride, isTrue);
      expect(e61.effectivePlannedUnloadingDate, DateTime(2026, 12, 22));

      // Reset override on ETA-less truck -> clears override and deselects it.
      await reloaded.updatePlannedUnloadingDate('2026-61', null);
      expect(reloaded.snapshot!.selectedTruckIds, ['2026-60']);

      await reloaded.markPlannedDatesSaved(
        {'2026-60': DateTime(2026, 12, 15)},
        DateTime(2026, 12, 13, 12, 0),
      );
      expect(
        reloaded.snapshot!.matchedEntries.first.dataRozladunku,
        DateTime(2026, 12, 15),
      );
      expect(reloaded.snapshot!.lastDbSyncAt, DateTime(2026, 12, 13, 12, 0));
    });
  });

  group('SledzikPage & SledzikSettingsDialog widgets', () {
    testWidgets(
      'checks mail, highlights Chyżne, shows upper-bound ETA, edits date per card, and saves selected planned unloading dates',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final store = SledzikStore(persistToDisk: false);
        await store.saveConfig(
          SledzikConfig.defaults().copyWith(
            imap: const SledzikImapConfig(
              host: 'imap.example.com',
              port: 993,
              username: 'biuro@aps.pl',
              password: 'pass',
            ),
          ),
        );

        final fakeImap = _FakeImapClient(
          fetchResult: ImapFetchResult(
            usedDaysBack: 0,
            scannedEmailCount: 1,
            messages: [
              SledzikEmailMessage(
                uid: 1,
                sender: 'onurgul@gulsantr.com',
                subject: 'Truck location',
                sentAt: DateTime(2026, 12, 13, 9, 30),
                bodyText: '''
31 FH 383 / 31 FH 384 - AKAN / APS – Chyżne
31 HG 398 / 31 HG 399 - BİBERCİLER / APS – Turkey
31 HG 894 / 31 HG 895 - GLOBUS / APS – Waiting for load.
''',
              ),
            ],
          ),
        );

        final trucks = [
          Truck(
            id: '2026-50',
            nrRejAuta: '31 FH 383 / 31 FH 384',
            dostawca: 'Akan',
            dataRozladunku: DateTime(2026, 12, 16),
            goods: const [GoodItem(truckId: '2026-50', towar: 'Pomidory')],
          ),
          Truck(
            id: '2026-51',
            nrRejAuta: '31 HG 398 / 31 HG 399',
            dostawca: 'Biberciler',
            goods: const [GoodItem(truckId: '2026-51', towar: 'Ogórki')],
          ),
        ];

        Map<String, DateTime>? savedDates;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SledzikPage(
                storeOverride: store,
                imapClientOverride: fakeImap,
                trucksOverride: trucks,
                nowOverride: DateTime(2026, 12, 13, 10, 0),
                onSavePlannedDatesOverride: (dates) async {
                  savedDates = dates;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Sprawdź maile').first);
        await tester.pumpAndSettle();

        expect(fakeImap.fetchCalls, 1);
        expect(find.text('2026-50'), findsOneWidget);
        expect(find.text('Pomidory'), findsOneWidget);
        expect(find.text('2026-51'), findsOneWidget);
        expect(find.text('Ogórki'), findsOneWidget);
        expect(find.text('Możliwy dojazd jutro!'), findsOneWidget);

        // Verify no checkboxes, pending changes badge, email date, and per-card action buttons.
        expect(find.byType(Checkbox), findsNothing);
        expect(find.text('Przewidywany czas'), findsNWidgets(2));
        expect(find.textContaining('ETA:'), findsNothing);
        expect(find.byTooltip('Zmień datę w kalendarzu'), findsNothing);
        expect(find.byIcon(Icons.edit_calendar_outlined), findsNothing);
        expect(find.text('Data maila: 13.12.2026 09:30'), findsNWidgets(3));
        expect(find.text('Do zmiany: 2'), findsOneWidget);
        expect(find.text('Zmień plan. rozładowanie'), findsNWidgets(2));
        expect(find.text('16.12.2026'), findsOneWidget);
        expect(find.text('14.12.2026'), findsOneWidget);
        expect(find.text('Brak w bazie'), findsOneWidget);
        expect(find.text('20.12.2026'), findsOneWidget);
        expect(find.text('Zapisz wszystkie (2)'), findsOneWidget);

        // Tap card's "Zmień plan. rozładowanie" button directly -> saves ONLY 2026-50 immediately.
        await tester.tap(find.text('Zmień plan. rozładowanie').first);
        await tester.pumpAndSettle();

        expect(savedDates, {'2026-50': DateTime(2026, 12, 14)});
        expect(find.textContaining('• BEZ ZMIAN'), findsNothing);
        expect(find.text('Planowane rozładowanie'), findsOneWidget);
        expect(find.text('Bez zmian'), findsOneWidget);
        expect(find.text('Zmień plan. rozładowanie'), findsOneWidget);
        expect(find.text('Do zmiany: 1'), findsOneWidget);
        expect(find.text('Zapisz wszystkie (1)'), findsOneWidget);

        // Clicking "Planowane rozładowanie / Bez zmian" opens date picker and saves new date immediately.
        await tester.tap(find.text('Bez zmian'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('17'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(savedDates, {'2026-50': DateTime(2026, 12, 17)});
        expect(find.text('17.12.2026'), findsOneWidget);
        expect(find.text('Bez zmian'), findsOneWidget);

        // Expand unmatched collapsible section to verify Waiting for load appears locally.
        await tester.tap(find.textContaining('Nieprzypisane wpisy z maila'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Waiting for load'), findsOneWidget);

        // Tap "Zapisz wszystkie (1)" -> saves ONLY remaining proposed change (2026-51).
        await tester.tap(find.text('Zapisz wszystkie (1)'));
        await tester.pumpAndSettle();

        expect(savedDates, {'2026-51': DateTime(2026, 12, 20)});
        expect(find.text('Planowane rozładowanie'), findsNWidgets(2));
        expect(find.text('Bez zmian'), findsNWidgets(2));
        expect(find.text('Wszystkie daty aktualne'), findsOneWidget);
        expect(find.text('Zapisz wszystkie'), findsOneWidget);
      },
    );

    testWidgets('SledzikSettingsDialog edits and saves rules to SledzikStore', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = SledzikStore(persistToDisk: false);
      await store.load();
      final fakeImap = _FakeImapClient(
        fetchResult: const ImapFetchResult(
          messages: [],
          usedDaysBack: -1,
          scannedEmailCount: 0,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SledzikSettingsDialog(
              storeOverride: store,
              imapClientOverride: fakeImap,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Connection/encryption banner removed; "Testuj połączenie" sits on the left of action buttons.
      expect(find.textContaining('EXAMINE'), findsNothing);
      expect(find.textContaining('DPAPI'), findsNothing);
      final testBtnRect = tester.getRect(find.text('Testuj połączenie'));
      final cancelBtnRect = tester.getRect(find.text('Anuluj'));
      final saveBtnRect = tester.getRect(find.text('Zapisz ustawienia'));
      expect(testBtnRect.center.dy, closeTo(cancelBtnRect.center.dy, 2.0));
      expect(cancelBtnRect.center.dy, closeTo(saveBtnRect.center.dy, 2.0));
      expect(testBtnRect.right, lessThan(cancelBtnRect.left));

      // Switch to Senders tab and add a second sender rule.
      await tester.tap(find.text('Nadawcy'));
      await tester.pumpAndSettle();
      expect(find.text('onurgul@gulsantr.com'), findsOneWidget);

      await tester.tap(find.text('Dodaj nadawcę'));
      await tester.pumpAndSettle();
      // Fill label and email inside add-sender alert dialog:
      final dialogFields = find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogFields.at(0), 'Nowy Dostawca');
      await tester.enterText(dialogFields.at(1), 'logistics@example.tr');
      await tester.tap(find.text('Zapisz'));
      await tester.pumpAndSettle();

      expect(find.text('logistics@example.tr'), findsOneWidget);

      await tester.tap(find.text('Zapisz ustawienia'));
      await tester.pumpAndSettle();

      expect(store.config.senderRules.length, 2);
      expect(
        store.config.senderRules.any((r) => r.senderEmail == 'logistics@example.tr'),
        isTrue,
      );
    });
  });
}
