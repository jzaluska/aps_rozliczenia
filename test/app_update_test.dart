import 'dart:convert';
import 'dart:io';

import 'package:aps_rozliczenia/dialogs/app_update_dialog.dart';
import 'package:aps_rozliczenia/pages/settings_page.dart';
import 'package:aps_rozliczenia/services/app_update_service.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _releaseJson({
  String tagName = 'v1.5.0',
  bool draft = false,
  bool prerelease = false,
  String body = 'Poprawki i nowa funkcja',
  String installerName = 'aps_rozliczenia-1.5.0-windows-x64-setup.exe',
  int size = 12345678,
}) {
  return {
    'tag_name': tagName,
    'name': 'APS Rozliczenia $tagName',
    'body': body,
    'draft': draft,
    'prerelease': prerelease,
    'html_url': 'https://github.com/jzaluska/aps_rozliczenia/releases/tag/$tagName',
    'published_at': '2026-12-30T10:00:00Z',
    'assets': [
      {
        'name': 'aps_rozliczenia-1.5.0-windows-x64-portable.zip',
        'browser_download_url':
            'https://example.com/aps_rozliczenia-1.5.0-windows-x64-portable.zip',
        'size': 14000000,
      },
      {
        'name': installerName,
        'browser_download_url': 'https://example.com/$installerName',
        'size': size,
      },
      {
        'name': 'SHA256SUMS.txt',
        'browser_download_url': 'https://example.com/SHA256SUMS.txt',
        'size': 225,
      },
    ],
  };
}

