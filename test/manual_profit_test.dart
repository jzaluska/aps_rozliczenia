import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/profit_page.dart';
import 'package:aps_rozliczenia/pages/profit_summary_page.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/state/app_navigation.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/utils/profit_calculator.dart';
import 'package:aps_rozliczenia/utils/profit_summary.dart';

Truck _makeTruck({
  String id = 'A-31',
  String dostawca = 'Globus',
  String cenaSprzedazy = '10.00',
  String zyskReczny = '',
  String zyskRecznyNotatka = '',
  String korekta = '',
  DateTime? dataRozladunku,
}) {
  return Truck(
    id: id,
    dostawca: dostawca,
    dataRozladunku: dataRozladunku ?? DateTime(2026, 12, 6),
    korekta: korekta,
    zyskReczny: zyskReczny,
    zyskRecznyNotatka: zyskRecznyNotatka,
    goods: [
      GoodItem(
        id: id.hashCode,
        truckId: id,
        towar: 'Pomidor',
        iloscPalet: '12',
        iloscKg: '5000',
        iloscOpakowan: '1000',
        cenaPl: '8.00',
        cenaOpakowanie: '40.00',
        cenaSprzedazy: cenaSprzedazy,
        cenaSprzedazyJednostka: 'kg',
      ),
    ],
  );
}

