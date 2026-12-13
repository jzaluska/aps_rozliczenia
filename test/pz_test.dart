import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/pz_page.dart';
import 'package:aps_rozliczenia/services/symfonia_pz_service.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/state/pz_list_repository.dart';
import 'package:aps_rozliczenia/utils/pz_calculator.dart';

class _FakeSymfoniaClient implements SymfoniaPzClient {
  _FakeSymfoniaClient({
    required this.pzItems,
    required this.detailsByPz,
    required this.salesByKey,
    this.autocompleteGate,
  });

  final List<SymfoniaPzItem> pzItems;
  final Map<String, SymfoniaPzDetails> detailsByPz;
  final Map<String, SymfoniaPzFetchResult> salesByKey;
  Completer<void>? autocompleteGate;

  int autocompleteFetchCount = 0;

  SymfoniaOdbcConfig _config = const SymfoniaOdbcConfig();

  @override
  Future<SymfoniaOdbcConfig> loadConfig() async => _config;

  @override
  Future<void> saveConfig(SymfoniaOdbcConfig config) async {
    _config = config;
  }

  @override
  Future<SymfoniaAutocompleteData> fetchAutocompleteLists({
    SymfoniaOdbcConfig? config,
  }) async {
    autocompleteFetchCount++;
    final gate = autocompleteGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    return SymfoniaAutocompleteData(pzItems: pzItems);
  }

  @override
  Future<SymfoniaPzDetails> fetchPzDetails(
    String pz, {
    SymfoniaOdbcConfig? config,
  }) async {
    return detailsByPz[pz] ?? SymfoniaPzDetails(pz: pz, dostawca: '', goods: const []);
  }

  @override
  Future<SymfoniaMultiPzDetails> fetchMultiPzDetails(
    List<String> pzCodes, {
    SymfoniaOdbcConfig? config,
  }) async {
    final headers = <SymfoniaPzItem>[];
    final goodsSet = <String>{};
    for (final code in pzCodes) {
      final detail = detailsByPz[code];
      headers.add(
        SymfoniaPzItem(
          kod: code,
          dostawca: detail?.dostawca ?? '',
          opis: detail?.opis ?? '',
        ),
      );
      if (detail != null) {
        goodsSet.addAll(detail.goods);
      }
    }
    final sortedGoods = goodsSet.toList()..sort();
    return SymfoniaMultiPzDetails(
      pzCodes: pzCodes,
      headers: headers,
      goods: sortedGoods,
    );
  }

  @override
  Future<SymfoniaPzItem?> findPzBySequenceNumber(
    int sequenceNumber, {
    String? preferredYearSuffix,
    SymfoniaOdbcConfig? config,
  }) async {
    for (final item in pzItems) {
      if (parsePzLeadingNumber(item.kod) == sequenceNumber) {
        return item;
      }
    }
    return null;
  }

  @override
  Future<SymfoniaPzFetchResult> fetchPzSalesData({
    required String pz,
    required String towar,
    SymfoniaOdbcConfig? config,
  }) {
    return fetchMultiPzSalesData(
      pzCodes: [pz],
      towar: towar,
      config: config,
    );
  }

  @override
  Future<SymfoniaPzFetchResult> fetchMultiPzSalesData({
    required List<String> pzCodes,
    required String towar,
    SymfoniaOdbcConfig? config,
  }) async {
    final combinedLabel = formatCombinedPzCodes(pzCodes);
    final direct = salesByKey['$combinedLabel|$towar'];
    if (direct != null) return direct;

    // Fallback: combine per-PZ entries for the requested product.
    final mergedRows = <PzSaleRow>[];
    var totalQty = 0.0;
    var foundAny = false;
    for (final pz in pzCodes) {
      final entry = salesByKey['$pz|$towar'];
      if (entry == null) continue;
      foundAny = true;
      totalQty += entry.totalPzQuantity;
      for (final row in entry.rows) {
        mergedRows.add(
          PzSaleRow(
            index: mergedRows.length,
            wz: row.wz,
            towar: row.towar,
            data: row.data,
            iloscFv: row.iloscFv,
            iloscPz: row.iloscPz,
            cena: row.cena,
          ),
        );
      }
    }
    if (!foundAny) {
      throw StateError('Brak danych dla $combinedLabel / $towar');
    }
    return SymfoniaPzFetchResult(
      pz: combinedLabel,
      towar: towar,
      rows: mergedRows,
      totalPzQuantity: totalQty,
    );
  }
}

