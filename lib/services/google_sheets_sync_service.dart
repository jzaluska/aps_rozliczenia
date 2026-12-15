import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../models/truck.dart';
import '../utils/formatters.dart';
import 'sync_config_store.dart';

enum SyncDirection {
  importFromSheet,
  exportToSheet,
}

enum SyncItemKind {
  create,
  update,
  unchanged,
  onlyInTarget,
}

class FieldDiff {
  const FieldDiff({
    required this.label,
    required this.before,
    required this.after,
  });

  final String label;
  final String before;
  final String after;
}

class TruckSyncItem {
  const TruckSyncItem({
    required this.truckId,
    required this.kind,
    this.sourceTruck,
    this.targetTruck,
    this.resolvedTruck,
    this.fieldDiffs = const [],
    this.willDelete = false,
  });

  final String truckId;
  final SyncItemKind kind;

  /// Truck from the source side (Sheet for Import, DB for Export).
  final Truck? sourceTruck;

  /// Existing truck on the target side (DB for Import, Sheet for Export).
  final Truck? targetTruck;

  /// Final merged truck ready to write to the target (preserving local prices on Import).
  final Truck? resolvedTruck;

  final List<FieldDiff> fieldDiffs;
  final bool willDelete;

  bool get hasActionableChange =>
      kind == SyncItemKind.create ||
      kind == SyncItemKind.update ||
      (kind == SyncItemKind.onlyInTarget && willDelete);
}

class SyncPlan {
  const SyncPlan({
    required this.direction,
    required this.sheetName,
    required this.fetchedAt,
    required this.items,
    required this.parseWarnings,
    required this.preserveLocalPrices,
    required this.deleteMissing,
  });

  final SyncDirection direction;
  final String sheetName;
  final DateTime fetchedAt;
  final List<TruckSyncItem> items;
  final List<String> parseWarnings;
  final bool preserveLocalPrices;
  final bool deleteMissing;

  List<TruckSyncItem> get toCreate =>
      items.where((i) => i.kind == SyncItemKind.create).toList();
  List<TruckSyncItem> get toUpdate =>
      items.where((i) => i.kind == SyncItemKind.update).toList();
  List<TruckSyncItem> get unchanged =>
      items.where((i) => i.kind == SyncItemKind.unchanged).toList();
  List<TruckSyncItem> get onlyInTarget =>
      items.where((i) => i.kind == SyncItemKind.onlyInTarget).toList();
  List<TruckSyncItem> get toDelete =>
      items.where((i) => i.kind == SyncItemKind.onlyInTarget && i.willDelete).toList();

  bool get hasChanges =>
      toCreate.isNotEmpty || toUpdate.isNotEmpty || toDelete.isNotEmpty;
}

class SheetPingResult {
  const SheetPingResult({
    required this.sheetName,
    required this.gid,
    required this.rowCount,
  });

  final String sheetName;
  final int gid;
  final int rowCount;
}

class ParsedSheetResult {
  const ParsedSheetResult({
    required this.sheetName,
    required this.gid,
    required this.fetchedAt,
    required this.trucks,
    required this.warnings,
  });

  final String sheetName;
  final int gid;
  final DateTime fetchedAt;
  final List<Truck> trucks;
  final List<String> warnings;
}

class SheetExportResult {
  const SheetExportResult({
    required this.sheetName,
    required this.updated,
    required this.appended,
    required this.deleted,
  });

  final String sheetName;
  final int updated;
  final int appended;
  final int deleted;
}

/// Handles two-way synchronization with Google Sheets through the user's
/// Google Apps Script Web App bridge, including safe parsing, diff generation,
/// and preservation of local Polish pricing fields.
class GoogleSheetsSyncService {
  GoogleSheetsSyncService({http.Client? client}) : _injectedClient = client;

  static final GoogleSheetsSyncService instance = GoogleSheetsSyncService();

  final http.Client? _injectedClient;

  static const Duration _timeout = Duration(seconds: 30);

  // MySQL varchar length limits so strict mode never rejects oversized values.
  static const Map<String, int> _maxLengths = {
    'id': 10,
    'dostawca': 50,
    'firma_transportowa': 50,
    'nr_rej_auta': 50,
    'fv_za_transport': 50,
    'agencja_celna': 50,
    'fv_od_agencji': 20,
    'towar': 255,
  };

  Future<T> _withClient<T>(Future<T> Function(http.Client client) action) async {
    if (_injectedClient != null) return action(_injectedClient);
    final client = http.Client();
    try {
      return await action(client);
    } finally {
      client.close();
    }
  }

  Uri _buildGetUri(SyncConfig config, {Map<String, String> extraQuery = const {}}) {
    final trimmed = config.webAppUrl.trim();
    final base = Uri.tryParse(trimmed);
    if (base == null || !base.hasScheme || !base.host.contains('.')) {
      throw const FormatException(
        'Podaj prawidłowy adres Web App z Google Apps Script (zaczynający się od https://).',
      );
    }
    final query = Map<String, String>.from(base.queryParameters);
    query['gid'] = config.sheetGid.toString();
    if (config.token.trim().isNotEmpty) {
      query['token'] = config.token.trim();
    }
    query.addAll(extraQuery);
    return base.replace(queryParameters: query);
  }

