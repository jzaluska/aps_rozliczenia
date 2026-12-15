import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/profit_summary_page.dart';
import 'package:aps_rozliczenia/utils/profit_summary.dart';
import 'package:aps_rozliczenia/widgets/produce_icon.dart';

List<Truck> _buildSampleTrucks() => [
      // Globus, Dec 2026: mixed truck with Pomidor (+10 000 zł) and Ogórek (-2 000 zł) -> truck net +8 000 zł
      Truck(
        id: 'A-31',
        dostawca: 'Globus',
        nrRejAuta: 'WE 99999',
        dataRozladunku: DateTime(2026, 12, 6),
        goods: const [
          GoodItem(
            id: 1,
            truckId: 'A-31',
            towar: 'pomidor',
            iloscPalet: '12',
            iloscKg: '5000',
            iloscOpakowan: '1000',
            cenaPl: '8.00',
            cenaOpakowanie: '40.00',
            cenaSprzedazy: '10.00',
            cenaSprzedazyJednostka: 'kg',
          ),
          GoodItem(
            id: 2,
            truckId: 'A-31',
            towar: 'Ogórek',
            iloscPalet: '10',
            iloscKg: '4000',
            iloscOpakowan: '800',
            cenaPl: '6.00',
            cenaOpakowanie: '30.00',
            cenaSprzedazy: '5.50',
            cenaSprzedazyJednostka: 'kg',
          ),
        ],
      ),
      // Globus, Nov 2026: Pomidor (+3 000 zł)
      Truck(
        id: 'A-20',
        dostawca: 'GLOBUS',
        dataRozladunku: DateTime(2026, 11, 15),
        goods: const [
          GoodItem(
            id: 3,
            truckId: 'A-20',
            towar: 'Pomidor',
            iloscPalet: '10',
            iloscKg: '3000',
            iloscOpakowan: '600',
            cenaPl: '7.00',
            cenaOpakowanie: '35.00',
            cenaSprzedazy: '8.00',
            cenaSprzedazyJednostka: 'kg',
          ),
        ],
      ),
      // Konfrut, Dec 2026: Pomidor (+15 000 zł, priced per op.)
      Truck(
        id: 'A-32',
        dostawca: 'Konfrut',
        dataRozladunku: DateTime(2026, 12, 4),
        goods: const [
          GoodItem(
            id: 4,
            truckId: 'A-32',
            towar: 'Pomidor',
            iloscPalet: '20',
            iloscKg: '10000',
            iloscOpakowan: '1000',
            cenaPl: '5.00',
            cenaOpakowanie: '50.00',
            cenaSprzedazy: '65.00',
            cenaSprzedazyJednostka: 'op',
          ),
        ],
      ),
      // Truck with no saved selling price: excluded from profit summary.
      Truck(
        id: 'A-33',
        dostawca: 'Bez Ceny',
        dataRozladunku: DateTime(2026, 12, 7),
        goods: const [
          GoodItem(
            id: 5,
            truckId: 'A-33',
            towar: 'Cytryna',
            iloscKg: '8000',
            cenaPl: '5.00',
          ),
        ],
      ),
    ];