void main() {
  test('SemanticVersion parses tags and compares numerically', () {
    final v140 = SemanticVersion.tryParse('v1.4.0+4')!;
    final v142 = SemanticVersion.tryParse('1.4.2')!;
    final v1410 = SemanticVersion.tryParse('v1.4.10')!;
    final v140Same = SemanticVersion.tryParse('1.4.0')!;

    expect(v140, v140Same);
    expect(v142.isNewerThan(v140), isTrue);
    expect(v1410.isNewerThan(v142), isTrue);
    expect(v140.isNewerThan(v142), isFalse);
    expect(SemanticVersion.tryParse('invalid'), isNull);
  });

  test('AppUpdateService.fallbackVersion matches pubspec.yaml', () async {
    final pubspec = await File('pubspec.yaml').readAsString();
    final match = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(AppUpdateService.fallbackVersion, match!.group(1));
  });

  test('parseLatestRelease and parseSha256ForFile handle GitHub payloads', () {
    expect(AppUpdateService.parseLatestRelease(_releaseJson(draft: true)), isNull);
    expect(
      AppUpdateService.parseLatestRelease(_releaseJson(prerelease: true)),
      isNull,
    );

    final info = AppUpdateService.parseLatestRelease(_releaseJson())!;
    expect(info.version, const SemanticVersion(1, 5, 0));
    expect(info.installerFileName, 'aps_rozliczenia-1.5.0-windows-x64-setup.exe');
    expect(info.checksumsUrl, 'https://example.com/SHA256SUMS.txt');

    final digest = 'A' * 64;
    final sums = '\uFEFF$digest  aps_rozliczenia-1.5.0-windows-x64-setup.exe\r\n'
        '${'B' * 64}  aps_rozliczenia-1.5.0-windows-x64-portable.zip\r\n';
    expect(
      AppUpdateService.parseSha256ForFile(
        sums,
        'aps_rozliczenia-1.5.0-windows-x64-setup.exe',
      ),
      'a' * 64,
    );
    expect(
      AppUpdateService.parseSha256ForFile(sums, 'missing.exe'),
      isNull,
    );
  });

  test('checkForUpdates detects newer release and honors skipVersion', () async {
    final tempDir = await Directory.systemTemp.createTemp('aps_update_check_');
    try {
      final client = MockClient((req) async {
        expect(req.url.toString(), AppUpdateService.latestReleaseApiUrl);
        return http.Response(
          jsonEncode(_releaseJson(tagName: 'v1.5.0')),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = AppUpdateService(
        httpClient: client,
        baseDirectory: tempDir,
        currentVersionOverride: '1.4.0',
        operatingSystemOverride: 'windows',
      );

      final first = await service.checkForUpdates(manual: false);
      expect(first.status, AppUpdateCheckStatus.updateAvailable);
      expect(first.update?.version, const SemanticVersion(1, 5, 0));

      await service.skipVersion('1.5.0');
      expect(service.availableUpdate, isNull);

      final autoAgain = await service.checkForUpdates(manual: false);
      expect(autoAgain.status, AppUpdateCheckStatus.skipped);

      final manualAgain = await service.checkForUpdates(manual: true);
      expect(manualAgain.status, AppUpdateCheckStatus.updateAvailable);
      expect(manualAgain.update?.version, const SemanticVersion(1, 5, 0));

      // Persists preferences to disk
      final reloaded = AppUpdateService(
        httpClient: client,
        baseDirectory: tempDir,
        currentVersionOverride: '1.4.0',
      );
      await reloaded.loadPreferences();
      expect(reloaded.skippedVersion, '1.5.0');
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });

  test('downloadAndVerifyInstaller verifies SHA-256 and deletes corrupted file',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('aps_update_dl_');
    try {
      final payload = utf8.encode('FAKE-INSTALLER-BYTES-123456');
      final validHash = sha256.convert(payload).toString().toUpperCase();
      final info = AppUpdateService.parseLatestRelease(_releaseJson())!;

      final okClient = MockClient((req) async {
        if (req.url.toString().endsWith('SHA256SUMS.txt')) {
          return http.Response(
            '$validHash  ${info.installerFileName}\n',
            200,
          );
        }
        return http.Response.bytes(payload, 200);
      });

      File? launchedFile;
      List<String>? launchedArgs;
      var exitCalled = false;

      final okService = AppUpdateService(
        httpClient: okClient,
        tempDirectory: tempDir,
        currentVersionOverride: '1.4.0',
        operatingSystemOverride: 'windows',
        persistToDisk: false,
        installerLauncher: (file, args) async {
          launchedFile = file;
          launchedArgs = args;
        },
        onExitApp: () => exitCalled = true,
      );

      final downloaded = await okService.downloadAndVerifyInstaller(info);
      expect(await downloaded.exists(), isTrue);
      expect(await downloaded.readAsBytes(), payload);

      await okService.installAndRestart(downloaded);
      expect(launchedFile?.path, downloaded.path);
      expect(launchedArgs, contains('/SILENT'));
      expect(launchedArgs, contains('/CLOSEAPPLICATIONS'));
      expect(launchedArgs, contains('/APS_RELAUNCH=1'));
      expect(exitCalled, isTrue);

      final badClient = MockClient((req) async {
        if (req.url.toString().endsWith('SHA256SUMS.txt')) {
          return http.Response(
            '${'0' * 64}  ${info.installerFileName}\n',
            200,
          );
        }
        return http.Response.bytes(payload, 200);
      });

      final badService = AppUpdateService(
        httpClient: badClient,
        tempDirectory: tempDir,
        currentVersionOverride: '1.4.0',
        operatingSystemOverride: 'windows',
        persistToDisk: false,
      );

      await expectLater(
        () => badService.downloadAndVerifyInstaller(info),
        throwsFormatException,
      );
      final partFile = File('${downloaded.path}.part');
      expect(await partFile.exists(), isFalse);
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });

  testWidgets('SettingsPage shows updates card and opens AppUpdateDialog',
      (tester) async {
    final client = MockClient((req) async {
      return http.Response(
        jsonEncode(_releaseJson(tagName: 'v1.5.0', body: 'Nowy auto-updater')),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final updateService = AppUpdateService(
      httpClient: client,
      currentVersionOverride: '1.4.0',
      operatingSystemOverride: 'windows',
      persistToDisk: false,
    );
    final settings = AppSettingsController(persistToDisk: false);

    await tester.pumpWidget(
      MaterialApp(
        theme: settings.lightTheme,
        home: Scaffold(
          body: SettingsPage(
            settingsController: settings,
            updateService: updateService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings_updates_card')), findsOneWidget);
    expect(find.text('Aktualizacje aplikacji'), findsOneWidget);
    expect(find.text('v1.4.0'), findsOneWidget);
    expect(find.text('Sprawdź aktualizacje'), findsOneWidget);

    await tester.ensureVisible(find.text('Sprawdź aktualizacje'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sprawdź aktualizacje'));
    await tester.pumpAndSettle();

    expect(find.byType(AppUpdateDialog), findsOneWidget);
    expect(find.text('Dostępna aktualizacja'), findsOneWidget);
    expect(find.textContaining('Nowy auto-updater'), findsOneWidget);
    expect(find.text('Aktualizuj teraz'), findsOneWidget);

    await tester.tap(find.text('Później'));
    await tester.pumpAndSettle();

    expect(find.byType(AppUpdateDialog), findsNothing);
    expect(find.text('Zainstaluj v1.5.0'), findsOneWidget);
  });
}
