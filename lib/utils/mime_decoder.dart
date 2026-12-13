import 'dart:convert';
import 'dart:typed_data';

/// Decoded headers and plain-text body extracted from a raw RFC 2822 / MIME email.
class MimeDecodedEmail {
  const MimeDecodedEmail({
    required this.from,
    required this.subject,
    required this.date,
    required this.bodyText,
  });

  final String from;
  final String subject;
  final DateTime? date;
  final String bodyText;
}

/// Pure-Dart RFC 2047 / RFC 2045 MIME decoder supporting `multipart/*`,
/// `base64`, `quoted-printable`, HTML fallback, and Turkish/Polish charsets.
class MimeDecoder {
  const MimeDecoder._();

  static final RegExp _encodedWordRegex = RegExp(
    r'=\?([^?]+)\?([bBqQ])\?([^?]*)\?=',
  );
  static final RegExp _adjacentEncodedWordsRegex = RegExp(
    r'(\?=)\s+(=\?)',
  );
  static final RegExp _boundaryParamRegex = RegExp(
    r'''boundary\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s;]+))''',
    caseSensitive: false,
  );
  static final RegExp _charsetParamRegex = RegExp(
    r'''charset\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s;]+))''',
    caseSensitive: false,
  );
  static final RegExp _rfc2822DateRegex = RegExp(
    r'^(?:[A-Za-z]{3},\s*)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s+([+-]\d{4}|[A-Za-z]{1,5}))?',
  );

  static const Map<String, int> _months = {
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

  /// Decodes raw RFC 2822 email bytes into clean headers and readable body text.
  static MimeDecodedEmail decodeRawMessage(
    Uint8List rawBytes, {
    DateTime? fallbackDate,
  }) {
    final split = _splitHeaderAndBody(rawBytes);
    final headerText = latin1.decode(split.headerBytes, allowInvalid: true);
    final headers = _parseHeaders(headerText);

    final from = decodeHeaderValue(headers['from'] ?? '');
    final subject = decodeHeaderValue(headers['subject'] ?? '');
    final parsedDate = parseRfc2822Date(headers['date'] ?? '') ?? fallbackDate;
    final bodyText = _decodeEntity(headers, split.bodyBytes).trim();

    return MimeDecodedEmail(
      from: from,
      subject: subject,
      date: parsedDate,
      bodyText: bodyText,
    );
  }

  /// Decodes RFC 2047 `=?charset?B|Q?...?=` encoded header tokens.
  static String decodeHeaderValue(String raw) {
    if (!raw.contains('=?')) return raw.trim();
    final collapsed = raw.replaceAll(_adjacentEncodedWordsRegex, r'$1$2');
    return collapsed.replaceAllMapped(_encodedWordRegex, (match) {
      final charset = match.group(1) ?? 'utf-8';
      final encoding = (match.group(2) ?? 'Q').toUpperCase();
      final payload = match.group(3) ?? '';
      try {
        if (encoding == 'B') {
          final bytes = base64Decode(payload.replaceAll(RegExp(r'\s+'), ''));
          return decodeCharset(bytes, charset);
        }
        // RFC 2047 Q-encoding uses '_' for spaces.
        final bytes = _decodeQuotedPrintableBytes(
          payload.replaceAll('_', ' '),
          isHeaderQ: true,
        );
        return decodeCharset(bytes, charset);
      } catch (_) {
        return match.group(0) ?? '';
      }
    }).trim();
  }

  /// Parses an RFC 2822 `Date` header into a local [DateTime].
  static DateTime? parseRfc2822Date(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\([^)]*\)'), ' ').trim();
    if (cleaned.isEmpty) return null;
    final match = _rfc2822DateRegex.firstMatch(cleaned);
    if (match == null) {
      return DateTime.tryParse(cleaned)?.toLocal();
    }

    final day = int.tryParse(match.group(1)!);
    final month = _months[match.group(2)!.toLowerCase()];
    var year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final second = int.tryParse(match.group(6) ?? '0') ?? 0;

    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        minute == null) {
      return null;
    }
    if (year < 100) year += year >= 70 ? 1900 : 2000;