void main() {
  group('buildProfitSummaryReport', () {
    test('filters independently and combined by supplier, product, and month', () {
      final trucks = _buildSampleTrucks();

      // Full unfiltered report excludes A-33 (no selling price).
      final all = buildProfitSummaryReport(trucks: trucks);
      expect(all.truckCount, 3);
      expect(all.itemCount, 4);
      expect(all.totalProfitPln, closeTo(26000.0, 0.01)); // 8k + 3k + 15k
      expect(all.availableMonths, const [
        ProfitMonthKey(2026, 12),
        ProfitMonthKey(2026, 11),
      ]);
      expect(all.availableSuppliers.map((s) => s.key), ['globus', 'konfrut']);
      expect(all.availableProducts.map((p) => p.key), ['ogórek', 'pomidor']);

      // Combined: Globus + Pomidor only -> excludes Ogórek (-2 000 zł) on A-31!
      final globusPomidor = buildProfitSummaryReport(
        trucks: trucks,
        selectedSupplierKeys: const {'globus'},
        selectedProductKeys: const {'pomidor'},
      );
      expect(globusPomidor.truckCount, 2);
      expect(globusPomidor.itemCount, 2);
      expect(globusPomidor.totalProfitPln, closeTo(13000.0, 0.01)); // 10k + 3k
      final a31 = globusPomidor.entries.firstWhere((e) => e.truck.id == 'A-31');
      expect(a31.goods.length, 1);
      expect(a31.isFilteredSubset, isTrue);
      expect(a31.totalProfitPln, closeTo(10000.0, 0.01));

      // Combined: Globus + Pomidor + December 2026 -> only A-31 Pomidor (+10 000 zł)
      final globusPomidorDec = buildProfitSummaryReport(
        trucks: trucks,
        selectedMonths: {const ProfitMonthKey(2026, 12)},
        selectedSupplierKeys: const {'globus'},
        selectedProductKeys: const {'pomidor'},
      );
      expect(globusPomidorDec.truckCount, 1);
      expect(globusPomidorDec.entries.single.truck.id, 'A-31');
      expect(globusPomidorDec.totalProfitPln, closeTo(10000.0, 0.01));

      // Month-only filter: November 2026 -> only A-20 (+3 000 zł)
      final novOnly = buildProfitSummaryReport(
        trucks: trucks,
        selectedMonths: {const ProfitMonthKey(2026, 11)},
      );
      expect(novOnly.truckCount, 1);
      expect(novOnly.entries.single.truck.id, 'A-20');
      expect(novOnly.totalProfitPln, closeTo(3000.0, 0.01));
    });

    test('sorts entries by profit, supplier, product, and month/date', () {
      final trucks = _buildSampleTrucks();

      final byProfitDesc = buildProfitSummaryReport(
        trucks: trucks,
        sort: ProfitSummarySort.profitDesc,
      );
      expect(byProfitDesc.entries.map((e) => e.truck.id), ['A-32', 'A-31', 'A-20']);

      final byProfitAsc = buildProfitSummaryReport(
        trucks: trucks,
        sort: ProfitSummarySort.profitAsc,
      );
      expect(byProfitAsc.entries.map((e) => e.truck.id), ['A-20', 'A-31', 'A-32']);

      final byDateAsc = buildProfitSummaryReport(
        trucks: trucks,
        sort: ProfitSummarySort.dateAsc,
      );
      expect(byDateAsc.entries.map((e) => e.truck.id), ['A-20', 'A-32', 'A-31']);

      final bySupplier = buildProfitSummaryReport(
        trucks: trucks,
        sort: ProfitSummarySort.supplierAsc,
      );
      expect(bySupplier.entries.map((e) => e.truck.id), ['A-31', 'A-20', 'A-32']);

      final byProduct = buildProfitSummaryReport(
        trucks: trucks,
        sort: ProfitSummarySort.productAsc,
      );
      // A-31 has Ogórek ('ogórek' < 'pomidor'), so it comes first.
      expect(byProduct.entries.first.truck.id, 'A-31');
    });

    test('aggregates bySupplier, byProduct, and byMonth accurately', () {
      final report = buildProfitSummaryReport(trucks: _buildSampleTrucks());

      expect(report.bySupplier.length, 2);
      expect(report.bySupplier[0].label, 'Konfrut');
      expect(report.bySupplier[0].profitPln, closeTo(15000.0, 0.01));
      expect(report.bySupplier[1].label, 'Globus');
      expect(report.bySupplier[1].profitPln, closeTo(11000.0, 0.01));

      expect(report.byProduct.length, 2);
      expect(report.byProduct[0].label, 'Pomidor');
      expect(report.byProduct[0].profitPln, closeTo(28000.0, 0.01));
      expect(report.byProduct[1].label, 'Ogórek');
      expect(report.byProduct[1].profitPln, closeTo(-2000.0, 0.01));

      expect(report.byMonth.length, 2);
      expect(report.byMonth[0].label, 'Grudzień 2026');
      expect(report.byMonth[0].profitPln, closeTo(23000.0, 0.01));
      expect(report.byMonth[1].label, 'Listopad 2026');
      expect(report.byMonth[1].profitPln, closeTo(3000.0, 0.01));
    });
  });

  testWidgets(
      'ProfitSummaryPage shows clean profit view without weights or edit buttons and supports combined filters',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfitSummaryPage(trucksOverride: _buildSampleTrucks()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Zestawienie zysków'), findsOneWidget);
    expect(find.text('+26 000,00 zł'), findsOneWidget);
    expect(find.text('A-32'), findsOneWidget);
    expect(find.text('A-31'), findsOneWidget);
    expect(find.text('A-20'), findsOneWidget);
    expect(find.text('A-33'), findsNothing);

    // Must NOT contain operational clutter (weight, plate) or edit buttons ("Rozlicz", "Szczegóły auta").
    expect(find.text('Rozlicz'), findsNothing);
    expect(find.byTooltip('Szczegóły auta'), findsNothing);
    expect(find.text('WE 99999'), findsNothing);
    expect(find.textContaining('5 000 kg'), findsNothing);
    expect(find.textContaining('12 pal.'), findsNothing);

    // Filter Supplier = Globus
    await tester.tap(find.text('Dostawca: Wszyscy'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Globus'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zastosuj'));
    await tester.pumpAndSettle();

    expect(find.text('A-32'), findsNothing);
    expect(find.text('A-31'), findsOneWidget);
    expect(find.text('A-20'), findsOneWidget);
    expect(find.text('+11 000,00 zł'), findsOneWidget);

    // Combine with Product = Pomidor -> excludes Ogórek from A-31, total jumps to +13 000,00 zł
    await tester.tap(find.text('Towar: Wszystkie'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Pomidor'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zastosuj'));
    await tester.pumpAndSettle();

    expect(find.text('+13 000,00 zł'), findsOneWidget);
    expect(find.text('Ogórek'), findsNothing);
    expect(find.text('Filtr towaru (1/2)'), findsOneWidget);

    // Combine with Month = Grudzień 2026 -> only A-31 Pomidor (+10 000,00 zł)
    await tester.tap(find.text('Miesiąc: Wszystkie'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Grudzień 2026'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zastosuj'));
    await tester.pumpAndSettle();

    expect(find.text('A-31'), findsOneWidget);
    expect(find.text('A-20'), findsNothing);
    expect(find.text('+10 000,00 zł'), findsWidgets);

    // Clear all filters restores full summary.
    await tester.tap(find.text('Wyczyść filtry'));
    await tester.pumpAndSettle();
    expect(find.text('+26 000,00 zł'), findsOneWidget);

    // Switch to "Wg dostawcy" grouped view and tap Konfrut -> filters by Konfrut and returns to trucks view.
    await tester.tap(find.text('Wg dostawcy'));
    await tester.pumpAndSettle();
    expect(find.text('Konfrut'), findsOneWidget);
    expect(find.text('Globus'), findsOneWidget);

    await tester.tap(find.text('Konfrut'));
    await tester.pumpAndSettle();
    expect(find.text('A-32'), findsOneWidget);
    expect(find.text('A-31'), findsNothing);
  });

  test('buildProfitSummaryReport includes truck korekta in KPIs, supplier, and month views but not product filters',
      () {
    final trucks = [
      _buildSampleTrucks()[0].copyWith(
        korekta: '2500.00',
        korektaNotatka: 'Korekta jakości',
      ),
      ..._buildSampleTrucks().skip(1),
    ];

    // Unfiltered: A-31 profit jumps from +8 000 to +10 500; total from +26 000 to +28 500
    final full = buildProfitSummaryReport(trucks: trucks);
    expect(full.totalKorektaPln, closeTo(2500.0, 0.01));
    expect(full.totalProfitPln, closeTo(28500.0, 0.01));

    final a31 = full.entries.firstWhere((e) => e.truck.id == 'A-31');
    expect(a31.korektaPln, closeTo(2500.0, 0.01));
    expect(a31.totalProfitPln, closeTo(10500.0, 0.01));

    // Supplier Globus includes A-31 correction: 11 000 + 2 500 = 13 500
    final globus = full.bySupplier.firstWhere((s) => s.key == 'globus');
    expect(globus.korektaPln, closeTo(2500.0, 0.01));
    expect(globus.profitPln, closeTo(13500.0, 0.01));

    // December 2026 includes A-31 correction: 23 000 + 2 500 = 25 500
    final dec =
        full.byMonth.firstWhere((m) => m.monthKey == const ProfitMonthKey(2026, 12));
    expect(dec.korektaPln, closeTo(2500.0, 0.01));
    expect(dec.profitPln, closeTo(25500.0, 0.01));

    // Product breakdown stays strictly product-only (no arbitrary korekta split)
    final pomidor = full.byProduct.firstWhere((p) => p.key == 'pomidor');
    expect(pomidor.korektaPln, 0.0);
    expect(pomidor.profitPln, closeTo(28000.0, 0.01));

    // Product filter excludes truck-level korekta
    final filteredPomidor = buildProfitSummaryReport(
      trucks: trucks,
      selectedProductKeys: const {'pomidor'},
    );
    expect(filteredPomidor.totalKorektaPln, 0.0);
    expect(filteredPomidor.totalProfitPln, closeTo(28000.0, 0.01));
  });

  testWidgets('ProfitSummaryPage displays green Korekta pills on KPI bar and truck cards',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final trucks = [
      _buildSampleTrucks()[0].copyWith(
        korekta: '2500.00',
        korektaNotatka: 'Korekta jakości',
      ),
      ..._buildSampleTrucks().skip(1),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfitSummaryPage(trucksOverride: trucks),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('+28 500,00 zł'), findsOneWidget);
    expect(find.text('Korekty +2 500,00 zł'), findsOneWidget);
    expect(find.text('Korekta +2 500,00 zł'), findsOneWidget);
  });

  testWidgets(
      'buildProfitSummaryReport and ProfitSummaryPage completely exclude cancelled trucks',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final base = _buildSampleTrucks();
    final trucksWithCancelled = [
      base[0].copyWith(anulowane: true), // A-31 cancelled (+8 000 excluded)
      base[1], // A-20 (+3 000)
      base[2], // A-32 (+15 000)
      base[3].copyWith(anulowane: true), // A-33 cancelled (unsettled excluded)
    ];

    final report = buildProfitSummaryReport(trucks: trucksWithCancelled);
    expect(report.truckCount, 2);
    expect(report.entries.map((e) => e.truck.id), isNot(contains('A-31')));
    // Remaining trucks: A-32 (+15 000) + A-20 (+3 000) = +18 000
    expect(report.totalProfitPln, closeTo(18000.0, 0.01));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfitSummaryPage(trucksOverride: trucksWithCancelled),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('+18 000,00 zł'), findsOneWidget);
    expect(find.text('A-31'), findsNothing);
    expect(find.text('A-32'), findsOneWidget);
    expect(find.text('A-20'), findsOneWidget);
    expect(find.textContaining('do rozliczenia'), findsNothing);
  });

  group('2025-2026 produce icons and canonical product grouping', () {
    test('resolveProduceTypes and resolveCanonicalProductGroup map all 2025-2026 varieties cleanly', () {
      final expectedTypes = <String, List<ProduceType>>{
        'Śliwka': [ProduceType.plum],
        'Śliwka Leticia': [ProduceType.plum],
        'truskawka': [ProduceType.strawberry],
        'truskawka 5 kg': [ProduceType.strawberry],
        'borówka': [ProduceType.blueberry],
        'borówka karton': [ProduceType.blueberry],
        'borówka plastik': [ProduceType.blueberry],
        'czereśnia': [ProduceType.sweetCherry],
        'czereśnia redpearl': [ProduceType.sweetCherry],
        'wiśnia': [ProduceType.sourCherry],
        'morela': [ProduceType.apricot],
        'arbuz': [ProduceType.watermelon],
        'arbuz 18 kg': [ProduceType.watermelon],
        'arbuz FR': [ProduceType.watermelon],
        'granat': [ProduceType.pomegranate],
        'kaki': [ProduceType.persimmon],
        'ziemniak': [ProduceType.potato],
        'ziemniak 10kg': [ProduceType.potato],
        'ziemniaki': [ProduceType.potato],
        'ziemniak Majorka': [ProduceType.potato],
        'marchew': [ProduceType.carrot],
        'sałata lodowa': [ProduceType.lettuce],
        'kalafior (6 główek)': [ProduceType.cauliflower],
        'cebula': [ProduceType.onion],
        'cebula żółta': [ProduceType.onion],
        'cebula czerwona': [ProduceType.redOnion],
        'cebula czer. 10kg': [ProduceType.redOnion],
        'mayer': [ProduceType.lemon],
        'lamas': [ProduceType.lemon],
        'cytryna ARG': [ProduceType.lemon],
        'cytryna UR': [ProduceType.lemon],
        'cherry trójkąt 12 x 250 g': [ProduceType.tomato],
        'pomidor cherry 250g': [ProduceType.tomato],
        'papryka czer. Fr.Matillas 5kg': [ProduceType.redPepper],
        'papryka IXAN': [ProduceType.redPepper],
        'papryka żółta': [ProduceType.yellowPepper],
        'mandarynka murcott': [ProduceType.mandarin],
        'Pomarańcz navel': [ProduceType.orange],
        'winogrono': [ProduceType.whiteGrape],
      };

      for (final entry in expectedTypes.entries) {
        expect(
          resolveProduceTypes(entry.key),
          entry.value,
          reason: 'Unexpected ProduceTypes for "${entry.key}"',
        );
      }

      expect(resolveCanonicalProductGroup('Śliwka Leticia').label, 'Śliwka');
      expect(resolveCanonicalProductGroup('śliwka').label, 'Śliwka');
      expect(resolveCanonicalProductGroup('truskawka 5 kg').label, 'Truskawka');
      expect(resolveCanonicalProductGroup('truskawka').label, 'Truskawka');
      expect(resolveCanonicalProductGroup('cebula').label, 'Cebula');
      expect(
        resolveCanonicalProductGroup('cebula czer. 10kg').label,
        'Cebula czerwona',
      );
      expect(
        resolveCanonicalProductGroup('cebula czerwona').label,
        'Cebula czerwona',
      );
      expect(resolveCanonicalProductGroup('czereśnia redpearl').label, 'Czereśnia');
      expect(resolveCanonicalProductGroup('wiśnia').label, 'Wiśnia');
    });

    test('buildProfitSummaryReport groups varieties while keeping red and regular onions distinct', () {
      Truck makeTruck(String id, String towar, double revenue) => Truck(
            id: id,
            dostawca: 'Dostawca',
            dataRozladunku: DateTime(2026, 6, 10),
            goods: [
              GoodItem(
                id: id.hashCode,
                truckId: id,
                towar: towar,
                iloscKg: '1000',
                cenaPl: '5.00',
                cenaSprzedazy: (revenue / 1000.0).toStringAsFixed(2),
                cenaSprzedazyJednostka: 'kg',
              ),
            ],
          );

      final trucks = [
        makeTruck('A-1', 'Śliwka Leticia', 7000),
        makeTruck('A-2', 'śliwka', 6000),
        makeTruck('A-3', 'truskawka 5 kg', 8000),
        makeTruck('A-4', 'TRUSKAWKA', 7000),
        makeTruck('A-5', 'cebula czer. 10kg', 6500),
        makeTruck('A-6', 'cebula', 5500),
      ];

      final report = buildProfitSummaryReport(trucks: trucks);
      expect(
        report.availableProducts.map((p) => p.label).toSet(),
        {'Śliwka', 'Truskawka', 'Cebula czerwona', 'Cebula'},
      );

      final plum = report.byProduct.firstWhere((p) => p.label == 'Śliwka');
      expect(plum.itemCount, 2);
      expect(plum.truckCount, 2);
      expect(plum.profitPln, closeTo(3000.0, 0.01));

      final strawberry = report.byProduct.firstWhere((p) => p.label == 'Truskawka');
      expect(strawberry.itemCount, 2);
      expect(strawberry.profitPln, closeTo(5000.0, 0.01));

      final onionFiltered = buildProfitSummaryReport(
        trucks: trucks,
        selectedProductKeys: const {'cebula'},
      );
      expect(onionFiltered.entries.map((e) => e.truck.id), ['A-6']);

      final redOnionFiltered = buildProfitSummaryReport(
        trucks: trucks,
        selectedProductKeys: const {'cebula czerwona'},
      );
      expect(redOnionFiltered.entries.map((e) => e.truck.id), ['A-5']);
    });

    testWidgets('all 26 ProduceType vector icons render without errors', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in ProduceType.values)
                  ProduceIcon(type: t, size: 22, tooltip: t.polishName),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(ProduceType.values.length, 26);
      expect(find.byType(ProduceIcon), findsNWidgets(26));
    });
  });
}
