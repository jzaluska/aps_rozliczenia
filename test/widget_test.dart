import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aps_rozliczenia/dialogs/add_truck.dart';
import 'package:aps_rozliczenia/dialogs/calculate_price.dart';
import 'package:aps_rozliczenia/main.dart';
import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/active_prices_page.dart';
import 'package:aps_rozliczenia/pages/profit_page.dart';
import 'package:aps_rozliczenia/services/image_clipboard_service.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/utils/formatters.dart';
import 'package:aps_rozliczenia/utils/price_calculator.dart';
import 'package:aps_rozliczenia/utils/profit_calculator.dart';
import 'package:aps_rozliczenia/widgets/custom_cell.dart';
import 'package:aps_rozliczenia/widgets/produce_icon.dart';

void main() {
  group('Truck model & sorting', () {
    test('compareTruckIdsDesc sorts numerically by trailing segment', () {
      final ids = ['2025-2', '2025-10', '2025-1', '2025-20'];
      ids.sort(compareTruckIdsDesc);
      expect(ids, ['2025-20', '2025-10', '2025-2', '2025-1']);
    });

    test('Truck status resolves correctly across document states', () {
      const missingDocs = Truck(id: '1', dok: false, sad: false, zc299291: false);
      const missingFv = Truck(id: '2', dok: true, fvZaTransport: '', sad: false);
      const ready = Truck(id: '3', dok: true, fvZaTransport: 'FV/1/2025', sad: false);
      const done = Truck(id: '4', dok: true, sad: true, zc299291: true);

      expect(missingDocs.status, TruckStatus.missingDocs);
      expect(missingFv.status, TruckStatus.missingTransportInvoice);
      expect(ready.status, TruckStatus.readyInTransit);
      expect(done.status, TruckStatus.completed);
    });
  });

  group('AppFormatters', () {
    test('formatCellValue only parses dates on date columns', () {
      expect(
        AppFormatters.formatCellValue('data_zaladunku', '2025-03-14'),
        '14-03-2025',
      );
      // Numeric invoice numbers must NOT be misinterpreted as dates.
      expect(
        AppFormatters.formatCellValue('fv_za_transport', '20250314'),
        '20250314',
      );
    });
  });

  group('Price calculator (whole-truck palette settlement)', () {
    const a25Goods = [
      GoodSettlementInput(
        towar: 'Papryka',
        iloscPalet: 14,
        iloscKg: 7620,
        iloscOpakowan: 1540,
        cenaEur: 2.15,
      ),
      GoodSettlementInput(
        towar: 'Ogórek',
        iloscPalet: 12,
        iloscKg: 8230,
        iloscOpakowan: 1660,
        cenaEur: 1.26,
      ),
    ];

    test('matches Auto A-25 benchmark without WNT (no VAT on transport or agency)', () {
      final res = calculateTruckSettlement(
        transportEur: 6800,
        kosztAgencjiPln: 1000,
        kursEur: 4.5,
        czyWnt: false,
        goods: a25Goods,
      );

      expect(res.isValid, isTrue);
      expect(res.totalPalettes, 26);
      expect(res.transportPln, closeTo(30600.0, 0.001));
      expect(res.agencyPln, closeTo(1000.0, 0.001));
      expect(res.totalSharedCostsPln, closeTo(31600.0, 0.001));

      final papryka = res.goods[0];
      expect(papryka.cenaPlPerKg, 12.50);
      expect(papryka.cenaPlPerOp, 61.87);
      expect(papryka.opPerPal, closeTo(110.0, 0.01));
      expect(papryka.kgPerOp, closeTo(4.95, 0.01));

      final ogorek = res.goods[1];
      expect(ogorek.cenaPlPerKg, 7.81);
      expect(ogorek.cenaPlPerOp, 38.74);
      expect(ogorek.opPerPal, closeTo(138.33, 0.01));
      expect(ogorek.kgPerOp, closeTo(4.96, 0.01));
    });

    test('matches Auto A-25 benchmark WITH WNT (+23% VAT only on transport, agency gross)', () {
      final res = calculateTruckSettlement(
        transportEur: 6800,
        kosztAgencjiPln: 1000,
        kursEur: 4.5,
        czyWnt: true,
        goods: a25Goods,
      );

      expect(res.isValid, isTrue);
      expect(res.transportPln, closeTo(37638.0, 0.001));
      expect(res.agencyPln, closeTo(1000.0, 0.001));
      expect(res.totalSharedCostsPln, closeTo(38638.0, 0.001));

      expect(res.goods[0].cenaPlPerKg, 13.03);
      expect(res.goods[0].cenaPlPerOp, 64.45);
      expect(res.goods[1].cenaPlPerKg, 8.23);
      expect(res.goods[1].cenaPlPerOp, 40.80);
    });

    test('returns clean warnings on zero EUR rate or zero weight', () {
      final noEur = calculateTruckSettlement(
        transportEur: 1000,
        kosztAgencjiPln: 500,
        kursEur: 0,
        czyWnt: false,
        goods: a25Goods,
      );
      expect(noEur.isValid, isFalse);
      expect(noEur.globalWarning, isNotNull);

      final noKg = calculateTruckSettlement(
        transportEur: 1000,
        kosztAgencjiPln: 500,
        kursEur: 4.5,
        czyWnt: false,
        goods: const [
          GoodSettlementInput(
            towar: 'Papryka',
            iloscPalet: 10,
            iloscKg: 0,
            iloscOpakowan: 100,
            cenaEur: 2.0,
          ),
        ],
      );
      expect(noKg.isValid, isFalse);
      expect(noKg.goods.first.cenaPlPerKg, isNull);
      expect(noKg.goods.first.warning, isNotNull);
    });

    test('resolveInitialEurRate suggests previous EUR rate when truck rate is empty', () {
      const trucks = [
        Truck(id: 'A-26', kursEur: ''),
        Truck(id: 'A-25', kursEur: ''),
        Truck(id: 'A-24', kursEur: '4.50'),
      ];

      final fromPrevTruck = resolveInitialEurRate(
        truck: trucks[1],
        allTrucks: trucks,
      );
      expect(fromPrevTruck.rate, '4.50');
      expect(fromPrevTruck.isSuggested, isTrue);

      final fromSession = resolveInitialEurRate(
        truck: trucks[1],
        allTrucks: trucks,
        lastUsedEurRate: '4.38',
      );
      expect(fromSession.rate, '4.38');
      expect(fromSession.isSuggested, isTrue);

      final ownRate = resolveInitialEurRate(
        truck: trucks[2],
        allTrucks: trucks,
        lastUsedEurRate: '4.38',
      );
      expect(ownRate.rate, '4.50');
      expect(ownRate.isSuggested, isFalse);
    });
  });

  group('Produce icon mapping', () {
    test('resolves all requested fruits and vegetables including red & white grapes', () {
      expect(resolveProduceTypes('cytryna'), [ProduceType.lemon]);
      expect(resolveProduceTypes('Mandarynki'), [ProduceType.mandarin]);
      expect(resolveProduceTypes('Pomarańcz'), [ProduceType.orange]);
      expect(resolveProduceTypes('pomarańcza'), [ProduceType.orange]);
      expect(resolveProduceTypes('Grejpfrut różowy'), [ProduceType.grapefruit]);
      expect(resolveProduceTypes('Pomidory malinowe'), [ProduceType.tomato]);
      expect(resolveProduceTypes('Ogórek długi'), [ProduceType.cucumber]);
      expect(resolveProduceTypes('papryka czerwona'), [ProduceType.redPepper]);
      expect(resolveProduceTypes('papryka zolta'), [ProduceType.yellowPepper]);
      expect(
        resolveProduceTypes('Papryka czerwona i żółta'),
        [ProduceType.redPepper, ProduceType.yellowPepper],
      );
      expect(resolveProduceTypes('Winogrono czerwone'), [ProduceType.redGrape]);
      expect(resolveProduceTypes('winogrono białe'), [ProduceType.whiteGrape]);
      expect(resolveProduceTypes('Winogrono'), [ProduceType.whiteGrape]);
      expect(resolveProduceTypes('Winogrono bezpestkowe'), [ProduceType.whiteGrape]);
      expect(resolveProduceTypes('winogrono italia'), [ProduceType.whiteGrape]);
      expect(
        resolveProduceTypes('Winogrono białe i czerwone'),
        [ProduceType.redGrape, ProduceType.whiteGrape],
      );
      expect(resolveProduceTypes('Awokado'), isEmpty);
    });

    testWidgets('TruckProduceIconsRow renders produce icons with tooltips and unknown chips',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TruckProduceIconsRow(
              goods: [
                GoodItem(truckId: 'A-1', towar: 'Cytryna', iloscPalet: '10'),
                GoodItem(truckId: 'A-1', towar: 'Grejpfrut', iloscPalet: '6'),
                GoodItem(truckId: 'A-1', towar: 'Papryka żółta', iloscPalet: '4'),
                GoodItem(truckId: 'A-1', towar: 'Winogrono sułtańskie', iloscPalet: '3'),
                GoodItem(truckId: 'A-1', towar: 'Awokado', iloscPalet: '2'),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(ProduceIcon), findsNWidgets(4));
      expect(find.byTooltip('Cytryna (10 pal.)'), findsOneWidget);
      expect(find.byTooltip('Grejpfrut (6 pal.)'), findsOneWidget);
      expect(find.byTooltip('Papryka żółta (4 pal.)'), findsOneWidget);
      expect(find.byTooltip('Winogrono sułtańskie (3 pal.)'), findsOneWidget);
      expect(find.text('Awokado'), findsOneWidget);
    });
  });

  testWidgets('AddTruckDialog shows optional registration plate field', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AddTruckDialog()),
      ),
    );

    expect(find.text('Nr rejestracyjny auta'), findsOneWidget);
    expect(find.text('Numer / ID auta *'), findsOneWidget);
  });

  testWidgets('NavigationRail switches destinations on desktop', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MyApp(settingsController: AppSettingsController(persistToDisk: false)),
    );
    await tester.pump();

    expect(find.text('Panel'), findsOneWidget);
    expect(find.text('Auta'), findsOneWidget);
    expect(find.text('Zakup'), findsOneWidget);
    expect(find.text('Cennik'), findsOneWidget);
    expect(find.text('Zysk'), findsOneWidget);
    expect(find.text('Zestaw.'), findsOneWidget);
    expect(find.text('Kalend.'), findsOneWidget);
    expect(find.text('Arkusz'), findsOneWidget);

    await tester.tap(find.text('Cennik'));
    await tester.pump();

    expect(find.text('Cennik bieżący'), findsOneWidget);

    await tester.tap(find.text('Zysk'));
    await tester.pump();

    expect(find.text('Kalkulator zysku'), findsOneWidget);

    await tester.tap(find.text('Zestaw.'));
    await tester.pump();

    expect(find.text('Zestawienie zysków'), findsOneWidget);

    await tester.tap(find.text('Kalend.'));
    await tester.pump();

    expect(find.text('Kalendarz rozładunków'), findsOneWidget);

    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pump();

    expect(find.text('Ustawienia'), findsOneWidget);
    expect(find.text('Motyw i wygląd'), findsOneWidget);
  });

  testWidgets('CustomCellWidget supports tooltips, produce icons, and calculator price cell',
      (tester) async {
    var calcTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CustomCellWidget(
                data: 'Bardzo długa uwaga do transportu',
                columnName: 'uwagi',
                rowId: '1',
                onEdit: () {},
              ),
              CustomCellWidget(
                data: 'Pomidory malinowe extra klasa',
                columnName: 'towar',
                rowId: '1',
                useProduceIcons: true,
                onEdit: () {},
              ),
              CustomCellWidget(
                data: 'WE 12345 / WZ 98765',
                columnName: 'nr_rej_auta',
                rowId: '1',
                onEdit: () {},
              ),
              CustomCellWidget(
                data: '12.50',
                columnName: 'cena_pl',
                rowId: 'A-25',
                onEdit: () => calcTapped = true,
              ),
              CustomCellWidget(
                data: 'Dostawca ABC',
                columnName: 'dostawca',
                rowId: '1',
                onEdit: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byTooltip('Bardzo długa uwaga do transportu'), findsOneWidget);
    expect(find.byTooltip('Pomidory malinowe extra klasa'), findsOneWidget);
    expect(find.byType(ProduceIcon), findsOneWidget);
    expect(find.byTooltip('WE 12345 / WZ 98765'), findsOneWidget);
    expect(find.byTooltip('Dostawca ABC'), findsNothing);
    expect(find.text('12,50 zł'), findsOneWidget);

    await tester.tap(find.text('12,50 zł'));
    await tester.pump();
    expect(calcTapped, isTrue);
  });

  testWidgets(
      'CalculatePriceDialog defaults agency cost to 1000 (non-WNT) and 0 (WNT) and preserves manual edits',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const truck = Truck(
      id: 'A-25',
      dostawca: 'Dostawca Test',
      stawkaZaFrachtEuro: '6800',
      kosztAgencji: '',
      kursEur: '',
      czyWnt: false,
      goods: [
        GoodItem(
          id: 1,
          truckId: 'A-25',
          towar: 'Papryka czerwona',
          iloscPalet: '14',
          iloscKg: '7620',
          iloscOpakowan: '1540',
          cena: '2.15',
        ),
        GoodItem(
          id: 2,
          truckId: 'A-25',
          towar: 'Ogórek',
          iloscPalet: '12',
          iloscKg: '8230',
          iloscOpakowan: '1660',
          cena: '1.26',
        ),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalculatePriceDialog(
            truck: truck,
            allTrucks: [
              truck,
              Truck(id: 'A-24', kursEur: '4.50'),
            ],
          ),
        ),
      ),
    );

    TextField agencyField() => tester.widget<TextField>(
          find.widgetWithText(TextField, 'Agencja celna (brutto)'),
        );

    // Non-WNT empty agency defaults to 1000 PLN and EUR rate is suggested from A-24 (4.50).
    expect(agencyField().controller?.text, '1000');
    expect(find.text('Podpowiedziano poprzedni kurs'), findsOneWidget);
    expect(find.text('12,50 zł'), findsOneWidget);
    expect(find.text('61,87 zł'), findsOneWidget);
    expect(find.text('7,81 zł'), findsOneWidget);
    expect(find.text('38,74 zł'), findsOneWidget);

    // Toggle WNT ON: agency switches automatically to 0 PLN and +23% VAT applies to transport.
    await tester.tap(find.text('Operacja WNT (dolicz 23% VAT do transportu)'));
    await tester.pumpAndSettle();

    expect(agencyField().controller?.text, '0');
    expect(find.text('12,95 zł'), findsOneWidget);
    expect(find.text('64,08 zł'), findsOneWidget);
    expect(find.text('8,17 zł'), findsOneWidget);
    expect(find.text('40,50 zł'), findsOneWidget);

    // Toggle WNT back OFF: agency switches back to 1000 PLN.
    await tester.tap(find.text('Operacja WNT (dolicz 23% VAT do transportu)'));
    await tester.pumpAndSettle();

    expect(agencyField().controller?.text, '1000');
    expect(find.text('12,50 zł'), findsOneWidget);

    // Toggle WNT ON (-> 0), then manually enter 1000 PLN: WNT + 1000 agency.
    await tester.tap(find.text('Operacja WNT (dolicz 23% VAT do transportu)'));
    await tester.pumpAndSettle();
    expect(agencyField().controller?.text, '0');

    await tester.enterText(
      find.widgetWithText(TextField, 'Agencja celna (brutto)'),
      '1000',
    );
    await tester.pump();

    expect(agencyField().controller?.text, '1000');
    expect(find.text('13,03 zł'), findsOneWidget);
    expect(find.text('64,45 zł'), findsOneWidget);
    expect(find.text('8,23 zł'), findsOneWidget);
    expect(find.text('40,80 zł'), findsOneWidget);

    // Manually enter custom value 1250 and toggle WNT OFF/ON: custom value is preserved.
    await tester.enterText(
      find.widgetWithText(TextField, 'Agencja celna (brutto)'),
      '1250',
    );
    await tester.pump();
    await tester.tap(find.text('Operacja WNT (dolicz 23% VAT do transportu)'));
    await tester.pumpAndSettle();
    expect(agencyField().controller?.text, '1250');

    await tester.tap(find.text('Operacja WNT (dolicz 23% VAT do transportu)'));
    await tester.pumpAndSettle();
    expect(agencyField().controller?.text, '1250');
  });

  testWidgets('CalculatePriceDialog defaults agency cost to 0 when opened as WNT',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const wntTruck = Truck(
      id: 'A-26',
      dostawca: 'Dostawca UE',
      stawkaZaFrachtEuro: '2000',
      kosztAgencji: '',
      kursEur: '4.50',
      czyWnt: true,
      goods: [
        GoodItem(
          id: 1,
          truckId: 'A-26',
          towar: 'Cytryna',
          iloscPalet: '10',
          iloscKg: '5000',
          iloscOpakowan: '500',
          cena: '1.50',
        ),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalculatePriceDialog(truck: wntTruck),
        ),
      ),
    );

    final agencyField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Agencja celna (brutto)'),
    );
    expect(agencyField.controller?.text, '0');
  });

  testWidgets(
      'ActivePricesPage uses unloading date only, hides status pills, and generates clean screenshots',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final today = DateTime(2026, 12, 2);
    Widget? capturedScreenshotWidget;

    final trucks = [
      Truck(
        id: 'A-25',
        nrRejAuta: 'WE 12345 / WZ 98765',
        dostawca: 'Konfrut',
        stawkaZaFrachtEuro: '6800',
        kursEur: '4.50',
        dataRozladunku: DateTime(2026, 12, 4),
        dok: false,
        fvZaTransport: '',
        sad: false,
        zc299291: false,
        goods: const [
          GoodItem(
            id: 1,
            truckId: 'A-25',
            towar: 'Papryka czerwona',
            iloscPalet: '14',
            iloscKg: '7620',
            iloscOpakowan: '1540',
            cena: '2.15',
            cenaPl: '12.50',
            cenaOpakowanie: '61.87',
          ),
        ],
      ),
      Truck(
        id: 'A-24',
        nrRejAuta: '31 GZ 216 / 31 GZ 217',
        dostawca: 'Akan',
        stawkaZaFrachtEuro: '6000',
        kursEur: '4.45',
        dataRozladunku: DateTime(2026, 12, 2),
        dok: true,
        sad: true,
        zc299291: true,
        goods: const [
          GoodItem(
            id: 2,
            truckId: 'A-24',
            towar: 'cytryna',
            iloscPalet: '26',
            iloscKg: '18200',
            iloscOpakowan: '1300',
            cena: '0.98',
            cenaPl: '6.40',
            cenaOpakowanie: '89.60',
          ),
        ],
      ),
      // Completed truck with loading date today but unloading in the past: must NOT appear.
      Truck(
        id: 'A-10',
        nrRejAuta: 'OLD 111',
        dostawca: 'Stary Dostawca',
        kursEur: '4.30',
        dataZaladunku: DateTime(2026, 12, 2),
        dataRozladunku: DateTime(2026, 11, 25),
        dok: true,
        sad: true,
        zc299291: true,
        goods: const [
          GoodItem(
            id: 3,
            truckId: 'A-10',
            towar: 'Grejpfrut',
            iloscPalet: '20',
            iloscKg: '12000',
            cena: '1.10',
            cenaPl: '7.10',
            cenaOpakowanie: '71.00',
          ),
        ],
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivePricesPage(
            trucksOverride: trucks,
            todayOverride: today,
            onCopyScreenshotOverride: (_, widget) async {
              capturedScreenshotWidget = widget;
            },
          ),
        ),
      ),
    );

    // Tab order: Dzisiaj, W drodze, Wszystkie.
    final todayChip = find.text('Dzisiaj (1)');
    final transitChip = find.text('W drodze (1)');
    final allChip = find.text('Wszystkie (3)');
    expect(todayChip, findsOneWidget);
    expect(transitChip, findsOneWidget);
    expect(allChip, findsOneWidget);
    expect(tester.getTopLeft(todayChip).dx, lessThan(tester.getTopLeft(transitChip).dx));
    expect(tester.getTopLeft(transitChip).dx, lessThan(tester.getTopLeft(allChip).dx));

    // Defaults to "Dzisiaj" when there is at least one truck unloading today (A-24).
    expect(find.text('A-24'), findsOneWidget);
    expect(find.text('A-25'), findsNothing);
    expect(find.text('A-10'), findsNothing);
    expect(find.text('Stary Dostawca'), findsNothing);

    // Document/invoice status pills and relative "dziś" date pills are intentionally hidden.
    expect(find.text('Niewysłane dokumenty'), findsNothing);
    expect(find.text('Brak FV za transport'), findsNothing);
    expect(find.text('Gotowe, w drodze'), findsNothing);
    expect(find.text('Zakończone'), findsNothing);
    expect(find.text('Załadunek dziś'), findsNothing);
    expect(find.text('Rozładunek dziś'), findsNothing);
    expect(
      find.text('Rozł. 02.12.2026', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Środa'), findsOneWidget);
    expect(find.text('Transport 6 000 €', findRichText: true), findsOneWidget);
    expect(find.text('Cytryna'), findsOneWidget);

    // Switching to "W drodze" shows in-transit truck A-25 and hides completed A-10.
    await tester.tap(transitChip);
    await tester.pumpAndSettle();

    expect(find.text('A-25'), findsOneWidget);
    expect(find.text('A-24'), findsNothing);
    expect(find.text('A-10'), findsNothing);
    expect(
      find.text('Rozł. 04.12.2026', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Piątek'), findsOneWidget);
    expect(find.text('WE 12345 / WZ 98765', findRichText: true), findsOneWidget);
    expect(find.text('Konfrut'), findsOneWidget);
    expect(find.text('Transport 6 800 €', findRichText: true), findsOneWidget);
    expect(find.text('EUR/PLN 4,50 zł', findRichText: true), findsOneWidget);
    expect(find.text('Papryka czerwona'), findsOneWidget);
    expect(find.text('Cena: 2,15 €', findRichText: true), findsOneWidget);
    expect(find.text('Palety: 14 pal.', findRichText: true), findsOneWidget);
    expect(find.text('Waga: 7 620 kg', findRichText: true), findsOneWidget);
    expect(find.text('12,50 zł'), findsOneWidget);
    expect(find.text('61,87 zł'), findsOneWidget);
    expect(find.byType(ProduceIcon), findsOneWidget);

    // Explicitly omits package counts and op/pal.
    expect(find.textContaining('1540', findRichText: true), findsNothing);
    expect(find.textContaining('op/pal', findRichText: true), findsNothing);

    // Switching to "Wszystkie" displays ALL trucks, including completed A-10.
    await tester.tap(allChip);
    await tester.pumpAndSettle();

    expect(find.text('A-24'), findsOneWidget);
    expect(find.text('A-25'), findsOneWidget);
    expect(find.text('A-10'), findsOneWidget);
    expect(find.text('Stary Dostawca'), findsOneWidget);
    expect(find.textContaining('1300', findRichText: true), findsNothing);

    // Tapping "Kopiuj screen" on A-24 (first card) produces a clean portrait screenshot.
    await tester.tap(find.text('Kopiuj screen').first);
    await tester.pumpAndSettle();

    expect(capturedScreenshotWidget, isNotNull);
    expect(find.text('Skopiowano screen auta A-24 do schowka'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 500,
              child: capturedScreenshotWidget!,
            ),
          ),
        ),
      ),
    );

    expect(find.text('A-24'), findsOneWidget);
    expect(find.text('Akan'), findsOneWidget);
    expect(find.text('31 GZ 216 / 31 GZ 217'), findsOneWidget);
    // Full DD.MM.YYYY unloading date is kept on screenshots.
    expect(find.text('Rozł. 02.12.2026', findRichText: true), findsOneWidget);
    expect(find.text('Środa'), findsOneWidget);
    expect(find.text('Transport'), findsOneWidget);
    expect(find.text('6 000 €'), findsOneWidget);
    expect(find.text('EUR/PLN'), findsOneWidget);
    expect(find.text('4,45 zł'), findsOneWidget);
    // Lowercase produce name is capitalized.
    expect(find.text('Cytryna'), findsOneWidget);
    expect(find.text('0,98 €'), findsOneWidget);
    expect(find.text('26 pal.'), findsOneWidget);
    expect(find.text('18 200 kg'), findsOneWidget);
    expect(find.text('6,40 zł'), findsOneWidget);
    expect(find.text('89,60 zł'), findsOneWidget);
    expect(find.text('Kopiuj screen'), findsNothing);
    expect(find.text('Rozlicz'), findsNothing);
    expect(find.byTooltip('Szczegóły auta'), findsNothing);

    // On screenshots: identity on top, unloading strip below, then Transport (left) and EUR/PLN (right).
    final plateBottom = tester.getBottomLeft(find.text('31 GZ 216 / 31 GZ 217')).dy;
    final dateCenterY =
        tester.getCenter(find.text('Rozł. 02.12.2026', findRichText: true)).dy;
    final weekdayCenterY = tester.getCenter(find.text('Środa')).dy;
    final dateTop =
        tester.getTopLeft(find.text('Rozł. 02.12.2026', findRichText: true)).dy;
    final dateBottom =
        tester.getBottomLeft(find.text('Rozł. 02.12.2026', findRichText: true)).dy;
    expect((dateCenterY - weekdayCenterY).abs(), lessThan(6.0));
    expect(dateTop, greaterThan(plateBottom));

    final transportCenter = tester.getCenter(find.text('Transport'));
    final eurCenter = tester.getCenter(find.text('EUR/PLN'));
    expect(transportCenter.dy, greaterThan(dateBottom));
    expect((transportCenter.dy - eurCenter.dy).abs(), lessThan(6.0));
    expect(transportCenter.dx, lessThan(eurCenter.dx));

    // Compact product header places inline metrics beside the produce icon.
    final iconRight = tester.getTopRight(find.byType(ProduceIcon)).dx;
    final cenaLeft = tester.getTopLeft(find.text('Cena')).dx;
    expect(cenaLeft, greaterThan(iconRight));

    // Price tiles are stacked vertically one above another on the screenshot.
    final kgTopLeft = tester.getTopLeft(find.text('CENA ZA KG'));
    final opTopLeft = tester.getTopLeft(find.text('CENA ZA OPAKOWANIE'));
    expect(opTopLeft.dy, greaterThan(kgTopLeft.dy));
    expect((opTopLeft.dx - kgTopLeft.dx).abs(), lessThan(2.0));
  });

  testWidgets(
      'ActivePricesPage falls back to W drodze when no trucks today, shows future-unloading trucks, and Wszystkie shows all',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final today = DateTime(2026, 12, 3);
    final trucks = [
      // All documents done (dok + SAD + ZC), but unloading is still in the future (en route).
      Truck(
        id: 'A-26',
        dostawca: 'Konfrut',
        dataRozladunku: DateTime(2026, 12, 5),
        dok: true,
        sad: true,
        zc299291: true,
        goods: const [
          GoodItem(id: 1, truckId: 'A-26', towar: 'Pomarańcz', cenaPl: '5.20'),
        ],
      ),
      // All documents done and unloading already happened in the past.
      Truck(
        id: 'A-12',
        dostawca: 'Historyczny',
        dataRozladunku: DateTime(2026, 12, 1),
        dok: true,
        sad: true,
        zc299291: true,
        goods: const [
          GoodItem(id: 2, truckId: 'A-12', towar: 'Cytryna', cenaPl: '4.90'),
        ],
      ),
    ];

    expect(isTruckInTransitForPrices(trucks[0], now: today), isTrue);
    expect(isTruckActiveOrToday(trucks[0], now: today), isTrue);
    expect(isTruckInTransitForPrices(trucks[1], now: today), isFalse);
    expect(isTruckActiveOrToday(trucks[1], now: today), isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivePricesPage(
            trucksOverride: trucks,
            todayOverride: today,
          ),
        ),
      ),
    );

    // No trucks today -> falls back to "W drodze" by default.
    expect(find.text('Dzisiaj (0)'), findsOneWidget);
    expect(find.text('W drodze (1)'), findsOneWidget);
    expect(find.text('Wszystkie (2)'), findsOneWidget);
    expect(find.text('A-26'), findsOneWidget);
    expect(find.text('A-12'), findsNothing);

    // Clicking "Wszystkie (2)" reveals historical/completed trucks too.
    await tester.tap(find.text('Wszystkie (2)'));
    await tester.pumpAndSettle();
    expect(find.text('A-26'), findsOneWidget);
    expect(find.text('A-12'), findsOneWidget);

    // Clicking "Dzisiaj (0)" shows empty state for today.
    await tester.tap(find.text('Dzisiaj (0)'));
    await tester.pumpAndSettle();
    expect(find.text('Brak aut z rozładunkiem dzisiaj'), findsOneWidget);
  });

  test('ImageClipboardService.buildWindowsDibBytes encodes bottom-up BGRA header & pixels',
      () {
    // 2x2 RGBA image: top-left red, top-right green, bottom-left blue, bottom-right white.
    final rgba = Uint8List.fromList([
      255, 0, 0, 255, 0, 255, 0, 255, // top row (y=0)
      0, 0, 255, 255, 255, 255, 255, 255, // bottom row (y=1)
    ]);

    final dib = ImageClipboardService.buildWindowsDibBytes(
      rgbaBytes: rgba,
      width: 2,
      height: 2,
    );

    expect(dib.length, 40 + 16);
    final header = ByteData.sublistView(dib, 0, 40);
    expect(header.getUint32(0, Endian.little), 40);
    expect(header.getInt32(4, Endian.little), 2);
    expect(header.getInt32(8, Endian.little), 2);
    expect(header.getUint16(14, Endian.little), 32);

    // Bottom-up: first DIB row is source y=1 (blue, white) in BGRA order.
    expect(dib.sublist(40, 44), [255, 0, 0, 255]); // blue -> B=255,G=0,R=0,A=255
    expect(dib.sublist(44, 48), [255, 255, 255, 255]); // white
    // Second DIB row is source y=0 (red, green) in BGRA order.
    expect(dib.sublist(48, 52), [0, 0, 255, 255]); // red -> B=0,G=0,R=255,A=255
    expect(dib.sublist(52, 56), [0, 255, 0, 255]); // green
  });

  group('Profit calculator & GoodItem selling price fields', () {
    const sampleTruck = Truck(
      id: 'A-25',
      dostawca: 'Bicofresh',
      nrRejAuta: 'WZ 12345',
      kursEur: '4.30',
      stawkaZaFrachtEuro: '5800',
      goods: [
        GoodItem(
          id: 101,
          truckId: 'A-25',
          towar: 'papryka',
          iloscPalet: '14',
          iloscKg: '7000',
          iloscOpakowan: '1400',
          cenaPl: '10.00',
          cenaOpakowanie: '50.00',
        ),
        GoodItem(
          id: 102,
          truckId: 'A-25',
          towar: 'ogórek',
          iloscPalet: '12',
          iloscKg: '8000',
          iloscOpakowan: '1600',
          cenaPl: '6.00',
          cenaOpakowanie: '30.00',
        ),
      ],
    );

    test('calculates gross profit per kg, per package, loss, and truck totals',
        () {
      final result = calculateTruckProfit(
        truck: sampleTruck,
        inputs: const [
          // Per kg: (12.50 - 10.00) * 7000 = +17 500 zł
          GoodSellingInput(rawPrice: '12,50', unit: SellingPriceUnit.perKg),
          // Per op.: (28.00 - 30.00) * 1600 = -3 200 zł (loss)
          GoodSellingInput(rawPrice: '28', unit: SellingPriceUnit.perOp),
        ],
      );

      expect(result.hasAnyCalculated, isTrue);
      expect(result.isComplete, isTrue);
      expect(result.calculatedCount, 2);

      final papryka = result.goods[0];
      expect(papryka.isCalculated, isTrue);
      expect(papryka.isProfitable, isTrue);
      expect(papryka.revenuePln, closeTo(87500.0, 0.01));
      expect(papryka.costPln, closeTo(70000.0, 0.01));
      expect(papryka.profitPln, closeTo(17500.0, 0.01));
      expect(papryka.profitPerKg, closeTo(2.50, 0.001));
      expect(papryka.profitPerOp, closeTo(12.50, 0.001));
      expect(papryka.marginPercent, closeTo(20.0, 0.01));

      final ogorek = result.goods[1];
      expect(ogorek.isCalculated, isTrue);
      expect(ogorek.isProfitable, isFalse);
      expect(ogorek.revenuePln, closeTo(44800.0, 0.01));
      expect(ogorek.costPln, closeTo(48000.0, 0.01));
      expect(ogorek.profitPln, closeTo(-3200.0, 0.01));
      expect(ogorek.profitPerOp, closeTo(-2.00, 0.001));
      expect(ogorek.profitPerKg, closeTo(-0.40, 0.001));

      // Whole truck: 17 500 - 3 200 = +14 300 zł across 15 000 kg
      expect(result.totalRevenuePln, closeTo(132300.0, 0.01));
      expect(result.totalCostPln, closeTo(118000.0, 0.01));
      expect(result.totalProfitPln, closeTo(14300.0, 0.01));
      expect(result.avgProfitPerKg, closeTo(14300.0 / 15000.0, 0.001));
    });

    test('GoodItem.fromRow parses cena_sprzedazy & unit with kg default', () {
      final opItem = GoodItem.fromRow(
        {
          'good_id': 77,
          'towar': 'cytryna',
          'cena_sprzedazy': 65.5,
          'cena_sprzedazy_jednostka': 'op',
        },
        'A-25',
      );
      expect(opItem.id, 77);
      expect(opItem.cenaSprzedazy, '65.5');
      expect(opItem.cenaSprzedazyJednostka, 'op');

      final defaultUnitItem = GoodItem.fromRow(
        {
          'good_id': 78,
          'towar': 'ogórek',
          'cena_sprzedazy': null,
          'cena_sprzedazy_jednostka': null,
        },
        'A-25',
      );
      expect(defaultUnitItem.cenaSprzedazy, '');
      expect(defaultUnitItem.cenaSprzedazyJednostka, 'kg');
    });
  });

  testWidgets(
      'ProfitPage loads saved DB price, persists edits to DB, hides clear button, and generates clean screenshot',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final today = DateTime(2026, 12, 5);
    final savedCalls = <({int goodId, String price, SellingPriceUnit unit})>[];
    final truck = Truck(
      id: 'A-30',
      dostawca: 'Konfrut',
      nrRejAuta: '31 GZ 216 / 31 GZ 217',
      dataRozladunku: DateTime(2026, 12, 6),
      kursEur: '4.35',
      stawkaZaFrachtEuro: '6000',
      goods: const [
        GoodItem(
          id: 201,
          truckId: 'A-30',
          towar: 'cytryna',
          iloscPalet: '26',
          iloscKg: '10000',
          iloscOpakowan: '1000',
          cenaPl: '5.00',
          cenaOpakowanie: '50.00',
          cenaSprzedazy: '6.20',
          cenaSprzedazyJednostka: 'kg',
        ),
      ],
    );

    Widget? capturedScreenshot;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfitPage(
            trucksOverride: [truck],
            todayOverride: today,
            onSaveSellingPriceOverride: (goodId, price, unit) async {
              savedCalls.add((goodId: goodId, price: price, unit: unit));
            },
            onCopyScreenshotOverride: (_, widget) async {
              capturedScreenshot = widget;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kalkulator zysku'), findsOneWidget);
    expect(find.text('A-30'), findsOneWidget);
    expect(find.text('Cytryna'), findsOneWidget);
    expect(
      find.text('Rozł. 06.12.2026', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Niedziela'), findsOneWidget);

    // Pre-saved DB value 6.20 zł/kg -> (6.20 - 5.00) * 10 000 = +12 000,00 zł
    expect(find.text('ZYSK NA AUCIE'), findsOneWidget);
    expect(find.text('+12 000,00 zł'), findsNWidgets(2));
    // Average profit per kg is intentionally hidden on ProfitPage.
    expect(find.text('Śr. zysk / kg'), findsNothing);
    expect(find.text('Śr. zysk/kg'), findsNothing);
    // Clear selling prices button must NOT be present.
    expect(find.byIcon(Icons.backspace_outlined), findsNothing);
    expect(find.byTooltip('Wyczyść wpisane ceny sprzedaży'), findsNothing);

    // Purchase chips stay in fixed reading order (Zakup / kg before Zakup / op.) and never swap.
    bool isBeforeInFlow(Offset a, Offset b) =>
        (a.dy - b.dy).abs() < 2.0 ? a.dx < b.dx : a.dy < b.dy;

    final kgChipBefore = tester.getTopLeft(find.text('Zakup / kg: '));
    final opChipBefore = tester.getTopLeft(find.text('Zakup / op.: '));
    expect(isBeforeInFlow(kgChipBefore, opChipBefore), isTrue);

    // Switch unit to zł/op. -> persists immediately, chip order does NOT swap
    await tester.tap(find.text('zł/op.'));
    await tester.pumpAndSettle();
    expect(savedCalls.length, 1);
    expect(savedCalls.last.goodId, 201);
    expect(savedCalls.last.price, '6.20');
    expect(savedCalls.last.unit, SellingPriceUnit.perOp);

    final kgChipAfter = tester.getTopLeft(find.text('Zakup / kg: '));
    final opChipAfter = tester.getTopLeft(find.text('Zakup / op.: '));
    expect(isBeforeInFlow(kgChipAfter, opChipAfter), isTrue);
    expect((kgChipAfter.dx - kgChipBefore.dx).abs(), lessThan(2.0));
    expect((opChipAfter.dx - opChipBefore.dx).abs(), lessThan(2.0));

    // Enter 65 zł/op. -> (65 - 50) * 1 000 = +15 000,00 zł and debounced save fires
    await tester.enterText(
      find.widgetWithText(TextField, 'Śr. cena brutto'),
      '65',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('+15 000,00 zł'), findsNWidgets(2));
    expect(savedCalls.last.goodId, 201);
    expect(savedCalls.last.price, '65');
    expect(savedCalls.last.unit, SellingPriceUnit.perOp);
    expect(find.byIcon(Icons.backspace_outlined), findsNothing);

    // Trigger screenshot copy and render the 500px mobile screenshot cleanly.
    await tester.tap(find.text('Kopiuj screen'));
    await tester.pumpAndSettle();
    expect(capturedScreenshot, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 500,
              child: capturedScreenshot!,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A-30'), findsOneWidget);
    expect(find.text('Konfrut'), findsOneWidget);
    expect(find.text('ZYSK NA AUCIE'), findsOneWidget);
    expect(find.text('Śr. zysk/kg'), findsNothing);
    expect(find.text('+15 000,00 zł'), findsNWidgets(2));
    expect(find.text('65,00 zł/op.'), findsOneWidget);
  });
}
