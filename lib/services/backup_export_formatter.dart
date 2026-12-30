import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/season.dart';
import '../models/truck.dart';
import '../utils/formatters.dart';
import 'database_backup_service.dart';
import 'sync_config_store.dart';

/// Shared plain-text / Excel export helper for database backup snapshots.
///
/// Supports:
/// - **CSV** (UTF-8 with BOM + `;` delimiter for seamless opening in Polish Excel)
/// - **XLSX** (genuine multi-sheet OOXML Excel workbook built with `archive`,
///   no extra dependencies required)
class BackupExportFormatter {
  const BackupExportFormatter._();

  static const List<String> _flatHeaders = [
    'Sezon',
    'Nr auta',
    'Data załadunku',
    'Data rozładunku',
    'Dostawca',
    'Firma transportowa',
    'Nr rej. auta',
    'Stawka fracht EUR',
    'Koszt agencji',
    'Kurs EUR',
    'VAT transport',
    'Czy kg',
    'Agencja celna',
    'FV od agencji',
    'FV za transport',
    'DOK',
    'SAD',
    'ZC',
    'Dojechało',
    'Anulowane',
    'Nr PZ',
    'Korekta PLN',
    'Notatka korekty',
    'Zysk ręczny PLN',
    'Notatka zysku ręcznego',
    'Ilość kg auto',
    'Uwagi',
    'Towar',
    'Ilość palet',
    'Ilość opakowań',
    'Ilość kg w op.',
    'Ilość kg',
    'Cena zakupu',
    'Cena PL',
    'Cena opakowanie',
    'Śr. cena sprzedaży',
    'Jednostka sprzedaży',
  ];

  static const List<String> _truckHeaders = [
    'Sezon',
    'Nr auta',
    'Data załadunku',
    'Data rozładunku',
    'Dostawca',
    'Firma transportowa',
    'Nr rej. auta',
    'Stawka fracht EUR',
    'Koszt agencji',
    'Kurs EUR',
    'VAT transport',
    'Czy kg',
    'Agencja celna',
    'FV od agencji',
    'FV za transport',
    'DOK',
    'SAD',
    'ZC',
    'Dojechało',
    'Anulowane',
    'Nr PZ',
    'Korekta PLN',
    'Notatka korekty',
    'Zysk ręczny PLN',
    'Notatka zysku ręcznego',
    'Ilość kg auto',
    'Liczba towarów',
    'Uwagi',
  ];

  static const List<String> _presetHeaders = [
    'Dostawca',
    'VAT transport',
    'VAT produkt 5%',
    'Waluta',
    'Jednostka',
    'Koszt agencji',
    'Zaktualizowano',
  ];

