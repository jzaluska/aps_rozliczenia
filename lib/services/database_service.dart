import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:mysql1/mysql1.dart';

import '../models/truck.dart';
import '../utils/formatters.dart';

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
    'uwagi',
    'czy_kg',
    'czy_wnt',
    'ilosc_kg_auto',
    'kurs_eur',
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
  };

  static const Set<String> _numericColumns = {
    'stawka_za_fracht_euro',
    'koszt_agencji',
    'ilosc_kg_auto',
    'kurs_eur',
    'cena',
    'ilosc_palet',
    'ilosc_kg_w_op',
    'ilosc_opakowan',
    'ilosc_kg',
    'cena_opakowanie',
    'cena_pl',
  };

  ConnectionSettings _buildSettings() {
    if (kIsWeb) {
      throw UnsupportedError(
        'Wersja przeglądarkowa (Web) nie obsługuje bezpośredniego połączenia TCP z MySQL. '
        'Uruchom aplikację jako Windows Desktop.',
      );
    }

    if (!dotenv.isInitialized) {
      throw StateError(
        'Plik .env nie został załadowany (sprawdź czy .env istnieje w katalogu projektu).',
      );
    }

    final host = dotenv.env['DB_HOST'];
    final port = int.tryParse(dotenv.env['DB_PORT'] ?? '');
    final user = dotenv.env['DB_USER'];
    final password = dotenv.env['DB_PASSWORD'];
    final db = dotenv.env['DB_NAME'];

    if (host == null || port == null || user == null || password == null || db == null) {
      throw StateError('Brak pełnej konfiguracji bazy danych w pliku .env.');
    }

    return ConnectionSettings(
      host: host,
      port: port,
      user: user,
      password: password,
      db: db,
      characterSet: CharacterSet.UTF8MB4,
      timeout: const Duration(seconds: 10),
    );
  }

  /// Opens a connection for [action] and always closes it afterward, even on error.
  Future<T> _withConnection<T>(Future<T> Function(MySqlConnection conn) action) async {
    final conn = await MySqlConnection.connect(_buildSettings());
    try {
      return await action(conn);
    } finally {
      await conn.close();
    }
  }

  /// Idempotently adds newer pricing columns (`trucks.koszt_agencji`, `trucks.czy_wnt`,
  /// `goods.ilosc_kg`, `goods.cena_opakowanie`) once per app session if missing.
  Future<void> _ensurePricingSchema(MySqlConnection conn) async {
    if (_pricingSchemaEnsured) return;

    final truckColsResult = await conn.query('SHOW COLUMNS FROM trucks');
    final truckCols = truckColsResult
        .map((r) => r.toColumnMap()['Field']?.toString().toLowerCase() ?? '')
        .toSet();

    if (!truckCols.contains('koszt_agencji')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN koszt_agencji DECIMAL(10,2) NULL',
      );
    }
    if (!truckCols.contains('czy_wnt')) {
      await conn.query(
        'ALTER TABLE trucks ADD COLUMN czy_wnt TINYINT(1) NOT NULL DEFAULT 0',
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
               g.cena_pl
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

        truckRows.putIfAbsent(id, () => Map<String, dynamic>.from(fields));
        final list = goodsByTruck.putIfAbsent(id, () => []);

        if (fields['good_id'] != null) {
          list.add(GoodItem.fromRow(fields, id));
        }
      }

      final trucks = truckRows.entries
          .map((e) => Truck.fromRow(e.value, goodsByTruck[e.key] ?? const []))
          .toList()
        ..sort((a, b) => compareTruckIdsDesc(a.id, b.id));

      return trucks;
    });
  }

  Future<void> insertTruck({
    required String id,
    required DateTime? dataZaladunku,
    required String dostawca,
    required String firmaTransportowa,
    String nrRejAuta = '',
    required String uwagi,
    required List<GoodItem> goods,
  }) async {
    await _withConnection((conn) async {
      await conn.transaction((tx) async {
        await tx.query(
          'INSERT INTO trucks (id, data_zaladunku, dostawca, firma_transportowa, nr_rej_auta, uwagi) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [
            id.trim(),
            AppFormatters.toSqlDate(dataZaladunku),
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
  }) async {
    await _withConnection((conn) async {
      await conn.query(
        'UPDATE trucks SET '
        'data_zaladunku = ?, dostawca = ?, firma_transportowa = ?, nr_rej_auta = ?, uwagi = ?, '
        'data_rozladunku = ?, fv_za_transport = ?, dok = ?, sad = ?, zc_299_291 = ? '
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

  /// Saves shared truck costs (freight, gross customs agency, EUR rate, WNT flag)
  /// and every good's inputs + calculated PLN prices in one atomic transaction.
  Future<void> saveTruckPriceCalculation({
    required String truckId,
    required String stawkaZaFrachtEuro,
    required String kosztAgencji,
    required String kursEur,
    required bool czyWnt,
    required List<GoodPriceUpdate> goods,
  }) async {
    await _withConnection((conn) async {
      await _ensurePricingSchema(conn);
      await conn.transaction((tx) async {
        await tx.query(
          'UPDATE trucks SET '
          'stawka_za_fracht_euro = ?, koszt_agencji = ?, kurs_eur = ?, czy_wnt = ?, czy_kg = 0 '
          'WHERE id = ?',
          [
            _normalizeParam('stawka_za_fracht_euro', stawkaZaFrachtEuro),
            _normalizeParam('koszt_agencji', kosztAgencji),
            _normalizeParam('kurs_eur', kursEur),
            czyWnt ? 1 : 0,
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
            'fv_od_agencji = ?, sad = ?, zc_299_291 = ?, uwagi = ?, czy_kg = ?, '
            'czy_wnt = ?, kurs_eur = ?, ilosc_kg_auto = ? '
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
              truck.uwagi.trim(),
              truck.czyKg ? 1 : 0,
              truck.czyWnt ? 1 : 0,
              _normalizeParam('kurs_eur', truck.kursEur),
              _normalizeParam('ilosc_kg_auto', truck.iloscKgAuto),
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
            if (good.id != null && existingIds.contains(good.id)) {
              await tx.query(
                'UPDATE goods SET '
                'towar = ?, cena = ?, ilosc_palet = ?, '
                'ilosc_opakowan = ?, ilosc_kg_w_op = ?, ilosc_kg = ?, '
                'cena_opakowanie = ?, cena_pl = ? '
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
                  good.id,
                  truck.id.trim(),
                ],
              );
            } else {
              await tx.query(
                'INSERT INTO goods '
                '(truck_id, towar, cena, ilosc_palet, ilosc_opakowan, ilosc_kg_w_op, ilosc_kg, cena_opakowanie, cena_pl) '
                'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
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
      'dok, fv_od_agencji, sad, zc_299_291, uwagi, czy_kg, czy_wnt, kurs_eur, ilosc_kg_auto'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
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
        truck.uwagi.trim(),
        truck.czyKg ? 1 : 0,
        truck.czyWnt ? 1 : 0,
        _normalizeParam('kurs_eur', truck.kursEur),
        _normalizeParam('ilosc_kg_auto', truck.iloscKgAuto),
      ],
    );

    for (final good in truck.goods) {
      await tx.query(
        'INSERT INTO goods '
        '(truck_id, towar, cena, ilosc_palet, ilosc_opakowan, ilosc_kg_w_op, ilosc_kg, cena_opakowanie, cena_pl) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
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
        ],
      );
    }
  }
}
