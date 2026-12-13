import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mysql1/mysql1.dart';

import '../models/truck.dart';
import '../utils/formatters.dart';
import 'database_config_store.dart';

/// Per-good payload saved atomically during whole-truck price settlement.
class GoodPriceUpdate {
  const GoodPriceUpdate({
    required this.goodId,
    required this.iloscPalet,
    required this.iloscOpakowan,
    required this.iloscKg,
    required this.cena,
    required this.cenaPl,
    required this.cenaOpakowanie,
  });

  final int goodId;
  final String iloscPalet;
  final String iloscOpakowan;
  final String iloscKg;
  final String cena;
  final String cenaPl;
  final String cenaOpakowanie;
}

/// Encapsulates all MySQL access with guaranteed connection cleanup,
/// column allowlists, and batched queries to avoid N+1 round-trips.
class DatabaseService {
  DatabaseService._();

  static final DatabaseService instance = DatabaseService._();

  bool _pricingSchemaEnsured = false;
  MySqlConnection? _sharedConn;
  DateTime? _lastUsedAt;
  Timer? _idleCloseTimer;
  Future<void> _serialQueue = Future<void>.value();

  static const Duration _idleTimeout = Duration(seconds: 45);
  static const Duration _probeThreshold = Duration(seconds: 8);

  static const Set<String> _allowedTruckColumns = {
    'data_zaladunku',
    'dostawca',
    'firma_transportowa',
    'stawka_za_fracht_euro',
    'koszt_agencji',
    'nr_rej_auta',
    'fv_za_transport',
    'data_rozladunku',
    'agencja_celna',
    'dok',
    'fv_od_agencji',
    'sad',
    'zc_299_291',
    'dojechalo',
    'uwagi',
    'czy_kg',
    'vat_transport',
    'ilosc_kg_auto',
    'kurs_eur',
    'nr_pz',
    'korekta',
    'korekta_notatka',
    'anulowane',
  };

  static const Set<String> _allowedGoodColumns = {
    'towar',
    'cena',
    'ilosc_palet',
    'ilosc_kg_w_op',
    'ilosc_opakowan',
    'ilosc_kg',
    'cena_opakowanie',
    'cena_pl',
    'cena_sprzedazy',
    'cena_sprzedazy_jednostka',
  };

  static const Set<String> _numericColumns = {
    'stawka_za_fracht_euro',
    'koszt_agencji',
    'ilosc_kg_auto',
    'kurs_eur',
    'korekta',
    'cena',
    'ilosc_palet',
    'ilosc_kg_w_op',
    'ilosc_opakowan',
    'ilosc_kg',
    'cena_opakowanie',
    'cena_pl',
    'cena_sprzedazy',
  };

  /// Resets the per-session schema check flag after switching database servers
  /// and closes any cached connection so the next query connects cleanly.
  void resetSchemaCheck() {
    _pricingSchemaEnsured = false;
    unawaited(closeConnection());
  }

  /// Closes the cached reusable MySQL connection, if open.
  Future<void> closeConnection() async {
    _idleCloseTimer?.cancel();
    _idleCloseTimer = null;
    final conn = _sharedConn;
    _sharedConn = null;
    _lastUsedAt = null;
    if (conn != null) {
      try {
        await conn.close();
      } catch (_) {}
    }
  }

  ConnectionSettings _buildSettings({DatabaseConfig? overrideConfig}) {
    if (kIsWeb) {
      throw UnsupportedError(
        'Wersja przeglądarkowa (Web) nie obsługuje bezpośredniego połączenia TCP z MySQL. '
        'Uruchom aplikację jako Windows Desktop.',
      );
    }

    final config = overrideConfig ?? DatabaseConfigStore.instance.current;
    if (!config.isConfigured) {
      throw StateError(
        'Brak konfiguracji połączenia z bazą MySQL. '
        'Otwórz Ustawienia, aby wprowadzić dane serwera bazy danych.',
      );
    }

    return ConnectionSettings(
      host: config.host.trim(),
      port: config.port,
      user: config.user.trim(),
      password: config.password.isEmpty ? null : config.password,
      db: config.database.trim(),
      characterSet: CharacterSet.UTF8MB4,
      timeout: const Duration(seconds: 10),
    );
  }