  static Map<String, dynamic> _decodeAppsScriptJson(String body, int statusCode) {
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('<!DOCTYPE') || trimmed.startsWith('<html')) {
      throw StateError(
        'Google zwróciło stronę HTML (najczęściej ekran logowania) zamiast JSON. '
        'W Apps Script przy wdrożeniu Web App ustaw: „Wykonaj jako: Ja” oraz „Kto ma dostęp: Każdy”.',
      );
    }
    if (statusCode < 200 || statusCode >= 300) {
      throw StateError('Serwer Google zwrócił błąd HTTP $statusCode.');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Nieoczekiwana odpowiedź ze skryptu Google Apps Script.');
    }
    if (decoded['ok'] != true) {
      throw StateError(
        decoded['error']?.toString() ?? 'Skrypt Apps Script zgłosił nieznany błąd.',
      );
    }
    return decoded;
  }

  Future<SheetPingResult> testConnection(SyncConfig config) async {
    return _withClient((client) async {
      final uri = _buildGetUri(config, extraQuery: const {'action': 'ping'});
      final response = await client.get(uri).timeout(_timeout);
      final json = _decodeAppsScriptJson(response.body, response.statusCode);
      return SheetPingResult(
        sheetName: json['sheetName']?.toString() ?? 'Arkusz',
        gid: parseNullableInt(json['gid']) ?? config.sheetGid,
        rowCount: parseNullableInt(json['rowCount']) ?? 0,
      );
    });
  }

  Future<ParsedSheetResult> fetchSheet(SyncConfig config) async {
    return _withClient((client) async {
      final uri = _buildGetUri(config);
      final response = await client.get(uri).timeout(_timeout);
      final body = response.body;
      final statusCode = response.statusCode;
      final defaultGid = config.sheetGid;

      return Isolate.run(() {
        final json = _decodeAppsScriptJson(body, statusCode);

        final headers = (json['headers'] is List)
            ? (json['headers'] as List).map((e) => e?.toString() ?? '').toList()
            : <String>[];

        final rawRows = (json['rows'] is List) ? (json['rows'] as List) : const [];
        final rows = <List<dynamic>>[];
        final rowNumbers = <int>[];
        for (var i = 0; i < rawRows.length; i++) {
          final item = rawRows[i];
          if (item is Map<String, dynamic> && item['values'] is List) {
            rows.add(List<dynamic>.from(item['values'] as List));
            rowNumbers.add(parseNullableInt(item['rowIndex']) ?? (i + 2));
          } else if (item is List) {
            rows.add(List<dynamic>.from(item));
            rowNumbers.add(i + 2);
          }
        }

        final parsed = parseSheetRows(
          headers: headers,
          rows: rows,
          rowNumbers: rowNumbers,
        );

        return ParsedSheetResult(
          sheetName: json['sheetName']?.toString() ?? 'Arkusz',
          gid: parseNullableInt(json['gid']) ?? defaultGid,
          fetchedAt: DateTime.tryParse(json['fetchedAt']?.toString() ?? '') ??
              DateTime.now(),
          trucks: parsed.trucks,
          warnings: parsed.warnings,
        );
      });
    });
  }

  /// Sends only modified/new trucks (plus [allLocalTruckIds] when deleting missing rows)
  /// to the Apps Script `doPost` endpoint. Follows Google's 302 redirect via GET.
  Future<SheetExportResult> exportPlan({
    required SyncConfig config,
    required SyncPlan plan,
    required List<String> allLocalTruckIds,
  }) async {
    final trucksToWrite = <Truck>[
      ...plan.toCreate.map((i) => i.resolvedTruck).whereType<Truck>(),
      ...plan.toUpdate.map((i) => i.resolvedTruck).whereType<Truck>(),
    ];

    final payload = {
      'token': config.token.trim(),
      'gid': config.sheetGid,
      'deleteMissing': plan.deleteMissing,
      'keepIds': allLocalTruckIds,
      'trucks': trucksToWrite.map(_truckToSheetPayload).toList(),
    };

    return _withClient((client) async {
      final uri = Uri.tryParse(config.webAppUrl.trim());
      if (uri == null || !uri.hasScheme) {
        throw const FormatException('Nieprawidłowy adres Web App Google Apps Script.');
      }

      // Google Apps Script Web Apps execute doPost and return HTTP 302 to a
      // script.googleusercontent.com echo URL, which must be followed with GET.
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..body = jsonEncode(payload);

      final streamed = await client.send(request).timeout(_timeout);
      var response = await http.Response.fromStream(streamed);

      if (response.statusCode == 301 ||
          response.statusCode == 302 ||
          response.statusCode == 303 ||
          response.statusCode == 307) {
        final location = response.headers['location'];
        if (location != null && location.isNotEmpty) {
          final redirectUri = uri.resolve(location);
          response = await client.get(redirectUri).timeout(_timeout);
        }
      }

      final json = _decodeAppsScriptJson(response.body, response.statusCode);
      return SheetExportResult(
        sheetName: json['sheetName']?.toString() ?? plan.sheetName,
        updated: parseNullableInt(json['updated']) ?? 0,
        appended: parseNullableInt(json['appended']) ?? 0,
        deleted: parseNullableInt(json['deleted']) ?? 0,
      );
    });
  }

  static Map<String, dynamic> _truckToSheetPayload(Truck t) => {
        'id': t.id.trim(),
        'data_zaladunku': AppFormatters.toSqlDate(t.dataZaladunku) ?? '',
        'dostawca': t.dostawca.trim(),
        'firma_transportowa': t.firmaTransportowa.trim(),
        'stawka_za_fracht_euro': t.stawkaZaFrachtEuro.trim(),
        'nr_rej_auta': t.nrRejAuta.trim(),
        'fv_za_transport': t.fvZaTransport.trim(),
        'data_rozladunku': AppFormatters.toSqlDate(t.dataRozladunku) ?? '',
        'agencja_celna': t.agencjaCelna.trim(),
        'dok': t.dok,
        'fv_od_agencji': t.fvOdAgencji.trim(),
        'sad': t.sad,
        'zc_299_291': t.zc299291,
        'uwagi': t.uwagi.trim(),
        'goods': t.goods
            .map(
              (g) => {
                'towar': g.towar.trim(),
                'ilosc_palet': g.iloscPalet.trim(),
                'cena': g.cena.trim(),
              },
            )
            .toList(),
      };

  /// Parses raw sheet rows (with headers from row 1) into normalized [Truck] records.
  /// Handles merged multi-good blocks, unmerged blank-ID continuation rows, mixed date
  /// formats, Polish decimal commas, and non-numeric placeholders (`X`, `XXX`, `15,75; 16`).
  static ({List<Truck> trucks, List<String> warnings}) parseSheetRows({
    required List<String> headers,
    required List<List<dynamic>> rows,
    List<int>? rowNumbers,
  }) {
    final colMap = _mapHeaders(headers);
    if (!colMap.containsKey('id')) {
      throw const FormatException(
        'W wierszu nagłówków arkusza nie znaleziono kolumny „NR AUTA”.',
      );
    }

    final warnings = <String>[];
    final builders = <String, _TruckBuilder>{};
    String? currentTruckId;

    String cellText(List<dynamic> row, String key) {
      final idx = colMap[key];
      if (idx == null || idx >= row.length) return '';
      final raw = row[idx];
      if (raw == null) return '';
      return raw.toString().replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    }

    dynamic cellRaw(List<dynamic> row, String key) {
      final idx = colMap[key];
      if (idx == null || idx >= row.length) return null;
      return row[idx];
    }

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final sheetRowNum =
          (rowNumbers != null && i < rowNumbers.length) ? rowNumbers[i] : (i + 2);

      final rawId = cellText(row, 'id');
      final rawTowar = cellText(row, 'towar');

      if (rawId.isEmpty && rawTowar.isEmpty) {
        continue;
      }

      String truckId;
      if (rawId.isNotEmpty) {
        truckId = _clampField(rawId, 'id', rawId, warnings);
        currentTruckId = truckId;
      } else if (currentTruckId != null) {
        // Continuation row for multi-good truck when cells aren't merged.
        truckId = currentTruckId;
      } else {
        warnings.add('Wiersz $sheetRowNum: brak numeru auta (NR AUTA) — pominięto.');
        continue;
      }

      final existing = builders[truckId];
      if (existing == null) {
        final stawka = _parseIntColumn(
          raw: cellText(row, 'stawka_za_fracht_euro'),
          truckId: truckId,
          fieldLabel: 'stawka za fracht euro',
          warnings: warnings,
        );

        final dataZal = _parseFlexibleDate(
          cellText(row, 'data_zaladunku'),
          truckId: truckId,
          fieldLabel: 'data załadunku',
          warnings: warnings,
        );
        final dataRoz = _parseFlexibleDate(
          cellText(row, 'data_rozladunku'),
          truckId: truckId,
          fieldLabel: 'data rozładunku',
          warnings: warnings,
        );

        builders[truckId] = _TruckBuilder(
          id: truckId,
          dataZaladunku: dataZal,
          dataRozladunku: dataRoz,
          dostawca: _clampField(cellText(row, 'dostawca'), 'dostawca', truckId, warnings),
          firmaTransportowa: _clampField(
            cellText(row, 'firma_transportowa'),
            'firma_transportowa',
            truckId,
            warnings,
          ),
          stawkaZaFrachtEuro: stawka,
          nrRejAuta: _clampField(cellText(row, 'nr_rej_auta'), 'nr_rej_auta', truckId, warnings),
          fvZaTransport:
              _clampField(cellText(row, 'fv_za_transport'), 'fv_za_transport', truckId, warnings),
          agencjaCelna:
              _clampField(cellText(row, 'agencja_celna'), 'agencja_celna', truckId, warnings),
          fvOdAgencji:
              _clampField(cellText(row, 'fv_od_agencji'), 'fv_od_agencji', truckId, warnings),
          dok: _parseSheetBool(cellRaw(row, 'dok')),
          sad: _parseSheetBool(cellRaw(row, 'sad')),
          zc299291: _parseSheetBool(cellRaw(row, 'zc_299_291')),
          uwagi: cellText(row, 'uwagi'),
        );
      } else {
        // Multi-row truck: if a later row marks status flags as true, preserve true.
        if (_parseSheetBool(cellRaw(row, 'dok'))) {
          existing.dok = true;
        }
        if (_parseSheetBool(cellRaw(row, 'sad'))) {
          existing.sad = true;
        }
        if (_parseSheetBool(cellRaw(row, 'zc_299_291'))) {
          existing.zc299291 = true;
        }
      }

      final builder = builders[truckId]!;
      final rawPalet = cellText(row, 'ilosc_palet');
      final rawCena = cellText(row, 'cena');
      if (rawTowar.isNotEmpty || rawPalet.isNotEmpty || rawCena.isNotEmpty) {
        final towar = _clampField(rawTowar, 'towar', truckId, warnings);
        final palety = _parseIntColumn(
          raw: rawPalet,
          truckId: truckId,
          fieldLabel: 'ilość palet${towar.isNotEmpty ? ' ($towar)' : ''}',
          warnings: warnings,
        );
        final cena = _parseDecimalColumn(
          raw: rawCena,
          truckId: truckId,
          fieldLabel: 'cena${towar.isNotEmpty ? ' ($towar)' : ''}',
          warnings: warnings,
        );
        builder.goods.add(
          GoodItem(
            truckId: truckId,
            towar: towar,
            iloscPalet: palety,
            cena: cena,
          ),
        );
      }
    }

    // Skip future placeholder rows that only contain a truck ID (and no real data).
    final trucks = builders.values
        .where((b) => b.hasAnyData)
        .map((b) => b.build())
        .toList()
      ..sort((a, b) => compareTruckIdsDesc(a.id, b.id));

    return (trucks: trucks, warnings: warnings);
  }

  /// Builds a dry-run plan for importing from Google Sheets into MySQL.
  static SyncPlan buildImportPlan({
    required List<Truck> localTrucks,
    required List<Truck> sheetTrucks,
    required String sheetName,
    required DateTime fetchedAt,
    required bool preserveLocalPrices,
    required bool deleteLocalMissing,
    List<String> parseWarnings = const [],
  }) {
    final localById = {for (final t in localTrucks) t.id.trim(): t};
    final sheetById = {for (final t in sheetTrucks) t.id.trim(): t};
    final items = <TruckSyncItem>[];

    for (final sheetTruck in sheetTrucks) {
      final id = sheetTruck.id.trim();
      final local = localById[id];
      if (local == null) {
        items.add(
          TruckSyncItem(
            truckId: id,
            kind: SyncItemKind.create,
            sourceTruck: sheetTruck,
            resolvedTruck: sheetTruck,
          ),
        );
        continue;
      }

      final merged = _mergeSheetIntoLocal(
        local: local,
        fromSheet: sheetTruck,
        preserveLocalPrices: preserveLocalPrices,
      );
      final diffs = _computeFieldDiffs(before: local, after: merged);
      items.add(
        TruckSyncItem(
          truckId: id,
          kind: diffs.isEmpty ? SyncItemKind.unchanged : SyncItemKind.update,
          sourceTruck: sheetTruck,
          targetTruck: local,
          resolvedTruck: merged,
          fieldDiffs: diffs,
        ),
      );
    }

    for (final local in localTrucks) {
      final id = local.id.trim();
      if (!sheetById.containsKey(id)) {
        items.add(
          TruckSyncItem(
            truckId: id,
            kind: SyncItemKind.onlyInTarget,
            targetTruck: local,
            willDelete: deleteLocalMissing,
          ),
        );
      }
    }

    items.sort((a, b) => compareTruckIdsDesc(a.truckId, b.truckId));
    return SyncPlan(
      direction: SyncDirection.importFromSheet,
      sheetName: sheetName,
      fetchedAt: fetchedAt,
      items: items,
      parseWarnings: parseWarnings,
      preserveLocalPrices: preserveLocalPrices,
      deleteMissing: deleteLocalMissing,
    );
  }

  /// Builds a dry-run plan for exporting from MySQL into Google Sheets.
  static SyncPlan buildExportPlan({
    required List<Truck> localTrucks,
    required List<Truck> sheetTrucks,
    required String sheetName,
    required DateTime fetchedAt,
    required bool deleteSheetMissing,
    List<String> parseWarnings = const [],
  }) {
    final localById = {for (final t in localTrucks) t.id.trim(): t};
    final sheetById = {for (final t in sheetTrucks) t.id.trim(): t};
    final items = <TruckSyncItem>[];

    for (final local in localTrucks) {
      final id = local.id.trim();
      final remote = sheetById[id];
      if (remote == null) {
        items.add(
          TruckSyncItem(
            truckId: id,
            kind: SyncItemKind.create,
            sourceTruck: local,
            resolvedTruck: local,
          ),
        );
        continue;
      }

      final diffs = _computeFieldDiffs(before: remote, after: local);
      items.add(
        TruckSyncItem(
          truckId: id,
          kind: diffs.isEmpty ? SyncItemKind.unchanged : SyncItemKind.update,
          sourceTruck: local,
          targetTruck: remote,
          resolvedTruck: local,
          fieldDiffs: diffs,
        ),
      );
    }

    for (final remote in sheetTrucks) {
      final id = remote.id.trim();
      if (!localById.containsKey(id)) {
        items.add(
          TruckSyncItem(
            truckId: id,
            kind: SyncItemKind.onlyInTarget,
            targetTruck: remote,
            willDelete: deleteSheetMissing,
          ),
        );
      }
    }

    items.sort((a, b) => compareTruckIdsDesc(a.truckId, b.truckId));
    return SyncPlan(
      direction: SyncDirection.exportToSheet,
      sheetName: sheetName,
      fetchedAt: fetchedAt,
      items: items,
      parseWarnings: parseWarnings,
      preserveLocalPrices: true,
      deleteMissing: deleteSheetMissing,
    );
  }

  /// Merges incoming sheet data into an existing DB truck while optionally
  /// retaining local Polish price calculation fields (`cena_pl`, `kurs_eur`, etc.).
  static Truck _mergeSheetIntoLocal({
    required Truck local,
    required Truck fromSheet,
    required bool preserveLocalPrices,
  }) {
    if (!preserveLocalPrices) {
      return fromSheet.copyWith(
        anulowane: local.anulowane,
        dojechalo: local.dojechalo,
      );
    }

    final usedLocalIndices = <int>{};
    final matchedGoods = List<GoodItem?>.filled(fromSheet.goods.length, null);

    // First pass: pair goods by case-insensitive product name in order.
    for (var i = 0; i < fromSheet.goods.length; i++) {
      final incoming = fromSheet.goods[i];
      final key = incoming.towar.trim().toLowerCase();
      for (var j = 0; j < local.goods.length; j++) {
        if (usedLocalIndices.contains(j)) continue;
        if (local.goods[j].towar.trim().toLowerCase() == key) {
          usedLocalIndices.add(j);
          final prev = local.goods[j];
          matchedGoods[i] = incoming.copyWith(
            id: prev.id,
            iloscOpakowan: prev.iloscOpakowan,
            iloscKgWOp: prev.iloscKgWOp,
            iloscKg: prev.iloscKg,
            cenaOpakowanie: prev.cenaOpakowanie,
            cenaPl: prev.cenaPl,
            cenaSprzedazy: prev.cenaSprzedazy,
            cenaSprzedazyJednostka: prev.cenaSprzedazyJednostka,
          );
          break;
        }
      }
    }

    // Second pass: if a product was simply renamed in place, preserve pricing by slot.
    final unmatchedIncoming = [
      for (var i = 0; i < matchedGoods.length; i++)
        if (matchedGoods[i] == null) i,
    ];
    final unmatchedLocal = [
      for (var j = 0; j < local.goods.length; j++)
        if (!usedLocalIndices.contains(j)) j,
    ];
    if (unmatchedIncoming.length == unmatchedLocal.length) {
      for (var k = 0; k < unmatchedIncoming.length; k++) {
        final inIdx = unmatchedIncoming[k];
        final locIdx = unmatchedLocal[k];
        final prev = local.goods[locIdx];
        matchedGoods[inIdx] = fromSheet.goods[inIdx].copyWith(
          id: prev.id,
          iloscOpakowan: prev.iloscOpakowan,
          iloscKgWOp: prev.iloscKgWOp,
          iloscKg: prev.iloscKg,
          cenaOpakowanie: prev.cenaOpakowanie,
          cenaPl: prev.cenaPl,
          cenaSprzedazy: prev.cenaSprzedazy,
          cenaSprzedazyJednostka: prev.cenaSprzedazyJednostka,
        );
      }
    } else {
      for (final inIdx in unmatchedIncoming) {
        matchedGoods[inIdx] = fromSheet.goods[inIdx];
      }
    }

    return fromSheet.copyWith(
      czyKg: local.czyKg,
      vatTransport: local.vatTransport,
      anulowane: local.anulowane,
      dojechalo: local.dojechalo,
      kosztAgencji: local.kosztAgencji,
      kursEur: local.kursEur,
      iloscKgAuto: local.iloscKgAuto,
      nrPz: local.nrPz,
      korekta: local.korekta,
      korektaNotatka: local.korektaNotatka,
      zyskReczny: local.zyskReczny,
      zyskRecznyNotatka: local.zyskRecznyNotatka,
      goods: matchedGoods.whereType<GoodItem>().toList(),
    );
  }

  static List<FieldDiff> _computeFieldDiffs({
    required Truck before,
    required Truck after,
  }) {
    final diffs = <FieldDiff>[];

    void compareText(String label, String a, String b) {
      final na = _normalizeCompareText(a);
      final nb = _normalizeCompareText(b);
      if (na != nb) {
        diffs.add(FieldDiff(label: label, before: _displayOrDash(na), after: _displayOrDash(nb)));
      }
    }

    void compareNumber(String label, String a, String b) {
      final na = _normalizeCompareNumber(a);
      final nb = _normalizeCompareNumber(b);
      if (na != nb) {
        diffs.add(FieldDiff(label: label, before: _displayOrDash(a.trim()), after: _displayOrDash(b.trim())));
      }
    }

    void compareDate(String label, DateTime? a, DateTime? b) {
      final sa = AppFormatters.toSqlDate(a) ?? '';
      final sb = AppFormatters.toSqlDate(b) ?? '';
      if (sa != sb) {
        diffs.add(
          FieldDiff(
            label: label,
            before: a != null ? AppFormatters.formatDate(a) : '—',
            after: b != null ? AppFormatters.formatDate(b) : '—',
          ),
        );
      }
    }

    void compareBool(String label, bool a, bool b) {
      if (a != b) {
        diffs.add(
          FieldDiff(
            label: label,
            before: a ? 'TAK' : 'NIE',
            after: b ? 'TAK' : 'NIE',
          ),
        );
      }
    }

    compareDate('Data załadunku', before.dataZaladunku, after.dataZaladunku);
    compareText('Dostawca', before.dostawca, after.dostawca);
    compareText('Firma transportowa', before.firmaTransportowa, after.firmaTransportowa);
    compareNumber('Stawka fracht (EUR)', before.stawkaZaFrachtEuro, after.stawkaZaFrachtEuro);
    compareText('Nr rej. auta', before.nrRejAuta, after.nrRejAuta);
    compareText('FV za transport', before.fvZaTransport, after.fvZaTransport);
    compareDate('Data rozładunku', before.dataRozladunku, after.dataRozladunku);
    compareText('Agencja celna', before.agencjaCelna, after.agencjaCelna);
    compareBool('DOK', before.dok, after.dok);
    compareText('FV od agencji', before.fvOdAgencji, after.fvOdAgencji);
    compareBool('SAD', before.sad, after.sad);
    compareBool('ZC 299/291 (429)', before.zc299291, after.zc299291);
    compareText('Uwagi', before.uwagi, after.uwagi);

    final beforeGoodsSig = _goodsSignature(before.goods);
    final afterGoodsSig = _goodsSignature(after.goods);
    if (beforeGoodsSig != afterGoodsSig) {
      diffs.add(
        FieldDiff(
          label: 'Towary (${before.goods.length} → ${after.goods.length})',
          before: _formatGoodsList(before.goods),
          after: _formatGoodsList(after.goods),
        ),
      );
    }

    return diffs;
  }

  static String _goodsSignature(List<GoodItem> goods) {
    return goods
        .map(
          (g) => '${_normalizeCompareText(g.towar)}|'
              '${_normalizeCompareNumber(g.iloscPalet)}|'
              '${_normalizeCompareNumber(g.cena)}',
        )
        .join(';;');
  }

  static String _formatGoodsList(List<GoodItem> goods) {
    if (goods.isEmpty) return '—';
    return goods.map((g) {
      final parts = <String>[
        g.towar.trim().isEmpty ? '(bez nazwy)' : g.towar.trim(),
        if (g.iloscPalet.trim().isNotEmpty) '${g.iloscPalet.trim()} pal.',
        if (g.cena.trim().isNotEmpty) '${g.cena.trim()} €',
      ];
      return parts.join(' • ');
    }).join(' | ');
  }

  static String _normalizeCompareText(String text) =>
      text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

  static String _normalizeCompareNumber(String text) {
    final cleaned = text.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return '';
    final parsed = double.tryParse(cleaned);
    if (parsed == null) return cleaned;
    return parsed.toStringAsFixed(2);
  }

  static String _displayOrDash(String text) => text.isEmpty ? '—' : text;

  static String _normalizeHeader(String header) {
    return header
        .trim()
        .toLowerCase()
        .replaceAll('ą', 'a')
        .replaceAll('ć', 'c')
        .replaceAll('ę', 'e')
        .replaceAll('ł', 'l')
        .replaceAll('ń', 'n')
        .replaceAll('ó', 'o')
        .replaceAll('ś', 's')
        .replaceAll('ź', 'z')
        .replaceAll('ż', 'z')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  static Map<String, int> _mapHeaders(List<String> headers) {
    final map = <String, int>{};
    for (var i = 0; i < headers.length; i++) {
      final h = _normalizeHeader(headers[i]);
      if (h == 'nr auta' || h == 'nr_auta' || h == 'id') {
        map['id'] = i;
      } else if (h.startsWith('data zaladunku')) {
        map['data_zaladunku'] = i;
      } else if (h == 'dostawca') {
        map['dostawca'] = i;
      } else if (h == 'towar') {
        map['towar'] = i;
      } else if (h.startsWith('ilosc palet')) {
        map['ilosc_palet'] = i;
      } else if (h == 'cena') {
        map['cena'] = i;
      } else if (h.startsWith('firma transportowa')) {
        map['firma_transportowa'] = i;
      } else if (h.startsWith('stawka za fracht')) {
        map['stawka_za_fracht_euro'] = i;
      } else if (h.startsWith('nr rej')) {
        map['nr_rej_auta'] = i;
      } else if (h.startsWith('fv za transport')) {
        map['fv_za_transport'] = i;
      } else if (h.startsWith('data rozladunku')) {
        map['data_rozladunku'] = i;
      } else if (h.startsWith('agencja celna')) {
        map['agencja_celna'] = i;
      } else if (h == 'dok') {
        map['dok'] = i;
      } else if (h.startsWith('fv od agencji')) {
        map['fv_od_agencji'] = i;
      } else if (h == 'sad') {
        map['sad'] = i;
      } else if (RegExp(r'^zc($|[\s_0-9])').hasMatch(h)) {
        map['zc_299_291'] = i;
      } else if (h == 'uwagi') {
        map['uwagi'] = i;
      }
    }
    return map;
  }

  /// Parses spreadsheet status flags (`DOK`, `SAD`, `ZC 299/429`).
  /// Any non-empty cell (e.g. `TAK`, `PRAWDA`, `XXX`, `XX`, `WNT`, notes,
  /// dates) evaluates to `true` unless the cell is empty or explicitly false
  /// (`NIE`, `NO`, `FALSE`, `FAŁSZ`, `0`).
  static bool _parseSheetBool(dynamic raw) {
    if (raw == null) return false;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    final normalized = raw.toString().trim().toLowerCase();
    if (normalized.isEmpty ||
        normalized == 'false' ||
        normalized == 'falsz' ||
        normalized == 'fałsz' ||
        normalized == '0' ||
        normalized == 'nie' ||
        normalized == 'no') {
      return false;
    }
    return true;
  }

  static bool _isPlaceholder(String raw) {
    final upper = raw.trim().toUpperCase();
    return upper.isEmpty || upper == 'X' || upper == 'XXX' || upper == '-' || upper == 'BRAK';
  }

  static String _parseIntColumn({
    required String raw,
    required String truckId,
    required String fieldLabel,
    required List<String> warnings,
  }) {
    final trimmed = raw.trim();
    if (_isPlaceholder(trimmed)) return '';

    final cleaned = trimmed
        .replaceAll('€', '')
        .replaceAll('EUR', '')
        .replaceAll(' ', '')
        .replaceAll(',', '.');

    final exactInt = int.tryParse(cleaned);
    if (exactInt != null) return exactInt.toString();

    final parsedDouble = double.tryParse(cleaned);
    if (parsedDouble != null) {
      final rounded = parsedDouble.round();
      warnings.add(
        '$truckId: $fieldLabel „$trimmed” zaokrąglono do $rounded (baza zapisuje liczby całkowite).',
      );
      return rounded.toString();
    }

    if (RegExp(r'^\d+(?:\.\d+)?(?:\+\d+(?:\.\d+)?)+$').hasMatch(cleaned)) {
      final sum = cleaned
          .split('+')
          .fold<double>(0.0, (acc, part) => acc + (double.tryParse(part) ?? 0.0));
      final rounded = sum.round();
      warnings.add(
        '$truckId: $fieldLabel „$trimmed” — zsumowano do $rounded.',
      );
      return rounded.toString();
    }

    final match = RegExp(r'-?\d+(?:[.,]\d+)?').firstMatch(trimmed);
    if (match != null) {
      final firstNum = double.tryParse(match.group(0)!.replaceAll(',', '.'));
      if (firstNum != null) {
        final rounded = firstNum.round();
        warnings.add(
          '$truckId: $fieldLabel „$trimmed” — użyto pierwszej liczby ($rounded).',
        );
        return rounded.toString();
      }
    }

    warnings.add('$truckId: $fieldLabel „$trimmed” nie jest liczbą — pozostawiono puste.');
    return '';
  }

  static String _parseDecimalColumn({
    required String raw,
    required String truckId,
    required String fieldLabel,
    required List<String> warnings,
  }) {
    final trimmed = raw.trim();
    if (_isPlaceholder(trimmed)) return '';

    final cleaned = trimmed
        .replaceAll('€', '')
        .replaceAll('EUR', '')
        .replaceAll(' ', '')
        .replaceAll(',', '.');

    final exact = double.tryParse(cleaned);
    if (exact != null) {
      return exact.toStringAsFixed(2);
    }

    final match = RegExp(r'-?\d+(?:[.,]\d+)?').firstMatch(trimmed);
    if (match != null) {
      final firstNum = double.tryParse(match.group(0)!.replaceAll(',', '.'));
      if (firstNum != null) {
        final formatted = firstNum.toStringAsFixed(2);
        warnings.add(
          '$truckId: $fieldLabel „$trimmed” — użyto pierwszej ceny ($formatted).',
        );
        return formatted;
      }
    }

    warnings.add('$truckId: $fieldLabel „$trimmed” nie jest liczbą — pozostawiono puste.');
    return '';
  }

  static DateTime? _parseFlexibleDate(
    String raw, {
    required String truckId,
    required String fieldLabel,
    required List<String> warnings,
  }) {
    final trimmed = raw.trim();
    if (_isPlaceholder(trimmed)) return null;

    // 1. ISO yyyy-MM-dd (primary format emitted by our Apps Script).
    final isoMatch = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(trimmed);
    if (isoMatch != null) {
      return DateTime(
        int.parse(isoMatch.group(1)!),
        int.parse(isoMatch.group(2)!),
        int.parse(isoMatch.group(3)!),
      );
    }

    // 2. US M/D/YYYY (default Google Sheets US locale shown in the sheet).
    final slashMatch = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{2,4})$').firstMatch(trimmed);
    if (slashMatch != null) {
      var a = int.parse(slashMatch.group(1)!);
      var b = int.parse(slashMatch.group(2)!);
      var y = int.parse(slashMatch.group(3)!);
      if (y < 100) y += 2000;
      if (a > 12 && b <= 12) {
        // Fallback when day is clearly in first position.
        return DateTime(y, b, a);
      }
      return DateTime(y, a, b);
    }

    // 3. Polish dd.MM.yyyy or dd-MM-yyyy.
    final plMatch = RegExp(r'^(\d{1,2})[.\-](\d{1,2})[.\-](\d{2,4})$').firstMatch(trimmed);
    if (plMatch != null) {
      final d = int.parse(plMatch.group(1)!);
      final m = int.parse(plMatch.group(2)!);
      var y = int.parse(plMatch.group(3)!);
      if (y < 100) y += 2000;
      return DateTime(y, m, d);
    }

    // 4. Excel serial day number (1900 date system, e.g. 46283 -> 2026-09-18).
    final serial = double.tryParse(trimmed.replaceAll(',', '.'));
    if (serial != null && serial >= 20000 && serial <= 80000) {
      final date = DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
      return DateTime(date.year, date.month, date.day);
    }

    final fallback = DateTime.tryParse(trimmed);
    if (fallback != null) {
      return DateTime(fallback.year, fallback.month, fallback.day);
    }

    warnings.add('$truckId: nierozpoznana data „$trimmed” w polu $fieldLabel — pominięto.');
    return null;
  }

  static String _clampField(
    String value,
    String columnName,
    String truckId,
    List<String> warnings,
  ) {
    final maxLen = _maxLengths[columnName];
    if (maxLen == null || value.length <= maxLen) return value;
    warnings.add(
      '$truckId: pole $columnName skrócono do $maxLen znaków (limit kolumny w bazie).',
    );
    return value.substring(0, maxLen);
  }
}