  /// Encodes all seasons in [seasons] into a single Excel-friendly CSV string
  /// (UTF-8 BOM + `;` delimiter so Polish diacritics and columns open cleanly).
  static String encodeCsv(Map<String, List<Truck>> seasons) {
    final buffer = StringBuffer('\uFEFF');
    buffer.writeln(_flatHeaders.map(_escapeCsvCell).join(';'));

    final sortedSeasons = seasons.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final season in sortedSeasons) {
      final trucks = seasons[season] ?? const [];
      for (final truck in trucks) {
        final rowPrefix = _truckPrefixValues(season, truck);
        if (truck.goods.isEmpty) {
          final row = [
            ...rowPrefix,
            for (var i = 0; i < 10; i++) '',
          ];
          buffer.writeln(row.map(_escapeCsvValue).join(';'));
        } else {
          for (final good in truck.goods) {
            final row = [
              ...rowPrefix,
              ..._goodValues(good),
            ];
            buffer.writeln(row.map(_escapeCsvValue).join(';'));
          }
        }
      }
    }
    return buffer.toString();
  }

  /// Encodes all seasons (and optional supplier settlement presets) into an
  /// uncompressed-friendly, genuine multi-sheet `.xlsx` workbook.
  static Uint8List encodeXlsx({
    required Map<String, List<Truck>> seasons,
    Map<String, Map<String, dynamic>>? supplierPresets,
  }) {
    final sortedSeasons = seasons.keys.toList()..sort((a, b) => b.compareTo(a));

    final flatRows = <List<Object?>>[_flatHeaders];
    final truckRows = <List<Object?>>[_truckHeaders];

    for (final season in sortedSeasons) {
      final trucks = seasons[season] ?? const [];
      for (final truck in trucks) {
        truckRows.add([
          season,
          truck.id,
          _sqlDate(truck.dataZaladunku),
          _sqlDate(truck.dataRozladunku),
          truck.dostawca,
          truck.firmaTransportowa,
          truck.nrRejAuta,
          _numOrText(truck.stawkaZaFrachtEuro),
          _numOrText(truck.kosztAgencji),
          _numOrText(truck.kursEur),
          _boolPl(truck.vatTransport),
          _boolPl(truck.czyKg),
          truck.agencjaCelna,
          truck.fvOdAgencji,
          truck.fvZaTransport,
          _boolPl(truck.dok),
          _boolPl(truck.sad),
          _boolPl(truck.zc299291),
          _boolPl(truck.dojechalo),
          _boolPl(truck.anulowane),
          truck.nrPz,
          _numOrText(truck.korekta),
          truck.korektaNotatka,
          _numOrText(truck.zyskReczny),
          truck.zyskRecznyNotatka,
          _numOrText(truck.iloscKgAuto),
          truck.goods.length,
          truck.uwagi,
        ]);

        final prefix = _truckPrefixValues(season, truck);
        if (truck.goods.isEmpty) {
          flatRows.add([...prefix, for (var i = 0; i < 10; i++) '']);
        } else {
          for (final good in truck.goods) {
            flatRows.add([...prefix, ..._goodValues(good)]);
          }
        }
      }
    }

    final sheets = <({String name, List<List<Object?>> rows})>[
      (name: 'Auta i towary', rows: flatRows),
      (name: 'Auta', rows: truckRows),
    ];

    if (supplierPresets != null && supplierPresets.isNotEmpty) {
      final presetRows = <List<Object?>>[_presetHeaders];
      final keys = supplierPresets.keys.toList()..sort();
      for (final key in keys) {
        final map = supplierPresets[key]!;
        presetRows.add([
          key,
          _boolPl(map['vatTransport'] == true),
          _boolPl(map['includeProduceVat'] == true),
          map['currency']?.toString() ?? '',
          map['unit']?.toString() ?? '',
          _numOrText(map['kosztAgencji']?.toString() ?? ''),
          map['updatedAt']?.toString() ?? '',
        ]);
      }
      sheets.add((name: 'Ustawienia dostawców', rows: presetRows));
    }

    final archive = Archive();

    void addXml(String path, String xml) {
      final bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    addXml('[Content_Types].xml', _buildContentTypesXml(sheets.length));
    addXml('_rels/.rels', _rootRelsXml);
    addXml('xl/workbook.xml', _buildWorkbookXml(sheets));
    addXml('xl/_rels/workbook.xml.rels', _buildWorkbookRelsXml(sheets.length));
    addXml('xl/styles.xml', _stylesXml);

    for (var i = 0; i < sheets.length; i++) {
      addXml('xl/worksheets/sheet${i + 1}.xml', _buildWorksheetXml(sheets[i].rows));
    }

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  /// Decodes a CSV backup created by [encodeCsv] back into a [BackupSnapshot].
  ///
  /// Handles UTF-8 BOM, `;` (or fallback `,`) delimiters, RFC 4180 quotes,
  /// Polish decimal commas, multi-season grouping, and trucks with zero goods.
  static BackupSnapshot decodeCsv(
    String csvText, {
    DateTime? createdAt,
    String? sourceFilePath,
    String fallbackSeason = SeasonHelper.defaultSeason,
  }) {
    final cleaned =
        csvText.startsWith('\uFEFF') ? csvText.substring(1) : csvText;
    final delimiter = _detectCsvDelimiter(cleaned);
    final rows = _parseCsvRows(cleaned, delimiter);
    if (rows.isEmpty) {
      throw const FormatException('Plik CSV jest pusty.');
    }
    final headers = rows.first.map((h) => h.trim()).toList();
    final dataRows = rows.skip(1).toList();
    final seasons = _rebuildSeasonsFromFlatTable(
      headers: headers,
      rows: dataRows,
      fallbackSeason: fallbackSeason,
    );
    return BackupSnapshot(
      format: 'aps_backup_csv',
      createdAt: createdAt ?? DateTime.now(),
      reason: 'Wczytano z pliku CSV',
      kind: BackupKind.manual,
      seasons: seasons,
      sourceFilePath: sourceFilePath,
    );
  }

  /// Decodes an `.xlsx` backup created by [encodeXlsx] back into a [BackupSnapshot].
  ///
  /// Reads the `Auta i towary` sheet (or falls back to the first sheet with
  /// `Nr auta` column) and optionally restores `Ustawienia dostawców`.
  static BackupSnapshot decodeXlsx(
    Uint8List bytes, {
    DateTime? createdAt,
    String? sourceFilePath,
    String fallbackSeason = SeasonHelper.defaultSeason,
  }) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('Nieprawidłowy lub uszkodzony plik .xlsx.');
    }

    final sheetRefs = _readXlsxSheetRefs(archive);
    if (sheetRefs.isEmpty) {
      throw const FormatException('Plik .xlsx nie zawiera żadnych arkuszy.');
    }
    final sharedStrings = _readXlsxSharedStrings(archive);

    ({String name, String path})? flatRef;
    ({String name, String path})? trucksOnlyRef;
    ({String name, String path})? presetsRef;
    for (final s in sheetRefs) {
      final lower = s.name.trim().toLowerCase();
      if (lower == 'auta i towary') {
        flatRef = s;
      } else if (lower == 'auta') {
        trucksOnlyRef = s;
      } else if (lower == 'ustawienia dostawców' ||
          lower == 'ustawienia dostawcow') {
        presetsRef = s;
      }
    }

    final chosenRef = flatRef ?? trucksOnlyRef ?? sheetRefs.first;
    final tableRows = _readXlsxSheetRows(archive, chosenRef.path, sharedStrings);
    if (tableRows.isEmpty) {
      throw const FormatException('Wybrany arkusz kopii w pliku .xlsx jest pusty.');
    }

    final headers = tableRows.first.map((h) => h.trim()).toList();
    final dataRows = tableRows.skip(1).toList();
    final seasons = _rebuildSeasonsFromFlatTable(
      headers: headers,
      rows: dataRows,
      fallbackSeason: fallbackSeason,
    );

    Map<String, Map<String, dynamic>>? supplierPresets;
    if (presetsRef != null) {
      final pRows = _readXlsxSheetRows(archive, presetsRef.path, sharedStrings);
      if (pRows.length > 1) {
        supplierPresets = _rebuildPresetsFromTable(
          headers: pRows.first.map((h) => h.trim()).toList(),
          rows: pRows.skip(1).toList(),
        );
      }
    }

    return BackupSnapshot(
      format: 'aps_backup_xlsx',
      createdAt: createdAt ?? DateTime.now(),
      reason: 'Wczytano z pliku Excel (.xlsx)',
      kind: BackupKind.manual,
      seasons: seasons,
      supplierPresets:
          (supplierPresets != null && supplierPresets.isNotEmpty)
              ? supplierPresets
              : null,
      sourceFilePath: sourceFilePath,
    );
  }

  static Map<String, List<Truck>> _rebuildSeasonsFromFlatTable({
    required List<String> headers,
    required List<List<String>> rows,
    required String fallbackSeason,
  }) {
    final indexByHeader = <String, int>{};
    for (var i = 0; i < headers.length; i++) {
      final key = _normalizeHeaderKey(headers[i]);
      if (key.isNotEmpty) {
        indexByHeader.putIfAbsent(key, () => i);
      }
    }

    if (!indexByHeader.containsKey('nr auta') &&
        !indexByHeader.containsKey('id')) {
      throw const FormatException(
        'Brak wymaganej kolumny „Nr auta” w pliku kopii zapasowej.',
      );
    }

    String cell(List<String> row, String headerName) {
      final idx = indexByHeader[_normalizeHeaderKey(headerName)];
      if (idx == null || idx >= row.length) return '';
      return row[idx].trim();
    }

    String normNum(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return '';
      return trimmed.replaceAll(',', '.').replaceAll(' ', '');
    }

    bool parsePlBool(String raw) {
      final s = raw.trim().toLowerCase();
      return s == 'tak' ||
          s == 'prawda' ||
          s == 'true' ||
          s == '1' ||
          s == 'yes';
    }

    final truckOrderBySeason = <String, List<String>>{};
    final truckDataBySeason = <String, Map<String, Truck>>{};
    final goodsBySeasonAndTruck = <String, Map<String, List<GoodItem>>>{};

    for (final row in rows) {
      if (row.every((c) => c.trim().isEmpty)) continue;

      final rawId = cell(row, 'Nr auta').isNotEmpty
          ? cell(row, 'Nr auta')
          : cell(row, 'id');
      if (rawId.isEmpty) continue;

      final rawSeason = cell(row, 'Sezon');
      final season = SeasonHelper.isValidSeasonId(rawSeason)
          ? SeasonHelper.normalizeOrDefault(rawSeason)
          : SeasonHelper.normalizeOrDefault(fallbackSeason);

      final seasonOrder =
          truckOrderBySeason.putIfAbsent(season, () => <String>[]);
      final seasonTrucks =
          truckDataBySeason.putIfAbsent(season, () => <String, Truck>{});
      final seasonGoods = goodsBySeasonAndTruck.putIfAbsent(
        season,
        () => <String, List<GoodItem>>{},
      );

      if (!seasonTrucks.containsKey(rawId)) {
        seasonOrder.add(rawId);
        seasonTrucks[rawId] = Truck(
          id: rawId,
          dataZaladunku: parseNullableDate(cell(row, 'Data załadunku')),
          dataRozladunku: parseNullableDate(cell(row, 'Data rozładunku')),
          dostawca: cell(row, 'Dostawca'),
          firmaTransportowa: cell(row, 'Firma transportowa'),
          nrRejAuta: cell(row, 'Nr rej. auta'),
          stawkaZaFrachtEuro: normNum(cell(row, 'Stawka fracht EUR')),
          kosztAgencji: normNum(cell(row, 'Koszt agencji')),
          kursEur: normNum(cell(row, 'Kurs EUR')),
          vatTransport: parsePlBool(cell(row, 'VAT transport')),
          czyKg: parsePlBool(cell(row, 'Czy kg')),
          agencjaCelna: cell(row, 'Agencja celna'),
          fvOdAgencji: cell(row, 'FV od agencji'),
          fvZaTransport: cell(row, 'FV za transport'),
          dok: parsePlBool(cell(row, 'DOK')),
          sad: parsePlBool(cell(row, 'SAD')),
          zc299291: parsePlBool(
            cell(row, 'ZC').isNotEmpty
                ? cell(row, 'ZC')
                : cell(row, 'ZC 299/291'),
          ),
          dojechalo: parsePlBool(cell(row, 'Dojechało')),
          anulowane: parsePlBool(cell(row, 'Anulowane')),
          nrPz: cell(row, 'Nr PZ'),
          korekta: normNum(cell(row, 'Korekta PLN')),
          korektaNotatka: cell(row, 'Notatka korekty'),
          zyskReczny: normNum(cell(row, 'Zysk ręczny PLN')),
          zyskRecznyNotatka: cell(row, 'Notatka zysku ręcznego'),
          iloscKgAuto: normNum(cell(row, 'Ilość kg auto')),
          uwagi: cell(row, 'Uwagi'),
        );
        seasonGoods[rawId] = <GoodItem>[];
      }

      final towar = cell(row, 'Towar');
      final hasGoodPayload = towar.isNotEmpty ||
          cell(row, 'Ilość palet').isNotEmpty ||
          cell(row, 'Ilość opakowań').isNotEmpty ||
          cell(row, 'Ilość kg').isNotEmpty ||
          cell(row, 'Cena zakupu').isNotEmpty ||
          cell(row, 'Cena PL').isNotEmpty ||
          cell(row, 'Śr. cena sprzedaży').isNotEmpty;
      if (hasGoodPayload) {
        final rawUnit = cell(row, 'Jednostka sprzedaży').toLowerCase();
        seasonGoods[rawId]!.add(
          GoodItem(
            truckId: rawId,
            towar: towar,
            iloscPalet: normNum(cell(row, 'Ilość palet')),
            iloscOpakowan: normNum(cell(row, 'Ilość opakowań')),
            iloscKgWOp: normNum(cell(row, 'Ilość kg w op.')),
            iloscKg: normNum(cell(row, 'Ilość kg')),
            cena: normNum(cell(row, 'Cena zakupu')),
            cenaPl: normNum(cell(row, 'Cena PL')),
            cenaOpakowanie: normNum(cell(row, 'Cena opakowanie')),
            cenaSprzedazy: normNum(cell(row, 'Śr. cena sprzedaży')),
            cenaSprzedazyJednostka: rawUnit == 'op' ? 'op' : 'kg',
          ),
        );
      }
    }

    if (truckOrderBySeason.isEmpty) {
      throw const FormatException(
        'Plik kopii zapasowej nie zawiera żadnych aut do przywrócenia.',
      );
    }

    final result = <String, List<Truck>>{};
    final sortedSeasons = truckOrderBySeason.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    for (final season in sortedSeasons) {
      final order = truckOrderBySeason[season]!;
      final trucksMap = truckDataBySeason[season]!;
      final goodsMap = goodsBySeasonAndTruck[season]!;
      result[season] = [
        for (final id in order)
          trucksMap[id]!.copyWith(goods: goodsMap[id] ?? const []),
      ];
    }
    return result;
  }

  static Map<String, Map<String, dynamic>> _rebuildPresetsFromTable({
    required List<String> headers,
    required List<List<String>> rows,
  }) {
    final indexByHeader = <String, int>{};
    for (var i = 0; i < headers.length; i++) {
      final key = _normalizeHeaderKey(headers[i]);
      if (key.isNotEmpty) {
        indexByHeader.putIfAbsent(key, () => i);
      }
    }
    String cell(List<String> row, String headerName) {
      final idx = indexByHeader[_normalizeHeaderKey(headerName)];
      if (idx == null || idx >= row.length) return '';
      return row[idx].trim();
    }
    bool parsePlBool(String raw) {
      final s = raw.trim().toLowerCase();
      return s == 'tak' || s == 'true' || s == '1';
    }

    final presets = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final supplier = cell(row, 'Dostawca');
      if (supplier.isEmpty) continue;
      final rawAgency = cell(row, 'Koszt agencji').replaceAll(',', '.');
      final updatedAt = cell(row, 'Zaktualizowano');
      presets[supplier] = {
        'vatTransport': parsePlBool(cell(row, 'VAT transport')),
        'includeProduceVat': parsePlBool(cell(row, 'VAT produkt 5%')),
        'currency': cell(row, 'Waluta').isEmpty ? 'eur' : cell(row, 'Waluta'),
        'unit': cell(row, 'Jednostka').isEmpty ? 'kg' : cell(row, 'Jednostka'),
        'kosztAgencji': rawAgency,
        if (updatedAt.isNotEmpty) 'updatedAt': updatedAt,
      };
    }
    return presets;
  }

  static String _normalizeHeaderKey(String raw) =>
      raw.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static String _detectCsvDelimiter(String text) {
    final firstLineEnd = text.indexOf(RegExp(r'\r?\n'));
    final firstLine =
        firstLineEnd >= 0 ? text.substring(0, firstLineEnd) : text;
    final semiCount = ';'.allMatches(firstLine).length;
    final commaCount = ','.allMatches(firstLine).length;
    return semiCount >= commaCount ? ';' : ',';
  }

  static List<List<String>> _parseCsvRows(String input, String delimiter) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == delimiter) {
          row.add(field.toString());
          field.clear();
        } else if (ch == '\r') {
          if (i + 1 < input.length && input[i + 1] == '\n') {
            i++;
          }
          row.add(field.toString());
          field.clear();
          rows.add(row);
          row = <String>[];
        } else if (ch == '\n') {
          row.add(field.toString());
          field.clear();
          rows.add(row);
          row = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }

  static List<({String name, String path})> _readXlsxSheetRefs(
    Archive archive,
  ) {
    final wbFile = archive.findFile('xl/workbook.xml');
    final relsFile = archive.findFile('xl/_rels/workbook.xml.rels');
    if (wbFile == null || relsFile == null) return const [];

    final targetById = <String, String>{};
    final relsDoc = XmlDocument.parse(utf8.decode(relsFile.content as List<int>));
    for (final rel in relsDoc.findAllElements('Relationship')) {
      final id = rel.getAttribute('Id') ?? '';
      var target = rel.getAttribute('Target') ?? '';
      if (target.startsWith('/')) {
        target = target.substring(1);
      } else if (!target.startsWith('xl/')) {
        target = 'xl/$target';
      }
      if (id.isNotEmpty && target.isNotEmpty) {
        targetById[id] = target;
      }
    }

    final result = <({String name, String path})>[];
    final wbDoc = XmlDocument.parse(utf8.decode(wbFile.content as List<int>));
    for (final sheet in wbDoc.findAllElements('sheet')) {
      final name = sheet.getAttribute('name') ?? '';
      final rId = sheet.getAttribute('r:id') ?? '';
      final path = targetById[rId];
      if (name.isNotEmpty && path != null) {
        result.add((name: name, path: path));
      }
    }
    return result;
  }

  static List<String> _readXlsxSharedStrings(Archive archive) {
    final file = archive.findFile('xl/sharedStrings.xml');
    if (file == null) return const [];
    final doc = XmlDocument.parse(utf8.decode(file.content as List<int>));
    final list = <String>[];
    for (final si in doc.findAllElements('si')) {
      final buf = StringBuffer();
      for (final t in si.findAllElements('t')) {
        buf.write(t.innerText);
      }
      list.add(buf.toString());
    }
    return list;
  }

  static List<List<String>> _readXlsxSheetRows(
    Archive archive,
    String sheetPath,
    List<String> sharedStrings,
  ) {
    final file = archive.findFile(sheetPath);
    if (file == null) return const [];
    final doc = XmlDocument.parse(utf8.decode(file.content as List<int>));
    final rows = <List<String>>[];
    var maxColCount = 0;

    for (final rowEl in doc.findAllElements('row')) {
      final cellsByCol = <int, String>{};
      for (final cellEl in rowEl.childElements) {
        if (cellEl.localName != 'c') continue;
        final ref = cellEl.getAttribute('r') ?? '';
        final colIdx = _parseCellColumnIndex(ref);
        if (colIdx < 0) continue;

        final type = cellEl.getAttribute('t') ?? '';
        String value = '';
        if (type == 'inlineStr') {
          final isEl = cellEl.childElements
              .where((e) => e.localName == 'is')
              .firstOrNull;
          if (isEl != null) {
            final buf = StringBuffer();
            for (final t in isEl.findAllElements('t')) {
              buf.write(t.innerText);
            }
            value = buf.toString();
          }
        } else if (type == 's') {
          final vEl = cellEl.childElements
              .where((e) => e.localName == 'v')
              .firstOrNull;
          final idx = int.tryParse(vEl?.innerText.trim() ?? '');
          if (idx != null && idx >= 0 && idx < sharedStrings.length) {
            value = sharedStrings[idx];
          }
        } else if (type == 'b') {
          final vEl = cellEl.childElements
              .where((e) => e.localName == 'v')
              .firstOrNull;
          value = vEl?.innerText.trim() == '1' ? 'TAK' : 'NIE';
        } else {
          final vEl = cellEl.childElements
              .where((e) => e.localName == 'v')
              .firstOrNull;
          value = vEl?.innerText ?? '';
        }

        cellsByCol[colIdx] = value;
        if (colIdx + 1 > maxColCount) {
          maxColCount = colIdx + 1;
        }
      }

      if (cellsByCol.isEmpty) continue;
      final rowValues = List<String>.filled(maxColCount, '');
      cellsByCol.forEach((col, val) {
        rowValues[col] = val;
      });
      rows.add(rowValues);
    }

    return [
      for (final r in rows)
        r.length < maxColCount
            ? [...r, ...List<String>.filled(maxColCount - r.length, '')]
            : r,
    ];
  }

  static int _parseCellColumnIndex(String cellRef) {
    final match = RegExp(r'^([A-Za-z]+)').firstMatch(cellRef.trim());
    if (match == null) return -1;
    final letters = match.group(1)!.toUpperCase();
    var idx = 0;
    for (var i = 0; i < letters.length; i++) {
      idx = idx * 26 + (letters.codeUnitAt(i) - 64);
    }
    return idx - 1;
  }

  static List<Object?> _truckPrefixValues(String season, Truck truck) => [
        season,
        truck.id,
        _sqlDate(truck.dataZaladunku),
        _sqlDate(truck.dataRozladunku),
        truck.dostawca,
        truck.firmaTransportowa,
        truck.nrRejAuta,
        _numOrText(truck.stawkaZaFrachtEuro),
        _numOrText(truck.kosztAgencji),
        _numOrText(truck.kursEur),
        _boolPl(truck.vatTransport),
        _boolPl(truck.czyKg),
        truck.agencjaCelna,
        truck.fvOdAgencji,
        truck.fvZaTransport,
        _boolPl(truck.dok),
        _boolPl(truck.sad),
        _boolPl(truck.zc299291),
        _boolPl(truck.dojechalo),
        _boolPl(truck.anulowane),
        truck.nrPz,
        _numOrText(truck.korekta),
        truck.korektaNotatka,
        _numOrText(truck.zyskReczny),
        truck.zyskRecznyNotatka,
        _numOrText(truck.iloscKgAuto),
        truck.uwagi,
      ];

  static List<Object?> _goodValues(GoodItem good) => [
        good.towar,
        _numOrText(good.iloscPalet),
        _numOrText(good.iloscOpakowan),
        _numOrText(good.iloscKgWOp),
        _numOrText(good.iloscKg),
        _numOrText(good.cena),
        _numOrText(good.cenaPl),
        _numOrText(good.cenaOpakowanie),
        _numOrText(good.cenaSprzedazy),
        good.cenaSprzedazyJednostka,
      ];

  static String _sqlDate(DateTime? date) => AppFormatters.toSqlDate(date) ?? '';

  static String _boolPl(bool value) => value ? 'TAK' : 'NIE';

  static Object? _numOrText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final normalized = trimmed.replaceAll(',', '.').replaceAll(' ', '');
    final parsed = double.tryParse(normalized);
    if (parsed != null && parsed.isFinite) {
      return parsed;
    }
    return trimmed;
  }

  static String _escapeCsvValue(Object? value) {
    if (value == null) return '';
    if (value is num) {
      // Use Polish decimal comma so Excel reads numbers without changing locale.
      final str = value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toString().replaceAll('.', ',');
      return _escapeCsvCell(str);
    }
    return _escapeCsvCell(value.toString());
  }

  static String _escapeCsvCell(String text) {
    final normalized = text.replaceAll('\r\n', ' ').replaceAll('\n', ' ');
    final needsQuotes = normalized.contains(';') ||
        normalized.contains('"') ||
        normalized.contains('\r');
    if (!needsQuotes) return normalized;
    return '"${normalized.replaceAll('"', '""')}"';
  }

  static String _escapeXml(String raw) => raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _colLetters(int zeroBasedIndex) {
    var n = zeroBasedIndex + 1;
    final chars = <String>[];
    while (n > 0) {
      final rem = (n - 1) % 26;
      chars.add(String.fromCharCode(65 + rem));
      n = (n - 1) ~/ 26;
    }
    return chars.reversed.join();
  }

  static String _buildContentTypesXml(int sheetCount) {
    final overrides = StringBuffer();
    for (var i = 1; i <= sheetCount; i++) {
      overrides.write(
        '<Override PartName="/xl/worksheets/sheet$i.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '$overrides'
        '</Types>';
  }

  static const String _rootRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static String _buildWorkbookXml(
    List<({String name, List<List<Object?>> rows})> sheets,
  ) {
    final buf = StringBuffer();
    for (var i = 0; i < sheets.length; i++) {
      final safeName = _escapeXml(sheets[i].name);
      buf.write('<sheet name="$safeName" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>$buf</sheets>'
        '</workbook>';
  }

  static String _buildWorkbookRelsXml(int sheetCount) {
    final buf = StringBuffer();
    for (var i = 1; i <= sheetCount; i++) {
      buf.write(
        '<Relationship Id="rId$i" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet$i.xml"/>',
      );
    }
    buf.write(
      '<Relationship Id="rId${sheetCount + 1}" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
      'Target="styles.xml"/>',
    );
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '$buf'
        '</Relationships>';
  }

  static const String _stylesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="2">'
      '<font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FF1F2937"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="3">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFE5E7EB"/><bgColor indexed="64"/></patternFill></fill>'
      '</fills>'
      '<borders count="2">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border><left/><right/><top/><bottom style="thin"><color rgb="FFCBD5E1"/></bottom><diagonal/></border>'
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="2">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>'
      '</cellXfs>'
      '</styleSheet>';

  static String _buildWorksheetXml(List<List<Object?>> rows) {
    final colCount = rows.isNotEmpty ? rows.first.length : 1;
    final lastCol = _colLetters(colCount - 1);
    final lastRow = rows.isNotEmpty ? rows.length : 1;

    final colWidths = List<int>.filled(colCount, 12);
    for (final row in rows) {
      for (var c = 0; c < row.length && c < colCount; c++) {
        final len = (row[c]?.toString().length ?? 0) + 3;
        if (len > colWidths[c]) {
          colWidths[c] = len > 38 ? 38 : len;
        }
      }
    }

    final colsBuf = StringBuffer('<cols>');
    for (var c = 0; c < colCount; c++) {
      colsBuf.write(
        '<col min="${c + 1}" max="${c + 1}" width="${colWidths[c]}" customWidth="1"/>',
      );
    }
    colsBuf.write('</cols>');

    final dataBuf = StringBuffer('<sheetData>');
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      final isHeader = r == 0;
      dataBuf.write('<row r="${r + 1}">');
      for (var c = 0; c < row.length; c++) {
        final cellRef = '${_colLetters(c)}${r + 1}';
        final val = row[c];
        if (val == null || (val is String && val.isEmpty)) {
          continue;
        }
        if (!isHeader && val is num && val.isFinite) {
          final numStr =
              val == val.roundToDouble() ? val.toInt().toString() : '$val';
          dataBuf.write('<c r="$cellRef" t="n"><v>$numStr</v></c>');
        } else {
          final styleAttr = isHeader ? ' s="1"' : '';
          final escaped = _escapeXml(val.toString());
          // Preserve leading/trailing whitespace safely if present.
          dataBuf.write(
            '<c r="$cellRef" t="inlineStr"$styleAttr><is><t xml:space="preserve">$escaped</t></is></c>',
          );
        }
      }
      dataBuf.write('</row>');
    }
    dataBuf.write('</sheetData>');

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>'
        '$colsBuf'
        '$dataBuf'
        '<autoFilter ref="A1:$lastCol$lastRow"/>'
        '</worksheet>';
  }
}
