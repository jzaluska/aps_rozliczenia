import 'package:aps_rozliczenia/dialogs/quick_jump_dialog.dart';
import 'package:aps_rozliczenia/dialogs/save_pz_to_truck_dialog.dart';
import 'package:aps_rozliczenia/dialogs/show_truck.dart';
import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/panel.dart';
import 'package:aps_rozliczenia/pages/prices.dart';
import 'package:aps_rozliczenia/pages/trucks.dart';
import 'package:aps_rozliczenia/services/symfonia_pz_service.dart';
import 'package:aps_rozliczenia/state/app_navigation.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/state/pz_list_repository.dart';
import 'package:aps_rozliczenia/state/truck_repository.dart';
import 'package:aps_rozliczenia/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FlakySymfoniaClient implements SymfoniaPzClient {
  int attemptCount = 0;
  bool shouldFail = true;

  @override
  Future<SymfoniaOdbcConfig> loadConfig() async => const SymfoniaOdbcConfig();

  @override
  Future<void> saveConfig(SymfoniaOdbcConfig config) async {}

  @override
  Future<SymfoniaAutocompleteData> fetchAutocompleteLists({
    String? season,
    SymfoniaOdbcConfig? config,
  }) async {
    attemptCount++;
    if (shouldFail) {
      throw StateError('Tymczasowy błąd połączenia ODBC');
    }
    return const SymfoniaAutocompleteData(
      pzItems: [
        SymfoniaPzItem(kod: '292/12/26/PZ', dostawca: 'Akan', opis: 'A-21'),
      ],
    );
  }

  @override
  Future<SymfoniaPzDetails> fetchPzDetails(
    String pz, {
    SymfoniaOdbcConfig? config,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<SymfoniaMultiPzDetails> fetchMultiPzDetails(
    List<String> pzCodes, {
    SymfoniaOdbcConfig? config,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<SymfoniaPzItem?> findPzBySequenceNumber(
    int sequenceNumber, {
    String? preferredYearSuffix,
    String? season,
    SymfoniaOdbcConfig? config,
  }) async =>
      null;

  @override
  Future<SymfoniaPzFetchResult> fetchPzSalesData({
    required String pz,
    required String towar,
    SymfoniaOdbcConfig? config,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<SymfoniaPzFetchResult> fetchMultiPzSalesData({
    required List<String> pzCodes,
    required String towar,
    SymfoniaOdbcConfig? config,
  }) {
    throw UnimplementedError();
  }
}

List<Truck> _sampleTrucks() => [
      Truck(
        id: 'A-21',
        dataZaladunku: DateTime(2026, 12, 8),
        dataRozladunku: DateTime(2026, 12, 11),
        dostawca: 'Akan',
        firmaTransportowa: 'Trans-Fruit',
        nrRejAuta: 'WA 12345',
        dok: true,
        sad: true,
        zc299291: false,
        fvZaTransport: 'FV/21/2026',
        goods: const [
          GoodItem(
            id: 1,
            truckId: 'A-21',
            towar: 'Cytryna Meyer',
            iloscPalet: '10',
            iloscOpakowan: '500',
            iloscKg: '7500',
            cena: '1.25',
            cenaPl: '6.10',
            cenaOpakowanie: '91.50',
          ),
        ],
      ),
      Truck(
        id: 'A-22',
        dataZaladunku: DateTime(2026, 12, 9),
        dataRozladunku: DateTime(2026, 12, 12),
        dostawca: 'Globus',
        dok: true,
        sad: false,
        fvZaTransport: '',
        goods: const [
          GoodItem(
            id: 2,
            truckId: 'A-22',
            towar: 'Grejpfrut',
            iloscPalet: '12',
            iloscOpakowan: '50',
            iloscKg: '1000',
            cena: '1.40',
          ),
        ],
      ),
    ];

void main() {
  group('AppSettingsController split ratio & per-table layout presets', () {
    test('clamps panelSplitRatio within 0.24..0.72 and isolates per-table presets',
        () async {
      final settings = AppSettingsController(persistToDisk: false);
      addTearDown(settings.dispose);

      expect(settings.panelSplitRatio, AppSettingsController.defaultPanelSplitRatio);

      await settings.setPanelSplitRatio(0.05);
      expect(settings.panelSplitRatio, AppSettingsController.minPanelSplitRatio);

      await settings.setPanelSplitRatio(0.95);
      expect(settings.panelSplitRatio, AppSettingsController.maxPanelSplitRatio);

      await settings.setPanelSplitRatio(0.58);
      expect(settings.panelSplitRatio, closeTo(0.58, 0.0001));

      expect(settings.tablePresetFor('trucks'), TableLayoutPreset.fitContent);
      expect(settings.tablePresetFor('prices'), TableLayoutPreset.fitContent);

      await settings.setTablePresetFor('trucks', TableLayoutPreset.wide);
      await settings.setTablePresetFor('prices', TableLayoutPreset.fitScreen);

      expect(settings.tablePresetFor('trucks'), TableLayoutPreset.wide);
      expect(settings.tablePresetFor('prices'), TableLayoutPreset.fitScreen);
    });
  });

  group('PanelWidget split handle & themed Polish calendar header', () {
    testWidgets(
        'dragging split handle updates ratio, hides legend/expand bar, and uses Polish calendar controls',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      TruckRepository.instance.setTestState(
        trucks: _sampleTrucks(),
        hasLoadedOnce: true,
      );
      addTearDown(
        () => TruckRepository.instance.setTestState(
          trucks: const [],
          hasLoadedOnce: false,
        ),
      );
      addTearDown(AppNavigationController.instance.reset);

      final settings = AppSettingsController(persistToDisk: false);
      addTearDown(settings.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PanelWidget(settingsController: settings),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialRatio = settings.panelSplitRatio;
      final handleFinder = find.byKey(const ValueKey('panel_split_handle'));
      expect(handleFinder, findsOneWidget);

      await tester.drag(handleFinder, const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(settings.panelSplitRatio, greaterThan(initialRatio));

      final prevFinder = find.byTooltip('Poprzedni miesiąc');
      final monthPickerFinder =
          find.byKey(const ValueKey('calendar_month_picker_button'));
      final nextFinder = find.byTooltip('Następny miesiąc');

      expect(find.text('Powiększ kalendarz'), findsNothing);
      expect(find.text('Today'), findsNothing);
      expect(find.text('Dziś'), findsNothing);
      expect(find.byIcon(Icons.arrow_drop_down_rounded), findsNothing);
      expect(prevFinder, findsOneWidget);
      expect(monthPickerFinder, findsOneWidget);
      expect(nextFinder, findsOneWidget);

      expect(
        tester.getCenter(prevFinder).dx,
        lessThan(tester.getCenter(monthPickerFinder).dx),
      );
      expect(
        tester.getCenter(monthPickerFinder).dx,
        lessThan(tester.getCenter(nextFinder).dx),
      );

      await tester.tap(monthPickerFinder);
      await tester.pumpAndSettle();
      expect(find.text('Wybierz miesiąc'), findsOneWidget);
      expect(find.text('Grudzień'), findsOneWidget);

      await tester.tap(find.text('Anuluj'));
      await tester.pumpAndSettle();
    });
  });

  group('CustomDataTable presets, narrow bool columns & Zakup columns', () {
    testWidgets(
        'TruckPricesPage displays Opak. & Kg without filters and TrucksPage switches presets',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      TruckRepository.instance.setTestState(
        trucks: _sampleTrucks(),
        hasLoadedOnce: true,
      );
      addTearDown(
        () => TruckRepository.instance.setTestState(
          trucks: const [],
          hasLoadedOnce: false,
        ),
      );
      addTearDown(AppNavigationController.instance.reset);

      final settings = AppSettingsController(persistToDisk: false);
      addTearDown(settings.dispose);

      // 1. Zakup page shows Opak. & Kg instead of Nr rej auta, with no status filter chips
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TruckPricesPage(settingsController: settings),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Zakup i kalkulacja cen'), findsOneWidget);
      expect(find.text('Opak.'), findsOneWidget);
      expect(find.text('Kg'), findsOneWidget);
      expect(find.text('Nr rej auta'), findsNothing);
      expect(find.text('W drodze'), findsNothing);
      expect(find.text('Brak dok.'), findsNothing);
      expect(find.text('Brak FV'), findsNothing);

      // 2. Auta page exposes the 3 layout presets and keeps boolean columns compact
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrucksPage(settingsController: settings),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Do ekranu'), findsOneWidget);
      expect(find.text('Do treści'), findsOneWidget);
      expect(find.text('Szeroki'), findsOneWidget);

      await tester.tap(find.text('Szeroki'));
      await tester.pumpAndSettle();
      expect(settings.tablePresetFor('trucks'), TableLayoutPreset.wide);

      await tester.tap(find.text('Do ekranu'));
      await tester.pumpAndSettle();
      expect(settings.tablePresetFor('trucks'), TableLayoutPreset.fitScreen);

      final sadHeaderSize = tester.getSize(find.text('SAD'));
      expect(sadHeaderSize.width, lessThanOrEqualTo(70.0));

      expect(find.text('Dojechało'), findsOneWidget);
      final arrivedHeaderSize = tester.getSize(find.text('Dojechało'));
      expect(arrivedHeaderSize.width, lessThanOrEqualTo(90.0));

      expect(find.text('Anuluj / Usuń'), findsOneWidget);
      final actionButton = find.byTooltip('Anuluj lub usuń auto A-21');
      final actionIcon = tester.widget<Icon>(
        find.descendant(
          of: actionButton,
          matching: find.byIcon(Icons.cancel_outlined),
        ),
      );
      expect(
        actionIcon.color,
        Theme.of(tester.element(actionButton)).colorScheme.error,
      );
      await tester.ensureVisible(actionButton);
      await tester.tap(actionButton);
      await tester.pumpAndSettle();

      expect(find.text('Akcja dla auta A-21'), findsOneWidget);
      expect(find.text('Anuluj auto'), findsOneWidget);
      expect(find.text('Usuń trwale z bazy'), findsOneWidget);

      await tester.tap(find.text('Usuń trwale z bazy'));
      await tester.pumpAndSettle();
      expect(find.text('Usunąć auto A-21?'), findsOneWidget);
      expect(find.text('Usuń auto'), findsOneWidget);

      await tester.tap(find.text('Wróć'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zamknij'));
      await tester.pumpAndSettle();
    });
  });

  group('Symfonia SQL relative naming & PzListRepository startup delay/retry', () {
    test('multi-PZ queries use relative HM.TW without hardcoded Symfonia4 prefix',
        () {
      final goodsSql =
          SymfoniaPzService.buildMultiPzGoodsSqlForTest(['292/12/26/PZ']);
      final qtySql = SymfoniaPzService.buildMultiPzQuantitySqlForTest(
        ['292/12/26/PZ'],
        'Cytryna Meyer',
      );

      expect(goodsSql, contains('JOIN HM.TW'));
      expect(goodsSql, isNot(contains('Symfonia4')));

      expect(
        qtySql,
        contains("WHERE idtw IN (SELECT id FROM HM.TW WHERE kod = 'Cytryna Meyer')"),
      );
      expect(qtySql, isNot(contains('Symfonia4')));
    });

    test('ensureLoaded respects initialDelay, auto-retries after error, and clears cache cleanly',
        () async {
      final client = _FlakySymfoniaClient();
      final repo = PzListRepository(client: client);
      addTearDown(repo.dispose);

      // 1. Initial load waits for initialDelay before querying ODBC
      final delayedLoad = repo.ensureLoaded(
        initialDelay: const Duration(milliseconds: 60),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(client.attemptCount, 0);

      await delayedLoad;
      expect(client.attemptCount, 1);
      expect(repo.hasLoadedOnce, isFalse);
      expect(repo.error, isNotNull);

      // 2. Next ensureLoaded() auto-retries because prior load never succeeded
      client.shouldFail = false;
      await repo.ensureLoaded();
      expect(client.attemptCount, 2);
      expect(repo.hasLoadedOnce, isTrue);
      expect(repo.error, isNull);
      expect(repo.pzItems.length, 1);

      // 3. Subsequent ensureLoaded() without force uses cached result
      await repo.ensureLoaded();
      expect(client.attemptCount, 2);

      // 4. clearConfigAndCache resets items, errors, and query cache
      repo.cacheDetails(
        ['292/12/26/PZ'],
        const SymfoniaMultiPzDetails(
          pzCodes: ['292/12/26/PZ'],
          headers: [],
          goods: ['Cytryna'],
        ),
      );
      repo.clearConfigAndCache();
      expect(repo.pzItems, isEmpty);
      expect(repo.hasLoadedOnce, isFalse);
      expect(repo.error, isNull);
      expect(repo.getCachedDetails(['292/12/26/PZ']), isNull);
    });
  });

  group('SavePzToTruckDialog pricing unit package mismatch warning', () {
    testWidgets('shows red package mismatch only in zł/op. mode, not in zł/kg mode',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SavePzToTruckDialog(
              trucks: [_sampleTrucks()[1]],
              pz: '295/12/26/PZ',
              pzDescriptions: const ['A-22'],
              symfoniaTowar: 'Grejpfrut',
              calculatedAverage: 8.50,
              calculatedQuantity: 100,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final grejpfrutFinder = find.text('Grejpfrut');
      await tester.ensureVisible(grejpfrutFinder);
      await tester.tap(grejpfrutFinder);
      await tester.pumpAndSettle();

      // Default is zł/kg -> 50 op. vs 100 must NOT render red mismatch Text widget
      expect(find.text('50 op.'), findsNothing);

      // Switch to zł/op. -> 50 op. mismatch highlights in theme error color
      final perOpFinder = find.text('zł/op.');
      await tester.ensureVisible(perOpFinder);
      await tester.tap(perOpFinder);
      await tester.pumpAndSettle();

      final mismatchText = tester.widget<Text>(find.text('50 op.'));
      final scheme = Theme.of(tester.element(find.byType(SavePzToTruckDialog)))
          .colorScheme;
      expect(mismatchText.style?.color, scheme.error);
      expect(mismatchText.style?.fontWeight, FontWeight.w700);
    });
  });

  group('Formatters, paste normalization & next truck ID suggestion', () {
    test('formatDecimal avoids -0,00 and dates use DD.MM.YYYY dot format', () {
      expect(AppFormatters.formatDecimal(-0.0001), '0,00');
      expect(AppFormatters.formatDecimal(-0.0049), '0,00');
      expect(AppFormatters.formatDecimal(-12.34), '-12,34');
      expect(AppFormatters.formatDate(DateTime(2026, 12, 8)), '08.12.2026');
      expect(
        AppFormatters.formatCellValue('data_rozladunku', '2026-12-08'),
        '08.12.2026',
      );

      const formatter = NumberInputFormatter();
      final result = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '1 234,50',
          selection: TextSelection.collapsed(offset: 8),
        ),
      );
      expect(result.text, '1234,50'.replaceAll(',', '.'));
      expect(result.selection, const TextSelection.collapsed(offset: 7));
    });

    test('suggestNextTruckId increments sequential prefix cleanly', () {
      expect(suggestNextTruckId(const []), 'A-1');
      expect(
        suggestNextTruckId(const [
          Truck(id: 'A-21'),
          Truck(id: 'A-22'),
        ]),
        'A-23',
      );
      expect(
        suggestNextTruckId(const [
          Truck(id: 'A-28A'),
          Truck(id: 'A-28B'),
        ]),
        'A-29',
      );
    });
  });

  group('QuickJumpDialog & ShowTruckDialog enhancements', () {
    testWidgets('QuickJumpDialog filters trucks by ID and supplier cleanly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuickJumpDialog(
              trucksOverride: _sampleTrucks(),
              pzItemsOverride: const [
                SymfoniaPzItem(
                  kod: '299/12/26/PZ',
                  dostawca: 'Akan',
                  opis: 'A-21',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('A-21'), findsOneWidget);
      expect(find.text('A-22'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Szukaj auta lub dokumentu PZ...'),
        'Globus',
      );
      await tester.pumpAndSettle();

      expect(find.text('A-22'), findsOneWidget);
      expect(find.text('A-21'), findsNothing);
    });

    testWidgets(
        'ShowTruckDialog updates header status pill live when FV za transport, documents, and dojechalo change',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const truck = Truck(
        id: 'A-10',
        dostawca: 'Akan',
        dok: true,
        fvZaTransport: '',
        sad: false,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ShowTruckDialog(
              truckId: 'A-10',
              truckOverride: truck,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Dokumenty'), findsOneWidget);
      expect(find.text('Dokumenty (Dok)'), findsNothing);
      expect(find.text('Dojechało'), findsOneWidget);
      expect(find.text('Brak FV za transport'), findsOneWidget);
      expect(find.text('Gotowe, w drodze'), findsNothing);
      expect(find.text('Auto anulowane'), findsNothing);
      expect(find.text('Anuluj auto'), findsNothing);

      final dokY = tester.getCenter(find.text('Dokumenty')).dy;
      final sadY = tester.getCenter(find.text('Odprawa SAD')).dy;
      final zcY = tester.getCenter(find.text('ZC 299/291')).dy;
      final arrivedY = tester.getCenter(find.text('Dojechało')).dy;
      expect((sadY - dokY).abs(), lessThan(2.0));
      expect((zcY - dokY).abs(), lessThan(2.0));
      expect((arrivedY - dokY).abs(), lessThan(2.0));

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Numer FV za transport'),
        'FV/2026/01',
      );
      await tester.pumpAndSettle();

      expect(find.text('Gotowe, w drodze'), findsOneWidget);
      expect(find.text('Brak FV za transport'), findsNothing);

      // Completing SAD + ZC without Dojechało keeps the truck in transit.
      final sadPill = find.text('Odprawa SAD');
      await tester.ensureVisible(sadPill);
      await tester.tap(sadPill);
      await tester.pumpAndSettle();

      final zcPill = find.text('ZC 299/291');
      await tester.ensureVisible(zcPill);
      await tester.tap(zcPill);
      await tester.pumpAndSettle();

      expect(find.text('Gotowe, w drodze'), findsOneWidget);
      expect(find.text('Zakończone'), findsNothing);

      // Marking Dojechało transitions status live to Zakończone and toggling off reverts it.
      final arrivedPill = find.text('Dojechało');
      await tester.ensureVisible(arrivedPill);
      await tester.tap(arrivedPill);
      await tester.pumpAndSettle();

      expect(find.text('Zakończone'), findsOneWidget);
      expect(find.text('Gotowe, w drodze'), findsNothing);

      await tester.ensureVisible(arrivedPill);
      await tester.tap(arrivedPill);
      await tester.pumpAndSettle();

      expect(find.text('Gotowe, w drodze'), findsOneWidget);
      expect(find.text('Zakończone'), findsNothing);
    });
  });
}