class _TruckBuilder {
  _TruckBuilder({
    required this.id,
    required this.dataZaladunku,
    required this.dataRozladunku,
    required this.dostawca,
    required this.firmaTransportowa,
    required this.stawkaZaFrachtEuro,
    required this.nrRejAuta,
    required this.fvZaTransport,
    required this.agencjaCelna,
    required this.fvOdAgencji,
    required this.dok,
    required this.sad,
    required this.zc299291,
    required this.uwagi,
  });

  final String id;
  final DateTime? dataZaladunku;
  final DateTime? dataRozladunku;
  final String dostawca;
  final String firmaTransportowa;
  final String stawkaZaFrachtEuro;
  final String nrRejAuta;
  final String fvZaTransport;
  final String agencjaCelna;
  final String fvOdAgencji;
  bool dok;
  bool sad;
  bool zc299291;
  final String uwagi;
  final List<GoodItem> goods = [];

  /// Returns `true` when the truck contains at least one meaningful field
  /// beyond its `id` (unchecked `FALSE`/`NIE` flags do not count as data).
  bool get hasAnyData =>
      dataZaladunku != null ||
      dataRozladunku != null ||
      dostawca.isNotEmpty ||
      firmaTransportowa.isNotEmpty ||
      stawkaZaFrachtEuro.isNotEmpty ||
      nrRejAuta.isNotEmpty ||
      fvZaTransport.isNotEmpty ||
      agencjaCelna.isNotEmpty ||
      fvOdAgencji.isNotEmpty ||
      dok ||
      sad ||
      zc299291 ||
      uwagi.isNotEmpty ||
      goods.isNotEmpty;

  Truck build() => Truck(
        id: id,
        dataZaladunku: dataZaladunku,
        dataRozladunku: dataRozladunku,
        dostawca: dostawca,
        firmaTransportowa: firmaTransportowa,
        stawkaZaFrachtEuro: stawkaZaFrachtEuro,
        nrRejAuta: nrRejAuta,
        fvZaTransport: fvZaTransport,
        agencjaCelna: agencjaCelna,
        fvOdAgencji: fvOdAgencji,
        dok: dok,
        sad: sad,
        zc299291: zc299291,
        uwagi: uwagi,
        goods: List<GoodItem>.unmodifiable(goods),
      );
}
