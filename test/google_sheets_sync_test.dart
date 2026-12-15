import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/settings_page.dart';
import 'package:aps_rozliczenia/pages/sync_page.dart';
import 'package:aps_rozliczenia/services/excel_reader_service.dart';
import 'package:aps_rozliczenia/services/google_sheets_sync_service.dart';
import 'package:aps_rozliczenia/services/microsoft_excel_sync_service.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';

void main() {
  group('GoogleSheetsSyncService.parseSheetRows', () {
    const sampleHeaders = [
      '',
      'NR AUTA ',
      'data załadunku',
      'Dostawca',
      'towar',
      'ilość palet',
      'cena ',
      'firma transportowa',
      'stawka za fracht euro ',
      'czy Piotr zapłacił gotówką za transport?',
      'nr rej auta ',
      'fv za transport',
      'data rozładunku (lub planowana data rozładunku)',
      'Agencja celna ',
      'dok',
      'fv od agencji ',
      'SAD',
      'ZC 429',
      'UWAGI',
    ];

    test('parses real multi-good sheet rows, US dates, XXX/X, and mixed prices safely', () {
      final rows = <List<dynamic>>[
        [
          'REKLAMACJA',
          'A-1',
          '9/18/2026',
          'Bicofresh',
          'grejpfrut',
          '1',
          '11.5',
          'Novex ban',
          '1291.5',
          '',
          'WZ1934Y / WZ8371R; WZ378GV / WLS40FE',
          '184',
          '9/20/2026',
          'XXX',
          true,
          'XXX',
          'XXX',
          'XXX',
          'REKLAMACJA',
        ],
        [
          'INV. 202631014',
          '',
          '',
          '',
          'cytryna',
          '1',
          '13',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          true,
          '',
          '',
          '',
          '',
        ],
        [
          'ZAM.202610984',
          '',
          '',
          '',
          'mandarynka',
          '7',
          '15,75; 16',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          true,
          '',
          '',
          '',
          '',
        ],
        [
          '15-717',
          'A-2',
          '9/26/2026',
          'Konfrut',
          'cytryna',
          '26',
          '0.65',
          'Gulsan',
          '6000',
          '',
          '31 GZ 216 / 31 GZ 217',
          '1462',
          '10/2/2026',
          'PKS',
          true,
          '39/01824',
          'TAK',
          'TAK',
          'rozliczenie zabezpieczenia celnego',
        ],
        [
          'ZAM 3/09/26, 15-668',
          'A-3',
          '10/3/2026',
          'Akan',
          'cytryna',
          '26',
          '0.98',
          'Gulsan',
          'X',
          '',
          '31 HG 527 / 31 HG 528',
          'X',
          '10/9/2026',
          'XXX',
          true,
          'XXX',
          'XXX',
          'XXX',
          '',
        ],
      ];

      final parsed = GoogleSheetsSyncService.parseSheetRows(
        headers: sampleHeaders,
        rows: rows,
      );

      expect(parsed.trucks.length, 3);
      final byId = {for (final t in parsed.trucks) t.id: t};

      final a1 = byId['A-1']!;
      expect(a1.dostawca, 'Bicofresh');
      expect(a1.dataZaladunku, DateTime(2026, 9, 18));
      expect(a1.dataRozladunku, DateTime(2026, 9, 20));
      expect(a1.stawkaZaFrachtEuro, '1292'); // rounded for int(11) column
      expect(a1.dok, isTrue);
      expect(a1.sad, isTrue);
      expect(a1.zc299291, isTrue);
      expect(a1.goods.length, 3);
      expect(a1.goods[0].towar, 'grejpfrut');
      expect(a1.goods[0].cena, '11.50');
      expect(a1.goods[1].towar, 'cytryna');
      expect(a1.goods[1].cena, '13.00');
      expect(a1.goods[2].towar, 'mandarynka');
      expect(a1.goods[2].cena, '15.75'); // extracted first valid price

      final a2 = byId['A-2']!;
      expect(a2.dataRozladunku, DateTime(2026, 10, 2));
      expect(a2.stawkaZaFrachtEuro, '6000');
      expect(a2.agencjaCelna, 'PKS');
      expect(a2.fvOdAgencji, '39/01824');
      expect(a2.sad, isTrue);
      expect(a2.zc299291, isTrue);

      final a3 = byId['A-3']!;
      expect(a3.stawkaZaFrachtEuro, ''); // X placeholder cleared safely
      expect(a3.fvZaTransport, 'X'); // kept on varchar column
      expect(a3.sad, isTrue);
      expect(a3.zc299291, isTrue);

      // Should report human-readable warnings for 1291.5 and "15,75; 16".
      expect(parsed.warnings.length, 2);
    });

    test(
      'skips ID-only future placeholder rows and treats any non-empty/non-NIE DOK/SAD/ZC value as true',
      () {
        const headers = [
          'NR AUTA',
          'Dostawca',
          'dok',
          'SAD',
          'ZC 299',
        ];
        final rows = <List<dynamic>>[
          // Future pre-filled rows with nothing beyond truck ID -> skipped
          ['A-90', '', '', '', ''],
          ['A-91', '', 'FAŁSZ', 'NIE', ''],
          ['A-92', '', false, '', 'nie'],
          // Real trucks with various DOK / SAD / ZC markers
          ['A-10', 'Bicofresh', 'XXX', 'nie dotyczy', 'WNT'],
          ['A-11', 'Konfrut', 'NIE', '', '15.10.2026'],
          ['A-12', 'Akan', 'PRAWDA', 'XX', 'NIE'],
        ];

        final parsed = GoogleSheetsSyncService.parseSheetRows(
          headers: headers,
          rows: rows,
        );

        expect(parsed.trucks.map((t) => t.id).toList(), ['A-12', 'A-11', 'A-10']);

        final byId = {for (final t in parsed.trucks) t.id: t};
        expect(byId['A-10']!.dok, isTrue);
        expect(byId['A-10']!.sad, isTrue);
        expect(byId['A-10']!.zc299291, isTrue);

        expect(byId['A-11']!.dok, isFalse); // NIE -> false
        expect(byId['A-11']!.sad, isFalse); // empty -> false
        expect(byId['A-11']!.zc299291, isTrue); // non-empty date text -> true

        expect(byId['A-12']!.dok, isTrue);
        expect(byId['A-12']!.sad, isTrue); // XX -> true
        expect(byId['A-12']!.zc299291, isFalse); // NIE -> false
      },
    );

    test(
      'accepts euro-pallet counts above 26 and sums additive pallet notation',
      () {
        const headers = [
          'NR AUTA',
          'Dostawca',
          'towar',
          'ilość palet',
          'cena',
        ];
        final rows = <List<dynamic>>[
          ['A-283', 'La bonita fruta', 'śliwka', '33', '1'],
          ['A-12', 'Bicofresh', 'mandarynka', '4 + 1', '16'],
          ['A-19', 'Bicofresh', 'mandarynka', '2+3', '15,5'],
        ];

        final parsed = GoogleSheetsSyncService.parseSheetRows(
          headers: headers,
          rows: rows,
        );

        final byId = {for (final t in parsed.trucks) t.id: t};
        expect(byId['A-283']!.goods.single.iloscPalet, '33');
        expect(byId['A-12']!.goods.single.iloscPalet, '5');
        expect(byId['A-19']!.goods.single.iloscPalet, '5');
        expect(parsed.warnings.length, 2);
        expect(parsed.warnings[0], contains('zsumowano do 5'));
        expect(parsed.warnings[1], contains('zsumowano do 5'));
      },
    );
  });

  group('GoogleSheetsSyncService diff engine', () {
    test('preserves local Polish prices & calculation fields during import', () {
      final local = [
        Truck(
          id: 'A-57',
          dataZaladunku: DateTime(2024, 12, 20),
          dostawca: 'VODO',
          firmaTransportowa: 'GULSAN',
          stawkaZaFrachtEuro: '5400',
          kosztAgencji: '1000',
          dok: false,
          sad: true,
          zc299291: true,
          dojechalo: true,
          czyKg: false,
          vatTransport: true,
          kursEur: '4.35',
          iloscKgAuto: '20171',
          goods: const [
            GoodItem(
              id: 10,
              truckId: 'A-57',
              towar: 'Grejpfrut',
              iloscPalet: '16',
              cena: '0.75',
              iloscOpakowan: '785',
              iloscKgWOp: '15',
              iloscKg: '11775',
              cenaOpakowanie: '70.65',
              cenaPl: '4.71',
              cenaSprzedazy: '6.20',
              cenaSprzedazyJednostka: 'kg',
            ),
            GoodItem(
              id: 11,
              truckId: 'A-57',
              towar: 'Pomarańcz',
              iloscPalet: '10',
              cena: '0.90',
              iloscOpakowan: '603',
              iloscKgWOp: '14',
              iloscKg: '8442',
              cenaOpakowanie: '74.62',
              cenaPl: '5.33',
              cenaSprzedazy: '88.50',
              cenaSprzedazyJednostka: 'op',
            ),
          ],
        ),
        const Truck(id: 'A-99', dostawca: 'Lokalne auto'),
      ];

      final sheet = [
        Truck(
          id: 'A-57',
          dataZaladunku: DateTime(2024, 12, 20),
          dostawca: 'VODO',
          firmaTransportowa: 'GULSAN',
          stawkaZaFrachtEuro: '5400',
          dok: true, // changed in sheet
          sad: true,
          zc299291: true,
          goods: const [
            GoodItem(
              truckId: 'A-57',
              towar: 'grejpfrut',
              iloscPalet: '16',
              cena: '0.75',
            ),
            GoodItem(
              truckId: 'A-57',
              towar: 'Pomarańcz',
              iloscPalet: '10',
              cena: '0.9', // numerically equal to 0.90
            ),
          ],
        ),
        const Truck(id: 'A-100', dostawca: 'Nowe z arkusza'),
      ];

      final plan = GoogleSheetsSyncService.buildImportPlan(
        localTrucks: local,
        sheetTrucks: sheet,
        sheetName: '2026',
        fetchedAt: DateTime(2026, 11, 26),
        preserveLocalPrices: true,
        deleteLocalMissing: false,
      );

      expect(plan.toCreate.map((e) => e.truckId), ['A-100']);
      expect(plan.toUpdate.map((e) => e.truckId), ['A-57']);
      expect(plan.onlyInTarget.map((e) => e.truckId), ['A-99']);
      expect(plan.toDelete, isEmpty); // non-destructive default!

      final updated = plan.toUpdate.single;
      // Only DOK changed — numeric "0.9" vs "0.90" and case difference didn't alter goods pricing.
      expect(updated.fieldDiffs.any((d) => d.label == 'DOK'), isTrue);

      final resolved = updated.resolvedTruck!;
      expect(resolved.kursEur, '4.35');
      expect(resolved.kosztAgencji, '1000');
      expect(resolved.vatTransport, isTrue);
      expect(resolved.dojechalo, isTrue);
      expect(resolved.iloscKgAuto, '20171');
      expect(resolved.goods[0].id, 10);
      expect(resolved.goods[0].cenaPl, '4.71');
      expect(resolved.goods[0].iloscKg, '11775');
      expect(resolved.goods[0].cenaOpakowanie, '70.65');
      expect(resolved.goods[0].iloscOpakowan, '785');
      expect(resolved.goods[0].cenaSprzedazy, '6.20');
      expect(resolved.goods[0].cenaSprzedazyJednostka, 'kg');
      expect(resolved.goods[1].id, 11);
      expect(resolved.goods[1].cenaPl, '5.33');
      expect(resolved.goods[1].iloscKg, '8442');
      expect(resolved.goods[1].cenaOpakowanie, '74.62');
      expect(resolved.goods[1].cenaSprzedazy, '88.50');
      expect(resolved.goods[1].cenaSprzedazyJednostka, 'op');

      final overwritePlan = GoogleSheetsSyncService.buildImportPlan(
        localTrucks: local,
        sheetTrucks: sheet,
        sheetName: '2026',
        fetchedAt: DateTime(2026, 11, 26),
        preserveLocalPrices: false,
        deleteLocalMissing: false,
      );
      expect(overwritePlan.toUpdate.single.resolvedTruck!.dojechalo, isTrue);
    });

    test('export plan marks identical numeric values as unchanged', () {
      const local = [
        Truck(
          id: 'A-2',
          dostawca: 'Konfrut',
          stawkaZaFrachtEuro: '6000',
          goods: [
            GoodItem(truckId: 'A-2', towar: 'cytryna', iloscPalet: '26', cena: '0.65'),
          ],
        ),
      ];
      const sheet = [
        Truck(
          id: 'A-2',
          dostawca: 'Konfrut',
          stawkaZaFrachtEuro: '6000.0',
          goods: [
            GoodItem(truckId: 'A-2', towar: 'cytryna', iloscPalet: '26', cena: '0,650'),
          ],
        ),
      ];

      final plan = GoogleSheetsSyncService.buildExportPlan(
        localTrucks: local,
        sheetTrucks: sheet,
        sheetName: '2026',
        fetchedAt: DateTime(2026, 11, 26),
        deleteSheetMissing: false,
      );

      expect(plan.hasChanges, isFalse);
      expect(plan.unchanged.length, 1);
    });
  });

  group('SyncConfigStore', () {
    test('saves & restores config and pre-import backup snapshots', () async {
      final tempDir = await Directory.systemTemp.createTemp('aps_sync_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final store = SyncConfigStore(baseDirectory: tempDir);
      const cfg = SyncConfig(
        webAppUrl: 'https://script.google.com/macros/s/test/exec',
        token: 'sekret123',
        sheetGid: 1200400097,
      );
      await store.saveConfig(cfg);
      final loaded = await store.loadConfig();
      expect(loaded.webAppUrl, cfg.webAppUrl);
      expect(loaded.token, cfg.token);
      expect(loaded.sheetGid, 1200400097);

      final trucks = [
        Truck(
          id: 'A-57',
          dataZaladunku: DateTime(2024, 12, 20),
          dostawca: 'VODO',
          kursEur: '4.35',
          dojechalo: true,
          goods: const [
            GoodItem(
              id: 10,
              truckId: 'A-57',
              towar: 'Grejpfrut',
              cena: '0.75',
              cenaPl: '4.71',
              cenaSprzedazy: '88.50',
              cenaSprzedazyJednostka: 'op',
            ),
          ],
        ),
      ];

      final meta = await store.saveBackup(trucks, reason: 'Test backup');
      final backups = await store.listBackups();
      expect(backups.length, 1);
      expect(backups.first.truckCount, 1);
      expect(backups.first.goodCount, 1);

      final restored = await store.loadBackup(meta.filePath);
      expect(restored.length, 1);
      expect(restored.first.id, 'A-57');
      expect(restored.first.kursEur, '4.35');
      expect(restored.first.dojechalo, isTrue);
      expect(restored.first.goods.single.cenaPl, '4.71');
      expect(restored.first.goods.single.cenaSprzedazy, '88.50');
      expect(restored.first.goods.single.cenaSprzedazyJednostka, 'op');
    });
  });

  testWidgets(
      'SyncPage shows not-logged-in notice without login form and links to Settings',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var openedSettings = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SyncPage(
          configStore: _InMemorySyncConfigStore(),
          onOpenSettings: () => openedSettings = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Synchronizacja arkuszy'), findsOneWidget);
    expect(find.text('Brak połączenia z Arkuszem Google'), findsOneWidget);
    expect(find.text('Link Web App (Google Apps Script)'), findsNothing);
    expect(find.textContaining('gid='), findsNothing);
    expect(find.text('Google Sheets'), findsOneWidget);
    expect(find.text('Excel / Microsoft'), findsOneWidget);
    expect(find.text('Import: Arkusz → Program'), findsOneWidget);
    expect(find.text('Eksport: Program → Arkusz'), findsOneWidget);
    expect(find.text('Zachowaj polskie ceny'), findsOneWidget);
    expect(find.text('Sprawdź różnice'), findsOneWidget);

    await tester.tap(find.text('Przejdź do ustawień'));
    await tester.pump();
    expect(openedSettings, isTrue);
  });

  group('AppSettingsController', () {
    test('persists theme mode and seed color and caches ThemeData', () async {
      final tempDir = await Directory.systemTemp.createTemp('aps_settings_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final settings = AppSettingsController(baseDirectory: tempDir);
      final initialLight = settings.lightTheme;
      await settings.setThemeMode(ThemeMode.dark);
      // Switching light <-> dark reuses the cached ThemeData instance.
      expect(identical(settings.lightTheme, initialLight), isTrue);

      await settings.setSeedColor(const Color(0xFF0E7490));

      final reloaded = AppSettingsController(baseDirectory: tempDir);
      await reloaded.load();
      expect(reloaded.themeMode, ThemeMode.dark);
      expect(reloaded.seedColor.toARGB32(), const Color(0xFF0E7490).toARGB32());
    });
  });

  testWidgets(
      'SettingsPage switches theme/colors and opens Google Sheets setup wizard',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final settings = AppSettingsController(persistToDisk: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsPage(
            settingsController: settings,
            configStore: _InMemorySyncConfigStore(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ustawienia'), findsOneWidget);
    expect(find.text('Motyw i wygląd'), findsOneWidget);
    expect(find.text('Połączenie z Arkuszem Google'), findsOneWidget);
    // Raw credentials are hidden by default until user clicks "Połącz arkusz".
    expect(find.text('Nie jesteś zalogowany'), findsOneWidget);
    expect(find.text('Link Web App (Google Apps Script)'), findsNothing);
    expect(find.text('Skąd wziąć ten link?'), findsNothing);
    expect(find.text('Instrukcja i skrypt'), findsOneWidget);

    // Clicking "Połącz arkusz" reveals the form; "Anuluj" collapses it again.
    await tester.ensureVisible(find.text('Połącz arkusz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Połącz arkusz'));
    await tester.pumpAndSettle();
    expect(find.text('Link Web App (Google Apps Script)'), findsOneWidget);
    expect(find.text('Skąd wziąć ten link?'), findsNothing);

    await tester.ensureVisible(find.text('Anuluj'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anuluj'));
    await tester.pumpAndSettle();
    expect(find.text('Link Web App (Google Apps Script)'), findsNothing);

    // All curated color presets fit cleanly on a single row without wrapping.
    final firstY = tester
        .getCenter(find.text(AppSettingsController.colorPresets.first.name))
        .dy;
    for (final preset in AppSettingsController.colorPresets) {
      final y = tester.getCenter(find.text(preset.name)).dy;
      expect((y - firstY).abs(), lessThan(2.0));
    }

    // Switch to dark mode and pick a color preset.
    await tester.ensureVisible(find.text('Ciemny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ciemny'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.dark);

    await tester.ensureVisible(find.text('Morski'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Morski'));
    await tester.pumpAndSettle();
    expect(settings.seedColor.toARGB32(), const Color(0xFF0E7490).toARGB32());

    // Opens setup wizard dialog from Settings.
    await tester.ensureVisible(find.text('Instrukcja i skrypt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instrukcja i skrypt'));
    await tester.pumpAndSettle();

    expect(find.text('Jednorazowa konfiguracja Google Sheets'), findsOneWidget);
    expect(find.text('Kopiuj gotowy skrypt (Code.gs)'), findsOneWidget);
  });

  testWidgets(
      'SettingsPage shows clean logged-in state without exposing URL/token until Zmień',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = _InMemorySyncConfigStore()
      .._config = const SyncConfig(
        webAppUrl: 'https://script.google.com/macros/s/secret/exec',
        token: 'tajny-token',
      );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsPage(
            settingsController: AppSettingsController(persistToDisk: false),
            configStore: store,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Jesteś zalogowany do Arkusza Google'), findsOneWidget);
    expect(find.text('Zmień'), findsOneWidget);
    expect(find.text('Wyloguj'), findsOneWidget);
    expect(find.textContaining('script.google.com'), findsNothing);
    expect(find.text('Link Web App (Google Apps Script)'), findsNothing);

    await tester.ensureVisible(find.text('Zmień'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zmień'));
    await tester.pumpAndSettle();
    expect(find.text('Link Web App (Google Apps Script)'), findsOneWidget);
  });

  group('ExcelReaderService & Polish .xlsx format', () {
    test(
      'reads real .xlsx workbook with Polish headers, PRAWDA, dd.MM.yyyy, serial dates, decimal commas, and multi-good rows',
      () {
        final xlsxBytes = _buildSamplePolishXlsx();

        final sheetNames = ExcelReaderService.listSheetNames(xlsxBytes);
        expect(sheetNames, ['Info', 'Sezon 2026']);

        // Auto-detects the sheet containing NR AUTA even when it is not the first sheet.
        final table = ExcelReaderService.readWorkbook(xlsxBytes);
        expect(table.sheetName, 'Sezon 2026');
        expect(table.headers.contains('NR AUTA '), isTrue);

        final parsed = GoogleSheetsSyncService.parseSheetRows(
          headers: table.headers,
          rows: table.rows,
        );

        expect(parsed.trucks.length, 4);
        final byId = {for (final t in parsed.trucks) t.id: t};

        final a1 = byId['A-1']!;
        expect(a1.id, 'A-1');
        expect(a1.dataZaladunku, DateTime(2026, 9, 18));
        expect(a1.dostawca, 'Bicofresh');
        expect(a1.firmaTransportowa, 'Novex ban');
        expect(a1.stawkaZaFrachtEuro, '1292');
        expect(a1.nrRejAuta, 'WZ1934Y / WZ8371R; WZ378GV / WLS40FE');
        expect(a1.fvZaTransport, '184');
        expect(a1.dataRozladunku, DateTime(2026, 9, 20));
        expect(a1.agencjaCelna, 'XXX');
        expect(a1.dok, isTrue); // PRAWDA -> true
        expect(a1.sad, isTrue); // XXX -> true (not required / done)
        expect(a1.zc299291, isTrue); // XXX -> true
        expect(a1.uwagi, 'REKLAMACJA');
        expect(a1.goods.length, 3);
        expect(a1.goods[0].towar, 'grejpfrut');
        expect(a1.goods[0].iloscPalet, '1');
        expect(a1.goods[0].cena, '11.50');
        expect(a1.goods[1].towar, 'cytryna');
        expect(a1.goods[1].cena, '13.00');
        expect(a1.goods[2].towar, 'mandarynka');
        expect(a1.goods[2].iloscPalet, '7');
        expect(a1.goods[2].cena, '15.75');

        final a2 = byId['A-2']!;
        expect(a2.id, 'A-2');
        expect(a2.dataZaladunku, DateTime(2026, 9, 26)); // Excel serial date 46291
        expect(a2.dataRozladunku, DateTime(2026, 10, 2));
        expect(a2.dostawca, 'Konfrut');
        expect(a2.stawkaZaFrachtEuro, '6000');
        expect(a2.agencjaCelna, 'PKS');
        expect(a2.dok, isTrue);
        expect(a2.fvOdAgencji, '39/01824');
        expect(a2.sad, isTrue);
        expect(a2.zc299291, isTrue); // ZC 429 -> TAK
        expect(a2.uwagi, 'rozliczenie zabezpieczenia celnego');
        expect(a2.goods.single.towar, 'cytryna');
        expect(a2.goods.single.cena, '0.65');

        final a3 = byId['A-3']!;
        expect(a3.id, 'A-3');
        expect(a3.stawkaZaFrachtEuro, ''); // X placeholder cleared safely
        expect(a3.fvZaTransport, 'X');
        expect(a3.goods.single.cena, '0.98');

        final a4 = byId['A-4']!;
        expect(a4.id, 'A-4');
        expect(a4.goods.single.towar, 'mandarynka');
        expect(a4.goods.single.cena, '1.00');
      },
    );
  });

  group('MicrosoftExcelSyncService & dual SyncConfigStore', () {
    test('encodes OneDrive / SharePoint links into Graph API u! share tokens',
        () {
      final token = MicrosoftExcelSyncService.encodeShareUrlForGraph(
        'https://contoso.sharepoint.com/:x:/s/team/Ef123?e=abc',
      );
      expect(token.startsWith('u!'), isTrue);
      expect(token.contains('='), isFalse);
      expect(token.contains('+'), isFalse);
      expect(token.contains('/'), isFalse);
    });

    test(
      'persists both Google Sheets and Microsoft Excel connections independently',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('aps_dual_sync_test_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final store = SyncConfigStore(baseDirectory: tempDir);
        const both = SyncConfig(
          webAppUrl: 'https://script.google.com/macros/s/test/exec',
          token: 'g-secret',
          microsoftExcel: MicrosoftExcelConfig(
            mode: ExcelSourceMode.microsoft365,
            clientId: '11111111-2222-3333-4444-555555555555',
            tenantId: 'organizations',
            oneDriveFileUrl: 'https://contoso.sharepoint.com/file.xlsx',
            sheetName: 'Sezon 2026',
            accountEmail: 'user@firma.pl',
            accessToken: 'ms-access',
            refreshToken: 'ms-refresh',
          ),
        );

        await store.saveConfig(both);
        final loaded = await store.loadConfig();

        expect(loaded.isGoogleConfigured, isTrue);
        expect(loaded.isMicrosoftConfigured, isTrue);
        expect(loaded.microsoftExcel.accountEmail, 'user@firma.pl');
        expect(loaded.microsoftExcel.sheetName, 'Sezon 2026');

        // Logging out of Google preserves Microsoft Excel auth untouched.
        await store.saveConfig(
          loaded.copyWith(webAppUrl: '', token: ''),
        );
        final afterGoogleLogout = await store.loadConfig();
        expect(afterGoogleLogout.isGoogleConfigured, isFalse);
        expect(afterGoogleLogout.isMicrosoftConfigured, isTrue);
        expect(afterGoogleLogout.microsoftExcel.accessToken, 'ms-access');
      },
    );
  });

  testWidgets(
    'SettingsPage supports simultaneous Google + Microsoft Excel login with collapsed credentials',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = _InMemorySyncConfigStore()
        .._config = const SyncConfig(
          webAppUrl: 'https://script.google.com/macros/s/secret/exec',
          token: 'google-token',
          microsoftExcel: MicrosoftExcelConfig(
            mode: ExcelSourceMode.localFile,
            localFilePath: r'C:\Users\Test\OneDrive\Rozliczenia.xlsx',
          ),
        );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              settingsController: AppSettingsController(persistToDisk: false),
              configStore: store,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Jesteś zalogowany do Arkusza Google'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Microsoft Excel / OneDrive'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Microsoft Excel / OneDrive'), findsOneWidget);
      expect(find.text('Tylko odczyt'), findsOneWidget);
      expect(find.text('Połączono z arkuszem Excel'), findsOneWidget);

      final excelCard = find.ancestor(
        of: find.text('Microsoft Excel / OneDrive'),
        matching: find.byType(Card),
      );
      final excelChangeBtn = find.descendant(
        of: excelCard,
        matching: find.text('Zmień'),
      );
      final excelLogoutBtn = find.descendant(
        of: excelCard,
        matching: find.text('Wyloguj'),
      );
      expect(excelChangeBtn, findsOneWidget);
      expect(excelLogoutBtn, findsOneWidget);
      expect(
        find.ancestor(
          of: excelChangeBtn,
          matching: find.bySubtype<FilledButton>(),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: excelLogoutBtn,
          matching: find.bySubtype<OutlinedButton>(),
        ),
        findsOneWidget,
      );

      // Raw file path input is hidden until user clicks "Zmień".
      expect(find.text('Ścieżka do pliku Excel (.xlsx)'), findsNothing);

      await tester.ensureVisible(excelChangeBtn);
      await tester.pumpAndSettle();
      await tester.tap(excelChangeBtn);
      await tester.pumpAndSettle();

      expect(find.text('Plik na dysku / OneDrive'), findsOneWidget);
      expect(find.text('Microsoft 365 (chmura)'), findsOneWidget);
      expect(find.text('Ścieżka do pliku Excel (.xlsx)'), findsOneWidget);

      // Switch to Microsoft 365 cloud mode inside the form.
      await tester.ensureVisible(find.text('Microsoft 365 (chmura)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Microsoft 365 (chmura)'));
      await tester.pumpAndSettle();
      expect(find.text('Application (Client) ID'), findsOneWidget);
      expect(find.text('Zaloguj przez Microsoft'), findsOneWidget);

      // Opens Microsoft setup instructions dialog.
      await tester.ensureVisible(find.text('Instrukcja'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Instrukcja'));
      await tester.pumpAndSettle();
      expect(
        find.text('Podłączenie pliku Excel / OneDrive'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'SyncPage switches between Google Sheets and read-only Excel and groups buttons without wide gap',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = _InMemorySyncConfigStore()
        .._config = const SyncConfig(
          webAppUrl: 'https://script.google.com/macros/s/test/exec',
          microsoftExcel: MicrosoftExcelConfig(
            mode: ExcelSourceMode.localFile,
            localFilePath: r'C:\Users\Test\OneDrive\Rozliczenia.xlsx',
          ),
        );

      await tester.pumpWidget(
        MaterialApp(
          home: SyncPage(configStore: store),
        ),
      );
      await tester.pumpAndSettle();

      // Google Sheets selected by default when both are configured.
      expect(find.text('Import: Arkusz → Program'), findsOneWidget);
      expect(find.text('Eksport: Program → Arkusz'), findsOneWidget);

      // Verify "Sprawdź różnice" sits closely next to the direction switcher (no huge wide-screen gap).
      final directionRect = tester.getRect(find.byType(SegmentedButton<SyncDirection>));
      final checkBtnRect = tester.getRect(
        find.widgetWithText(FilledButton, 'Sprawdź różnice'),
      );
      final horizontalGap = checkBtnRect.left - directionRect.right;
      expect(horizontalGap, greaterThanOrEqualTo(0));
      expect(horizontalGap, lessThan(48));

      // Switch to Excel / Microsoft -> strictly read-only, Export disappears!
      await tester.tap(find.text('Excel / Microsoft'));
      await tester.pumpAndSettle();

      expect(find.text('Eksport: Program → Arkusz'), findsNothing);
      expect(find.text('Import: Excel → Program (tylko odczyt)'), findsOneWidget);
      expect(find.text('Zachowaj polskie ceny'), findsOneWidget);
    },
  );

  testWidgets(
    'SyncPage auto-selects Excel / Microsoft when only Excel is configured',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = _InMemorySyncConfigStore()
        .._config = const SyncConfig(
          microsoftExcel: MicrosoftExcelConfig(
            mode: ExcelSourceMode.localFile,
            localFilePath: r'C:\Users\Test\OneDrive\Rozliczenia.xlsx',
          ),
        );

      await tester.pumpWidget(
        MaterialApp(
          home: SyncPage(configStore: store),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Import: Excel → Program (tylko odczyt)'), findsOneWidget);
      expect(find.text('Eksport: Program → Arkusz'), findsNothing);
      expect(find.text('Brak połączenia z Arkuszem Google'), findsNothing);
    },
  );
}

/// Builds a valid in-memory OOXML (.xlsx) workbook matching the user's real
/// Polish spreadsheet layout (with a dummy first sheet to test auto-detection,
/// shared strings, Polish booleans, Excel serial dates, and multi-good rows).
Uint8List _buildSamplePolishXlsx() {
  const workbookXml = '''<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Info" sheetId="1" r:id="rId1"/>
    <sheet name="Sezon 2026" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>''';

  const relsXml = '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Target="worksheets/sheet2.xml"/>
</Relationships>''';

  // Style 0 = general, Style 1 = built-in date (numFmtId 14)
  const stylesXml = '''<?xml version="1.0" encoding="UTF-8"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <cellXfs count="2">
    <xf numFmtId="0"/>
    <xf numFmtId="14"/>
  </cellXfs>
</styleSheet>''';

  const sheet1Xml = '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1"><c r="A1" t="inlineStr"><is><t>Notatki</t></is></c></row>
  </sheetData>
</worksheet>''';

  String inlineCell(String ref, String text) {
    final escaped = text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    return '<c r="$ref" t="inlineStr"><is><t>$escaped</t></is></c>';
  }

  String colName(int idx) {
    var n = idx;
    final buf = StringBuffer();
    while (n >= 0) {
      buf.writeCharCode(65 + (n % 26));
      n = (n ~/ 26) - 1;
    }
    return buf.toString().split('').reversed.join();
  }

  String buildRow(int rowNum, List<String> cells) {
    final buf = StringBuffer('<row r="$rowNum">');
    for (var i = 0; i < cells.length; i++) {
      final val = cells[i];
      if (val.isEmpty) continue;
      buf.write(inlineCell('${colName(i)}$rowNum', val));
    }
    buf.write('</row>');
    return buf.toString();
  }

  final headers = [
    '',
    'NR AUTA ',
    'data załadunku',
    'Dostawca',
    'towar',
    'ilość palet',
    'cena ',
    'firma transportowa',
    'stawka za fracht euro ',
    'nr rej auta ',
    'fv za transport',
    'data rozładunku (lub planowana data rozładunku)',
    'Agencja celna ',
    'dok',
    'fv od agencji ',
    'SAD',
    'ZC 429',
    'UWAGI',
  ];

  // Row A-2 uses an Excel numeric serial date (46291 = 2026-09-26) styled with s="1"
  // and an OOXML boolean t="b" (<v>1</v>) to test native Excel cell types too.
  final rowA2 = '<row r="5">'
      '${inlineCell('A5', '15-717')}'
      '${inlineCell('B5', 'A-2')}'
      '<c r="C5" s="1"><v>46291</v></c>'
      '${inlineCell('D5', 'Konfrut')}'
      '${inlineCell('E5', 'cytryna')}'
      '<c r="F5"><v>26</v></c>'
      '${inlineCell('G5', '0,65')}'
      '${inlineCell('H5', 'Gulsan')}'
      '<c r="I5"><v>6000</v></c>'
      '${inlineCell('J5', '31 GZ 216 / 31 GZ 217')}'
      '${inlineCell('K5', '1462')}'
      '${inlineCell('L5', '02.10.2026')}'
      '${inlineCell('M5', 'PKS')}'
      '<c r="N5" t="b"><v>1</v></c>'
      '${inlineCell('O5', '39/01824')}'
      '${inlineCell('P5', 'TAK')}'
      '${inlineCell('Q5', 'TAK')}'
      '${inlineCell('R5', 'rozliczenie zabezpieczenia celnego')}'
      '</row>';

  final sheet2Xml = '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    ${buildRow(1, headers)}
    ${buildRow(2, [
      'REKLAMACJA',
      'A-1',
      '18.09.2026',
      'Bicofresh',
      'grejpfrut',
      '1',
      '11,5',
      'Novex ban',
      '1291,5',
      'WZ1934Y / WZ8371R; WZ378GV / WLS40FE',
      '184',
      '20.09.2026',
      'XXX',
      'PRAWDA',
      'XXX',
      'XXX',
      'XXX',
      'REKLAMACJA',
    ])}
    ${buildRow(3, [
      'INV. 202631014',
      '',
      '',
      '',
      'cytryna',
      '1',
      '13',
      '',
      '',
      '',
      '',
      '',
      '',
      'PRAWDA',
      '',
      '',
      '',
      '',
    ])}
    ${buildRow(4, [
      'ZAM.202610984',
      '',
      '',
      '',
      'mandarynka',
      '7',
      '15,75; 16',
      '',
      '',
      '',
      '',
      '',
      '',
      'PRAWDA',
      '',
      '',
      '',
      '',
    ])}
    $rowA2
    ${buildRow(6, [
      'ZAM 3/09/26, 15-668',
      'A-3',
      '03.10.2026',
      'Akan',
      'cytryna',
      '26',
      '0,98',
      'Gulsan',
      'X',
      '31 HG 527 / 31 HG 528',
      'X',
      '09.10.2026',
      'XXX',
      'PRAWDA',
      'XXX',
      'XXX',
      'XXX',
      '',
    ])}
    ${buildRow(7, [
      'ZAM 7/09/26, 15-682',
      'A-4',
      '07.10.2026',
      'Akan',
      'mandarynka',
      '26',
      '1',
      'Gulsan',
      'X',
      '31 HG 818 / 31 HG 819',
      'X',
      '15.10.2026',
      'XXX',
      'PRAWDA',
      'XXX',
      'XXX',
      'XXX',
      '',
    ])}
  </sheetData>
</worksheet>''';

  final archive = Archive()
    ..addFile(ArchiveFile.string('xl/workbook.xml', workbookXml))
    ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', relsXml))
    ..addFile(ArchiveFile.string('xl/styles.xml', stylesXml))
    ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sheet1Xml))
    ..addFile(ArchiveFile.string('xl/worksheets/sheet2.xml', sheet2Xml));

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

class _InMemorySyncConfigStore extends SyncConfigStore {
  final Map<String, SyncConfig> _configs = {};

  SyncConfig get _config => _configs['2026-2027'] ?? const SyncConfig();
  set _config(SyncConfig value) => _configs['2026-2027'] = value;

  String _keyFor(String? season) => season?.trim().isNotEmpty == true
      ? season!.trim()
      : '2026-2027';

  @override
  Future<SyncConfig> loadConfig({String? season}) async =>
      season == null ? _config : (_configs[_keyFor(season)] ?? const SyncConfig());

  @override
  Future<void> saveConfig(SyncConfig config, {String? season}) async {
    _configs[_keyFor(season)] = config;
    notifyListeners();
  }

  @override
  Future<Map<String, SyncConfig>> loadAllSeasonConfigs() async =>
      Map<String, SyncConfig>.from(_configs);

  @override
  Future<void> saveAllSeasonConfigs(Map<String, SyncConfig> configs) async {
    _configs.addAll(configs);
    notifyListeners();
  }

  @override
  Future<List<BackupSnapshotMeta>> listBackups() async => const [];
}
