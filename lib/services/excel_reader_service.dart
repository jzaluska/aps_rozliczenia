import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Raw grid extracted from a single Excel worksheet (read-only).
class ExcelSheetTable {
  const ExcelSheetTable({
    required this.sheetName,
    required this.availableSheets,
    required this.headers,
    required this.rows,
    required this.rowNumbers,
  });

  final String sheetName;
  final List<String> availableSheets;
  final List<String> headers;
  final List<List<dynamic>> rows;
  final List<int> rowNumbers;
}

class _WorkbookSheetRef {
  const _WorkbookSheetRef({
    required this.name,
    required this.targetPath,
  });

  final String name;
  final String targetPath;
}

/// Lightweight, read-only `.xlsx` workbook parser built on `archive` + `xml`.
/// Handles shared strings (including rich text), inline strings, booleans,
/// cached formula values, built-in/custom Excel date formats, and sparse rows
/// without ever writing to or locking the source workbook.
class ExcelReaderService {
  const ExcelReaderService._();

  // Standard OOXML built-in date/time number format IDs.
  static const Set<int> _builtInDateFmtIds = {
    14, 15, 16, 17, 18, 19, 20, 21, 22, 27, 28, 29, 30, 31, 32, 33, 34, 35,
    36, 45, 46, 47, 50, 51, 52, 53, 54, 55, 56, 57, 58,
  };

  /// Returns the ordered list of worksheet names inside an `.xlsx` file.
  static List<String> listSheetNames(Uint8List bytes) {
    final archive = _decodeArchive(bytes);
    return _readSheetRefs(archive).map((s) => s.name).toList();
  }

  /// Extracts header row and data rows from [preferredSheetName] (case-insensitive).
  /// When [preferredSheetName] is empty, picks the first sheet containing a
  /// `NR AUTA` header row (falling back to the first worksheet).
  static ExcelSheetTable readWorkbook(
    Uint8List bytes, {
    String? preferredSheetName,
  }) {
    final archive = _decodeArchive(bytes);
    final sheets = _readSheetRefs(archive);
    if (sheets.isEmpty) {
      throw const FormatException('Plik Excel nie zawiera żadnych zakładek.');
    }

    final availableNames = sheets.map((s) => s.name).toList();
    final is1904 = _is1904DateSystem(archive);
    final sharedStrings = _readSharedStrings(archive);
    final dateStyleIndices = _readDateStyleIndices(archive);

    _WorkbookSheetRef? chosen;
    final trimmedPreferred = preferredSheetName?.trim() ?? '';
    if (trimmedPreferred.isNotEmpty) {
      for (final s in sheets) {
        if (s.name.trim().toLowerCase() == trimmedPreferred.toLowerCase()) {
          chosen = s;
          break;
        }
      }
      if (chosen == null) {
        throw FormatException(
          'Nie znaleziono zakładki „$trimmedPreferred” w pliku Excel. '
          'Dostępne zakładki: ${availableNames.join(', ')}.',
        );
      }
    } else {
      // Auto-detect the first worksheet that contains a "NR AUTA" header row.
      for (final s in sheets) {
        final rawRows = _readWorksheetRows(
          archive: archive,
          sheetPath: s.targetPath,
          sharedStrings: sharedStrings,
          dateStyleIndices: dateStyleIndices,
          is1904: is1904,
          maxRows: 12,
        );
        if (_findHeaderRowIndex(rawRows) != null) {
          chosen = s;
          break;
        }
      }
      chosen ??= sheets.first;
    }

    final allRows = _readWorksheetRows(
      archive: archive,
      sheetPath: chosen.targetPath,
      sharedStrings: sharedStrings,
      dateStyleIndices: dateStyleIndices,
      is1904: is1904,
    );

    if (allRows.isEmpty) {
      return ExcelSheetTable(
        sheetName: chosen.name,
        availableSheets: availableNames,
        headers: const [],
        rows: const [],
        rowNumbers: const [],
      );
    }

    final headerIdx = _findHeaderRowIndex(allRows) ?? 0;
    final headerRow = allRows[headerIdx].values;
    final headers = headerRow.map((e) => e?.toString() ?? '').toList();

    final dataRows = <List<dynamic>>[];
    final rowNumbers = <int>[];
    for (var i = headerIdx + 1; i < allRows.length; i++) {
      dataRows.add(allRows[i].values);
      rowNumbers.add(allRows[i].rowNumber);
    }

    return ExcelSheetTable(
      sheetName: chosen.name,
      availableSheets: availableNames,
      headers: headers,
      rows: dataRows,
      rowNumbers: rowNumbers,
    );
  }

