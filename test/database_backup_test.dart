import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/settings_page.dart';
import 'package:aps_rozliczenia/services/backup_export_formatter.dart';
import 'package:aps_rozliczenia/services/database_backup_service.dart';
import 'package:aps_rozliczenia/services/database_config_store.dart';
import 'package:aps_rozliczenia/services/sledzik_store.dart';
import 'package:aps_rozliczenia/services/sync_config_store.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';

Map<String, List<Truck>> _sampleMultiSeasonData() => {
      '2026-2027': [
        Truck(
          id: 'A-31',
          dataZaladunku: DateTime(2026, 12, 1),
          dataRozladunku: DateTime(2026, 12, 6),
          dostawca: 'Globus; Sp. z o.o.',
          nrRejAuta: 'WE 12345',
          kursEur: '4.2500',
          korekta: '500.00',
          korektaNotatka: 'Reklamacja "jakości"',
          zyskReczny: '-1200.50',
          zyskRecznyNotatka: 'Strata ręczna',
          nrPz: 'PZ 12/2026',
          goods: const [
            GoodItem(
              id: 1,
              truckId: 'A-31',
              towar: 'Śliwka Leticia',
              iloscPalet: '12',
              iloscOpakowan: '1000',
              iloscKg: '5000',
              cena: '1.80',
              cenaPl: '8.123456',
              cenaOpakowanie: '40.617280',
              cenaSprzedazy: '9.50',
              cenaSprzedazyJednostka: 'kg',
            ),
          ],
        ),
      ],
      '2025-2026': [
        Truck(
          id: 'A-10',
          dataRozladunku: DateTime(2026, 5, 10),
          dostawca: 'Konfrut',
          anulowane: true,
          goods: const [],
        ),
      ],
    };

