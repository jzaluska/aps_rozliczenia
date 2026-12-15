import 'dart:io';

import 'package:aps_rozliczenia/main.dart';
import 'package:aps_rozliczenia/models/season.dart';
import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/active_prices_page.dart';
import 'package:aps_rozliczenia/pages/panel.dart';
import 'package:aps_rozliczenia/pages/settings_page.dart';
import 'package:aps_rozliczenia/services/database_config_store.dart';
import 'package:aps_rozliczenia/services/settings_bundle_service.dart';
import 'package:aps_rozliczenia/services/symfonia_pz_service.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/state/app_navigation.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/state/truck_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('SeasonHelper domain rules', () {
    test('seasons start in September and end in August', () {
      expect(SeasonHelper.defaultSeason, '2026-2027');
      expect(SeasonHelper.seasonForDate(DateTime(2026, 8, 31)), '2025-2026');
      expect(SeasonHelper.seasonForDate(DateTime(2026, 9, 1)), '2026-2027');
      expect(SeasonHelper.seasonForDate(DateTime(2026, 12, 14)), '2026-2027');
      expect(SeasonHelper.seasonForDate(DateTime(2027, 8, 31)), '2026-2027');
      expect(SeasonHelper.seasonForDate(DateTime(2027, 9, 1)), '2027-2028');

      final range = SeasonHelper.dateRangeForSeason('2026-2027');
      expect(range.start, DateTime(2026, 9, 1));
      expect(range.end, DateTime(2027, 8, 31, 23, 59, 59));
      expect(SeasonHelper.isDateInSeason(DateTime(2026, 9, 1), '2026-2027'), isTrue);
      expect(SeasonHelper.isDateInSeason(DateTime(2026, 8, 31), '2026-2027'), isFalse);

      expect(SeasonHelper.previousSeason('2026-2027'), '2025-2026');
      expect(SeasonHelper.nextSeason('2026-2027'), '2027-2028');
      expect(SeasonHelper.isValidSeasonId('2024-2025'), isTrue);
      expect(SeasonHelper.isValidSeasonId('2024-2026'), isFalse);
      expect(SeasonHelper.isValidSeasonId('invalid'), isFalse);
    });

    test('sortSeasonsDesc and isSeasonArchived detect finished seasons properly', () {
      final sorted = SeasonHelper.sortSeasonsDesc([
        '2025-2026',
        '2027-2028',
        '2026-2027',
        '2025-2026',
        'bad-value',
      ]);
      expect(sorted, ['2027-2028', '2026-2027', '2025-2026']);

      expect(
        SeasonHelper.isSeasonArchived('2026-2027', ['2026-2027']),
        isFalse,
      );
      expect(
        SeasonHelper.isSeasonArchived('2025-2026', ['2026-2027', '2025-2026']),
        isTrue,
      );
      expect(
        SeasonHelper.isSeasonArchived('2026-2027', ['2026-2027', '2025-2026']),
        isFalse,
      );
      expect(
        SeasonHelper.isSeasonArchived(
          '2026-2027',
          ['2027-2028', '2026-2027', '2025-2026'],
        ),
        isTrue,
      );
    });
  });

  group('Per-season Excel & Sync configuration + Bundle/QR transfer', () {
    test(
      'SyncConfigStore saves Excel & Google configs separately per season while sharing Microsoft OAuth tokens',
      () async {
        final tempDir =
            Directory.systemTemp.createTempSync('aps_season_sync_test_');
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final store = SyncConfigStore(baseDirectory: tempDir);

        await store.saveConfig(
          const SyncConfig(
            webAppUrl: 'https://script.google.com/macros/s/s2627/exec',
            sheetGid: 101,
            microsoftExcel: MicrosoftExcelConfig(
              mode: ExcelSourceMode.microsoft365,
              clientId: 'client-shared-id',
              tenantId: 'tenant-1',
              oneDriveFileUrl: 'https://onedrive.live.com/file_2026_2027.xlsx',
              sheetName: 'Sezon 26-27',
              accountEmail: 'biuro@aps.pl',
              accessToken: 'tok-access',
              refreshToken: 'tok-refresh',
            ),
          ),
          season: '2026-2027',
        );

        await store.saveConfig(
          const SyncConfig(
            webAppUrl: 'https://script.google.com/macros/s/s2526/exec',
            sheetGid: 202,
            microsoftExcel: MicrosoftExcelConfig(
              mode: ExcelSourceMode.localFile,
              localFilePath: r'C:\Dane\Archiwum_2025_2026.xlsx',
              sheetName: 'Arkusz 25-26',
            ),
          ),
          season: '2025-2026',
        );

        final cfg2627 = await store.loadConfig(season: '2026-2027');
        final cfg2526 = await store.loadConfig(season: '2025-2026');
        final cfgNew2425 = await store.loadConfig(season: '2024-2025');

        expect(cfg2627.sheetGid, 101);
        expect(
          cfg2627.microsoftExcel.oneDriveFileUrl,
          'https://onedrive.live.com/file_2026_2027.xlsx',
        );
        expect(cfg2627.microsoftExcel.sheetName, 'Sezon 26-27');

        expect(cfg2526.sheetGid, 202);
        expect(
          cfg2526.microsoftExcel.localFilePath,
          r'C:\Dane\Archiwum_2025_2026.xlsx',
        );
        expect(cfg2526.microsoftExcel.sheetName, 'Arkusz 25-26');
        // Shared M365 OAuth tokens are inherited if season has none, while keeping its own local file!
        expect(cfg2526.microsoftExcel.accountEmail, 'biuro@aps.pl');

        // Brand-new season starts without Excel/Google file configured, while preserving M365 login.
        expect(cfgNew2425.isGoogleConfigured, isFalse);
        expect(cfgNew2425.isMicrosoftConfigured, isFalse);
        expect(cfgNew2425.microsoftExcel.refreshToken, 'tok-refresh');
        expect(cfgNew2425.microsoftExcel.oneDriveFileUrl, isEmpty);
      },
    );

    test(
      'SettingsBundle and QR payload round-trip season configs and season lists',
      () async {
        final bundle = SettingsBundle(
          database: const DatabaseConfig(
            host: 'mysql.aps.pl',
            port: 3306,
            user: 'aps',
            password: 'secret',
            database: 'aps_db',
          ),
          activeSeason: '2025-2026',
          availableSeasons: const ['2026-2027', '2025-2026'],
          seasonSyncConfigs: const {
            '2026-2027': SyncConfig(
              webAppUrl: 'https://script.google.com/macros/s/cur/exec',
              sheetGid: 1,
            ),
            '2025-2026': SyncConfig(
              webAppUrl: 'https://script.google.com/macros/s/old/exec',
              sheetGid: 2,
            ),
          },
        );

        final encoded = SettingsBundleService.encodeBundle(
          bundle,
          password: 'pass',
          iterations: 2000,
        );
        final decoded = SettingsBundleService.decodeBundle(
          encoded,
          password: 'pass',
        );

        expect(decoded.activeSeason, '2025-2026');
        expect(decoded.availableSeasons, ['2026-2027', '2025-2026']);
        expect(decoded.seasonSyncConfigs?['2026-2027']?.sheetGid, 1);
        expect(decoded.seasonSyncConfigs?['2025-2026']?.sheetGid, 2);

        final qr = SettingsBundleService.encodeDatabaseForQr(
          bundle.database!,
          activeSeason: '2025-2026',
          availableSeasons: const ['2026-2027', '2025-2026'],
          iterations: 2000,
        );
        final qrPayload = SettingsBundleService.decodeAndroidQrPayload(qr);
        expect(qrPayload.activeSeason, '2025-2026');
        expect(qrPayload.availableSeasons, ['2026-2027', '2025-2026']);
      },
    );
  });

  group('Multi-season Desktop UI', () {
    testWidgets(
      'SettingsPage lets user create past/future/custom seasons and displays separate Excel per season',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final tempDir =
            Directory.systemTemp.createTempSync('aps_settings_season_ui_');
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final settings = AppSettingsController(persistToDisk: false);
        final dbStore = DatabaseConfigStore(baseDirectory: tempDir);
        final symService = SymfoniaPzService(baseDirectory: tempDir);
        final syncStore = SyncConfigStore(baseDirectory: tempDir);

        await syncStore.saveConfig(
          const SyncConfig(
            microsoftExcel: MicrosoftExcelConfig(
              mode: ExcelSourceMode.localFile,
              localFilePath: r'C:\Pliki\Nowy_2026_2027.xlsx',
            ),
          ),
          season: '2026-2027',
        );
        await syncStore.saveConfig(
          const SyncConfig(
            microsoftExcel: MicrosoftExcelConfig(
              mode: ExcelSourceMode.localFile,
              localFilePath: r'C:\Pliki\Stary_2025_2026.xlsx',
            ),
          ),
          season: '2025-2026',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SettingsPage(
                settingsController: settings,
                configStore: syncStore,
                databaseConfigStore: dbStore,
                symfoniaService: symService,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sezon rozliczeniowy'), findsOneWidget);
        expect(find.text('Aktualny sezon'), findsOneWidget);
        expect(find.textContaining('Dodaj poprzedni'), findsNothing);
        expect(find.textContaining('Dodaj następny'), findsNothing);
        expect(find.widgetWithText(FilledButton, 'Dodaj sezon'), findsOneWidget);

        final activeChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '2026-2027'),
        );
        expect(activeChip.selected, isTrue);
        expect(activeChip.showCheckmark, isFalse);

        // Verify current season's Excel path is shown.
        await tester.scrollUntilVisible(
          find.textContaining('Nowy_2026_2027.xlsx'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Nowy_2026_2027.xlsx'),
          findsOneWidget,
        );

        // Create previous season backward in time (2025-2026) via "Dodaj sezon".
        await tester.scrollUntilVisible(
          find.text('Dodaj sezon'),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dodaj sezon'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Utworzy sezon 2025-2026'),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Dodaj sezon'),
          ),
        );
        await tester.pumpAndSettle();

        expect(settings.activeSeason, '2025-2026');
        expect(settings.isArchivedSeason, isTrue);
        expect(find.text('Sezon archiwalny (zakończony)'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.textContaining('Stary_2025_2026.xlsx'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Stary_2025_2026.xlsx'),
          findsOneWidget,
        );

        // Create custom earlier season via dialog ("Dodaj sezon" -> 2023 => 2023-2024).
        await tester.scrollUntilVisible(
          find.text('Dodaj sezon'),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dodaj sezon'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Rok rozpoczęcia sezonu (wrzesień)',
          ),
          '2023',
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Utworzy sezon 2023-2024'),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Dodaj sezon'),
          ),
        );
        await tester.pumpAndSettle();

        expect(settings.activeSeason, '2023-2024');
        expect(
          settings.availableSeasons,
          ['2026-2027', '2025-2026', '2023-2024'],
        );
      },
    );

    testWidgets(
      'PanelWidget displays current season badge and prominent archived banner when finished season is active',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        TruckRepository.instance.setTestState(trucks: const [], hasLoadedOnce: true);
        addTearDown(
          () => TruckRepository.instance.setTestState(trucks: const [], hasLoadedOnce: false),
        );

        final settings = AppSettingsController(persistToDisk: false);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PanelWidget(settingsController: settings),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('panel_active_season_badge')), findsOneWidget);
        expect(find.text('Sezon 2026-2027'), findsOneWidget);
        expect(find.byKey(const ValueKey('panel_archived_season_banner')), findsNothing);

        await settings.addSeason('2025-2026', select: true);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('panel_archived_season_banner')),
          findsOneWidget,
        );
        expect(
          find.text('SEZON ARCHIWALNY: 2025-2026 (ZAKOŃCZONY)'),
          findsOneWidget,
        );
        expect(find.text('Wróć do 2026-2027'), findsOneWidget);

        await tester.tap(find.text('Wróć do 2026-2027'));
        await tester.pumpAndSettle();

        expect(settings.activeSeason, '2026-2027');
        expect(
          find.byKey(const ValueKey('panel_archived_season_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'MyHomePage hides Śledzik in archived season while keeping settlements, PZ, and profits',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        TruckRepository.instance.setTestState(trucks: const [], hasLoadedOnce: true);
        addTearDown(() {
          AppNavigationController.instance.reset();
          TruckRepository.instance.setTestState(trucks: const [], hasLoadedOnce: false);
        });

        final settings = AppSettingsController(persistToDisk: false);
        final nav = AppNavigationController.instance..reset();

        await tester.pumpWidget(
          MyApp(
            settingsController: settings,
            navigationController: nav,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('sidebar_season_badge')), findsOneWidget);
        expect(find.text('Śledzik'), findsOneWidget);
        expect(find.text('Zakup'), findsOneWidget);
        expect(find.text('Cennik'), findsOneWidget);
        expect(find.text('PZ'), findsOneWidget);
        expect(find.text('Zysk'), findsOneWidget);
        expect(find.text('Zestaw.'), findsOneWidget);

        // Open Śledzik first, then switch to archived season -> Śledzik is hidden and tab falls back to Panel.
        nav.selectTab(AppTabIndex.sledzik);
        await tester.pumpAndSettle();
        expect(nav.selectedIndex, AppTabIndex.sledzik);

        await settings.addSeason('2025-2026', select: true);
        await tester.pumpAndSettle();

        expect(find.text('Śledzik'), findsNothing);
        expect(find.text('Zakup'), findsOneWidget);
        expect(find.text('Cennik'), findsOneWidget);
        expect(find.text('PZ'), findsOneWidget);
        expect(find.text('Zysk'), findsOneWidget);
        expect(find.text('Zestaw.'), findsOneWidget);
        expect(nav.selectedIndex, AppTabIndex.panel);

        // Ctrl+3 shortcut does not navigate to Śledzik while in an archived season.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.digit3);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.digit3);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(nav.selectedIndex, AppTabIndex.panel);
      },
    );

    testWidgets(
      'ActivePricesPage hides Dzisiaj/W drodze tabs and unloading banner in archived season',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final settings = AppSettingsController(persistToDisk: false);
        await settings.addSeason('2025-2026', select: true);

        final today = DateTime(2026, 5, 10);
        final truck = Truck(
          id: 'A-10',
          dostawca: 'Globus',
          dataRozladunku: today,
          sad: true,
          zc299291: true,
          dojechalo: true,
          goods: const [
            GoodItem(
              id: 1,
              truckId: 'A-10',
              towar: 'Pomidor',
              iloscKg: '1000',
              cenaPl: '5.50',
              cenaOpakowanie: '27.50',
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ActivePricesPage(
                trucksOverride: [truck],
                todayOverride: today,
                settingsController: settings,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Dzisiaj ('), findsNothing);
        expect(find.textContaining('W drodze ('), findsNothing);
        expect(find.text('Wszystkie (1)'), findsOneWidget);
        expect(find.text('Archiwum sezonu 2025-2026'), findsOneWidget);
        expect(find.byType(UnloadingScheduleBanner), findsNothing);
        expect(find.text('Globus'), findsOneWidget);
      },
    );
  });
}