  static Archive _decodeArchive(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('Wybrany plik Excel jest pusty.');
    }
    try {
      return ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException(
        'Nie udało się otworzyć pliku jako arkusza .xlsx. '
        'Upewnij się, że plik ma format Excel (.xlsx), a nie starszy .xls.',
      );
    }
  }

  static ArchiveFile? _findEntry(Archive archive, String path) {
    final normalized = path.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '').toLowerCase();
    for (final file in archive.files) {
      final candidate = file.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '').toLowerCase();
      if (candidate == normalized) return file;
    }
    return null;
  }

  static String? _readEntryUtf8(Archive archive, String path) {
    final entry = _findEntry(archive, path);
    if (entry == null) return null;
    return utf8.decode(entry.content, allowMalformed: true);
  }

  static bool _is1904DateSystem(Archive archive) {
    final xmlText = _readEntryUtf8(archive, 'xl/workbook.xml');
    if (xmlText == null) return false;
    try {
      final doc = XmlDocument.parse(xmlText);
      for (final pr in doc.descendants.whereType<XmlElement>()) {
        if (pr.name.local == 'workbookPr') {
          final v = pr.getAttribute('date1904')?.toLowerCase();
          return v == '1' || v == 'true';
        }
      }
    } catch (_) {}
    return false;
  }

  static List<_WorkbookSheetRef> _readSheetRefs(Archive archive) {
    final workbookXml = _readEntryUtf8(archive, 'xl/workbook.xml');
    if (workbookXml == null) {
      throw const FormatException('Brak pliku xl/workbook.xml wewnątrz arkusza .xlsx.');
    }

    final relTargets = <String, String>{};
    final relsXml = _readEntryUtf8(archive, 'xl/_rels/workbook.xml.rels');
    if (relsXml != null) {
      final relDoc = XmlDocument.parse(relsXml);
      for (final rel in relDoc.descendants.whereType<XmlElement>()) {
        if (rel.name.local == 'Relationship') {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null) {
            relTargets[id] = _resolveWorkbookTarget(target);
          }
        }
      }
    }

    final doc = XmlDocument.parse(workbookXml);
    final result = <_WorkbookSheetRef>[];
    var fallbackIndex = 1;
    for (final sheetEl in doc.descendants.whereType<XmlElement>()) {
      if (sheetEl.name.local != 'sheet') continue;
      final name = sheetEl.getAttribute('name') ?? 'Arkusz $fallbackIndex';
      String? rId;
      for (final attr in sheetEl.attributes) {
        if (attr.name.local == 'id') {
          rId = attr.value;
          break;
        }
      }
      final targetPath = (rId != null ? relTargets[rId] : null) ??
          'xl/worksheets/sheet$fallbackIndex.xml';
      result.add(_WorkbookSheetRef(name: name, targetPath: targetPath));
      fallbackIndex++;
    }
    return result;
  }

  static String _resolveWorkbookTarget(String target) {
    final cleaned = target.replaceAll('\\', '/');
    if (cleaned.startsWith('/')) {
      return cleaned.substring(1);
    }
    if (cleaned.startsWith('xl/')) {
      return cleaned;
    }
    return 'xl/$cleaned';
  }

  static List<String> _readSharedStrings(Archive archive) {
    final xmlText = _readEntryUtf8(archive, 'xl/sharedStrings.xml');
    if (xmlText == null) return const [];
    final doc = XmlDocument.parse(xmlText);
    final strings = <String>[];
    for (final si in doc.rootElement.childElements) {
      if (si.name.local != 'si') continue;
      final buffer = StringBuffer();
      for (final t in si.descendants.whereType<XmlElement>()) {
        if (t.name.local == 't') {
          buffer.write(t.innerText);
        }
      }
      strings.add(buffer.toString());
    }
    return strings;
  }

  /// Identifies style indices (`s="..."`) whose number format represents a date.
  static Set<int> _readDateStyleIndices(Archive archive) {
    final xmlText = _readEntryUtf8(archive, 'xl/styles.xml');
    if (xmlText == null) return const {};
    try {
      final doc = XmlDocument.parse(xmlText);
      final customDateFmtIds = <int>{};
      for (final el in doc.descendants.whereType<XmlElement>()) {
        if (el.name.local == 'numFmt') {
          final id = int.tryParse(el.getAttribute('numFmtId') ?? '');
          final code = el.getAttribute('formatCode') ?? '';
          if (id != null && _looksLikeDateFormatCode(code)) {
            customDateFmtIds.add(id);
          }
        }
      }

      final dateStyles = <int>{};
      for (final el in doc.descendants.whereType<XmlElement>()) {
        if (el.name.local != 'cellXfs') continue;
        var idx = 0;
        for (final xf in el.childElements) {
          if (xf.name.local != 'xf') continue;
          final numFmtId = int.tryParse(xf.getAttribute('numFmtId') ?? '');
          if (numFmtId != null &&
              (_builtInDateFmtIds.contains(numFmtId) ||
                  customDateFmtIds.contains(numFmtId))) {
            dateStyles.add(idx);
          }
          idx++;
        }
        break;
      }
      return dateStyles;
    } catch (_) {
      return const {};
    }
  }

  static bool _looksLikeDateFormatCode(String code) {
    // Strip quoted literals and bracketed locale/color modifiers before inspecting tokens.
    final stripped = code
        .replaceAll(RegExp(r'"[^"]*"'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .toLowerCase();
    if (stripped.contains('#') || stripped.contains('0.0')) return false;
    final hasDayOrYear = stripped.contains('y') || stripped.contains('d');
    final hasMonth = stripped.contains('m');
    return hasDayOrYear && hasMonth;
  }

  static List<({int rowNumber, List<dynamic> values})> _readWorksheetRows({
    required Archive archive,
    required String sheetPath,
    required List<String> sharedStrings,
    required Set<int> dateStyleIndices,
    required bool is1904,
    int? maxRows,
  }) {
    final xmlText = _readEntryUtf8(archive, sheetPath);
    if (xmlText == null) {
      throw FormatException('Nie znaleziono zawartości arkusza ($sheetPath).');
    }

    final doc = XmlDocument.parse(xmlText);
    XmlElement? sheetData;
    for (final el in doc.descendants.whereType<XmlElement>()) {
      if (el.name.local == 'sheetData') {
        sheetData = el;
        break;
      }
    }
    if (sheetData == null) return const [];

    final parsedRows = <({int rowNumber, List<dynamic> values})>[];
    var fallbackRowNum = 1;

    for (final rowEl in sheetData.childElements) {
      if (rowEl.name.local != 'row') continue;
      if (maxRows != null && parsedRows.length >= maxRows) break;

      final rowNum = int.tryParse(rowEl.getAttribute('r') ?? '') ?? fallbackRowNum;
      fallbackRowNum = rowNum + 1;

      final values = <dynamic>[];
      var nextCol = 0;

      for (final cellEl in rowEl.childElements) {
        if (cellEl.name.local != 'c') continue;
        final ref = cellEl.getAttribute('r');
        final colIdx = ref != null ? _columnIndexFromRef(ref) : nextCol;
        nextCol = colIdx + 1;

        while (values.length <= colIdx) {
          values.add('');
        }

        values[colIdx] = _extractCellValue(
          cellEl: cellEl,
          sharedStrings: sharedStrings,
          dateStyleIndices: dateStyleIndices,
          is1904: is1904,
        );
      }

      if (values.any((v) => v != null && v.toString().trim().isNotEmpty)) {
        parsedRows.add((rowNumber: rowNum, values: values));
      }
    }

    return parsedRows;
  }

  static dynamic _extractCellValue({
    required XmlElement cellEl,
    required List<String> sharedStrings,
    required Set<int> dateStyleIndices,
    required bool is1904,
  }) {
    final type = cellEl.getAttribute('t');
    final styleIdx = int.tryParse(cellEl.getAttribute('s') ?? '');

    if (type == 'inlineStr') {
      final buffer = StringBuffer();
      for (final t in cellEl.descendants.whereType<XmlElement>()) {
        if (t.name.local == 't') buffer.write(t.innerText);
      }
      return buffer.toString();
    }

    String? rawValue;
    for (final child in cellEl.childElements) {
      if (child.name.local == 'v') {
        rawValue = child.innerText;
        break;
      }
    }
    if (rawValue == null) return '';

    switch (type) {
      case 's':
        final idx = int.tryParse(rawValue.trim());
        if (idx != null && idx >= 0 && idx < sharedStrings.length) {
          return sharedStrings[idx];
        }
        return '';
      case 'b':
        return rawValue.trim() == '1' || rawValue.trim().toLowerCase() == 'true';
      case 'str':
      case 'e':
        return rawValue;
      default:
        final numVal = double.tryParse(rawValue.trim());
        if (numVal == null) return rawValue;

        if (styleIdx != null && dateStyleIndices.contains(styleIdx)) {
          return _excelSerialToIsoDate(numVal, is1904: is1904);
        }

        // Preserve whole numbers without trailing ".0" (e.g. 26 pallets, 6000 EUR).
        if (numVal == numVal.roundToDouble() && numVal.abs() < 1e15) {
          return numVal.round().toString();
        }
        return rawValue.trim();
    }
  }

  static String _excelSerialToIsoDate(double serial, {required bool is1904}) {
    final base = is1904 ? DateTime(1904, 1, 1) : DateTime(1899, 12, 30);
    final date = base.add(Duration(days: serial.floor()));
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static int _columnIndexFromRef(String cellRef) {
    var col = 0;
    for (var i = 0; i < cellRef.length; i++) {
      final code = cellRef.codeUnitAt(i);
      if (code >= 65 && code <= 90) {
        col = col * 26 + (code - 64);
      } else if (code >= 97 && code <= 122) {
        col = col * 26 + (code - 96);
      } else {
        break;
      }
    }
    return col > 0 ? col - 1 : 0;
  }

  static int? _findHeaderRowIndex(
    List<({int rowNumber, List<dynamic> values})> rows,
  ) {
    final limit = rows.length < 10 ? rows.length : 10;
    for (var i = 0; i < limit; i++) {
      for (final cell in rows[i].values) {
        final normalized = (cell?.toString() ?? '')
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), ' ');
        if (normalized == 'nr auta' || normalized == 'nr_auta') {
          return i;
        }
      }
    }
    return null;
  }
}