    final tzRaw = match.group(7)?.trim() ?? '';
    int? offsetMinutes;
    if (RegExp(r'^[+-]\d{4}$').hasMatch(tzRaw)) {
      final sign = tzRaw.startsWith('-') ? -1 : 1;
      final tzHours = int.parse(tzRaw.substring(1, 3));
      final tzMins = int.parse(tzRaw.substring(3, 5));
      offsetMinutes = sign * (tzHours * 60 + tzMins);
    } else {
      offsetMinutes = switch (tzRaw.toUpperCase()) {
        'UTC' || 'GMT' || 'UT' || 'Z' => 0,
        'CET' => 60,
        'CEST' || 'EET' => 120,
        'EEST' || 'TRT' => 180,
        _ => null,
      };
    }

    if (offsetMinutes == null) {
      return DateTime(year, month, day, hour, minute, second);
    }
    final utcMillis =
        DateTime.utc(year, month, day, hour, minute, second).millisecondsSinceEpoch -
            offsetMinutes * 60 * 1000;
    return DateTime.fromMillisecondsSinceEpoch(utcMillis, isUtc: true).toLocal();
  }

  /// Decodes raw bytes using common email charsets (including Turkish Windows-1254).
  static String decodeCharset(List<int> bytes, String? charset) {
    final normalized = (charset ?? 'utf-8').trim().toLowerCase().replaceAll('_', '-');
    if (normalized.isEmpty || normalized == 'utf-8' || normalized == 'utf8') {
      return utf8.decode(bytes, allowMalformed: true);
    }
    if (normalized == 'us-ascii' ||
        normalized == 'ascii' ||
        normalized == 'iso-8859-1' ||
        normalized == 'latin1') {
      return latin1.decode(bytes, allowInvalid: true);
    }
    if (normalized == 'iso-8859-9' ||
        normalized == 'latin5' ||
        normalized == 'windows-1254' ||
        normalized == 'cp1254') {
      return _decodeSingleByteMap(bytes, _windows1254High);
    }
    if (normalized == 'windows-1250' || normalized == 'cp1250') {
      return _decodeSingleByteMap(bytes, _windows1250High);
    }
    if (normalized == 'iso-8859-2' || normalized == 'latin2') {
      return _decodeSingleByteMap(bytes, _iso88592High);
    }
    if (normalized == 'windows-1252' || normalized == 'cp1252') {
      return _decodeSingleByteMap(bytes, _windows1252High);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static String _decodeEntity(Map<String, String> headers, Uint8List bodyBytes) {
    final contentType = headers['content-type'] ?? 'text/plain; charset=utf-8';
    final lowerCt = contentType.toLowerCase();

    if (lowerCt.contains('multipart/')) {
      final bMatch = _boundaryParamRegex.firstMatch(contentType);
      final boundary =
          bMatch?.group(1) ?? bMatch?.group(2) ?? bMatch?.group(3);
      if (boundary != null && boundary.isNotEmpty) {
        final parts = _splitMultipart(bodyBytes, boundary);
        String? htmlFallback;
        for (final partBytes in parts) {
          final split = _splitHeaderAndBody(partBytes);
          final partHeaders =
              _parseHeaders(latin1.decode(split.headerBytes, allowInvalid: true));
          final partCt =
              (partHeaders['content-type'] ?? 'text/plain').toLowerCase();
          final decoded = _decodeEntity(partHeaders, split.bodyBytes);
          if (decoded.trim().isEmpty) continue;
          if (partCt.contains('text/plain') || partCt.startsWith('multipart/')) {
            return decoded;
          }
          if (partCt.contains('text/html') && htmlFallback == null) {
            htmlFallback = decoded;
          }
        }
        return htmlFallback ?? '';
      }
    }

    if (lowerCt.contains('image/') ||
        lowerCt.contains('application/') ||
        lowerCt.contains('audio/') ||
        lowerCt.contains('video/')) {
      return '';
    }

    final transferEncoding =
        (headers['content-transfer-encoding'] ?? '').trim().toLowerCase();
    final cMatch = _charsetParamRegex.firstMatch(contentType);
    final charset =
        cMatch?.group(1) ?? cMatch?.group(2) ?? cMatch?.group(3) ?? 'utf-8';

    List<int> decodedBytes;
    if (transferEncoding == 'base64') {
      final rawStr = latin1.decode(bodyBytes, allowInvalid: true);
      final compact = rawStr.replaceAll(RegExp(r'\s+'), '');
      try {
        final padded = compact.length % 4 == 0
            ? compact
            : compact.padRight(compact.length + (4 - compact.length % 4), '=');
        decodedBytes = base64Decode(padded);
      } catch (_) {
        decodedBytes = bodyBytes;
      }
    } else if (transferEncoding == 'quoted-printable') {
      final rawStr = latin1.decode(bodyBytes, allowInvalid: true);
      decodedBytes = _decodeQuotedPrintableBytes(rawStr);
    } else {
      decodedBytes = bodyBytes;
    }

    final text = decodeCharset(decodedBytes, charset);
    if (lowerCt.contains('text/html')) {
      return htmlToPlainText(text);
    }
    return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  /// Converts an HTML email body into line-oriented plain text.
  static String htmlToPlainText(String html) {
    var out = html;
    out = out.replaceAll(
      RegExp(r'<(script|style|head)[^>]*>[\s\S]*?</\1>', caseSensitive: false),
      '',
    );
    out = out.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      '\n',
    );
    out = out.replaceAll(
      RegExp(r'</(p|div|tr|li|h[1-6]|blockquote)>', caseSensitive: false),
      '\n',
    );
    out = out.replaceAll(RegExp(r'<td[^>]*>', caseSensitive: false), ' ');
    out = out.replaceAll(RegExp(r'<[^>]+>'), '');
    out = _decodeHtmlEntities(out);
    out = out.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return out.trim();
  }

  static String _decodeHtmlEntities(String text) {
    var out = text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#160;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&ndash;', '–')
        .replaceAll('&mdash;', '—')
        .replaceAll('&minus;', '-');

    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null && code > 0 ? String.fromCharCode(code) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null && code > 0 ? String.fromCharCode(code) : m.group(0)!;
    });
    return out;
  }

  static ({Uint8List headerBytes, Uint8List bodyBytes}) _splitHeaderAndBody(
    Uint8List raw,
  ) {
    for (var i = 0; i < raw.length; i++) {
      if (i + 3 < raw.length &&
          raw[i] == 13 &&
          raw[i + 1] == 10 &&
          raw[i + 2] == 13 &&
          raw[i + 3] == 10) {
        return (
          headerBytes: raw.sublist(0, i),
          bodyBytes: raw.sublist(i + 4),
        );
      }
      if (i + 1 < raw.length && raw[i] == 10 && raw[i + 1] == 10) {
        return (
          headerBytes: raw.sublist(0, i),
          bodyBytes: raw.sublist(i + 2),
        );
      }
    }
    return (headerBytes: raw, bodyBytes: Uint8List(0));
  }

  static Map<String, String> _parseHeaders(String headerText) {
    final unfolded = headerText
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'\n[ \t]+'), ' ');
    final map = <String, String>{};
    for (final line in unfolded.split('\n')) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final name = line.substring(0, colon).trim().toLowerCase();
      final val = line.substring(colon + 1).trim();
      map[name] = val;
    }
    return map;
  }

  static List<Uint8List> _splitMultipart(Uint8List bodyBytes, String boundary) {
    final text = latin1.decode(bodyBytes, allowInvalid: true);
    final marker = '--$boundary';
    final segments = text.split(marker);
    if (segments.length <= 1) return const [];

    final parts = <Uint8List>[];
    for (var i = 1; i < segments.length; i++) {
      var seg = segments[i];
      if (seg.startsWith('--')) break; // Closing boundary `--boundary--`
      if (seg.startsWith('\r\n')) {
        seg = seg.substring(2);
      } else if (seg.startsWith('\n')) {
        seg = seg.substring(1);
      }
      if (seg.endsWith('\r\n')) {
        seg = seg.substring(0, seg.length - 2);
      } else if (seg.endsWith('\n')) {
        seg = seg.substring(0, seg.length - 1);
      }
      if (seg.isEmpty) continue;
      parts.add(Uint8List.fromList(latin1.encode(seg)));
    }
    return parts;
  }

  static Uint8List _decodeQuotedPrintableBytes(
    String input, {
    bool isHeaderQ = false,
  }) {
    final cleaned = isHeaderQ
        ? input
        : input.replaceAll('=\r\n', '').replaceAll('=\n', '');
    final out = <int>[];
    for (var i = 0; i < cleaned.length; i++) {
      final ch = cleaned.codeUnitAt(i);
      if (ch == 61 /* '=' */ && i + 2 < cleaned.length) {
        final hex = cleaned.substring(i + 1, i + 3);
        final byteVal = int.tryParse(hex, radix: 16);
        if (byteVal != null) {
          out.add(byteVal);
          i += 2;
          continue;
        }
      }
      out.add(ch & 0xFF);
    }
    return Uint8List.fromList(out);
  }

  static String _decodeSingleByteMap(List<int> bytes, List<int> highTable) {
    final codes = List<int>.filled(bytes.length, 0);
    for (var i = 0; i < bytes.length; i++) {
      final b = bytes[i] & 0xFF;
      codes[i] = b < 0x80 ? b : highTable[b - 0x80];
    }
    return String.fromCharCodes(codes);
  }

  // Windows-1254 / ISO-8859-9 hybrid (0x80..0xFF) supporting Turkish characters.
  static const List<int> _windows1254High = [
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x008E, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x009E, 0x0178,
    0x00A0, 0x00A1, 0x00A2, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7,
    0x00A8, 0x00A9, 0x00AA, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x00AF,
    0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x00B4, 0x00B5, 0x00B6, 0x00B7,
    0x00B8, 0x00B9, 0x00BA, 0x00BB, 0x00BC, 0x00BD, 0x00BE, 0x00BF,
    0x00C0, 0x00C1, 0x00C2, 0x00C3, 0x00C4, 0x00C5, 0x00C6, 0x00C7,
    0x00C8, 0x00C9, 0x00CA, 0x00CB, 0x00CC, 0x00CD, 0x00CE, 0x00CF,
    0x011E, 0x00D1, 0x00D2, 0x00D3, 0x00D4, 0x00D5, 0x00D6, 0x00D7,
    0x00D8, 0x00D9, 0x00DA, 0x00DB, 0x00DC, 0x0130, 0x015E, 0x00DF,
    0x00E0, 0x00E1, 0x00E2, 0x00E3, 0x00E4, 0x00E5, 0x00E6, 0x00E7,
    0x00E8, 0x00E9, 0x00EA, 0x00EB, 0x00EC, 0x00ED, 0x00EE, 0x00EF,
    0x011F, 0x00F1, 0x00F2, 0x00F3, 0x00F4, 0x00F5, 0x00F6, 0x00F7,
    0x00F8, 0x00F9, 0x00FA, 0x00FB, 0x00FC, 0x0131, 0x015F, 0x00FF,
  ];

  // Windows-1250 (0x80..0xFF) supporting Polish / Central European characters.
  static const List<int> _windows1250High = [
    0x20AC, 0x0081, 0x201A, 0x0083, 0x201E, 0x2026, 0x2020, 0x2021,
    0x0088, 0x2030, 0x0160, 0x2039, 0x015A, 0x0164, 0x017D, 0x0179,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x0098, 0x2122, 0x0161, 0x203A, 0x015B, 0x0165, 0x017E, 0x017A,
    0x00A0, 0x02C7, 0x02D8, 0x0141, 0x00A4, 0x0104, 0x00A6, 0x00A7,
    0x00A8, 0x00A9, 0x015E, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x017B,
    0x00B0, 0x00B1, 0x02DB, 0x0142, 0x00B4, 0x00B5, 0x00B6, 0x00B7,
    0x00B8, 0x0105, 0x015F, 0x00BB, 0x013D, 0x02DD, 0x013E, 0x017C,
    0x0154, 0x00C1, 0x00C2, 0x0102, 0x00C4, 0x0139, 0x0106, 0x00C7,
    0x010C, 0x00C9, 0x0118, 0x00CB, 0x011A, 0x00CD, 0x00CE, 0x010E,
    0x0110, 0x0143, 0x0147, 0x00D3, 0x00D4, 0x0150, 0x00D6, 0x00D7,
    0x0158, 0x016E, 0x00DA, 0x0170, 0x00DC, 0x00DD, 0x0162, 0x00DF,
    0x0155, 0x00E1, 0x00E2, 0x0103, 0x00E4, 0x013A, 0x0107, 0x00E7,
    0x010D, 0x00E9, 0x0119, 0x00EB, 0x011B, 0x00ED, 0x00EE, 0x010F,
    0x0111, 0x0144, 0x0148, 0x00F3, 0x00F4, 0x0151, 0x00F6, 0x00F7,
    0x0159, 0x016F, 0x00FA, 0x0171, 0x00FC, 0x00FD, 0x0163, 0x02D9,
  ];

  // ISO-8859-2 (0x80..0xFF)
  static const List<int> _iso88592High = [
    0x0080, 0x0081, 0x0082, 0x0083, 0x0084, 0x0085, 0x0086, 0x0087,
    0x0088, 0x0089, 0x008A, 0x008B, 0x008C, 0x008D, 0x008E, 0x008F,
    0x0090, 0x0091, 0x0092, 0x0093, 0x0094, 0x0095, 0x0096, 0x0097,
    0x0098, 0x0099, 0x009A, 0x009B, 0x009C, 0x009D, 0x009E, 0x009F,
    0x00A0, 0x0104, 0x02D8, 0x0141, 0x00A4, 0x013D, 0x015A, 0x00A7,
    0x00A8, 0x0160, 0x015E, 0x0164, 0x0179, 0x00AD, 0x017D, 0x017B,
    0x00B0, 0x0105, 0x02DB, 0x0142, 0x00B4, 0x013E, 0x015B, 0x02C7,
    0x00B8, 0x0161, 0x015F, 0x0165, 0x017A, 0x02DD, 0x017E, 0x017C,
    0x0154, 0x00C1, 0x00C2, 0x0102, 0x00C4, 0x0139, 0x0106, 0x00C7,
    0x010C, 0x00C9, 0x0118, 0x00CB, 0x011A, 0x00CD, 0x00CE, 0x010E,
    0x0110, 0x0143, 0x0147, 0x00D3, 0x00D4, 0x0150, 0x00D6, 0x00D7,
    0x0158, 0x016E, 0x00DA, 0x0170, 0x00DC, 0x00DD, 0x0162, 0x00DF,
    0x0155, 0x00E1, 0x00E2, 0x0103, 0x00E4, 0x013A, 0x0107, 0x00E7,
    0x010D, 0x00E9, 0x0119, 0x00EB, 0x011B, 0x00ED, 0x00EE, 0x010F,
    0x0111, 0x0144, 0x0148, 0x00F3, 0x00F4, 0x0151, 0x00F6, 0x00F7,
    0x0159, 0x016F, 0x00FA, 0x0171, 0x00FC, 0x00FD, 0x0163, 0x02D9,
  ];

  // Windows-1252 (0x80..0xFF)
  static const List<int> _windows1252High = [
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
    0x00A0, 0x00A1, 0x00A2, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7,
    0x00A8, 0x00A9, 0x00AA, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x00AF,
    0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x00B4, 0x00B5, 0x00B6, 0x00B7,
    0x00B8, 0x00B9, 0x00BA, 0x00BB, 0x00BC, 0x00BD, 0x00BE, 0x00BF,
    0x00C0, 0x00C1, 0x00C2, 0x00C3, 0x00C4, 0x00C5, 0x00C6, 0x00C7,
    0x00C8, 0x00C9, 0x00CA, 0x00CB, 0x00CC, 0x00CD, 0x00CE, 0x00CF,
    0x00D0, 0x00D1, 0x00D2, 0x00D3, 0x00D4, 0x00D5, 0x00D6, 0x00D7,
    0x00D8, 0x00D9, 0x00DA, 0x00DB, 0x00DC, 0x00DD, 0x00DE, 0x00DF,
    0x00E0, 0x00E1, 0x00E2, 0x00E3, 0x00E4, 0x00E5, 0x00E6, 0x00E7,
    0x00E8, 0x00E9, 0x00EA, 0x00EB, 0x00EC, 0x00ED, 0x00EE, 0x00EF,
    0x00F0, 0x00F1, 0x00F2, 0x00F3, 0x00F4, 0x00F5, 0x00F6, 0x00F7,
    0x00F8, 0x00F9, 0x00FA, 0x00FB, 0x00FC, 0x00FD, 0x00FE, 0x00FF,
  ];
}