void main() {
  late Directory tempDir;
  late DatabaseBackupService backupService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('aps_backup_test_');
    backupService = DatabaseBackupService(baseDirectory: tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('BackupExportFormatter encodes Excel-friendly CSV with UTF-8 BOM and semicolon delimiter', () {
    final csv = BackupExportFormatter.encodeCsv(_sampleMultiSeasonData());

    expect(csv.startsWith('\uFEFF'), isTrue);
    final lines = csv.trim().split(RegExp(r'\r?\n'));
    // 1 header + 1 good row (A-31) + 1 truck-without-goods row (A-10)
    expect(lines.length, 3);
    expect(lines[0], contains('Sezon;Nr auta;'));
    expect(lines[0], contains('Zysk ręczny PLN;Notatka zysku ręcznego'));
    // Properly escapes semicolon and double quotes, preserves Polish diacritics
    expect(lines[1], contains('"Globus; Sp. z o.o."'));
    expect(lines[1], contains('"Reklamacja ""jakości"""'));
    expect(lines[1], contains('Śliwka Leticia'));
    expect(lines[1], contains('-1200,5'));
    expect(lines[2], contains('2025-2026;A-10;'));
    expect(lines[2], contains(';TAK;')); // anulowane = TAK
  });

  test('BackupExportFormatter encodes valid multi-sheet .xlsx workbook', () {
    final bytes = BackupExportFormatter.encodeXlsx(
      seasons: _sampleMultiSeasonData(),
      supplierPresets: {
        'globus': {
          'vatTransport': true,
          'includeProduceVat': false,
          'currency': 'eur',
          'unit': 'kg',
          'kosztAgencji': '450.00',
        },
      },
    );

    final archive = ZipDecoder().decodeBytes(bytes);
    final names = archive.files.map((f) => f.name).toSet();
    expect(names, contains('[Content_Types].xml'));
    expect(names, contains('xl/workbook.xml'));
    expect(names, contains('xl/styles.xml'));
    expect(names, contains('xl/worksheets/sheet1.xml'));
    expect(names, contains('xl/worksheets/sheet2.xml'));
    expect(names, contains('xl/worksheets/sheet3.xml'));

    final workbookXml = utf8.decode(
      archive.findFile('xl/workbook.xml')!.content as List<int>,
    );
    expect(workbookXml, contains('Auta i towary'));
    expect(workbookXml, contains('Auta'));
    expect(workbookXml, contains('Ustawienia dostawców'));

    final sheet1Xml = utf8.decode(
      archive.findFile('xl/worksheets/sheet1.xml')!.content as List<int>,
    );
    expect(sheet1Xml, contains('Śliwka Leticia'));
    expect(sheet1Xml, contains('Globus; Sp. z o.o.'));
    expect(sheet1Xml, contains('-1200.5'));
  });

  test('DatabaseBackupService saves plain JSON + CSV, retains strictly 7 auto daily copies, and deletes pairs', () async {
    final data = _sampleMultiSeasonData();

    // Create 9 daily automatic backups across consecutive days.
    for (var day = 1; day <= 9; day++) {
      await backupService.saveLocalSnapshot(
        seasons: data,
        supplierPresets: {
          'globus': {'currency': 'eur'},
        },
        kind: BackupKind.autoDaily,
        reason: 'Auto dzień $day',
        alsoWriteCsv: true,
        timestamp: DateTime(2026, 12, day, 9, 0, 0),
      );
    }

    // Also add 1 manual backup — must NOT be pruned by the 7-auto limit.
    final manual = await backupService.saveLocalSnapshot(
      seasons: data,
      kind: BackupKind.manual,
      reason: 'Ręczna kopia testowa',
      alsoWriteCsv: true,
      timestamp: DateTime(2026, 12, 10, 12, 0, 0),
    );

    final list = await backupService.listBackups();
    final autos = list.where((b) => b.kind == BackupKind.autoDaily).toList();
    final manuals = list.where((b) => b.kind == BackupKind.manual).toList();

    expect(autos.length, 7);
    expect(manuals.length, 1);
    // Oldest kept auto backup is day 3 (days 1 and 2 pruned along with CSVs).
    expect(autos.last.createdAt.day, 3);
    expect(autos.first.createdAt.day, 9);
    expect(autos.every((b) => b.csvFilePath != null), isTrue);

    final jsonFiles = await backupService.backupsDirectory
        .list()
        .where((e) => e.path.endsWith('.json'))
        .toList();
    final csvFiles = await backupService.backupsDirectory
        .list()
        .where((e) => e.path.endsWith('.csv'))
        .toList();
    expect(jsonFiles.length, 8);
    expect(csvFiles.length, 8);

    // JSON is plain uncompressed UTF-8 readable in Notepad.
    final rawJson = await File(manual.filePath).readAsString();
    expect(rawJson, contains('"format": "aps_backup_v2"'));
    expect(rawJson, contains('"zysk_reczny": "-1200.50"'));
    expect(rawJson, contains('Śliwka Leticia'));

    // Round-trip load preserves all seasons, manual profit, and supplier presets.
    final loaded = await backupService.loadBackupFile(manual.filePath);
    expect(loaded.isLegacyV1, isFalse);
    expect(loaded.seasonKeys, ['2026-2027', '2025-2026']);
    expect(loaded.totalTruckCount, 2);
    expect(loaded.totalGoodCount, 1);
    expect(loaded.seasons['2026-2027']!.first.zyskReczny, '-1200.50');
    expect(loaded.seasons['2026-2027']!.first.zyskRecznyNotatka, 'Strata ręczna');
    expect(loaded.seasons['2025-2026']!.first.anulowane, isTrue);

    // Deleting a backup removes both JSON and paired CSV.
    final manualCsvPath = manual.csvFilePath!;
    await backupService.deleteBackup(manual.filePath);
    expect(await File(manual.filePath).exists(), isFalse);
    expect(await File(manualCsvPath).exists(), isFalse);
  });

  test('DatabaseBackupService loads legacy v1 single-season JSON backups cleanly', () async {
    final legacyFile = File('${tempDir.path}${Platform.pathSeparator}legacy.json');
    await legacyFile.writeAsString(
      jsonEncode({
        'createdAt': '2026-10-01T10:00:00.000',
        'reason': 'Stara kopia przed importem',
        'trucks': [
          {
            'id': 'A-5',
            'dostawca': 'Legacy Supplier',
            'goods': [],
          },
        ],
      }),
    );

    final loaded = await backupService.loadBackupFile(
      legacyFile.path,
      fallbackSeason: '2025-2026',
    );
    expect(loaded.isLegacyV1, isTrue);
    expect(loaded.seasonKeys, ['2025-2026']);
    expect(loaded.seasons['2025-2026']!.first.id, 'A-5');
    expect(loaded.seasons['2025-2026']!.first.dostawca, 'Legacy Supplier');
  });

  test('DatabaseBackupService round-trips CSV and XLSX backup files accurately', () async {
    final data = _sampleMultiSeasonData();
    final presets = {
      'globus': {
        'vatTransport': true,
        'includeProduceVat': false,
        'currency': 'eur',
        'unit': 'kg',
        'kosztAgencji': '450.00',
      },
    };

    // CSV round-trip
    final csvFile = File('${tempDir.path}${Platform.pathSeparator}roundtrip.csv');
    await csvFile.writeAsString(BackupExportFormatter.encodeCsv(data));
    final fromCsv = await backupService.loadBackupFile(csvFile.path);
    expect(fromCsv.seasonKeys, ['2026-2027', '2025-2026']);
    expect(fromCsv.totalTruckCount, 2);
    expect(fromCsv.totalGoodCount, 1);
    final csvTruck = fromCsv.seasons['2026-2027']!.first;
    expect(csvTruck.id, 'A-31');
    expect(csvTruck.dostawca, 'Globus; Sp. z o.o.');
    expect(csvTruck.korekta, '500');
    expect(csvTruck.korektaNotatka, 'Reklamacja "jakości"');
    expect(csvTruck.zyskReczny, '-1200.5');
    expect(csvTruck.zyskRecznyNotatka, 'Strata ręczna');
    expect(csvTruck.goods.first.towar, 'Śliwka Leticia');
    expect(csvTruck.goods.first.cenaPl, '8.123456');
    expect(fromCsv.seasons['2025-2026']!.first.anulowane, isTrue);
    expect(fromCsv.seasons['2025-2026']!.first.goods, isEmpty);

    // XLSX round-trip (including supplier presets sheet)
    final xlsxFile = File('${tempDir.path}${Platform.pathSeparator}roundtrip.xlsx');
    await xlsxFile.writeAsBytes(
      BackupExportFormatter.encodeXlsx(
        seasons: data,
        supplierPresets: presets,
      ),
    );
    final fromXlsx = await backupService.loadBackupFile(xlsxFile.path);
    expect(fromXlsx.seasonKeys, ['2026-2027', '2025-2026']);
    expect(fromXlsx.totalTruckCount, 2);
    expect(fromXlsx.totalGoodCount, 1);
    final xlsxTruck = fromXlsx.seasons['2026-2027']!.first;
    expect(xlsxTruck.dostawca, 'Globus; Sp. z o.o.');
    expect(xlsxTruck.zyskReczny, '-1200.5');
    expect(xlsxTruck.zyskRecznyNotatka, 'Strata ręczna');
    expect(xlsxTruck.goods.first.towar, 'Śliwka Leticia');
    expect(xlsxTruck.goods.first.cenaOpakowanie, '40.61728');
    expect(fromXlsx.seasons['2025-2026']!.first.anulowane, isTrue);
    expect(fromXlsx.hasSupplierPresets, isTrue);
    expect(fromXlsx.supplierPresets!['globus']!['vatTransport'], isTrue);
    expect(fromXlsx.supplierPresets!['globus']!['kosztAgencji'], '450');
  });

  test('Pre-import backups retain at most 5 latest copies', () async {
    final data = _sampleMultiSeasonData();
    for (var i = 1; i <= 7; i++) {
      await backupService.saveLocalSnapshot(
        seasons: data,
        kind: BackupKind.preImport,
        reason: 'Import $i',
        alsoWriteCsv: false,
        timestamp: DateTime(2026, 12, i, 10, 0, 0),
      );
    }

    final preImports = (await backupService.listBackups())
        .where((b) => b.kind == BackupKind.preImport)
        .toList();
    expect(preImports.length, 5);
    expect(preImports.first.createdAt.day, 7);
    expect(preImports.last.createdAt.day, 3);
  });

  testWidgets('SettingsPage renders Kopia zapasowa card directly beneath Przenoszenie ustawień', (tester) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final settings = AppSettingsController(persistToDisk: false);
    final syncStore = SyncConfigStore(baseDirectory: tempDir);
    final dbStore = DatabaseConfigStore(baseDirectory: tempDir);
    final sledzikStore = SledzikStore(baseDirectory: tempDir);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsPage(
            settingsController: settings,
            configStore: syncStore,
            databaseConfigStore: dbStore,
            sledzikStore: sledzikStore,
            backupService: backupService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Przenoszenie ustawień'), findsOneWidget);
    expect(find.text('Kopia zapasowa'), findsOneWidget);
    expect(find.text('Przywróć'), findsOneWidget);
    expect(find.text('Zapisz do pliku'), findsNothing);
    expect(find.text('Utwórz kopię'), findsOneWidget);
    expect(find.textContaining('ostatnie 0/7 kopii'), findsOneWidget);

    // Tapping "Utwórz kopię" shows XLSX, CSV, and JSON export options.
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Excel (.xlsx)'), findsOneWidget);
    expect(find.text('CSV (.csv)'), findsOneWidget);
    expect(find.text('JSON (.json)'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    final transferBottom = tester.getBottomLeft(find.text('Przenoszenie ustawień')).dy;
    final backupTop = tester.getTopLeft(find.byKey(const ValueKey('settings_backup_card'))).dy;
    expect(backupTop, greaterThan(transferBottom));

    // Clicking Przywróć opens the upgraded BackupsDialog with external file loading.
    await tester.tap(find.text('Przywróć'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
    expect(find.text('Kopie zapasowe'), findsOneWidget);
    expect(find.text('Wczytaj z pliku...'), findsOneWidget);
    expect(find.textContaining('Brak zapisanych kopii zapasowych'), findsOneWidget);
  });
}
