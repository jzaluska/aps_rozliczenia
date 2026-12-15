import 'dart:async';

import 'package:aps_rozliczenia/main.dart';
import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/active_prices_page.dart';
import 'package:aps_rozliczenia/pages/panel.dart';
import 'package:aps_rozliczenia/pages/profit_page.dart';
import 'package:aps_rozliczenia/pages/profit_summary_page.dart';
import 'package:aps_rozliczenia/pages/pz_page.dart';
import 'package:aps_rozliczenia/services/database_service.dart';
import 'package:aps_rozliczenia/services/symfonia_pz_service.dart';
import 'package:aps_rozliczenia/state/app_navigation.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/state/pz_list_repository.dart';
import 'package:aps_rozliczenia/state/truck_repository.dart';
import 'package:aps_rozliczenia/utils/formatters.dart';
import 'package:aps_rozliczenia/utils/pz_calculator.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeDatabaseService implements DatabaseService {
  int fetchCount = 0;
  int updateTruckCount = 0;
  int updateGoodCount = 0;
  List<Truck> nextTrucks = const [];
  Object? nextError;
  Object? nextUpdateError;
  Completer<void>? fetchGate;
  Completer<void>? updateGate;

  @override
  Future<List<Truck>> fetchAllTrucks({String? season}) async {
    fetchCount++;
    final gate = fetchGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (nextError != null) {
      throw nextError!;
    }
    return nextTrucks;
  }

  @override
  Future<List<String>> fetchSeasons() async => const [];

  @override
  Future<void> createSeason(String season) async {}

  @override
  Future<void> updateTruckField(
    String truckId,
    String columnName,
    dynamic value, {
    String? season,
  }) async {
    updateTruckCount++;
    final gate = updateGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (nextUpdateError != null) {
      throw nextUpdateError!;
    }
  }

  @override
  Future<void> updateGoodField(
    int goodId,
    String columnName,
    dynamic value,
  ) async {
    updateGoodCount++;
    final gate = updateGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (nextUpdateError != null) {
      throw nextUpdateError!;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DelayedSymfoniaClient implements SymfoniaPzClient {
  _DelayedSymfoniaClient({
    required this.detailsGate,
    required this.salesGate,
  });

  final Completer<void> detailsGate;
  final Completer<void> salesGate;

  @override
  Future<SymfoniaOdbcConfig> loadConfig() async => const SymfoniaOdbcConfig();

  @override
  Future<void> saveConfig(SymfoniaOdbcConfig config) async {}

  @override
  Future<SymfoniaAutocompleteData> fetchAutocompleteLists({
    String? season,
    SymfoniaOdbcConfig? config,
  }) async {
    return const SymfoniaAutocompleteData(
      pzItems: [
        SymfoniaPzItem(kod: '292/12/26/PZ', dostawca: 'Akan', opis: 'A-23'),
        SymfoniaPzItem(kod: '301/12/26/PZ', dostawca: 'Globus', opis: 'A-21A'),
        SymfoniaPzItem(kod: '302/12/26/PZ', dostawca: 'Globus', opis: 'A-21B'),
      ],
    );
  }

  @override
  Future<SymfoniaPzDetails> fetchPzDetails(
    String pz, {
    SymfoniaOdbcConfig? config,
  }) async {
    final multi = await fetchMultiPzDetails([pz], config: config);
    return SymfoniaPzDetails(
      pz: pz,
      dostawca: multi.headers.first.dostawca,
      opis: multi.headers.first.opis,
      goods: multi.goods,
    );
  }

  @override
  Future<SymfoniaMultiPzDetails> fetchMultiPzDetails(
    List<String> pzCodes, {
    SymfoniaOdbcConfig? config,
  }) async {
    await detailsGate.future;
    return SymfoniaMultiPzDetails(
      pzCodes: pzCodes,
      headers: const [
        SymfoniaPzItem(kod: '292/12/26/PZ', dostawca: 'Akan', opis: 'A-23'),
      ],
      goods: const ['Cytryna Meyer'],
    );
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
    return fetchMultiPzSalesData(pzCodes: [pz], towar: towar, config: config);
  }

  @override
  Future<SymfoniaPzFetchResult> fetchMultiPzSalesData({
    required List<String> pzCodes,
    required String towar,
    SymfoniaOdbcConfig? config,
  }) async {
    await salesGate.future;
    return SymfoniaPzFetchResult(
      pz: pzCodes.join(', '),
      towar: towar,
      totalPzQuantity: 100,
      rows: const [
        PzSaleRow(
          index: 0,
          wz: '7122/12/26/WZ',
          towar: 'Cytryna Meyer',
          data: '2026-12-09',
          iloscFv: 100,
          iloscPz: 100,
          cena: 12.50,
        ),
      ],
    );
  }
}

void main() {
  group('trucksDataEquals deep value comparison', () {
    Truck buildTruck({
      String id = 'A-10',
      String dostawca = 'Akan',
      String cenaSprzedazy = '10.00',
      bool dojechalo = false,
    }) {
      return Truck(
        id: id,
        dataZaladunku: DateTime(2026, 12, 1),
        dostawca: dostawca,
        dok: true,
        dojechalo: dojechalo,
        goods: [
          GoodItem(
            id: 1,
            truckId: id,
            towar: 'Cytryna',
            iloscOpakowan: '100',
            cenaSprzedazy: cenaSprzedazy,
          ),
        ],
      );
    }

    test('returns true for equal lists with distinct object instances', () {
      expect(trucksDataEquals([buildTruck()], [buildTruck()]), isTrue);
    });

    test('detects truck-level and good-level field mutations', () {
      expect(
        trucksDataEquals(
          [buildTruck(dostawca: 'Akan')],
          [buildTruck(dostawca: 'Konfrut')],
        ),
        isFalse,
      );
      expect(
        trucksDataEquals(
          [buildTruck(dojechalo: false)],
          [buildTruck(dojechalo: true)],
        ),
        isFalse,
      );
      expect(
        trucksDataEquals(
          [buildTruck(cenaSprzedazy: '10.00')],
          [buildTruck(cenaSprzedazy: '11.50')],
        ),
        isFalse,
      );
      expect(
        trucksDataEquals([buildTruck()], [buildTruck(), buildTruck(id: 'A-11')]),
        isFalse,
      );
    });
  });

  group('TruckRepository async loading, optimistic updates & findByPz', () {
    test('deduplicates concurrent loadTrucks() calls into a single DB query', () async {
      final db = _FakeDatabaseService();
      final gate = Completer<void>();
      db.fetchGate = gate;
      db.nextTrucks = const [Truck(id: 'A-1', dostawca: 'Akan')];

      final repo = TruckRepository(db: db);
      addTearDown(repo.dispose);

      final f1 = repo.loadTrucks();
      final f2 = repo.loadTrucks();
      gate.complete();
      await Future.wait([f1, f2]);

      expect(db.fetchCount, 1);
      expect(repo.trucks.length, 1);
      expect(repo.hasLoadedOnce, isTrue);
      expect(repo.lastSyncedAt, isNotNull);
    });

    test('checkForUpdatesInBackground skips notifications when data is unchanged and notifies on diff', () async {
      final db = _FakeDatabaseService();
      db.nextTrucks = const [
        Truck(
          id: 'A-1',
          dostawca: 'Akan',
          goods: [GoodItem(id: 10, truckId: 'A-1', towar: 'Cytryna', cenaSprzedazy: '8.50')],
        ),
      ];

      final repo = TruckRepository(db: db);
      addTearDown(repo.dispose);
      await repo.loadTrucks();

      var notifications = 0;
      repo.addListener(() => notifications++);

      // 1. Identical data returned -> 0 notifications, returns false
      db.nextTrucks = const [
        Truck(
          id: 'A-1',
          dostawca: 'Akan',
          goods: [GoodItem(id: 10, truckId: 'A-1', towar: 'Cytryna', cenaSprzedazy: '8.50')],
        ),
      ];
      final changed1 = await repo.checkForUpdatesInBackground();
      expect(changed1, isFalse);
      expect(notifications, 0);
      expect(repo.isLoading, isFalse);

      // 2. Transient DB error -> preserves cached trucks, 0 notifications
      db.nextError = StateError('Temporary timeout');
      final changedOnErr = await repo.checkForUpdatesInBackground();
      expect(changedOnErr, isFalse);
      expect(notifications, 0);
      expect(repo.trucks.length, 1);
      expect(repo.error, isNull);

      // 3. Real data change (new selling price) -> 1 notification, updated cache
      db.nextError = null;
      db.nextTrucks = const [
        Truck(
          id: 'A-1',
          dostawca: 'Akan',
          goods: [GoodItem(id: 10, truckId: 'A-1', towar: 'Cytryna', cenaSprzedazy: '9.25')],
        ),
      ];
      final changed2 = await repo.checkForUpdatesInBackground();
      expect(changed2, isTrue);
      expect(notifications, 1);
      expect(repo.trucks.first.goods.first.cenaSprzedazy, '9.25');
    });

    test('updateTruckField and updateGoodField apply optimistically and roll back on DB error', () async {
      final db = _FakeDatabaseService();
      db.nextTrucks = const [
        Truck(
          id: 'A-5',
          dostawca: 'Akan',
          dok: false,
          goods: [
            GoodItem(id: 77, truckId: 'A-5', towar: 'Cytryna', cena: '1.20'),
          ],
        ),
      ];

      final repo = TruckRepository(db: db);
      addTearDown(repo.dispose);
      await repo.loadTrucks();
      expect(db.fetchCount, 1);

      // 1. Optimistic truck field update takes effect immediately before DB completes
      final truckGate = Completer<void>();
      db.updateGate = truckGate;
      final truckFuture = repo.updateTruckField('A-5', 'dok', '1');
      expect(repo.findById('A-5')?.dok, isTrue);
      expect(db.fetchCount, 1); // No full table reload triggered!
      truckGate.complete();
      await truckFuture;
      expect(db.updateTruckCount, 1);
      expect(repo.findById('A-5')?.dok, isTrue);

      final arrivedGate = Completer<void>();
      db.updateGate = arrivedGate;
      final arrivedFuture = repo.updateTruckField('A-5', 'dojechalo', '1');
      expect(repo.findById('A-5')?.dojechalo, isTrue);
      arrivedGate.complete();
      await arrivedFuture;
      expect(db.updateTruckCount, 2);
      expect(repo.findById('A-5')?.dojechalo, isTrue);

      // 2. Optimistic good field update takes effect immediately before DB completes
      final goodGate = Completer<void>();
      db.updateGate = goodGate;
      final goodFuture = repo.updateGoodField(77, 'cena', '1.45');
      expect(repo.findById('A-5')?.goods.first.cena, '1.45');
      goodGate.complete();
      await goodFuture;
      expect(db.updateGoodCount, 1);
      expect(db.fetchCount, 1);

      // 3. DB error rolls back optimistic change cleanly
      db.updateGate = null;
      db.nextUpdateError = StateError('Write denied');
      await expectLater(
        repo.updateTruckField('A-5', 'dostawca', 'Inny'),
        throwsStateError,
      );
      expect(repo.findById('A-5')?.dostawca, 'Akan');

      await expectLater(
        repo.updateGoodField(77, 'cena', '9.99'),
        throwsStateError,
      );
      expect(repo.findById('A-5')?.goods.first.cena, '1.45');
    });

    test('findByPz matches individual PZ codes inside combined nrPz strings', () async {
      final db = _FakeDatabaseService();
      db.nextTrucks = const [
        Truck(
          id: 'A-21',
          dostawca: 'Globus',
          nrPz: '292/12/26/PZ, 293/12/26/PZ',
        ),
      ];
      final repo = TruckRepository(db: db);
      addTearDown(repo.dispose);
      await repo.loadTrucks();

      expect(repo.findByPz('292/12/26/PZ')?.id, 'A-21');
      expect(repo.findByPz('293/12/26/PZ')?.id, 'A-21');
      expect(repo.findByPz(' 293/12/26/pz ')?.id, 'A-21');
      expect(repo.findByPz('999/12/26/PZ'), isNull);
    });

    test('refresh() immediately shows loading state and preserves minimum visual feedback window', () async {
      final db = _FakeDatabaseService()
        ..nextTrucks = const [Truck(id: 'A-1', dostawca: 'Akan')];
      final repo = TruckRepository(
        db: db,
        minRefreshFeedbackDuration: const Duration(milliseconds: 80),
      );
      addTearDown(repo.dispose);

      await repo.loadTrucks();
      expect(repo.isLoading, isFalse);

      final loadingStates = <bool>[];
      repo.addListener(() => loadingStates.add(repo.isLoading));

      final sw = Stopwatch()..start();
      final future = repo.refresh();

      // Synchronously transitions to loading so UI spinners render on the very next frame.
      expect(repo.isLoading, isTrue);
      expect(loadingStates, [true]);

      await future;
      sw.stop();

      expect(repo.isLoading, isFalse);
      expect(loadingStates, [true, false]);
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(60));
    });
  });

  group('PzListRepository session LRU cache & truck ID lookup', () {
    test('caches details and sales, clears cache on refresh, and finds split PZs for truck ID', () async {
      final client = _DelayedSymfoniaClient(
        detailsGate: Completer<void>()..complete(),
        salesGate: Completer<void>()..complete(),
      );
      final repo = PzListRepository(client: client);
      addTearDown(repo.dispose);
      await repo.ensureLoaded();

      // Split PZ lookup by truck ID (A-21 -> A-21A & A-21B)
      expect(
        repo.findPzCodesForTruckId('A-21'),
        ['301/12/26/PZ', '302/12/26/PZ'],
      );
      expect(repo.findPzCodesForTruckId('A-23'), ['292/12/26/PZ']);
      expect(repo.findPzCodesForTruckId('A-99'), isEmpty);

      // Session cache hit regardless of PZ order/casing
      const details = SymfoniaMultiPzDetails(
        pzCodes: ['301/12/26/PZ', '302/12/26/PZ'],
        headers: [],
        goods: ['Pomidor'],
      );
      repo.cacheDetails(['301/12/26/PZ', '302/12/26/PZ'], details);
      expect(
        repo.getCachedDetails(['302/12/26/pz', '301/12/26/PZ'])?.goods,
        ['Pomidor'],
      );

      const sales = SymfoniaPzFetchResult(
        pz: '301/12/26/PZ',
        towar: 'Pomidor',
        totalPzQuantity: 50,
        rows: [],
      );
      repo.cacheSales(['301/12/26/PZ'], 'Pomidor', sales);
      expect(
        repo.getCachedSales(['301/12/26/PZ'], 'pomidor')?.totalPzQuantity,
        50,
      );

      // Refresh clears session query caches
      await repo.refresh();
      expect(repo.getCachedDetails(['301/12/26/PZ', '302/12/26/PZ']), isNull);
      expect(repo.getCachedSales(['301/12/26/PZ'], 'Pomidor'), isNull);
    });
  });

  group('AppFormatters consolidated helpers', () {
    test('pluralizes Polish nouns and formats numbers, rates, and errors cleanly', () {
      expect(
        AppFormatters.pluralizePl(1, one: 'auto', few: 'auta', many: 'aut'),
        'auto',
      );
      expect(
        AppFormatters.pluralizePl(2, one: 'auto', few: 'auta', many: 'aut'),
        'auta',
      );
      expect(
        AppFormatters.pluralizePl(5, one: 'auto', few: 'auta', many: 'aut'),
        'aut',
      );
      expect(
        AppFormatters.pluralizePl(12, one: 'auto', few: 'auta', many: 'aut'),
        'aut',
      );
      expect(
        AppFormatters.pluralizePl(22, one: 'auto', few: 'auta', many: 'aut'),
        'auta',
      );
      expect(AppFormatters.formatSignedPln(1234.5), '+1 234,50 zł');
      expect(AppFormatters.formatSignedPln(-50), '-50,00 zł');
      expect(AppFormatters.formatSignedPercent(12.34), '+12,3%');
      expect(AppFormatters.formatEurRate('4.2500'), '4,25 zł');
      expect(AppFormatters.formatTransportEur('6800'), '6 800 €');
      expect(
        AppFormatters.cleanErrorMessage(StateError('Brak połączenia')),
        'Brak połączenia',
      );
      expect(
        AppFormatters.isTruckUnsettled(
          const Truck(
            id: 'A-1',
            goods: [GoodItem(truckId: 'A-1', towar: 'Cytryna', cenaSprzedazy: '')],
          ),
        ),
        isTrue,
      );
      expect(
        AppFormatters.isTruckUnsettled(
          const Truck(
            id: 'A-2',
            goods: [
              GoodItem(truckId: 'A-2', towar: 'Cytryna', cenaSprzedazy: '10.00'),
            ],
          ),
        ),
        isFalse,
      );
    });
  });

  group('Unsettled filters, cross-tab navigation, shortcuts & grouped sidebar', () {
    testWidgets('ProfitPage unsettled filter & Otwórz w PZ action work cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(AppNavigationController.instance.reset);

      final trucks = [
        Truck(
          id: 'A-40',
          dostawca: 'Akan',
          nrPz: '292/12/26/PZ, 293/12/26/PZ',
          dataRozladunku: DateTime(2026, 12, 8),
          goods: const [
            GoodItem(
              id: 1,
              truckId: 'A-40',
              towar: 'Cytryna',
              iloscKg: '5000',
              cenaPl: '6.00',
              cenaSprzedazy: '',
            ),
          ],
        ),
        Truck(
          id: 'A-41',
          dostawca: 'Globus',
          dataRozladunku: DateTime(2026, 12, 9),
          goods: const [
            GoodItem(
              id: 2,
              truckId: 'A-41',
              towar: 'Pomidor',
              iloscKg: '5000',
              cenaPl: '6.00',
              cenaSprzedazy: '8.00',
            ),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProfitPage(trucksOverride: trucks))),
      );
      await tester.pumpAndSettle();

      // Both trucks visible initially
      expect(find.text('A-40'), findsOneWidget);
      expect(find.text('A-41'), findsOneWidget);

      // Tap "Tylko nierozliczone (1)" -> only A-40 remains
      await tester.tap(find.text('Tylko nierozliczone (1)'));
      await tester.pumpAndSettle();
      expect(find.text('A-40'), findsOneWidget);
      expect(find.text('A-41'), findsNothing);

      // Inline "Otwórz w PZ" and "Szczegóły auta" buttons were moved to context menu
      expect(find.text('Otwórz w PZ'), findsNothing);
      expect(find.byTooltip('Szczegóły auta'), findsNothing);

      // Right-click truck card -> shows Edytuj, Otwórz w PZ, Otwórz w Zysku
      await tester.tap(find.text('A-40'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Edytuj'), findsOneWidget);
      expect(find.text('Otwórz w PZ'), findsOneWidget);
      expect(find.text('Otwórz w Zysku'), findsOneWidget);

      // Tap "Otwórz w PZ" -> queues both PZ codes & switches nav to PZ tab
      await tester.tap(find.text('Otwórz w PZ'));
      await tester.pumpAndSettle();
      expect(AppNavigationController.instance.activeTabIndex, AppTabIndex.pz);
      expect(
        AppNavigationController.instance.pendingPzCodes,
        ['292/12/26/PZ', '293/12/26/PZ'],
      );
    });

    testWidgets(
      'Truck cards expose context menus across Panel (without Edytuj), ActivePricesPage, and ProfitSummaryPage',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(AppNavigationController.instance.reset);

        final truck = Truck(
          id: 'A-77',
          dostawca: 'Globus',
          dataRozladunku: DateTime(2026, 12, 8),
          goods: const [
            GoodItem(
              id: 7,
              truckId: 'A-77',
              towar: 'Pomidor',
              iloscKg: '1000',
              cenaPl: '5.00',
              cenaSprzedazy: '7.50',
            ),
          ],
        );

        // 1. Panel: right-click shows Otwórz w PZ & Otwórz w Zysku, but NOT Edytuj
        TruckRepository.instance.setTestState(
          trucks: [truck],
          hasLoadedOnce: true,
        );
        addTearDown(
          () => TruckRepository.instance.setTestState(
            trucks: const [],
            hasLoadedOnce: false,
          ),
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: PanelWidget())),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.textContaining('A-77', findRichText: true).first,
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('Edytuj'), findsNothing);
        expect(find.text('Otwórz w PZ'), findsOneWidget);
        expect(find.text('Otwórz w Zysku'), findsOneWidget);

        await tester.tap(find.text('Otwórz w PZ'));
        await tester.pumpAndSettle();
        expect(AppNavigationController.instance.activeTabIndex, AppTabIndex.pz);
        expect(AppNavigationController.instance.pendingPzTruckId, 'A-77');
        AppNavigationController.instance.reset();

        // 2. ActivePricesPage (Cennik): no "Szczegóły auta" button, right-click shows all 3 items
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ActivePricesPage(
                trucksOverride: [truck],
                todayOverride: DateTime(2026, 12, 8),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Szczegóły auta'), findsNothing);
        await tester.tap(find.text('A-77'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        expect(find.text('Edytuj'), findsOneWidget);
        expect(find.text('Otwórz w PZ'), findsOneWidget);
        expect(find.text('Otwórz w Zysku'), findsOneWidget);

        await tester.tap(find.text('Otwórz w Zysku'));
        await tester.pumpAndSettle();
        expect(
          AppNavigationController.instance.activeTabIndex,
          AppTabIndex.profit,
        );
        expect(AppNavigationController.instance.pendingProfitTruckId, 'A-77');
        AppNavigationController.instance.reset();

        // 3. ProfitSummaryPage (Zestawienia): right-click shows all 3 items
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ProfitSummaryPage(trucksOverride: [truck])),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('A-77'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        expect(find.text('Edytuj'), findsOneWidget);
        expect(find.text('Otwórz w PZ'), findsOneWidget);
        expect(find.text('Otwórz w Zysku'), findsOneWidget);
      },
    );

    testWidgets('ProfitSummaryPage shows settled trucks without Tylko nierozliczone filter', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final trucks = [
        Truck(
          id: 'A-50',
          dostawca: 'Rozliczony',
          dataRozladunku: DateTime(2026, 12, 8),
          goods: const [
            GoodItem(
              id: 1,
              truckId: 'A-50',
              towar: 'Pomidor',
              iloscKg: '1000',
              cenaPl: '5.00',
              cenaSprzedazy: '7.00',
            ),
          ],
        ),
        Truck(
          id: 'A-51',
          dostawca: 'Nierozliczony',
          dataRozladunku: DateTime(2026, 12, 9),
          goods: const [
            GoodItem(
              id: 2,
              truckId: 'A-51',
              towar: 'Cytryna',
              iloscKg: '1000',
              cenaPl: '5.00',
              cenaSprzedazy: '',
            ),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ProfitSummaryPage(trucksOverride: trucks)),
        ),
      );
      await tester.pumpAndSettle();

      // Default view shows settled truck only and has no Tylko nierozliczone filter button
      expect(find.text('A-50'), findsOneWidget);
      expect(find.text('A-51'), findsNothing);
      expect(find.textContaining('Tylko nierozliczone'), findsNothing);
    });

    testWidgets('MyHomePage grouped rail, sync indicator, lazy IndexedStack & Ctrl+F shortcut work', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      addTearDown(AppNavigationController.instance.reset);
      TruckRepository.instance.setTestState(trucks: const [], hasLoadedOnce: true);
      addTearDown(
        () => TruckRepository.instance.setTestState(
          trucks: const [],
          hasLoadedOnce: false,
        ),
      );

      await tester.pumpWidget(
        MyApp(settingsController: AppSettingsController(persistToDisk: false)),
      );
      await tester.pump();

      // Verify APS logo, grouped section headers & sync indicator exist in left rail
      expect(
        find.byKey(const ValueKey('sidebar_aps_logo')),
        findsOneWidget,
      );
      expect(find.text('OPERACJE'), findsOneWidget);
      expect(find.text('CENY'), findsOneWidget);
      expect(find.text('WYNIK'), findsOneWidget);
      expect(find.text('NARZĘDZIA'), findsNothing);
      final syncButtonFinder =
          find.byKey(const ValueKey('sidebar_sync_page_button'));
      final settingsButtonFinder = find.byTooltip('Ustawienia');
      expect(syncButtonFinder, findsOneWidget);
      expect(settingsButtonFinder, findsOneWidget);
      expect(
        tester.getBottomLeft(syncButtonFinder).dy,
        lessThanOrEqualTo(tester.getTopLeft(settingsButtonFinder).dy),
      );
      expect(
        find.byKey(const ValueKey('sidebar_sync_indicator')),
        findsOneWidget,
      );

      // Clear any focus (simulates clicking blank canvas on Windows desktop)
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      // Ctrl+F still focuses the active Panel search field via global keyboard handler
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      final panelFieldBefore =
          tester.widget<TextField>(find.byType(TextField).first);
      expect(panelFieldBefore.focusNode?.hasFocus, isTrue);

      // Enter search text on Panel tab
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'A-23');
      await tester.pump();
      expect(find.text('A-23'), findsOneWidget);

      // Unfocus and press Ctrl+F again -> re-focuses and selects all text
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(panelFieldBefore.focusNode?.hasFocus, isTrue);
      expect(
        panelFieldBefore.controller?.selection,
        const TextSelection(baseOffset: 0, extentOffset: 4),
      );

      // Switch away to Cennik tab
      await tester.tap(find.text('Cennik'));
      await tester.pump();
      expect(find.text('Cennik bieżący'), findsOneWidget);

      // Unfocus and press Ctrl+F -> focuses Cennik's search field
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      final activePricesField = tester.widget<TextField>(
        find.widgetWithText(
          TextField,
          'Szukaj auta, nr rej., dostawcy, towaru...',
        ),
      );
      expect(activePricesField.focusNode?.hasFocus, isTrue);

      // Switch back to Panel tab -> previous search query is still preserved
      await tester.tap(find.text('Panel'));
      await tester.pump();
      final panelField = tester.widget<TextField>(find.byType(TextField).first);
      expect(panelField.controller?.text, 'A-23');
    });

    testWidgets('Global F5 refreshes active tab and respects open modal dialogs', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      TruckRepository.instance.setTestState(trucks: const [], hasLoadedOnce: true);
      addTearDown(
        () => TruckRepository.instance.setTestState(
          trucks: const [],
          hasLoadedOnce: false,
        ),
      );

      final nav = AppNavigationController();
      addTearDown(nav.dispose);

      var refreshCount = 0;
      var searchFocusCount = 0;
      nav.registerTabActions(
        AppTabIndex.panel,
        onFocusSearch: () => searchFocusCount++,
        onRefresh: () => refreshCount++,
      );

      await tester.pumpWidget(
        MyApp(
          settingsController: AppSettingsController(persistToDisk: false),
          navigationController: nav,
        ),
      );
      await tester.pump();

      // Clear focus and press F5 -> active tab's onRefresh fires
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(refreshCount, 1);

      // Open a modal dialog -> F5 and Ctrl+F must not hijack underneath the dialog
      final hostContext = tester.element(find.byType(MyHomePage));
      unawaited(
        showDialog<void>(
          context: hostContext,
          builder: (ctx) => const AlertDialog(title: Text('Dialog testowy')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dialog testowy'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(refreshCount, 1);
      expect(searchFocusCount, 0);

      // Close dialog -> shortcuts resume working immediately
      Navigator.of(hostContext).pop();
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(refreshCount, 2);
    });

    testWidgets('PzPage displays smooth loading card while async Symfonia queries run', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final detailsGate = Completer<void>();
      final salesGate = Completer<void>();
      final client = _DelayedSymfoniaClient(
        detailsGate: detailsGate,
        salesGate: salesGate,
      );
      final listRepo = PzListRepository(client: client);
      addTearDown(listRepo.dispose);
      await listRepo.ensureLoaded();

      await tester.pumpWidget(
        MaterialApp(
          home: PzPage(
            symfoniaClient: client,
            pzListRepository: listRepo,
            trucksOverride: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Submit a PZ code -> details fetch starts asynchronously
      await tester.enterText(
        find.widgetWithText(TextField, 'Numer PZ'),
        '292/12/26/PZ',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(find.text('Wczytywanie towarów z bazy Symfonia...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      // Resolve details -> transitions to sales loading message
      detailsGate.complete();
      await tester.pump();
      await tester.pump();

      expect(find.text('Pobieranie danych sprzedaży (WZ/FV)...'), findsOneWidget);

      // Resolve sales -> renders calculated result cleanly
      salesGate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Pobieranie danych sprzedaży (WZ/FV)...'), findsNothing);
      expect(find.text('12,50 zł'), findsWidgets);
    });
  });
}