  /// Tests connectivity against [config] with a lightweight `SELECT 1` probe.
  Future<void> testConnection(DatabaseConfig config) async {
    final settings = _buildSettings(overrideConfig: config);
    final conn = await MySqlConnection.connect(settings);
    try {
      await conn.query('SELECT 1');
    } finally {
      await conn.close();
    }
  }

  void _scheduleIdleClose() {
    _idleCloseTimer?.cancel();
    _idleCloseTimer = Timer(_idleTimeout, () {
      unawaited(_closeIfIdle());
    });
  }

  Future<void> _closeIfIdle() async {
    final conn = _sharedConn;
    final lastUsed = _lastUsedAt;
    if (conn == null || lastUsed == null) return;
    if (DateTime.now().difference(lastUsed) < _idleTimeout) return;
    await closeConnection();
  }

  Future<MySqlConnection> _obtainConnection() async {
    final existing = _sharedConn;
    if (existing != null) {
      final lastUsed = _lastUsedAt;
      final needsProbe = lastUsed == null ||
          DateTime.now().difference(lastUsed) >= _probeThreshold;
      if (!needsProbe) {
        return existing;
      }
      try {
        await existing.query('SELECT 1');
        return existing;
      } catch (_) {
        _sharedConn = null;
        _lastUsedAt = null;
        try {
          await existing.close();
        } catch (_) {}
      }
    }

    final fresh = await MySqlConnection.connect(_buildSettings());
    _sharedConn = fresh;
    return fresh;
  }