void main() {
  group('Manual profit model, backup, and calculation', () {
    test('Truck model & SyncConfigStore preserve zysk_reczny and note', () {
      final original = _makeTruck(
        zyskReczny: '-3450.25',
        zyskRecznyNotatka: 'Rozliczenie wspólne A-31 i A-32',
      );

      final json = SyncConfigStore.truckToBackupJson(original);
      expect(json['zysk_reczny'], '-3450.25');
      expect(json['zysk_reczny_notatka'], 'Rozliczenie wspólne A-31 i A-32');

      final restored = SyncConfigStore.truckFromBackupJson(json);
      expect(restored.zyskReczny, '-3450.25');
      expect(restored.zyskRecznyNotatka, 'Rozliczenie wspólne A-31 i A-32');
      expect(truckDataEquals(original, restored), isTrue);

      final mutated = restored.withColumnValue('zysk_reczny', '1200.00');
      expect(mutated.zyskReczny, '1200.00');
      expect(truckDataEquals(original, mutated), isFalse);
    });

    test('resolveTruckManualProfitPln distinguishes unset, zero, negative, and positive', () {
      expect(resolveTruckManualProfitPln(_makeTruck(zyskReczny: '')), isNull);
      expect(resolveTruckManualProfitPln(_makeTruck(zyskReczny: '   ')), isNull);
      expect(resolveTruckManualProfitPln(_makeTruck(zyskReczny: '0')), 0.0);
      expect(resolveTruckManualProfitPln(_makeTruck(zyskReczny: '0,00')), 0.0);
      expect(
        resolveTruckManualProfitPln(_makeTruck(zyskReczny: '-2500,50')),
        closeTo(-2500.50, 0.001),
      );
      expect(
        resolveTruckManualProfitPln(_makeTruck(zyskReczny: '12345.67')),
        closeTo(12345.67, 0.001),
      );
    });

    test('calculateTruckProfit overrides totalProfitPln while preserving calculatedProfitPln', () {
      // Calculated profit: (10 - 8) * 5000 = +10 000 zł
      final autoTruck = _makeTruck();
      final autoRes = calculateTruckProfitFromSaved(autoTruck);
      expect(autoRes.hasManualProfit, isFalse);
      expect(autoRes.calculatedProfitPln, closeTo(10000.0, 0.01));
      expect(autoRes.totalProfitPln, closeTo(10000.0, 0.01));

      final manualTruck = _makeTruck(
        zyskReczny: '-1500.00',
        zyskRecznyNotatka: 'Reklamacja końcowa',
      );
      final manualRes = calculateTruckProfitFromSaved(manualTruck);
      expect(manualRes.hasManualProfit, isTrue);
      expect(manualRes.hasCalculatedGoods, isTrue);
      expect(manualRes.calculatedProfitPln, closeTo(10000.0, 0.01));
      expect(manualRes.manualProfitPln, closeTo(-1500.0, 0.01));
      expect(manualRes.totalProfitPln, closeTo(-1500.0, 0.01));
      expect(manualRes.isProfitable, isFalse);
      expect(manualRes.manualProfitNotatka, 'Reklamacja końcowa');

      // Manual-only truck with no selling price entered is still considered calculated.
      final manualOnlyTruck = _makeTruck(
        cenaSprzedazy: '',
        zyskReczny: '0.00',
        zyskRecznyNotatka: 'Rozliczone na zero',
      );
      final manualOnlyRes = calculateTruckProfitFromSaved(manualOnlyTruck);
      expect(manualOnlyRes.hasManualProfit, isTrue);
      expect(manualOnlyRes.hasCalculatedGoods, isFalse);
      expect(manualOnlyRes.hasAnyCalculated, isTrue);
      expect(manualOnlyRes.totalProfitPln, 0.0);
    });

    test('buildProfitSummaryReport uses manual profit as main profit across entries, KPIs, suppliers, and months', () {
      final trucks = [
        // Calculated +10 000 zł, overridden manually to -2 000 zł
        _makeTruck(
          id: 'A-31',
          dostawca: 'Globus',
          zyskReczny: '-2000.00',
          zyskRecznyNotatka: 'Korekta z faktury zbiorczej',
          dataRozladunku: DateTime(2026, 12, 6),
        ),
        // Regular calculated +10 000 zł
        _makeTruck(
          id: 'A-32',
          dostawca: 'Globus',
          dataRozladunku: DateTime(2026, 12, 10),
        ),
        // Manual-only truck without selling prices (+5 000 zł)
        _makeTruck(
          id: 'A-33',
          dostawca: 'Konfrut',
          cenaSprzedazy: '',
          zyskReczny: '5000.00',
          zyskRecznyNotatka: 'Rozliczenie ręczne bez cen PZ',
          dataRozladunku: DateTime(2026, 11, 20),
        ),
      ];

      final report = buildProfitSummaryReport(trucks: trucks);
      expect(report.truckCount, 3);
      // Total profit: -2 000 + 10 000 + 5 000 = +13 000 zł
      expect(report.totalProfitPln, closeTo(13000.0, 0.01));
      expect(report.profitableTruckCount, 2);
      expect(report.lossTruckCount, 1);

      final a31 = report.entries.firstWhere((e) => e.truck.id == 'A-31');
      expect(a31.hasManualProfit, isTrue);
      expect(a31.totalProfitPln, closeTo(-2000.0, 0.01));
      expect(a31.calculatedProfitPln, closeTo(10000.0, 0.01));
      expect(a31.manualProfitNotatka, 'Korekta z faktury zbiorczej');

      final globus = report.bySupplier.firstWhere((s) => s.label == 'Globus');
      expect(globus.profitPln, closeTo(8000.0, 0.01));
      expect(globus.profitableCount, 1);
      expect(globus.lossCount, 1);

      final dec = report.byMonth.firstWhere(
        (m) => m.monthKey == const ProfitMonthKey(2026, 12),
      );
      expect(dec.profitPln, closeTo(8000.0, 0.01));

      final nov = report.byMonth.firstWhere(
        (m) => m.monthKey == const ProfitMonthKey(2026, 11),
      );
      expect(nov.profitPln, closeTo(5000.0, 0.01));
    });
  });

  group('Manual profit UI widgets', () {
    testWidgets(
      'ProfitPage shows only calculated profit when unset, then shows manual profit + description and greys out calculated profit when set',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        String? savedTruckId;
        String? savedAmount;
        String? savedNote;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ProfitPage(
                trucksOverride: [_makeTruck(id: 'A-31')],
                todayOverride: DateTime(2026, 12, 6),
                onSaveManualProfitOverride: (truckId, amount, note) async {
                  savedTruckId = truckId;
                  savedAmount = amount;
                  savedNote = note;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially no manual profit -> only calculated profit is shown.
        expect(find.text('ZYSK NA AUCIE'), findsOneWidget);
        expect(find.text('+10 000,00 zł'), findsWidgets);
        expect(find.text('ZYSK RĘCZNY'), findsNothing);
        expect(find.text('STRATA RĘCZNA'), findsNothing);
        expect(find.byKey(const ValueKey('muted_calculated_profit_chip')), findsNothing);

        // Open manual profit dialog and enter a negative manual profit + reason.
        await tester.tap(find.text('Zysk ręczny'));
        await tester.pumpAndSettle();

        expect(find.text('Zysk ręczny auta A-31'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Zysk ręczny'),
          '-2500,50',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Krótki opis / powód'),
          'Wspólne rozliczenie z A-32',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Zapisz'));
        await tester.pumpAndSettle();

        expect(savedTruckId, 'A-31');
        expect(savedAmount, '-2500.50');
        expect(savedNote, 'Wspólne rozliczenie z A-32');

        // Manual negative profit & note are now prominent in orange manual-loss
        // colors; calculated profit is greyed out.
        expect(find.text('STRATA RĘCZNA'), findsOneWidget);
        expect(find.text('-2 500,50 zł'), findsOneWidget);
        final manualProfitText =
            tester.widget<Text>(find.text('-2 500,50 zł'));
        final sem = AppSemanticColors.of(
          tester.element(find.text('-2 500,50 zł')),
        );
        expect(manualProfitText.style?.color, sem.onManualLossContainer);
        expect(find.text('Wspólne rozliczenie z A-32'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('muted_calculated_profit_chip')),
          findsOneWidget,
        );
        expect(find.text('Wyliczony ze śr. ceny'), findsOneWidget);

        // Remove manual profit -> reverts back to calculated only.
        await tester.tap(find.text('Zysk ręczny'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Usuń ręczny'));
        await tester.pumpAndSettle();

        expect(savedAmount, '');
        expect(savedNote, '');
        expect(find.text('ZYSK NA AUCIE'), findsOneWidget);
        expect(find.text('STRATA RĘCZNA'), findsNothing);
        expect(
          find.byKey(const ValueKey('muted_calculated_profit_chip')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'ProfitSummaryPage shows manual profit as main profit, displays hand icon tooltip with reason, and navigates to Zysk on click',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        AppNavigationController.instance.selectTab(AppTabIndex.profitSummary);
        AppNavigationController.instance.takePendingProfitTruckId();

        final trucks = [
          _makeTruck(
            id: 'A-31',
            dostawca: 'Globus',
            zyskReczny: '4200.00',
            zyskRecznyNotatka: 'Ręczne rozliczenie partii łączonej',
          ),
          _makeTruck(
            id: 'A-32',
            dostawca: 'Konfrut',
          ),
          _makeTruck(
            id: 'A-33',
            dostawca: 'Citrus',
            zyskReczny: '-1200.00',
            zyskRecznyNotatka: 'Strata ręczna po reklamacji',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ProfitSummaryPage(trucksOverride: trucks),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Main KPI total: +4 200 + +10 000 - 1 200 = +13 000,00 zł.
        // A-31 (+4 200) uses light-blue info color; A-33 (-1 200) uses orange manual-loss color.
        expect(find.text('+13 000,00 zł'), findsOneWidget);
        expect(find.text('+4 200,00 zł'), findsOneWidget);
        expect(find.text('-1 200,00 zł'), findsOneWidget);
        final summarySem = AppSemanticColors.of(
          tester.element(find.text('+4 200,00 zł')),
        );
        expect(
          tester.widget<Text>(find.text('+4 200,00 zł')).style?.color,
          summarySem.onInfoContainer,
        );
        expect(
          tester.widget<Text>(find.text('-1 200,00 zł')).style?.color,
          summarySem.onManualLossContainer,
        );

        // Hand icon appears ONLY on A-31, not A-32.
        final handBadge = find.byKey(const ValueKey('manual_profit_hand_A-31'));
        expect(handBadge, findsOneWidget);
        expect(
          find.byKey(const ValueKey('manual_profit_hand_A-32')),
          findsNothing,
        );

        // Tooltip contains the manual profit reason.
        final tooltipFinder = find.ancestor(
          of: handBadge,
          matching: find.byType(Tooltip),
        );
        final tooltip = tester.widget<Tooltip>(tooltipFinder.first);
        expect(
          tooltip.message,
          contains('Ręczne rozliczenie partii łączonej'),
        );

        // Clicking the hand icon opens tab Zysk focused on A-31.
        await tester.tap(handBadge);
        await tester.pumpAndSettle();

        expect(
          AppNavigationController.instance.selectedIndex,
          AppTabIndex.profit,
        );
        expect(
          AppNavigationController.instance.takePendingProfitTruckId(),
          'A-31',
        );
      },
    );
  });
}