void main() {
  group('SymfoniaPzService read-only SQL guard', () {
    test('allows SELECT and CTE WITH...SELECT queries', () {
      expect(
        () => SymfoniaPzService.assertReadOnlySql('''
          SELECT TOP 130
            CAST(m.kod AS NVARCHAR(100)) AS kod,
            COALESCE(
              NULLIF(LTRIM(RTRIM(CAST(c.Name AS NVARCHAR(200)))), ''),
              CAST(c.Shortcut AS NVARCHAR(100)),
              ''
            ) AS dostawca,
            COALESCE(LTRIM(RTRIM(CAST(m.opis AS NVARCHAR(255)))), '') AS opis
          FROM HM.MG m
          LEFT JOIN SSCommon.STContractors c ON c.Id = m.khid
          WHERE m.seria = 'PZ'
          ORDER BY m.data DESC, m.serianr DESC, m.id DESC
        '''),
        returnsNormally,
      );
      expect(
        () => SymfoniaPzService.assertReadOnlySql('''
          WITH pw AS (
            SELECT idtw, iddkmg, SUM(ilosc) AS ilosc
            FROM HM.PW
            WHERE iddw IN (10, 20, 30)
            GROUP BY idtw, iddkmg
          )
          SELECT CAST(m.kod AS NVARCHAR(100)) AS wz
          FROM HM.MG m
          LEFT JOIN pw ON m.id = pw.iddkmg
        '''),
        returnsNormally,
      );
      expect(
        () => SymfoniaPzService.assertReadOnlySql('''
          SELECT CAST(ilosc AS NVARCHAR(100)) AS ilosc
          FROM HM.MZ
          WHERE idtw = (SELECT id FROM Symfonia4.HM.TW WHERE kod = 'Cytryna')
          AND superkoryg IN (SELECT id FROM HM.MG WHERE kod IN ('292/12/26/PZ', '293/12/26/PZ'))
        '''),
        returnsNormally,
      );
      // Keyword inside single-quoted string literal must not falsely trigger.
      expect(
        () => SymfoniaPzService.assertReadOnlySql(
          "SELECT id FROM HM.TW WHERE kod = 'UPDATE DROP DELETE'",
        ),
        returnsNormally,
      );
    });

    test('blocks every write, DDL, exec, and stacked SQL statement', () {
      const forbidden = [
        "UPDATE HM.MG SET kod = 'X' WHERE id = 1",
        "DELETE FROM HM.MG WHERE id = 1",
        "INSERT INTO HM.MG (kod) VALUES ('X')",
        'DROP TABLE HM.MG',
        'ALTER TABLE HM.MG ADD x INT',
        'TRUNCATE TABLE HM.MG',
        'EXEC sp_help',
        'SELECT * INTO HM.BACKUP FROM HM.MG',
        'SELECT 1; DELETE FROM HM.MG',
        '',
      ];

      for (final sql in forbidden) {
        expect(
          () => SymfoniaPzService.assertReadOnlySql(sql),
          throwsA(isA<StateError>()),
          reason: 'Expected read-only guard to reject: $sql',
        );
      }
    });
  });

  group('calculatePzSettlement', () {
    test('matches Excel formulas for FV<PZ, FV>PZ, duplicate WZ, RW, SUMA, ŚREDNIA', () {
      final rows = [
        // Normal row: FV == PZ -> 100 * 10 = 1000
        const PzSaleRow(
          index: 0,
          wz: 'WZ/10/2026',
          towar: 'POMIDOR',
          data: '2026-11-10',
          iloscFv: 100,
          iloscPz: 100,
          cena: 10,
        ),
        // FV < PZ -> gray on PZ & Wartość; Wartość = FV * Cena = 40 * 12 = 480
        const PzSaleRow(
          index: 1,
          wz: 'WZ/09/2026',
          towar: 'POMIDOR',
          data: '2026-11-10',
          iloscFv: 40,
          iloscPz: 50,
          cena: 12,
        ),
        // FV > PZ -> gray on FV; Wartość = PZ * Cena = 50 * 8 = 400
        const PzSaleRow(
          index: 2,
          wz: 'WZ/08/2026',
          towar: 'POMIDOR',
          data: '2026-11-09',
          iloscFv: 80,
          iloscPz: 50,
          cena: 8,
        ),
        // Duplicate WZ with row 2 -> red on WZ; Wartość = 50 * 8 = 400
        const PzSaleRow(
          index: 3,
          wz: 'WZ/08/2026',
          towar: 'POMIDOR',
          data: '2026-11-09',
          iloscFv: 50,
          iloscPz: 50,
          cena: 8,
        ),
      ];

      final summary = calculatePzSettlement(
        pz: 'PZ/100/2026',
        towar: 'POMIDOR',
        totalPzFromDb: 260,
        rows: rows,
      );

      // Suspicious flags
      expect(summary.rows[0].isSuspicious, isFalse);
      expect(summary.rows[1].fvLessThanPz, isTrue);
      expect(summary.rows[1].fvGreaterThanPz, isFalse);
      expect(summary.rows[2].fvGreaterThanPz, isTrue);
      expect(summary.rows[2].duplicateWzActive, isTrue);
      expect(summary.rows[3].duplicateWzActive, isTrue);
      expect(summary.activeDuplicateWzCount, 2);
      expect(summary.activeMismatchCount, 2);

      // Sum active PZ qty = 100 + 50 + 50 + 50 = 250; RW = 260 - 250 = 10
      expect(summary.sumActiveIloscPz, closeTo(250, 0.001));
      expect(summary.effectiveRw, closeTo(10, 0.001));
      expect(summary.sumQuantity, closeTo(260, 0.001));
      // Sum value = 1000 + 480 + 400 + 400 = 2280
      expect(summary.sumValue, closeTo(2280, 0.001));
      // Average = 2280 / 260
      expect(summary.averagePrice, closeTo(2280 / 260, 0.0001));

      // Now exclude the duplicate row (index 3) and verify live recalculation
      final cleaned = [
        rows[0],
        rows[1],
        rows[2],
        rows[3].copyWith(included: false),
      ];
      final cleanedSummary = calculatePzSettlement(
        pz: 'PZ/100/2026',
        towar: 'POMIDOR',
        totalPzFromDb: 260,
        rows: cleaned,
      );

      expect(cleanedSummary.activeDuplicateWzCount, 0);
      expect(cleanedSummary.rows[2].duplicateWzActive, isFalse);
      expect(cleanedSummary.sumActiveIloscPz, closeTo(200, 0.001));
      expect(cleanedSummary.effectiveRw, closeTo(60, 0.001));
      expect(cleanedSummary.sumValue, closeTo(1880, 0.001));
      expect(cleanedSummary.averagePrice, closeTo(1880 / 260, 0.0001));

      // Manual RW = 0 computes average strictly over sold qty (200)
      final zeroRwSummary = calculatePzSettlement(
        pz: 'PZ/100/2026',
        towar: 'POMIDOR',
        totalPzFromDb: 260,
        rows: cleaned,
        manualRwOverride: 0,
      );
      expect(zeroRwSummary.sumQuantity, closeTo(200, 0.001));
      expect(zeroRwSummary.averagePrice, closeTo(1880 / 200, 0.0001));
    });

    test('suggestGoodIndexForSymfoniaProduct matches products intelligently', () {
      const truck = Truck(
        id: 'A-10',
        goods: [
          GoodItem(id: 1, truckId: 'A-10', towar: 'Ogórek'),
          GoodItem(id: 2, truckId: 'A-10', towar: 'Pomidor malinowy'),
        ],
      );

      expect(suggestGoodIndexForSymfoniaProduct(truck, 'POMIDOR MALINOWY 6KG'), 1);
      expect(suggestGoodIndexForSymfoniaProduct(truck, 'Ogorek szklarniowy'), 0);
      expect(suggestGoodIndexForSymfoniaProduct(truck, 'Mandarynka'), isNull);
    });

    test('backup serialization preserves Truck.nrPz', () {
      const original = Truck(
        id: 'A-55',
        dostawca: 'Globus',
        nrPz: 'PZ/77/2026',
        goods: [
          GoodItem(
            id: 10,
            truckId: 'A-55',
            towar: 'Pomidor',
            cenaSprzedazy: '11.40',
            cenaSprzedazyJednostka: 'kg',
          ),
        ],
      );

      final json = SyncConfigStore.truckToBackupJson(original);
      final restored = SyncConfigStore.truckFromBackupJson(json);

      expect(restored.nrPz, 'PZ/77/2026');
      expect(restored.goods.single.cenaSprzedazy, '11.40');
    });
  });

  group('PZ code stepping helpers', () {
    test('parsePzLeadingNumber and parsePzYearSuffix parse standard codes', () {
      expect(parsePzLeadingNumber('292/12/26/PZ'), 292);
      expect(parsePzLeadingNumber(' 7/01/26/PZ '), 7);
      expect(parsePzLeadingNumber('PZ/55/2026'), isNull);
      expect(parsePzLeadingNumber(''), isNull);

      expect(parsePzYearSuffix('292/12/26/PZ'), '/26/pz');
      expect(parsePzYearSuffix('290/11/26/PZ'), '/26/pz');
      expect(parsePzYearSuffix('12/PZ'), isNull);
    });

    test('stepPzCode resolves month rollover via knownCodes and falls back cleanly', () {
      const known = [
        '292/12/26/PZ',
        '291/12/26/PZ',
        '290/11/26/PZ',
        '290/11/25/PZ',
      ];

      // Same month decrement
      expect(stepPzCode('292/12/26/PZ', -1, knownCodes: known), '291/12/26/PZ');
      // Month boundary decrement (12 -> 11) with year suffix preference (26/PZ over 25/PZ)
      expect(stepPzCode('291/12/26/PZ', -1, knownCodes: known), '290/11/26/PZ');
      // Month boundary increment (11 -> 12)
      expect(stepPzCode('290/11/26/PZ', 1, knownCodes: known), '291/12/26/PZ');
      // Fallback prefix replacement when target is not in knownCodes
      expect(stepPzCode('292/12/26/PZ', 1, knownCodes: known), '293/12/26/PZ');
      // Floor at 1
      expect(stepPzCode('1/01/26/PZ', -1, knownCodes: known), isNull);
    });

    test('formatCompactDecimalText omits decimal zeros and keeps non-zero decimals', () {
      expect(formatCompactDecimalText('12500.00'), '12500');
      expect(formatCompactDecimalText('12500,0'), '12500');
      expect(formatCompactDecimalText('12500'), '12500');
      expect(formatCompactDecimalText('12500.50'), '12500,5');
      expect(formatCompactDecimalText('12500.25'), '12500,25');
      expect(formatCompactDecimalText(''), '');
    });

    test('suggestTruckIndexForPzOpis matches truck IDs safely with token boundaries', () {
      const trucks = [
        Truck(id: 'A-2'),
        Truck(id: 'A-9'),
        Truck(id: 'A-19'),
        Truck(id: 'A-23'),
        Truck(id: 'A-28'),
      ];

      expect(suggestTruckIndexForPzOpis(trucks, 'A-23 1 CZ.'), 3);
      expect(suggestTruckIndexForPzOpis(trucks, 'A-19 2 CZ.'), 2);
      expect(suggestTruckIndexForPzOpis(trucks, 'a-9'), 1);
      expect(suggestTruckIndexForPzOpis(trucks, 'A-28A'), 4);
      expect(suggestTruckIndexForPzOpis(trucks, 'A-99'), isNull);
      expect(suggestTruckIndexForPzOpis(trucks, ''), isNull);

      // Prefers exact longer ID when both A-28 and A-28A exist
      const withVariant = [
        Truck(id: 'A-28'),
        Truck(id: 'A-28A'),
      ];
      expect(suggestTruckIndexForPzOpis(withVariant, 'A-28A'), 1);
    });
  });

  group('PzPage widget flow', () {
    testWidgets(
      'auto-discovers PZ products, displays Symfonia supplier, steps PZ with arrows, excludes duplicate, and saves 1:1 gross price',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const pz292 = '292/12/26/PZ';
        const pz291 = '291/12/26/PZ';
        const pz290 = '290/11/26/PZ';

        final fakeClient = _FakeSymfoniaClient(
          pzItems: const [
            SymfoniaPzItem(kod: pz292, dostawca: 'Akan', opis: 'A-23 1 CZ.'),
            SymfoniaPzItem(kod: pz291, dostawca: 'Globus', opis: 'A-24'),
            SymfoniaPzItem(kod: pz290, dostawca: 'Globus', opis: 'A-21'),
          ],
          detailsByPz: const {
            pz292: SymfoniaPzDetails(
              pz: pz292,
              dostawca: 'Akan',
              opis: 'A-23 1 CZ.',
              goods: ['Cytryna Meyer Akan', 'Grejpfrut Akan'],
            ),
            pz291: SymfoniaPzDetails(
              pz: pz291,
              dostawca: 'Globus',
              opis: 'A-24',
              goods: ['Pomidor Globus'],
            ),
            pz290: SymfoniaPzDetails(
              pz: pz290,
              dostawca: 'Globus',
              opis: 'A-21',
              goods: ['Ogórek Globus'],
            ),
          },
          salesByKey: const {
            '$pz292|Cytryna Meyer Akan': SymfoniaPzFetchResult(
              pz: pz292,
              towar: 'Cytryna Meyer Akan',
              totalPzQuantity: 100,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/1/2026',
                  towar: 'Cytryna Meyer Akan',
                  data: '2026-12-01',
                  iloscFv: 60,
                  iloscPz: 60,
                  cena: 10,
                ),
                PzSaleRow(
                  index: 1,
                  wz: 'WZ/2/2026',
                  towar: 'Cytryna Meyer Akan',
                  data: '2026-12-02',
                  iloscFv: 40,
                  iloscPz: 40,
                  cena: 15,
                ),
                // Suspicious duplicate WZ row
                PzSaleRow(
                  index: 2,
                  wz: 'WZ/2/2026',
                  towar: 'Cytryna Meyer Akan',
                  data: '2026-12-02',
                  iloscFv: 40,
                  iloscPz: 40,
                  cena: 15,
                ),
              ],
            ),
            '$pz292|Grejpfrut Akan': SymfoniaPzFetchResult(
              pz: pz292,
              towar: 'Grejpfrut Akan',
              totalPzQuantity: 50,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/3/2026',
                  towar: 'Grejpfrut Akan',
                  data: '2026-12-02',
                  iloscFv: 50,
                  iloscPz: 50,
                  cena: 9,
                ),
              ],
            ),
            '$pz291|Pomidor Globus': SymfoniaPzFetchResult(
              pz: pz291,
              towar: 'Pomidor Globus',
              totalPzQuantity: 80,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/4/2026',
                  towar: 'Pomidor Globus',
                  data: '2026-12-01',
                  iloscFv: 80,
                  iloscPz: 80,
                  cena: 11,
                ),
              ],
            ),
            '$pz290|Ogórek Globus': SymfoniaPzFetchResult(
              pz: pz290,
              towar: 'Ogórek Globus',
              totalPzQuantity: 70,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/5/2026',
                  towar: 'Ogórek Globus',
                  data: '2026-11-30',
                  iloscFv: 70,
                  iloscPz: 70,
                  cena: 7,
                ),
              ],
            ),
          },
        );

        const trucks = [
          Truck(
            id: 'A-12',
            dostawca: 'Akan',
            nrPz: pz292,
            goods: [
              GoodItem(
                id: 101,
                truckId: 'A-12',
                towar: 'Grejpfrut',
                iloscPalet: '10',
                iloscOpakowan: '50',
                iloscKg: '750.50',
              ),
              GoodItem(
                id: 102,
                truckId: 'A-12',
                towar: 'Cytryna Meyer',
                iloscPalet: '20',
                iloscOpakowan: '100',
                iloscKg: '1200.00',
                cenaSprzedazy: '11.50',
                cenaSprzedazyJednostka: 'kg',
              ),
            ],
          ),
          Truck(
            id: 'A-11',
            dostawca: 'Globus',
            goods: [
              GoodItem(id: 103, truckId: 'A-11', towar: 'Pomidor'),
            ],
          ),
        ];

        String? savedTruckId;
        int? savedGoodId;
        String? savedPrice;
        String? savedUnit;
        String? savedPz;

        await tester.pumpWidget(
          MaterialApp(
            home: PzPage(
              symfoniaClient: fakeClient,
              trucksOverride: trucks,
              onSavePzSellingPriceOverride: ({
                required String truckId,
                required int goodId,
                required String cenaSprzedazy,
                required String jednostka,
                String? nrPz,
              }) async {
                savedTruckId = truckId;
                savedGoodId = goodId;
                savedPrice = cenaSprzedazy;
                savedUnit = jednostka;
                savedPz = nrPz;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Read-only badge is visible; manual Towar TextField and Pobierz button are gone
        expect(find.textContaining('Tylko odczyt'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'Towar'), findsNothing);
        expect(find.text('Pobierz'), findsNothing);

        // Enter PZ and select from autocomplete dropdown (auto-loads without Pobierz button)
        await tester.enterText(
          find.widgetWithText(TextField, 'Numer PZ'),
          pz292,
        );
        await tester.pumpAndSettle();

        // Supplier, PZ description (opis), and linked truck banner appear immediately
        expect(find.text('Akan'), findsWidgets);
        expect(find.text('A-23 1 CZ.'), findsWidgets);
        expect(find.textContaining('powiązana z autem A-12'), findsOneWidget);

        // Verify Numer PZ field is significantly wider than Dostawca badge on desktop
        final pzWidth = tester
            .getSize(find.widgetWithText(TextField, 'Numer PZ'))
            .width;
        final supplierWidth = tester
            .getSize(
              find.ancestor(
                of: find.text('Dostawca'),
                matching: find.byType(Container),
              ).first,
            )
            .width;
        expect(pzWidth, greaterThan(supplierWidth * 1.8));

        // Tap the dropdown option (contains inline opis + supplier pills) to auto-load
        await tester.tap(
          find.descendant(
            of: find.byType(ListView),
            matching: find.text(pz292),
          ),
        );
        await tester.pumpAndSettle();

        // Both products from PZ appear as chips and first product is auto-loaded
        expect(find.widgetWithText(ChoiceChip, 'Cytryna Meyer Akan'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Grejpfrut Akan'), findsOneWidget);

        // Duplicate WZ warning appears (3 rows: 60*10 + 40*15 + 40*15 = 1800 / 100 = 18,00 zł)
        expect(find.textContaining('zdublowany numer WZ'), findsOneWidget);
        expect(find.text('18,00 zł'), findsWidgets);

        // Step down across same month and then month rollover (292/12 -> 291/12 -> 290/11)
        await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Globus'), findsOneWidget);
        expect(find.text('A-24'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Pomidor Globus'), findsOneWidget);
        expect(find.text('11,00 zł'), findsWidgets);

        await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
        await tester.pumpAndSettle();
        final pzField = tester.widget<TextField>(
          find.widgetWithText(TextField, 'Numer PZ'),
        );
        expect(pzField.controller?.text, pz290);
        expect(find.text('A-21'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Ogórek Globus'), findsOneWidget);
        expect(find.text('7,00 zł'), findsWidgets);

        // Step back up twice to return to 292/12/26/PZ (Akan / A-23 1 CZ.)
        await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
        await tester.pumpAndSettle();
        expect(pzField.controller?.text, pz292);
        expect(find.text('Akan'), findsOneWidget);
        expect(find.text('A-23 1 CZ.'), findsOneWidget);

        // Switch product chip to Grejpfrut Akan and back to Cytryna Meyer Akan
        await tester.tap(find.widgetWithText(ChoiceChip, 'Grejpfrut Akan'));
        await tester.pumpAndSettle();
        expect(find.text('9,00 zł'), findsWidgets);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Cytryna Meyer Akan'));
        await tester.pumpAndSettle();
        expect(find.text('18,00 zł'), findsWidgets);

        // Uncheck the 3rd row (duplicate WZ/2/2026) -> value = 60*10 + 40*15 = 1200 / 100 = 12,00 zł
        final checkboxes = find.byType(Checkbox);
        expect(checkboxes, findsNWidgets(3));
        await tester.ensureVisible(checkboxes.at(2));
        await tester.pumpAndSettle();
        await tester.tap(checkboxes.at(2));
        await tester.pumpAndSettle();

        expect(find.text('12,00 zł'), findsWidgets);

        // Open save dialog
        final saveBtn = find.text('Zapisz cenę do auta');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        // Truck A-12 (linked to 292/12/26/PZ) and Good 'Cytryna Meyer' should be pre-selected
        expect(find.text('Wybrano: A-12'), findsOneWidget);
        expect(find.text('Ta PZ'), findsOneWidget);

        // Save dialog goods list: no pallets, packages shown (50 op. red mismatch vs 100),
        // compact kg (1200 kg without .00, 750,5 kg with decimal), bold existing selling price.
        final dialogFinder = find.byType(AlertDialog);
        expect(
          find.descendant(of: dialogFinder, matching: find.textContaining('pal.')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('100 op.', findRichText: true),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('1200 kg', findRichText: true),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('1200,00', findRichText: true),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('750,5 kg', findRichText: true),
          ),
          findsOneWidget,
        );

        // Unselected Grejpfrut (50 op. != 100) must NOT be highlighted red
        expect(
          find.descendant(of: dialogFinder, matching: find.text('50 op.')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.textContaining('50 op.', findRichText: true),
          ),
          findsOneWidget,
        );

        // Selecting Grejpfrut in default zł/kg mode must NOT highlight 50 op. red
        final grejpfrutFinder = find.descendant(
          of: dialogFinder,
          matching: find.text('Grejpfrut'),
        );
        await tester.ensureVisible(grejpfrutFinder);
        await tester.tap(grejpfrutFinder);
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: dialogFinder, matching: find.text('50 op.')),
          findsNothing,
        );

        // Switching pricing unit to zł/op. highlights Grejpfrut's 50 op. mismatch in red
        final perOpFinder = find.descendant(
          of: dialogFinder,
          matching: find.text('zł/op.'),
        );
        await tester.ensureVisible(perOpFinder);
        await tester.tap(perOpFinder);
        await tester.pumpAndSettle();

        final mismatchOpWidget = tester.widget<Text>(
          find.descendant(of: dialogFinder, matching: find.text('50 op.')),
        );
        final scheme = Theme.of(
          tester.element(dialogFinder),
        ).colorScheme;
        expect(mismatchOpWidget.style?.color, scheme.error);
        expect(mismatchOpWidget.style?.fontWeight, FontWeight.w700);

        // Switching back to Cytryna Meyer removes the red highlight on Grejpfrut
        final cytrynaFinder = find.descendant(
          of: dialogFinder,
          matching: find.text('Cytryna Meyer'),
        );
        await tester.ensureVisible(cytrynaFinder);
        await tester.tap(cytrynaFinder);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: dialogFinder, matching: find.text('50 op.')),
          findsNothing,
        );

        // Existing selling price span is bold
        final boldSellingSpanFound = tester
            .widgetList<Text>(
              find.descendant(of: dialogFinder, matching: find.byType(Text)),
            )
            .any((t) {
          final span = t.textSpan;
          if (span is! TextSpan) return false;
          for (final child in span.children ?? const <InlineSpan>[]) {
            if (child is TextSpan &&
                (child.text?.contains('Obecna sprzedaż: 11,50 zł/kg') ?? false) &&
                child.style?.fontWeight == FontWeight.w700) {
              return true;
            }
          }
          return false;
        });
        expect(boldSellingSpanFound, isTrue);

        // Save directly without re-selecting
        await tester.tap(
          find.descendant(
            of: dialogFinder,
            matching: find.text('Zapisz'),
          ),
        );
        await tester.pumpAndSettle();

        expect(savedTruckId, 'A-12');
        expect(savedGoodId, 102);
        expect(savedPrice, '12.00');
        expect(savedUnit, 'kg');
        expect(savedPz, pz292);

        // Save SnackBar shows 'Pokaż w Zysku' briefly and auto-dismisses
        final snackBarAction = find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Pokaż w Zysku'),
        );
        expect(snackBarAction, findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(snackBarAction, findsNothing);
      },
    );

    testWidgets(
      'save dialog automatically suggests truck from Symfonia PZ description when unlinked',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const pz291 = '291/12/26/PZ';
        final fakeClient = _FakeSymfoniaClient(
          pzItems: const [
            SymfoniaPzItem(kod: pz291, dostawca: 'Globus', opis: 'A-24 1 CZ.'),
          ],
          detailsByPz: const {
            pz291: SymfoniaPzDetails(
              pz: pz291,
              dostawca: 'Globus',
              opis: 'A-24 1 CZ.',
              goods: ['Pomidor Globus'],
            ),
          },
          salesByKey: const {
            '$pz291|Pomidor Globus': SymfoniaPzFetchResult(
              pz: pz291,
              towar: 'Pomidor Globus',
              totalPzQuantity: 80,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/4/2026',
                  towar: 'Pomidor Globus',
                  data: '2026-12-01',
                  iloscFv: 80,
                  iloscPz: 80,
                  cena: 11,
                ),
              ],
            ),
          },
        );

        const trucks = [
          Truck(
            id: 'A-2',
            dostawca: 'Akan',
            goods: [GoodItem(id: 201, truckId: 'A-2', towar: 'Pomidor')],
          ),
          Truck(
            id: 'A-24',
            dostawca: 'Globus',
            goods: [
              GoodItem(
                id: 202,
                truckId: 'A-24',
                towar: 'Pomidor',
                iloscOpakowan: '80',
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: PzPage(
              symfoniaClient: fakeClient,
              trucksOverride: trucks,
              onSavePzSellingPriceOverride: ({
                required String truckId,
                required int goodId,
                required String cenaSprzedazy,
                required String jednostka,
                String? nrPz,
              }) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step arrow loads the first PZ (291/12/26/PZ with opis 'A-24 1 CZ.')
        await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
        await tester.pumpAndSettle();

        final saveBtn = find.text('Zapisz cenę do auta');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        // Truck A-24 should be auto-selected from opis with 'Z opisu PZ' pill
        expect(find.text('Wybrano: A-24'), findsOneWidget);
        expect(find.text('Z opisu PZ'), findsOneWidget);
      },
    );

    testWidgets(
      'combines up to 5 PZs via +, calculates shared goods together, and saves to a single truck (A-21A + A-21B -> A-21)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 950));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const pzA = '292/12/26/PZ';
        const pzB = '293/12/26/PZ';

        final fakeClient = _FakeSymfoniaClient(
          pzItems: const [
            SymfoniaPzItem(kod: pzB, dostawca: 'Akan', opis: 'A-21B'),
            SymfoniaPzItem(kod: pzA, dostawca: 'Akan', opis: 'A-21A'),
          ],
          detailsByPz: const {
            pzA: SymfoniaPzDetails(
              pz: pzA,
              dostawca: 'Akan',
              opis: 'A-21A',
              goods: ['Cytryna Meyer Akan', 'Grejpfrut Akan'],
            ),
            pzB: SymfoniaPzDetails(
              pz: pzB,
              dostawca: 'Akan',
              opis: 'A-21B',
              goods: ['Cytryna Meyer Akan', 'Pomarańcza Akan'],
            ),
          },
          salesByKey: const {
            '$pzA|Cytryna Meyer Akan': SymfoniaPzFetchResult(
              pz: pzA,
              towar: 'Cytryna Meyer Akan',
              totalPzQuantity: 100,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/10/2026',
                  towar: 'Cytryna Meyer Akan',
                  data: '2026-12-01',
                  iloscFv: 100,
                  iloscPz: 100,
                  cena: 10,
                ),
              ],
            ),
            '$pzB|Cytryna Meyer Akan': SymfoniaPzFetchResult(
              pz: pzB,
              towar: 'Cytryna Meyer Akan',
              totalPzQuantity: 100,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/11/2026',
                  towar: 'Cytryna Meyer Akan',
                  data: '2026-12-02',
                  iloscFv: 100,
                  iloscPz: 100,
                  cena: 20,
                ),
              ],
            ),
          },
        );

        const trucks = [
          Truck(
            id: 'A-20',
            dostawca: 'Globus',
            goods: [GoodItem(id: 301, truckId: 'A-20', towar: 'Pomidor')],
          ),
          Truck(
            id: 'A-21',
            dostawca: 'Akan',
            goods: [
              GoodItem(
                id: 302,
                truckId: 'A-21',
                towar: 'Cytryna Meyer',
                iloscOpakowan: '200',
                iloscKg: '2400.00',
              ),
            ],
          ),
        ];

        String? savedTruckId;
        int? savedGoodId;
        String? savedPrice;
        String? savedPz;

        await tester.pumpWidget(
          MaterialApp(
            home: PzPage(
              symfoniaClient: fakeClient,
              trucksOverride: trucks,
              onSavePzSellingPriceOverride: ({
                required String truckId,
                required int goodId,
                required String cenaSprzedazy,
                required String jednostka,
                String? nrPz,
              }) async {
                savedTruckId = truckId;
                savedGoodId = goodId;
                savedPrice = cenaSprzedazy;
                savedPz = nrPz;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter first PZ (292/12/26/PZ, opis A-21A) and submit
        await tester.enterText(
          find.widgetWithText(TextField, 'Numer PZ'),
          pzA,
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        // Single PZ average = 100 * 10 / 100 = 10,00 zł
        expect(find.text('10,00 zł'), findsWidgets);
        expect(find.text('A-21A'), findsOneWidget);

        // Tap '+' button to add a second PZ slot
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pumpAndSettle();

        expect(find.widgetWithText(TextField, 'Numer PZ 1'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'Numer PZ 2'), findsOneWidget);

        // Step up on the empty 2nd slot -> automatically steps from slot 1 (292 -> 293)
        await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded).at(1));
        await tester.pumpAndSettle();

        final slot2Field = tester.widget<TextField>(
          find.widgetWithText(TextField, 'Numer PZ 2'),
        );
        expect(slot2Field.controller?.text, pzB);
        expect(find.text('A-21B'), findsOneWidget);

        // Union of goods from both PZs appears as chips
        expect(find.text('Towary na połączonych PZ (2):'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Cytryna Meyer Akan'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Grejpfrut Akan'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Pomarańcza Akan'), findsOneWidget);

        // Combined average for Cytryna Meyer Akan = (100*10 + 100*20) / 200 = 15,00 zł
        expect(find.text('15,00 zł'), findsWidgets);
        expect(find.text('3 000,00 zł'), findsWidgets);

        // Verify '+' adds up to hard max of 5 slots (cannot add a 6th)
        for (var i = 0; i < 5; i++) {
          await tester.tap(find.byIcon(Icons.add_rounded));
          await tester.pumpAndSettle();
        }
        expect(find.byIcon(Icons.remove_rounded), findsNWidgets(4));
        expect(find.widgetWithText(TextField, 'Numer PZ 5'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'Numer PZ 6'), findsNothing);

        // Remove the 3 empty extra slots (leaving PZ 1 and PZ 2)
        for (var i = 0; i < 3; i++) {
          await tester.tap(find.byIcon(Icons.remove_rounded).last);
          await tester.pumpAndSettle();
        }
        expect(find.byIcon(Icons.remove_rounded), findsOneWidget);

        // Open save dialog -> A-21 should be auto-suggested from A-21A + A-21B
        final saveBtn = find.text('Zapisz cenę do auta');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final dialogFinder = find.byType(AlertDialog);
        expect(find.text('Wybrano: A-21'), findsOneWidget);
        expect(find.text('Z opisu PZ'), findsOneWidget);

        // Save combined result to single truck A-21
        await tester.tap(
          find.descendant(of: dialogFinder, matching: find.text('Zapisz')),
        );
        await tester.pumpAndSettle();

        expect(savedTruckId, 'A-21');
        expect(savedGoodId, 302);
        expect(savedPrice, '15.00');
        expect(savedPz, '$pzA, $pzB');
      },
    );

    testWidgets(
      'caches PZ lists across tab switches and only re-fetches when Odśwież listy is clicked',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const pz292 = '292/12/26/PZ';
        final fakeClient = _FakeSymfoniaClient(
          pzItems: const [
            SymfoniaPzItem(kod: pz292, dostawca: 'Akan', opis: 'A-23'),
          ],
          detailsByPz: const {},
          salesByKey: const {},
        );
        final sharedRepo = PzListRepository(client: fakeClient);
        addTearDown(sharedRepo.dispose);

        // Simulate startup background preload
        await sharedRepo.ensureLoaded();
        expect(fakeClient.autocompleteFetchCount, 1);

        // Mount PzPage (tab open 1) -> uses cached list without re-fetching
        await tester.pumpWidget(
          MaterialApp(
            home: PzPage(
              symfoniaClient: fakeClient,
              pzListRepository: sharedRepo,
              trucksOverride: const [],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fakeClient.autocompleteFetchCount, 1);

        // Simulate leaving PZ tab and returning later -> still no extra fetch
        await tester.pumpWidget(const MaterialApp(home: Scaffold()));
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          MaterialApp(
            home: PzPage(
              symfoniaClient: fakeClient,
              pzListRepository: sharedRepo,
              trucksOverride: const [],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fakeClient.autocompleteFetchCount, 1);

        // Clicking Numer PZ immediately opens cached dropdown
        await tester.tap(find.widgetWithText(TextField, 'Numer PZ'));
        await tester.pumpAndSettle();
        expect(find.text(pz292), findsOneWidget);

        // Explicitly clicking "Odśwież listy" triggers a fresh Symfonia fetch
        await tester.tap(find.text('Odśwież listy'));
        await tester.pumpAndSettle();
        expect(fakeClient.autocompleteFetchCount, 2);
      },
    );

    testWidgets(
      'fast-clicking Numer PZ while lists are still loading shows loading dropdown and auto-opens options once loaded',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const pz292 = '292/12/26/PZ';
        final gate = Completer<void>();
        final fakeClient = _FakeSymfoniaClient(
          pzItems: const [
            SymfoniaPzItem(kod: pz292, dostawca: 'Akan', opis: 'A-23'),
          ],
          detailsByPz: const {
            pz292: SymfoniaPzDetails(
              pz: pz292,
              dostawca: 'Akan',
              opis: 'A-23',
              goods: ['Cytryna Meyer Akan'],
            ),
          },
          salesByKey: const {
            '$pz292|Cytryna Meyer Akan': SymfoniaPzFetchResult(
              pz: pz292,
              towar: 'Cytryna Meyer Akan',
              totalPzQuantity: 100,
              rows: [
                PzSaleRow(
                  index: 0,
                  wz: 'WZ/1/2026',
                  towar: 'Cytryna Meyer Akan',
                  data: '2026-12-01',
                  iloscFv: 100,
                  iloscPz: 100,
                  cena: 12,
                ),
              ],
            ),
          },
          autocompleteGate: gate,
        );
        final sharedRepo = PzListRepository(client: fakeClient);
        addTearDown(sharedRepo.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: PzPage(
              symfoniaClient: fakeClient,
              pzListRepository: sharedRepo,
              trucksOverride: const [],
            ),
          ),
        );
        // Pump microtasks so loading begins, while gate stays incomplete.
        await tester.pump();
        await tester.pump();

        // User immediately clicks Numer PZ while the list is still fetching
        await tester.tap(find.widgetWithText(TextField, 'Numer PZ'));
        await tester.pump();

        expect(find.text('Ładowanie listy PZ z Symfonii...'), findsWidgets);

        // Complete the initial fetch — dropdown should auto-update with real items without re-tapping!
        gate.complete();
        await tester.pumpAndSettle();

        expect(find.text('Ładowanie listy PZ z Symfonii...'), findsNothing);
        expect(find.text(pz292), findsOneWidget);

        // User can select the newly revealed option immediately
        await tester.tap(find.text(pz292));
        await tester.pumpAndSettle();
        expect(find.text('12,00 zł'), findsWidgets);
      },
    );
  });

  group('Multi-PZ helper utilities', () {
    test('parseStoredPzCodes and formatCombinedPzCodes normalize and deduplicate', () {
      expect(
        parseStoredPzCodes('292/12/26/PZ, 293/12/26/PZ , 292/12/26/pz'),
        ['292/12/26/PZ', '293/12/26/PZ'],
      );
      expect(
        formatCombinedPzCodes([' 292/12/26/PZ ', '', '293/12/26/PZ', '292/12/26/PZ']),
        '292/12/26/PZ, 293/12/26/PZ',
      );
    });

    test('truckMatchesExactPzSet and truckMatchesAnyPz handle combined nrPz links', () {
      const truck = Truck(id: 'A-21', nrPz: '292/12/26/PZ, 293/12/26/PZ');
      expect(truckMatchesExactPzSet(truck, ['293/12/26/PZ', '292/12/26/PZ']), isTrue);
      expect(truckMatchesExactPzSet(truck, ['292/12/26/PZ']), isFalse);
      expect(truckMatchesAnyPz(truck, ['292/12/26/PZ']), isTrue);
      expect(truckMatchesAnyPz(truck, ['294/12/26/PZ']), isFalse);
    });

    test('suggestTruckIndexForPzDescriptions suggests single truck from split descriptions', () {
      const trucks = [
        Truck(id: 'A-2'),
        Truck(id: 'A-21'),
        Truck(id: 'A-23'),
      ];
      expect(
        suggestTruckIndexForPzDescriptions(trucks, ['A-21A', 'A-21B']),
        1,
      );
      expect(
        suggestTruckIndexForPzDescriptions(trucks, ['A-23 1 CZ.', 'A-23 2 CZ.']),
        2,
      );
      expect(
        suggestTruckIndexForPzDescriptions(trucks, ['', 'A-21B']),
        1,
      );
    });
  });
}