  /// Executes [action] on a serialized reusable MySQL connection, probing stale
  /// sockets and closing cleanly after an idle period.
  Future<T> _withConnection<T>(
    Future<T> Function(MySqlConnection conn) action,
  ) {
    final completer = Completer<T>();
    _serialQueue = _serialQueue.then((_) async {
      _idleCloseTimer?.cancel();
      _idleCloseTimer = null;
      if (!DatabaseConfigStore.instance.isLoaded) {
        await DatabaseConfigStore.instance.load();
      }
      MySqlConnection? conn;
      try {
        conn = await _obtainConnection();
        final result = await action(conn);
        _lastUsedAt = DateTime.now();
        _scheduleIdleClose();
        completer.complete(result);
      } catch (e, st) {
        if (conn != null && identical(_sharedConn, conn)) {
          _sharedConn = null;
          _lastUsedAt = null;
          try {
            await conn.close();
          } catch (_) {}
        }
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Idempotently adds/migrates pricing columns (`trucks.koszt_agencji`,
  /// `trucks.vat_transport` renamed from `czy_wnt` preserving existing values,
  /// `goods.ilosc_kg`, `goods.cena_opakowanie`) once per app session.
  Future<void> _ensurePricingSchema(MySqlConnection conn) async {
    if (_pricingSchemaEnsured) return;

    final truckColsResult = await conn.query('SHOW COLUMNS FROM trucks');
    final truckColTypes = <String, String>{};
    for (final r in truckColsResult) {
      final map = r.toColumnMap();
      final field = map['Field']?.toString().toLowerCase() ?? '';
      final type = map['Type']?.toString().toLowerCase() ?? '';
      if (field.isNotEmpty) {
        truckColTypes[field] = type;
      }
    }
    final truckCols = truckColTypes.keys.toSet();

    if (!truckCols.contains('koszt_agencji')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN koszt_agencji DECIMAL(10,2) NULL',
      );
    }
    if (truckCols.contains('czy_wnt') && !truckCols.contains('vat_transport')) {
      // Rename in place to preserve every existing 0/1 value across MySQL 5.7+/8+/MariaDB.
      await conn.query(
        'ALTER TABLE trucks CHANGE COLUMN czy_wnt vat_transport TINYINT(1) NOT NULL DEFAULT 0',
      );
    } else if (truckCols.contains('czy_wnt') &&
        truckCols.contains('vat_transport')) {
      await conn.query(
        'UPDATE trucks SET vat_transport = 1 WHERE czy_wnt = 1 AND vat_transport = 0',
      );
      await conn.query('ALTER TABLE trucks DROP COLUMN czy_wnt');
    } else if (!truckCols.contains('vat_transport')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN vat_transport TINYINT(1) NOT NULL DEFAULT 0',
      );
    }
    if (!truckCols.contains('nr_pz')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN nr_pz VARCHAR(255) NULL',
      );
    } else {
      final nrPzType = truckColTypes['nr_pz'] ?? '';
      final match = RegExp(r'^varchar\((\d+)\)$').firstMatch(nrPzType);
      final currentLen = match != null ? int.tryParse(match.group(1)!) : null;
      if (currentLen != null && currentLen < 255) {
        await conn.query(
          'ALTER TABLE trucks MODIFY COLUMN nr_pz VARCHAR(255) NULL',
        );
      }
    }
    if (!truckCols.contains('korekta')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN korekta DECIMAL(10,2) NULL',
      );
    }
    if (!truckCols.contains('korekta_notatka')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN korekta_notatka VARCHAR(255) NULL',
      );
    }
    if (!truckCols.contains('anulowane')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN anulowane TINYINT(1) NOT NULL DEFAULT 0',
      );
    }
    if (!truckCols.contains('dojechalo')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN dojechalo TINYINT(1) NOT NULL DEFAULT 0',
      );
      await conn.query(
        'UPDATE trucks SET dojechalo = 1 WHERE sad = 1 AND zc_299_291 = 1 AND anulowane = 0',
      );
    }

    final goodColsResult = await conn.query('SHOW COLUMNS FROM goods');
    final goodCols = goodColsResult
        .map((r) => r.toColumnMap()['Field']?.toString().toLowerCase() ?? '')
        .toSet();

    if (!goodCols.contains('ilosc_kg')) {
      await conn.query(
        'ALTER TABLE goods ADD COLUMN ilosc_kg DECIMAL(10,2) NULL',
      );
    }
    if (!goodCols.contains('cena_opakowanie')) {
      await conn.query(
        'ALTER TABLE goods ADD COLUMN cena_opakowanie DECIMAL(10,2) NULL',
      );
    }
    if (!goodCols.contains('cena_sprzedazy')) {
      await conn.query(
        'ALTER TABLE goods ADD COLUMN cena_sprzedazy DECIMAL(10,2) NULL',
      );
    }
    if (!goodCols.contains('cena_sprzedazy_jednostka')) {
      await conn.query(
        "ALTER TABLE goods ADD COLUMN cena_sprzedazy_jednostka VARCHAR(8) NULL DEFAULT 'kg'",
      );
    }

    _pricingSchemaEnsured = true;
  }

  /// Normalizes empty strings to SQL NULL for numeric/date columns so strict MySQL
  /// modes don't reject cleared input fields.
  Object? _normalizeParam(String columnName, dynamic value) {
    if (value == null) return null;
    if (AppFormatters.boolColumns.contains(columnName)) {
      return parseBool(value) ? 1 : 0;
    }
    if (value is DateTime) {
      return AppFormatters.toSqlDate(value);
    }
    final str = value.toString().trim();
    if (str.isEmpty &&
        (_numericColumns.contains(columnName) ||
            AppFormatters.dateColumns.contains(columnName))) {
      return null;
    }
    if (_numericColumns.contains(columnName)) {
      return str.replaceAll(',', '.');
    }
    return str;
  }

  /// Fetches all trucks and their goods in a single LEFT JOIN query.
  Future<List<Truck>> fetchAllTrucks() async {
    return _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      final results = await conn.query('''
        SELECT t.*,
               g.id AS good_id,
               g.towar,
               g.cena,
               g.ilosc_palet,
               g.ilosc_kg_w_op,
               g.ilosc_opakowan,
               g.ilosc_kg,
               g.cena_opakowanie,
               g.cena_pl,
               g.cena_sprzedazy,
               g.cena_sprzedazy_jednostka
        FROM trucks t
        LEFT JOIN goods g ON t.id = g.truck_id
        ORDER BY t.id, g.id
      ''');

      final Map<String, Map<String, dynamic>> truckRows = {};
      final Map<String, List<GoodItem>> goodsByTruck = {};

      for (final row in results) {
        final fields = row.toColumnMap();
        final id = fields['id']?.toString() ?? '';
        if (id.isEmpty) continue;

        truckRows.putIfAbsent(id, () => fields);
        final list = goodsByTruck.putIfAbsent(id, () => []);

        if (fields['good_id'] != null) {
          list.add(GoodItem.fromRow(fields, id));
        }
      }

      final trucks = [
        for (final entry in truckRows.entries)
          Truck.fromRow(entry.value, goodsByTruck[entry.key] ?? const []),
      ];
      sortTrucksByIdDesc(trucks);

      return trucks;
    });
  }

  Future<void> insertTruck({
    required String id,
    required DateTime? dataZaladunku,
    DateTime? dataRozladunku,
    required String dostawca,
    required String firmaTransportowa,
    String nrRejAuta = '',
    required String uwagi,
    required List<GoodItem> goods,
  }) async {
    await _withConnection((conn) async {
      await conn.transaction((tx) async {
        await tx.query(
          'INSERT INTO trucks (id, data_zaladunku, data_rozladunku, dostawca, firma_transportowa, nr_rej_auta, uwagi) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            id.trim(),
            AppFormatters.toSqlDate(dataZaladunku),
            AppFormatters.toSqlDate(dataRozladunku),
            dostawca.trim(),
            firmaTransportowa.trim(),
            nrRejAuta.trim(),
            uwagi.trim(),
          ],
        );

        for (final good in goods) {
          await tx.query(
            'INSERT INTO goods (truck_id, towar, cena, ilosc_palet) VALUES (?, ?, ?, ?)',
            [
              id.trim(),
              good.towar.trim(),
              _normalizeParam('cena', good.cena),
              _normalizeParam('ilosc_palet', good.iloscPalet),
            ],
          );
        }
      });
    });
  }

  Future<void> updateTruckField(String truckId, String columnName, dynamic value) async {
    if (!_allowedTruckColumns.contains(columnName)) {
      throw ArgumentError('Niedozwolona kolumna tabeli trucks: $columnName');
    }

    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.query(
        'UPDATE trucks SET $columnName = ? WHERE id = ?',
        [_normalizeParam(columnName, value), truckId],
      );
    });
  }

  Future<void> updateGoodField(int goodId, String columnName, dynamic value) async {
    if (!_allowedGoodColumns.contains(columnName)) {
      throw ArgumentError('Niedozwolona kolumna tabeli goods: $columnName');
    }

    await _withConnection((conn) async {
      await conn.query(
        'UPDATE goods SET $columnName = ? WHERE id = ?',
        [_normalizeParam(columnName, value), goodId],
      );
    });
  }

  /// Persists the average gross selling price and unit (`kg` or `op`) on a good.
  Future<void> updateGoodSellingPrice({
    required int goodId,
    required String cenaSprzedazy,
    required String jednostka,
  }) async {
    final normalizedUnit = jednostka == 'op' ? 'op' : 'kg';
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.query(
        'UPDATE goods SET cena_sprzedazy = ?, cena_sprzedazy_jednostka = ? WHERE id = ?',
        [
          _normalizeParam('cena_sprzedazy', cenaSprzedazy),
          normalizedUnit,
          goodId,
        ],
      );
    });
  }

  /// Persists a whole-truck profit correction (`korekta` in PLN) and optional note.
  Future<void> updateTruckCorrection({
    required String truckId,
    required String korekta,
    required String notatka,
  }) async {
    final trimmedNote = notatka.trim();
    final limitedNote =
        trimmedNote.length > 255 ? trimmedNote.substring(0, 255) : trimmedNote;
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.query(
        'UPDATE trucks SET korekta = ?, korekta_notatka = ? WHERE id = ?',
        [
          _normalizeParam('korekta', korekta),
          limitedNote.isEmpty ? null : limitedNote,
          truckId,
        ],
      );
    });
  }

  /// Atomically saves a PZ-derived average gross selling price on [goodId] and
  /// optionally links [nrPz] to [truckId] in `trucks.nr_pz`.
  Future<void> savePzSellingPrice({
    required String truckId,
    required int goodId,
    required String cenaSprzedazy,
    required String jednostka,
    String? nrPz,
  }) async {
    final normalizedUnit = jednostka == 'op' ? 'op' : 'kg';
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.transaction((tx) async {
        await tx.query(
          'UPDATE goods SET cena_sprzedazy = ?, cena_sprzedazy_jednostka = ? '
          'WHERE id = ? AND truck_id = ?',
          [
            _normalizeParam('cena_sprzedazy', cenaSprzedazy),
            normalizedUnit,
            goodId,
            truckId,
          ],
        );
        if (nrPz != null) {
          final trimmedPz = nrPz.trim();
          await tx.query(
            'UPDATE trucks SET nr_pz = ? WHERE id = ?',
            [trimmedPz.isEmpty ? null : trimmedPz, truckId],
          );
        }
      });
    });
  }

  Future<void> updateTruckDetails({
    required String truckId,
    required String dostawca,
    required String firmaTransportowa,
    String nrRejAuta = '',
    required String uwagi,
    required String fvZaTransport,
    required DateTime? dataZaladunku,
    required DateTime? dataRozladunku,
    required bool dok,
    required bool sad,
    required bool zc299291,
    required bool dojechalo,
    bool anulowane = false,
  }) async {
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.query(
        'UPDATE trucks SET '
        'data_zaladunku = ?, dostawca = ?, firma_transportowa = ?, nr_rej_auta = ?, uwagi = ?, '
        'data_rozladunku = ?, fv_za_transport = ?, dok = ?, sad = ?, zc_299_291 = ?, dojechalo = ?, anulowane = ? '
        'WHERE id = ?',
        [
          AppFormatters.toSqlDate(dataZaladunku),
          dostawca.trim(),
          firmaTransportowa.trim(),
          nrRejAuta.trim(),
          uwagi.trim(),
          AppFormatters.toSqlDate(dataRozladunku),
          fvZaTransport.trim(),
          dok ? 1 : 0,
          sad ? 1 : 0,
          zc299291 ? 1 : 0,
          dojechalo ? 1 : 0,
          anulowane ? 1 : 0,
          truckId,
        ],
      );
    });
  }

  Future<void> deleteTruck(String truckId) async {
    await _withConnection((conn) async {
      await conn.transaction((tx) async {
        await tx.query('DELETE FROM goods WHERE truck_id = ?', [truckId]);
        await tx.query('DELETE FROM trucks WHERE id = ?', [truckId]);
      });
    });
  }

  /// Persists additions, edits, and deletions for a truck's goods in one transaction.
  Future<void> syncTruckGoods({
    required String truckId,
    required List<GoodItem> originalGoods,
    required List<GoodItem> updatedGoods,
  }) async {
    final keptIds = updatedGoods.map((g) => g.id).whereType<int>().toSet();
    final deletedIds = originalGoods
        .map((g) => g.id)
        .whereType<int>()
        .where((id) => !keptIds.contains(id))
        .toList();

    await _withConnection((conn) async {
      await conn.transaction((tx) async {
        for (final id in deletedIds) {
          await tx.query('DELETE FROM goods WHERE id = ? AND truck_id = ?', [id, truckId]);
        }

        for (final good in updatedGoods) {
          if (good.id == null) {
            await tx.query(
              'INSERT INTO goods (truck_id, towar, cena, ilosc_palet) VALUES (?, ?, ?, ?)',
              [
                truckId,
                good.towar.trim(),
                _normalizeParam('cena', good.cena),
                _normalizeParam('ilosc_palet', good.iloscPalet),
              ],
            );
          } else {
            await tx.query(
              'UPDATE goods SET towar = ?, cena = ?, ilosc_palet = ? WHERE id = ? AND truck_id = ?',
              [
                good.towar.trim(),
                _normalizeParam('cena', good.cena),
                _normalizeParam('ilosc_palet', good.iloscPalet),
                good.id,
                truckId,
              ],
            );
          }
        }
      });
    });
  }

  /// Saves shared truck costs (freight, gross customs agency, EUR rate, transport VAT flag)
  /// and every good's inputs + calculated PLN prices in one atomic transaction.
  Future<void> saveTruckPriceCalculation({
    required String truckId,
    required String stawkaZaFrachtEuro,
    required String kosztAgencji,
    required String kursEur,
    required bool vatTransport,
    required List<GoodPriceUpdate> goods,
  }) async {
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.transaction((tx) async {
        await tx.query(
          'UPDATE trucks SET '
          'stawka_za_fracht_euro = ?, koszt_agencji = ?, kurs_eur = ?, vat_transport = ? '
          'WHERE id = ?',
          [
            _normalizeParam('stawka_za_fracht_euro', stawkaZaFrachtEuro),
            _normalizeParam('koszt_agencji', kosztAgencji),
            _normalizeParam('kurs_eur', kursEur),
            vatTransport ? 1 : 0,
            truckId,
          ],
        );

        for (final g in goods) {
          await tx.query(
            'UPDATE goods SET '
            'ilosc_palet = ?, ilosc_opakowan = ?, ilosc_kg = ?, cena = ?, '
            'cena_pl = ?, cena_opakowanie = ? '
            'WHERE id = ? AND truck_id = ?',
            [
              _normalizeParam('ilosc_palet', g.iloscPalet),
              _normalizeParam('ilosc_opakowan', g.iloscOpakowan),
              _normalizeParam('ilosc_kg', g.iloscKg),
              _normalizeParam('cena', g.cena),
              _normalizeParam('cena_pl', g.cenaPl),
              _normalizeParam('cena_opakowanie', g.cenaOpakowanie),
              g.goodId,
              truckId,
            ],
          );
        }
      });
    });
  }

  /// Applies a full sync import (inserts, updates, optional deletions) atomically.
  /// If any statement fails, the entire transaction rolls back cleanly.
  Future<void> applyTruckSyncImport({
    required List<Truck> trucksToInsert,
    required List<Truck> trucksToUpdate,
    List<String> truckIdsToDelete = const [],
  }) async {
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.transaction((tx) async {
        for (final truckId in truckIdsToDelete) {
          await tx.query('DELETE FROM goods WHERE truck_id = ?', [truckId]);
          await tx.query('DELETE FROM trucks WHERE id = ?', [truckId]);
        }

        for (final truck in trucksToInsert) {
          await _insertTruckFull(tx, truck);
        }

        for (final truck in trucksToUpdate) {
          await tx.query(
            'UPDATE trucks SET '
            'data_zaladunku = ?, dostawca = ?, firma_transportowa = ?, '
            'stawka_za_fracht_euro = ?, koszt_agencji = ?, nr_rej_auta = ?, '
            'fv_za_transport = ?, data_rozladunku = ?, agencja_celna = ?, dok = ?, '
            'fv_od_agencji = ?, sad = ?, zc_299_291 = ?, dojechalo = ?, uwagi = ?, czy_kg = ?, '
            'vat_transport = ?, anulowane = ?, kurs_eur = ?, ilosc_kg_auto = ?, nr_pz = ?, '
            'korekta = ?, korekta_notatka = ? '
            'WHERE id = ?',
            [
              AppFormatters.toSqlDate(truck.dataZaladunku),
              truck.dostawca.trim(),
              truck.firmaTransportowa.trim(),
              _normalizeParam('stawka_za_fracht_euro', truck.stawkaZaFrachtEuro),
              _normalizeParam('koszt_agencji', truck.kosztAgencji),
              truck.nrRejAuta.trim(),
              truck.fvZaTransport.trim(),
              AppFormatters.toSqlDate(truck.dataRozladunku),
              truck.agencjaCelna.trim(),
              truck.dok ? 1 : 0,
              truck.fvOdAgencji.trim(),
              truck.sad ? 1 : 0,
              truck.zc299291 ? 1 : 0,
              truck.dojechalo ? 1 : 0,
              truck.uwagi.trim(),
              truck.czyKg ? 1 : 0,
              truck.vatTransport ? 1 : 0,
              truck.anulowane ? 1 : 0,
              _normalizeParam('kurs_eur', truck.kursEur),
              _normalizeParam('ilosc_kg_auto', truck.iloscKgAuto),
              truck.nrPz.trim().isEmpty ? null : truck.nrPz.trim(),
              _normalizeParam('korekta', truck.korekta),
              truck.korektaNotatka.trim().isEmpty
                  ? null
                  : truck.korektaNotatka.trim(),
              truck.id.trim(),
            ],
          );

          final existingGoodRows = await tx.query(
            'SELECT id FROM goods WHERE truck_id = ?',
            [truck.id.trim()],
          );
          final existingIds = existingGoodRows
              .map((r) => parseNullableInt(r.toColumnMap()['id']))
              .whereType<int>()
              .toSet();
          final keptIds = truck.goods.map((g) => g.id).whereType<int>().toSet();

          for (final removedId in existingIds.difference(keptIds)) {
            await tx.query(
              'DELETE FROM goods WHERE id = ? AND truck_id = ?',
              [removedId, truck.id.trim()],
            );
          }

          for (final good in truck.goods) {
            final sellingUnit =
                good.cenaSprzedazyJednostka == 'op' ? 'op' : 'kg';
            if (good.id != null && existingIds.contains(good.id)) {
              await tx.query(
                'UPDATE goods SET '
                'towar = ?, cena = ?, ilosc_palet = ?, '
                'ilosc_opakowan = ?, ilosc_kg_w_op = ?, ilosc_kg = ?, '
                'cena_opakowanie = ?, cena_pl = ?, '
                'cena_sprzedazy = ?, cena_sprzedazy_jednostka = ? '
                'WHERE id = ? AND truck_id = ?',
                [
                  good.towar.trim(),
                  _normalizeParam('cena', good.cena),
                  _normalizeParam('ilosc_palet', good.iloscPalet),
                  _normalizeParam('ilosc_opakowan', good.iloscOpakowan),
                  _normalizeParam('ilosc_kg_w_op', good.iloscKgWOp),
                  _normalizeParam('ilosc_kg', good.iloscKg),
                  _normalizeParam('cena_opakowanie', good.cenaOpakowanie),
                  _normalizeParam('cena_pl', good.cenaPl),
                  _normalizeParam('cena_sprzedazy', good.cenaSprzedazy),
                  sellingUnit,
                  good.id,
                  truck.id.trim(),
                ],
              );
            } else {
              await tx.query(
                'INSERT INTO goods '
                '(truck_id, towar, cena, ilosc_palet, ilosc_opakowan, ilosc_kg_w_op, ilosc_kg, cena_opakowanie, cena_pl, cena_sprzedazy, cena_sprzedazy_jednostka) '
                'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
                [
                  truck.id.trim(),
                  good.towar.trim(),
                  _normalizeParam('cena', good.cena),
                  _normalizeParam('ilosc_palet', good.iloscPalet),
                  _normalizeParam('ilosc_opakowan', good.iloscOpakowan),
                  _normalizeParam('ilosc_kg_w_op', good.iloscKgWOp),
                  _normalizeParam('ilosc_kg', good.iloscKg),
                  _normalizeParam('cena_opakowanie', good.cenaOpakowanie),
                  _normalizeParam('cena_pl', good.cenaPl),
                  _normalizeParam('cena_sprzedazy', good.cenaSprzedazy),
                  sellingUnit,
                ],
              );
            }
          }
        }
      });
    });
  }

  /// Replaces database contents with a previously saved local backup snapshot
  /// inside a single transaction.
  Future<void> restoreSnapshot(List<Truck> snapshotTrucks) async {
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.transaction((tx) async {
        await tx.query('DELETE FROM goods');
        await tx.query('DELETE FROM trucks');
        for (final truck in snapshotTrucks) {
          await _insertTruckFull(tx, truck);
        }
      });
    });
  }

  Future<void> _insertTruckFull(TransactionContext tx, Truck truck) async {
    await tx.query(
      'INSERT INTO trucks ('
      'id, data_zaladunku, dostawca, firma_transportowa, stawka_za_fracht_euro, '
      'koszt_agencji, nr_rej_auta, fv_za_transport, data_rozladunku, agencja_celna, '
      'dok, fv_od_agencji, sad, zc_299_291, dojechalo, uwagi, czy_kg, vat_transport, anulowane, kurs_eur, '
      'ilosc_kg_auto, nr_pz, korekta, korekta_notatka'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        truck.id.trim(),
        AppFormatters.toSqlDate(truck.dataZaladunku),
        truck.dostawca.trim(),
        truck.firmaTransportowa.trim(),
        _normalizeParam('stawka_za_fracht_euro', truck.stawkaZaFrachtEuro),
        _normalizeParam('koszt_agencji', truck.kosztAgencji),
        truck.nrRejAuta.trim(),
        truck.fvZaTransport.trim(),
        AppFormatters.toSqlDate(truck.dataRozladunku),
        truck.agencjaCelna.trim(),
        truck.dok ? 1 : 0,
        truck.fvOdAgencji.trim(),
        truck.sad ? 1 : 0,
        truck.zc299291 ? 1 : 0,
        truck.dojechalo ? 1 : 0,
        truck.uwagi.trim(),
        truck.czyKg ? 1 : 0,
        truck.vatTransport ? 1 : 0,
        truck.anulowane ? 1 : 0,
        _normalizeParam('kurs_eur', truck.kursEur),
        _normalizeParam('ilosc_kg_auto', truck.iloscKgAuto),
        truck.nrPz.trim().isEmpty ? null : truck.nrPz.trim(),
        _normalizeParam('korekta', truck.korekta),
        truck.korektaNotatka.trim().isEmpty
            ? null
            : truck.korektaNotatka.trim(),
      ],
    );

    for (final good in truck.goods) {
      final sellingUnit = good.cenaSprzedazyJednostka == 'op' ? 'op' : 'kg';
      await tx.query(
        'INSERT INTO goods '
        '(truck_id, towar, cena, ilosc_palet, ilosc_opakowan, ilosc_kg_w_op, ilosc_kg, cena_opakowanie, cena_pl, cena_sprzedazy, cena_sprzedazy_jednostka) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          truck.id.trim(),
          good.towar.trim(),
          _normalizeParam('cena', good.cena),
          _normalizeParam('ilosc_palet', good.iloscPalet),
          _normalizeParam('ilosc_opakowan', good.iloscOpakowan),
          _normalizeParam('ilosc_kg_w_op', good.iloscKgWOp),
          _normalizeParam('ilosc_kg', good.iloscKg),
          _normalizeParam('cena_opakowanie', good.cenaOpakowanie),
          _normalizeParam('cena_pl', good.cenaPl),
          _normalizeParam('cena_sprzedazy', good.cenaSprzedazy),
          sellingUnit,
        ],
      );
    }
  }

  /// Batch-updates existing `trucks.data_rozladunku` ("Planowane rozładowanie")
  /// inside a single transaction without altering database schema or tables.
  Future<void> updateTrucksPlannedUnloadingDates(
    Map<String, DateTime> datesByTruckId,
  ) async {
    if (datesByTruckId.isEmpty) return;
    await _withConnection((conn) async {
      await conn.transaction((tx) async {
        for (final entry in datesByTruckId.entries) {
          final id = entry.key.trim();
          if (id.isEmpty) continue;
          final sqlDate = AppFormatters.toSqlDate(entry.value);
          if (sqlDate == null) continue;
          await tx.query(
            'UPDATE trucks SET data_rozladunku = ? WHERE id = ?',
            [sqlDate, id],
          );
        }
      });
    });
  }
}
