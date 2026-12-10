import 'dart:convert';
import 'dart:io';

import 'package:aps_rozliczenia/pages/settings_page.dart';
import 'package:aps_rozliczenia/services/database_config_store.dart';
import 'package:aps_rozliczenia/services/symfonia_pz_service.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/services/windows_dpapi_crypto.dart';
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
  });
}
