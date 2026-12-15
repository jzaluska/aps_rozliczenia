import 'dart:convert';
import 'dart:io';

import 'package:aps_rozliczenia/models/sledzik.dart';
import 'package:aps_rozliczenia/pages/settings_page.dart';
import 'package:aps_rozliczenia/services/database_config_store.dart';
import 'package:aps_rozliczenia/services/settings_bundle_service.dart';
import 'package:aps_rozliczenia/services/sledzik_store.dart';
import 'package:aps_rozliczenia/services/symfonia_pz_service.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/services/windows_dpapi_crypto.dart';
import 'package:aps_rozliczenia/services/windows_odbc_helper.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/widgets/state_views.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('WindowsDpapiCrypto', () {
    test('round-trips secrets including Polish characters without storing plaintext', () {
      const secret = 'TajneHasło!@#2026_Żółć';
      final encrypted = WindowsDpapiCrypto.protect(secret);

      if (Platform.isWindows) {
        expect(WindowsDpapiCrypto.isProtected(encrypted), isTrue);
        expect(encrypted.startsWith(WindowsDpapiCrypto.prefix), isTrue);
        expect(encrypted.contains(secret), isFalse);
      }

      final decrypted = WindowsDpapiCrypto.unprotect(encrypted);
      expect(decrypted, secret);
    });

    test('handles empty values and legacy plaintext transparently', () {
      expect(WindowsDpapiCrypto.protect(''), isEmpty);
      expect(WindowsDpapiCrypto.unprotect(''), isEmpty);
      expect(WindowsDpapiCrypto.unprotect('legacy-plain-password'),
          'legacy-plain-password');
    });
  });

  group('Per-user DPAPI config stores', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('aps_secure_cfg_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('DatabaseConfigStore encrypts MySQL password on disk and reloads cleanly',
        () async {
      final store = DatabaseConfigStore(baseDirectory: tempDir);
      const original = DatabaseConfig(
        host: 'db.example.local',
        port: 3307,
        user: 'aps_user',
        password: 'SuperSecretMySqlPassword!99',
        database: 'aps_db',
      );

      await store.save(original);

      final rawDisk = await store.configFile.readAsString();
      final rawJson = jsonDecode(rawDisk) as Map<String, dynamic>;
      if (Platform.isWindows) {
        expect(rawDisk.contains(original.password), isFalse);
        expect(
          WindowsDpapiCrypto.isProtected(rawJson['password'] as String),
          isTrue,
        );
      }

      final freshStore = DatabaseConfigStore(baseDirectory: tempDir);
      final loaded = await freshStore.load();
      expect(loaded.host, 'db.example.local');
      expect(loaded.port, 3307);
      expect(loaded.user, 'aps_user');
      expect(loaded.password, 'SuperSecretMySqlPassword!99');
      expect(loaded.database, 'aps_db');
      expect(loaded.isConfigured, isTrue);

      await freshStore.clear();
      expect(freshStore.isConfigured, isFalse);
      expect(await freshStore.configFile.exists(), isFalse);
    });

    test('SymfoniaPzService encrypts ODBC password on disk and has empty public defaults',
        () async {
      expect(SymfoniaOdbcConfig.defaultUsername, isEmpty);
      expect(SymfoniaOdbcConfig.defaultPassword, isEmpty);

      final service = SymfoniaPzService(baseDirectory: tempDir);
      const original = SymfoniaOdbcConfig(
        dsn: 'SymfoniaTest',
        username: 'readonly_user',
        password: 'SymfoniaSecretPassword#1',
        pathToDriver: '',
      );

      await service.saveConfig(original);

      final file = File('${tempDir.path}${Platform.pathSeparator}symfonia_config.json');
      final rawDisk = await file.readAsString();
      if (Platform.isWindows) {
        expect(rawDisk.contains(original.password), isFalse);
        final decoded = jsonDecode(rawDisk) as Map<String, dynamic>;
        expect(
          WindowsDpapiCrypto.isProtected(decoded['password'] as String),
          isTrue,
        );
      }

      final loaded = await service.loadConfig();
      expect(loaded.dsn, 'SymfoniaTest');
      expect(loaded.username, 'readonly_user');
      expect(loaded.password, 'SymfoniaSecretPassword#1');

      await service.clearConfig();
      expect(await file.exists(), isFalse);
      final afterClear = await service.loadConfig();
      if ((Platform.environment['SYMFONIA_DSN'] ?? '').trim().isEmpty) {
        expect(afterClear.isValid, isFalse);
      }
    });

    test('SyncConfigStore encrypts Google and Microsoft tokens on disk', () async {
      expect(SyncConfig.defaultSpreadsheetUrl, isEmpty);
      expect(SyncConfig.defaultSheetGid, 0);

      final store = SyncConfigStore(baseDirectory: tempDir);
      const original = SyncConfig(
        webAppUrl: 'https://script.google.com/macros/s/test/exec',
        token: 'google-secret-token-xyz',
        sheetGid: 12345,
        microsoftExcel: MicrosoftExcelConfig(
          mode: ExcelSourceMode.microsoft365,
          clientId: 'client-id-123',
          oneDriveFileUrl: 'https://onedrive.example/file.xlsx',
          accessToken: 'ms-access-secret-111',
          refreshToken: 'ms-refresh-secret-222',
        ),
      );

      await store.saveConfig(original);

      final file = File('${tempDir.path}${Platform.pathSeparator}sync_config.json');
      final rawDisk = await file.readAsString();
      if (Platform.isWindows) {
        expect(rawDisk.contains('google-secret-token-xyz'), isFalse);
        expect(rawDisk.contains('ms-access-secret-111'), isFalse);
        expect(rawDisk.contains('ms-refresh-secret-222'), isFalse);
      }

      final loaded = await store.loadConfig();
      expect(loaded.token, 'google-secret-token-xyz');
      expect(loaded.microsoftExcel.accessToken, 'ms-access-secret-111');
      expect(loaded.microsoftExcel.refreshToken, 'ms-refresh-secret-222');
    });
  });

  group('Database configuration UI', () {
    testWidgets('DatabaseErrorView exposes Konfiguruj bazę danych shortcut',
        (tester) async {
      var openedSettings = false;
      var retried = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DatabaseErrorView(
              message: 'Brak konfiguracji połączenia z bazą MySQL.',
              onRetry: () => retried = true,
              onOpenSettings: () => openedSettings = true,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Konfiguruj bazę danych'));
      await tester.pump();
      expect(openedSettings, isTrue);

      await tester.tap(find.text('Spróbuj ponownie'));
      await tester.pump();
      expect(retried, isTrue);
    });

    testWidgets('SettingsPage saves and tests MySQL credentials with DPAPI',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final tempDir =
          Directory.systemTemp.createTempSync('aps_settings_db_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final dbStore = DatabaseConfigStore(baseDirectory: tempDir);
      final symService = SymfoniaPzService(baseDirectory: tempDir);
      final syncStore = SyncConfigStore(baseDirectory: tempDir);

      DatabaseConfig? testedConfig;
      var onSavedCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              settingsController: AppSettingsController(persistToDisk: false),
              configStore: syncStore,
              databaseConfigStore: dbStore,
              symfoniaService: symService,
              dbConnectionTester: (cfg) async {
                testedConfig = cfg;
              },
              onDatabaseSaved: () async {
                onSavedCalled = true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Konfiguruj bazę'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Baza danych MySQL'), findsOneWidget);
      expect(find.text('Brak połączenia z bazą MySQL'), findsOneWidget);
      // Encryption / server / user details remain hidden until entering edit mode.
      expect(find.textContaining('DPAPI'), findsNothing);

      await tester.tap(find.text('Konfiguruj bazę'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Serwer MySQL (Host)'),
        '10.0.0.5',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Nazwa bazy danych'),
        'trucks_prod',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Użytkownik'),
        'aps_admin',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Hasło'),
        'MySecretPass2026!',
      );

      await tester.scrollUntilVisible(
        find.text('Zapisz i połącz'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Zapisz i połącz'));
      await tester.pumpAndSettle();

      expect(testedConfig?.host, '10.0.0.5');
      expect(testedConfig?.database, 'trucks_prod');
      expect(testedConfig?.user, 'aps_admin');
      expect(testedConfig?.password, 'MySecretPass2026!');
      expect(onSavedCalled, isTrue);

      final rawDisk = dbStore.configFile.readAsStringSync();
      if (Platform.isWindows) {
        expect(rawDisk.contains('MySecretPass2026!'), isFalse);
      }
      // Collapsed view shows clean status without exposing host/db/user strings.
      expect(find.text('Połączono z bazą MySQL'), findsOneWidget);
      expect(find.textContaining('10.0.0.5'), findsNothing);
      expect(find.textContaining('trucks_prod'), findsNothing);
      expect(find.textContaining('aps_admin'), findsNothing);
    });

    testWidgets(
        'SettingsPage Symfonia card exposes unified Zmień and Wyczyść buttons',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final tempDir =
          Directory.systemTemp.createTempSync('aps_settings_sym_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final dbStore = DatabaseConfigStore(baseDirectory: tempDir);
      final symService = SymfoniaPzService(baseDirectory: tempDir);
      final syncStore = SyncConfigStore(baseDirectory: tempDir);

      await symService.saveConfig(
        const SymfoniaOdbcConfig(
          dsn: 'SymfoniaTest',
          username: 'readonly_user',
          password: 'SecretOdbcPassword',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              settingsController: AppSettingsController(persistToDisk: false),
              configStore: syncStore,
              databaseConfigStore: dbStore,
              symfoniaService: symService,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Symfonia (ODBC)'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final symCard = find.ancestor(
        of: find.text('Symfonia (ODBC)'),
        matching: find.byType(Card),
      );
      final changeBtn = find.descendant(
        of: symCard,
        matching: find.text('Zmień'),
      );
      final clearBtn = find.descendant(
        of: symCard,
        matching: find.text('Wyczyść'),
      );

      expect(changeBtn, findsOneWidget);
      expect(clearBtn, findsOneWidget);
      expect(
        find.ancestor(
          of: changeBtn,
          matching: find.bySubtype<FilledButton>(),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: clearBtn,
          matching: find.bySubtype<OutlinedButton>(),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      // Canceling preserves existing Symfonia configuration
      expect(find.text('Usunąć konfigurację Symfonia (ODBC)?'), findsOneWidget);
      await tester.tap(find.text('Anuluj'));
      await tester.pumpAndSettle();
      expect(find.text('Symfonia (ODBC) jest skonfigurowana'), findsOneWidget);

      // Confirming removal clears config and deletes DPAPI file
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Usuń'));
      await tester.pumpAndSettle();

      expect(
        find.text('Brak konfiguracji Symfonia (ODBC)'),
        findsOneWidget,
      );
      expect(find.text('Konfiguruj ODBC'), findsOneWidget);
      final symFile = File(
        '${tempDir.path}${Platform.pathSeparator}symfonia_config.json',
      );
      expect(symFile.existsSync(), isFalse);
    });
  });

  group('WindowsOdbcHelper & direct Symfonia connection', () {
    test('buildDirectConnectionString picks best installed driver and escapes special chars', () {
      final conn18 = WindowsOdbcHelper.buildDirectConnectionString(
        server: r'SERWER\SQLEXPRESS',
        database: 'Symfonia4',
        username: 'aps_ro',
        password: 'p@ss;with}special',
        preferredDriver: 'ODBC Driver 18 for SQL Server',
        installedDrivers: const [
          'SQL Server',
          'ODBC Driver 17 for SQL Server',
          'ODBC Driver 18 for SQL Server',
        ],
      );
      expect(conn18, contains('Driver={ODBC Driver 18 for SQL Server};'));
      expect(conn18, contains(r'Server=SERWER\SQLEXPRESS;'));
      expect(conn18, contains('Database=Symfonia4;'));
      expect(conn18, contains('UID=aps_ro;'));
      expect(conn18, contains('PWD={p@ss;with}}special};'));
      expect(conn18, contains('Encrypt=Optional;'));
      expect(conn18, contains('TrustServerCertificate=Yes;'));
      expect(conn18, contains('ApplicationIntent=ReadOnly;'));

      // Target PC without Driver 18 falls back automatically to Driver 17
      final conn17 = WindowsOdbcHelper.buildDirectConnectionString(
        server: r'SERWER\SQLEXPRESS',
        database: 'Symfonia4',
        preferredDriver: 'ODBC Driver 18 for SQL Server',
        installedDrivers: const [
          'SQL Server',
          'ODBC Driver 17 for SQL Server',
        ],
      );
      expect(conn17, contains('Driver={ODBC Driver 17 for SQL Server};'));
      expect(conn17, contains('Trusted_Connection=Yes;'));
      expect(conn17, isNot(contains('Encrypt=Optional')));

      // Legacy built-in SQL Server driver omits modern TLS attributes
      final connLegacy = WindowsOdbcHelper.buildDirectConnectionString(
        server: r'SERWER\SQLEXPRESS',
        database: 'Symfonia4',
        username: 'aps',
        password: '123',
        installedDrivers: const ['SQL Server'],
      );
      expect(connLegacy, contains('Driver={SQL Server};'));
      expect(connLegacy, isNot(contains('TrustServerCertificate')));
    });

    test('SymfoniaOdbcConfig preserves empty DSN when direct Server/Database are configured', () {
      const direct = SymfoniaOdbcConfig(
        dsn: '',
        server: r'SQL01\SQLEXPRESS',
        database: 'Symfonia4',
        odbcDriver: 'ODBC Driver 18 for SQL Server',
        username: 'aps_ro',
        password: 'Secret!',
      );
      expect(direct.isDirectConfigured, isTrue);
      expect(direct.isValid, isTrue);

      final json = direct.toProtectedJson();
      final decoded = SymfoniaOdbcConfig.fromJson(json);
      expect(decoded.dsn, isEmpty);
      expect(decoded.server, r'SQL01\SQLEXPRESS');
      expect(decoded.database, 'Symfonia4');
      expect(decoded.odbcDriver, 'ODBC Driver 18 for SQL Server');
      expect(decoded.password, 'Secret!');
    });

    test('enrichFromWindowsRegistry populates server and database from DSN details', () {
      const dsnOnly = SymfoniaOdbcConfig(
        dsn: 'Symfonia2',
        username: 'aps',
        password: 'pw',
      );
      final enriched = SymfoniaPzService.enrichFromWindowsRegistry(
        dsnOnly,
        dsnReader: (dsn) => const OdbcDsnDetails(
          dsnName: 'Symfonia2',
          driverName: 'ODBC Driver 18 for SQL Server',
          server: r'HOST\SQLEXPRESS',
          database: 'Symfonia4',
          trustServerCertificate: true,
        ),
      );
      expect(enriched.isDirectConfigured, isTrue);
      expect(enriched.server, r'HOST\SQLEXPRESS');
      expect(enriched.database, 'Symfonia4');
      expect(enriched.odbcDriver, 'ODBC Driver 18 for SQL Server');
    });

    test('lists built-in SQL Server ODBC drivers on Windows', () {
      if (!Platform.isWindows) return;
      final drivers = WindowsOdbcHelper.listInstalledSqlServerDrivers();
      expect(drivers, isNotEmpty);
      expect(
        drivers.any((d) => d.toLowerCase().contains('sql server')),
        isTrue,
      );
    });
  });

  group('SettingsBundleService single-file export & import', () {
    late Directory srcDir;
    late Directory dstDir;

    setUp(() {
      srcDir = Directory.systemTemp.createTempSync('aps_bundle_src_');
      dstDir = Directory.systemTemp.createTempSync('aps_bundle_dst_');
    });

    tearDown(() {
      if (srcDir.existsSync()) srcDir.deleteSync(recursive: true);
      if (dstDir.existsSync()) dstDir.deleteSync(recursive: true);
    });

    test('encrypts bundle with password, rejects wrong/missing password, and enriches Symfonia DSN', () async {
      final dbStore = DatabaseConfigStore(baseDirectory: srcDir);
      final symService = SymfoniaPzService(baseDirectory: srcDir);
      final syncStore = SyncConfigStore(baseDirectory: srcDir);
      final settings = AppSettingsController(
        baseDirectory: srcDir,
        persistToDisk: true,
      );

      await dbStore.save(
        const DatabaseConfig(
          host: '192.168.1.50',
          port: 3306,
          user: 'aps_db',
          password: 'DbPassword#2026',
          database: 'aps_prod',
        ),
      );
      await symService.saveConfig(
        const SymfoniaOdbcConfig(
          dsn: 'Symfonia2',
          username: 'sym_ro',
          password: 'SymPassword#2026',
        ),
      );
      await syncStore.saveConfig(
        const SyncConfig(
          webAppUrl: 'https://script.google.com/macros/s/demo/exec',
          token: 'GoogleSecretToken!',
          sheetGid: 777,
          microsoftExcel: MicrosoftExcelConfig(
            mode: ExcelSourceMode.localFile,
            localFilePath: r'C:\Users\Sender\OneDrive\Rozliczenia.xlsx',
          ),
        ),
      );
      await settings.setThemeMode(ThemeMode.dark);

      final bundle = await SettingsBundleService.collectCurrentBundle(
        databaseStore: dbStore,
        symfoniaService: symService,
        syncStore: syncStore,
        settingsController: settings,
        dsnReader: (_) => const OdbcDsnDetails(
          dsnName: 'Symfonia2',
          driverName: 'ODBC Driver 18 for SQL Server',
          server: r'OFFICE-PC\SQLEXPRESS',
          database: 'Symfonia4',
        ),
      );

      // Machine-specific local Excel path must not be exported
      expect(bundle.hasMicrosoftExcel, isFalse);
      expect(jsonEncode(bundle.toPayloadJson()).contains('Rozliczenia.xlsx'), isFalse);

      final encoded = SettingsBundleService.encodeBundle(
        bundle,
        password: 'TransferPass!123',
        iterations: 2000,
      );

      // Secrets must never appear in plaintext inside encrypted .apsconfig file
      expect(encoded.contains('DbPassword#2026'), isFalse);
      expect(encoded.contains('SymPassword#2026'), isFalse);
      expect(encoded.contains('GoogleSecretToken!'), isFalse);
      expect(SettingsBundleService.isEncryptedBundleContent(encoded), isTrue);

      expect(
        () => SettingsBundleService.decodeBundle(encoded),
        throwsA(isA<SettingsBundleNeedsPasswordException>()),
      );
      expect(
        () => SettingsBundleService.decodeBundle(encoded, password: 'wrong'),
        throwsA(isA<SettingsBundleWrongPasswordException>()),
      );

      // Tampering with ciphertext fails HMAC check
      final map = jsonDecode(encoded) as Map<String, dynamic>;
      final ct = base64Decode(map['ciphertext'] as String);
      ct[0] ^= 0xFF;
      map['ciphertext'] = base64Encode(ct);
      expect(
        () => SettingsBundleService.decodeBundle(
          jsonEncode(map),
          password: 'TransferPass!123',
        ),
        throwsA(isA<SettingsBundleWrongPasswordException>()),
      );

      // Correct password decrypts and applies cleanly on destination stores
      final decoded = SettingsBundleService.decodeBundle(
        encoded,
        password: 'TransferPass!123',
      );
      final dstDb = DatabaseConfigStore(baseDirectory: dstDir);
      final dstSym = SymfoniaPzService(baseDirectory: dstDir);
      final dstSync = SyncConfigStore(baseDirectory: dstDir);
      final dstSettings = AppSettingsController(
        baseDirectory: dstDir,
        persistToDisk: true,
      );

      final summary = await SettingsBundleService.applyBundle(
        decoded,
        databaseStore: dstDb,
        symfoniaService: dstSym,
        syncStore: dstSync,
        settingsController: dstSettings,
      );

      expect(summary.importedDatabase, isTrue);
      expect(summary.importedSymfonia, isTrue);
      expect(summary.importedSymfoniaDirect, isTrue);
      expect(summary.importedGoogleSheets, isTrue);
      expect(summary.importedMicrosoftExcel, isFalse);
      expect(summary.importedAppearance, isTrue);

      final loadedDb = await dstDb.load();
      expect(loadedDb.password, 'DbPassword#2026');
      final loadedSym = await dstSym.loadConfig();
      expect(loadedSym.server, r'OFFICE-PC\SQLEXPRESS');
      expect(loadedSym.database, 'Symfonia4');
      expect(loadedSym.password, 'SymPassword#2026');
      final loadedSync = await dstSync.loadConfig();
      expect(loadedSync.token, 'GoogleSecretToken!');
      expect(loadedSync.microsoftExcel.localFilePath, isEmpty);
      expect(dstSettings.themeMode, ThemeMode.dark);
    });

    testWidgets(
        'SettingsPage exports encrypted .apsconfig and imports it on a fresh setup',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final exportFile = File(
        '${srcDir.path}${Platform.pathSeparator}shared_settings.apsconfig',
      );

      // 1. Source setup
      final srcDb = DatabaseConfigStore(baseDirectory: srcDir);
      final srcSym = SymfoniaPzService(baseDirectory: srcDir);
      final srcSync = SyncConfigStore(baseDirectory: srcDir);
      final srcSettings = AppSettingsController(persistToDisk: false);

      await srcDb.save(
        const DatabaseConfig(
          host: '10.10.0.5',
          user: 'db_u',
          password: 'DbPassExport',
          database: 'aps_db',
        ),
      );
      await srcSym.saveConfig(
        const SymfoniaOdbcConfig(
          dsn: '',
          server: r'SERWER\SQLEXPRESS',
          database: 'Symfonia4',
          username: 'sym_u',
          password: 'SymPassExport',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              settingsController: srcSettings,
              configStore: srcSync,
              databaseConfigStore: srcDb,
              symfoniaService: srcSym,
              pickExportFilePath: () async => exportFile.path,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final importBtnFinder = find.text('Importuj');
      final exportBtnFinder = find.text('Eksportuj');
      final qrBtnFinder = find.byIcon(Icons.qr_code_2_rounded);
      expect(importBtnFinder, findsOneWidget);
      expect(exportBtnFinder, findsOneWidget);
      expect(qrBtnFinder, findsOneWidget);
      expect(
        tester.getTopLeft(importBtnFinder).dx,
        lessThan(tester.getTopLeft(exportBtnFinder).dx),
      );
      expect(
        tester.getTopLeft(exportBtnFinder).dx,
        lessThan(tester.getTopLeft(qrBtnFinder).dx),
      );

      await tester.tap(exportBtnFinder);
      await tester.pumpAndSettle();

      expect(find.text('Eksportuj ustawienia do pliku'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Hasło do pliku'),
        'aps2026',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Powtórz hasło'),
        'aps2026',
      );
      await tester.tap(find.text('Zapisz plik'));
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (!exportFile.existsSync() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(exportFile.existsSync(), isTrue);
      final rawExport = exportFile.readAsStringSync();
      expect(rawExport.contains('DbPassExport'), isFalse);
      expect(rawExport.contains('SymPassExport'), isFalse);

      // 2. Destination fresh setup imports the .apsconfig file
      final dstDb = DatabaseConfigStore(baseDirectory: dstDir);
      final dstSym = SymfoniaPzService(baseDirectory: dstDir);
      final dstSync = SyncConfigStore(baseDirectory: dstDir);
      final dstSettings = AppSettingsController(persistToDisk: false);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              settingsController: dstSettings,
              configStore: dstSync,
              databaseConfigStore: dstDb,
              symfoniaService: dstSym,
              pickImportFilePath: () async => exportFile.path,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(dstDb.isConfigured, isFalse);

      await tester.tap(find.text('Importuj'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(find.text('Importuj ustawienia z pliku'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Hasło do pliku'),
        'aps2026',
      );
      await tester.tap(find.text('Odblokuj'));
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          if (tester.any(
            find.textContaining('Symfonia (ODBC — połączenie bezpośrednie:'),
          )) {
            break;
          }
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Symfonia (ODBC — połączenie bezpośrednie:'),
        findsOneWidget,
      );
      await tester.tap(find.text('Importuj ustawienia'));
      await tester.pumpAndSettle();

      final importedDb = await dstDb.load();
      final importedSym = await dstSym.loadConfig();
      expect(importedDb.host, '10.10.0.5');
      expect(importedDb.password, 'DbPassExport');
      expect(importedSym.server, r'SERWER\SQLEXPRESS');
      expect(importedSym.database, 'Symfonia4');
      expect(importedSym.password, 'SymPassExport');

      await tester.scrollUntilVisible(
        find.text('Baza MySQL jest skonfigurowana'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Baza MySQL jest skonfigurowana'), findsOneWidget);
    });

    test(
      'encodeDatabaseForQr encrypts ONLY MySQL config with shared app key and rejects tampering',
      () {
        const db = DatabaseConfig(
          host: 'mysql.aps-external.pl',
          port: 3307,
          user: 'aps_mobile',
          password: 'TajneHasloMySQL!2026',
          database: 'aps_rozliczenia',
        );

        final qrText = SettingsBundleService.encodeDatabaseForQr(
          db,
          iterations: 5000,
        );

        expect(SettingsBundleService.isDatabaseQrPayload(qrText), isTrue);
        expect(qrText.startsWith('APSDB1:'), isTrue);
        // Plaintext secrets & host must never appear in QR payload.
        expect(qrText.contains('TajneHasloMySQL'), isFalse);
        expect(qrText.contains('mysql.aps-external.pl'), isFalse);
        expect(qrText.contains('Symfonia'), isFalse);

        // Tampered QR payload must be rejected.
        final tampered = '${qrText.substring(0, qrText.length - 1)}'
            '${qrText.endsWith('A') ? 'B' : 'A'}';
        expect(
          () => SettingsBundleService.decodeDatabaseFromQr(tampered),
          throwsA(isA<FormatException>()),
        );

        // Decoder round-trips accurately.
        final decoded = SettingsBundleService.decodeDatabaseFromQr(qrText);
        expect(decoded.host, 'mysql.aps-external.pl');
        expect(decoded.port, 3307);
        expect(decoded.user, 'aps_mobile');
        expect(decoded.password, 'TajneHasloMySQL!2026');
        expect(decoded.database, 'aps_rozliczenia');

        final payloadOnlyDb = SettingsBundleService.decodeAndroidQrPayload(qrText);
        expect(payloadOnlyDb.hasImap, isFalse);
        expect(payloadOnlyDb.imap, isNull);
      },
    );

    test(
      'encodeDatabaseForQr optionally bundles encrypted IMAP config while remaining backward compatible',
      () {
        const db = DatabaseConfig(
          host: 'mysql.aps-external.pl',
          port: 3306,
          user: 'aps_mobile',
          password: 'TajneHasloMySQL!2026',
          database: 'aps_rozliczenia',
        );
        const imap = SledzikImapConfig(
          host: 'imap.aps-mail.pl',
          port: 993,
          security: ImapSecurityMode.sslTls,
          username: 'sledzik@aps-mail.pl',
          password: 'TajneHasloIMAP!2026',
          folder: 'INBOX',
          maxLookbackDays: 3,
        );

        final qrText = SettingsBundleService.encodeDatabaseForQr(
          db,
          imapConfig: imap,
          iterations: 5000,
        );

        expect(SettingsBundleService.isDatabaseQrPayload(qrText), isTrue);
        expect(qrText.startsWith('APSDB1:'), isTrue);
        expect(qrText.contains('TajneHasloIMAP'), isFalse);
        expect(qrText.contains('imap.aps-mail.pl'), isFalse);

        // Legacy decoder still extracts MySQL config cleanly.
        final dbOnly = SettingsBundleService.decodeDatabaseFromQr(qrText);
        expect(dbOnly.host, 'mysql.aps-external.pl');
        expect(dbOnly.database, 'aps_rozliczenia');

        // Full Android payload decoder extracts both MySQL and IMAP.
        final decoded = SettingsBundleService.decodeAndroidQrPayload(qrText);
        expect(decoded.database.host, 'mysql.aps-external.pl');
        expect(decoded.hasImap, isTrue);
        expect(decoded.imap!.host, 'imap.aps-mail.pl');
        expect(decoded.imap!.port, 993);
        expect(decoded.imap!.security, ImapSecurityMode.sslTls);
        expect(decoded.imap!.username, 'sledzik@aps-mail.pl');
        expect(decoded.imap!.password, 'TajneHasloIMAP!2026');
        expect(decoded.imap!.folder, 'INBOX');
        expect(decoded.imap!.maxLookbackDays, 3);
      },
    );

    testWidgets(
      'SettingsPage QR button immediately displays encrypted MySQL QR code dialog',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tempDir =
            Directory.systemTemp.createTempSync('aps_qr_widget_test_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final dbStore = DatabaseConfigStore(baseDirectory: tempDir);
        final symService = SymfoniaPzService(baseDirectory: tempDir);
        final syncStore = SyncConfigStore(baseDirectory: tempDir);
        final sledzikStore = SledzikStore(baseDirectory: tempDir);
        final settings = AppSettingsController(persistToDisk: false);

        await dbStore.save(
          const DatabaseConfig(
            host: 'db.aps-example.pl',
            port: 3306,
            user: 'aps_ro',
            password: 'MySqlSecretPassword',
            database: 'rozliczenia',
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SettingsPage(
                settingsController: settings,
                configStore: syncStore,
                databaseConfigStore: dbStore,
                symfoniaService: symService,
                sledzikStore: sledzikStore,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final qrButton = find.byTooltip('Kod QR — MySQL i IMAP (Android)');
        expect(qrButton, findsOneWidget);
        await tester.tap(qrButton);
        await tester.pumpAndSettle();

        expect(find.text('Kod QR — baza MySQL'), findsOneWidget);
        expect(
          find.textContaining('db.aps-example.pl:3306 • rozliczenia'),
          findsOneWidget,
        );
        expect(find.text('Kopiuj tekst'), findsOneWidget);
        expect(find.byType(CustomPaint), findsWidgets);
        // No password prompt or SSL checkbox should be shown.
        expect(find.text('Hasło do kodu QR'), findsNothing);
        expect(find.textContaining('SSL'), findsNothing);
      },
    );

    testWidgets(
      'SettingsPage QR dialog includes IMAP summary when Śledzik IMAP is configured',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tempDir =
            Directory.systemTemp.createTempSync('aps_qr_imap_widget_test_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final dbStore = DatabaseConfigStore(baseDirectory: tempDir);
        final symService = SymfoniaPzService(baseDirectory: tempDir);
        final syncStore = SyncConfigStore(baseDirectory: tempDir);
        final sledzikStore = SledzikStore(baseDirectory: tempDir);
        final settings = AppSettingsController(persistToDisk: false);

        await dbStore.save(
          const DatabaseConfig(
            host: 'db.aps-example.pl',
            port: 3306,
            user: 'aps_ro',
            password: 'MySqlSecretPassword',
            database: 'rozliczenia',
          ),
        );
        await sledzikStore.saveConfig(
          SledzikConfig.defaults().copyWith(
            imap: const SledzikImapConfig(
              host: 'imap.aps-example.pl',
              port: 993,
              security: ImapSecurityMode.sslTls,
              username: 'biuro@aps-example.pl',
              password: 'ImapSecretPassword',
              folder: 'INBOX',
              maxLookbackDays: 2,
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SettingsPage(
                settingsController: settings,
                configStore: syncStore,
                databaseConfigStore: dbStore,
                symfoniaService: symService,
                sledzikStore: sledzikStore,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final qrButton = find.byTooltip('Kod QR — MySQL i IMAP (Android)');
        expect(qrButton, findsOneWidget);
        await tester.tap(qrButton);
        await tester.pumpAndSettle();

        expect(find.text('Kod QR — MySQL i IMAP'), findsOneWidget);
        expect(
          find.textContaining('MySQL: db.aps-example.pl:3306 • rozliczenia'),
          findsOneWidget,
        );
        expect(
          find.textContaining('IMAP: imap.aps-example.pl:993 • biuro@aps-example.pl'),
          findsOneWidget,
        );
      },
    );
  });
}
