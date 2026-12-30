import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/season.dart';
import '../models/truck.dart';
import 'app_data_paths.dart';
import 'backup_export_formatter.dart';
import 'database_service.dart';
import 'supplier_settlement_store.dart';
import 'sync_config_store.dart';

/// Full decoded backup snapshot supporting both `aps_backup_v2` (multi-season +
/// supplier presets) and legacy v1 (`backup_*.json` single-season `trucks` list).
class BackupSnapshot {
  const BackupSnapshot({
    required this.format,
    required this.createdAt,
    required this.reason,
    required this.kind,
    required this.seasons,
    this.supplierPresets,
    this.isLegacyV1 = false,
    this.sourceFilePath,
  });

  final String format;
  final DateTime createdAt;
  final String reason;
  final BackupKind kind;
  final Map<String, List<Truck>> seasons;
  final Map<String, Map<String, dynamic>>? supplierPresets;
  final bool isLegacyV1;
  final String? sourceFilePath;

  List<String> get seasonKeys {
    final keys = seasons.keys.toList()..sort((a, b) => b.compareTo(a));
    return keys;
  }

  int get totalTruckCount =>
      seasons.values.fold<int>(0, (sum, list) => sum + list.length);

  int get totalGoodCount => seasons.values.fold<int>(
        0,
        (sum, list) => sum + list.fold<int>(0, (s, t) => s + t.goods.length),
      );

  bool get hasSupplierPresets =>
      supplierPresets != null && supplierPresets!.isNotEmpty;
}

/// Manages local multi-season backups (plain uncompressed JSON + Excel-friendly CSV),
/// daily automatic backup retention (last 7 copies), manual exports (`.xlsx` or `.json`),
/// and safe transactional restores with an automatic pre-restore safety snapshot.
class DatabaseBackupService with ChangeNotifier {
  DatabaseBackupService({Directory? baseDirectory})
      : _overrideBaseDir = baseDirectory;

  static final DatabaseBackupService instance = DatabaseBackupService();

  static const String formatV2 = 'aps_backup_v2';
  static const int maxAutoDailyBackups = 7;
  static const int maxManualBackups = 20;
  static const int maxPreRestoreBackups = 10;

  final Directory? _overrideBaseDir;

  Directory get backupsDirectory =>
      AppDataPaths.subDir('backups', overrideBaseDir: _overrideBaseDir);

  /// Formats a timestamp as `YYYYMMDD_HHmmss`.
  static String _formatStamp(DateTime dt) => '${dt.year}'
      '${dt.month.toString().padLeft(2, '0')}'
      '${dt.day.toString().padLeft(2, '0')}_'
      '${dt.hour.toString().padLeft(2, '0')}'
      '${dt.minute.toString().padLeft(2, '0')}'
      '${dt.second.toString().padLeft(2, '0')}';

  static String _dateKey(DateTime dt) => '${dt.year}'
      '${dt.month.toString().padLeft(2, '0')}'
      '${dt.day.toString().padLeft(2, '0')}';

  static String _prefixForKind(BackupKind kind) => switch (kind) {
        BackupKind.autoDaily => 'auto_backup_',
        BackupKind.manual => 'manual_backup_',
        BackupKind.preImport => 'backup_',
        BackupKind.preRestore => 'pre_restore_',
      };

  /// Fetches every season's trucks from [db] along with local supplier presets.
  Future<({
    Map<String, List<Truck>> seasons,
    Map<String, Map<String, dynamic>> supplierPresets,
  })> collectAllData({
    DatabaseService? db,
    SupplierSettlementStore? supplierStore,
  }) async {
    final effectiveDb = db ?? DatabaseService.instance;
    final effectiveSuppliers = supplierStore ?? SupplierSettlementStore.instance;
    final seasonIds = await effectiveDb.fetchSeasons();
    final sortedSeasons = SeasonHelper.sortSeasonsDesc(
      seasonIds.isEmpty ? const [SeasonHelper.defaultSeason] : seasonIds,
    );

    final seasons = <String, List<Truck>>{};
    for (final season in sortedSeasons) {
      seasons[season] = await effectiveDb.fetchAllTrucks(season: season);
    }

    return (
      seasons: seasons,
      supplierPresets: effectiveSuppliers.exportPresetsJson(),
    );
  }

  /// Builds an uncompressed pretty-printed JSON payload (`aps_backup_v2`).
  static String encodeSnapshotJson(BackupSnapshot snapshot) {
    final sortedSeasons = snapshot.seasonKeys;
    final payload = <String, dynamic>{
      'format': formatV2,
      'kind': snapshot.kind.name,
      'createdAt': snapshot.createdAt.toIso8601String(),
      'reason': snapshot.reason,
      'truckCount': snapshot.totalTruckCount,
      'goodCount': snapshot.totalGoodCount,
      'seasons': {
        for (final season in sortedSeasons)
          season: {
            'trucks': (snapshot.seasons[season] ?? const [])
                .map(SyncConfigStore.truckToBackupJson)
                .toList(),
          },
      },
      if (snapshot.supplierPresets != null)
        'supplierPresets': snapshot.supplierPresets,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Saves a local snapshot (both `.json` and Excel-friendly `.csv`) into the
  /// default backups directory and enforces retention limits for its [kind].
  Future<BackupSnapshotMeta> saveLocalSnapshot({
    required Map<String, List<Truck>> seasons,
    Map<String, Map<String, dynamic>>? supplierPresets,
    required BackupKind kind,
    required String reason,
    bool alsoWriteCsv = true,
    DateTime? timestamp,
  }) async {
    final dir = backupsDirectory;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final now = timestamp ?? DateTime.now();
    final baseName = '${_prefixForKind(kind)}${_formatStamp(now)}';
    final jsonFile = File('${dir.path}${Platform.pathSeparator}$baseName.json');
    final csvFile = File('${dir.path}${Platform.pathSeparator}$baseName.csv');

    final snapshot = BackupSnapshot(
      format: formatV2,
      createdAt: now,
      reason: reason,
      kind: kind,
      seasons: seasons,
      supplierPresets: supplierPresets,
      sourceFilePath: jsonFile.path,
    );

    final jsonText = encodeSnapshotJson(snapshot);
    await jsonFile.writeAsString(jsonText, encoding: utf8, flush: true);

    String? writtenCsvPath;
    if (alsoWriteCsv) {
      final csvText = BackupExportFormatter.encodeCsv(seasons);
      await csvFile.writeAsString(csvText, encoding: utf8, flush: true);
      writtenCsvPath = csvFile.path;
    }

    await _pruneByKind(kind);
    notifyListeners();

    return BackupSnapshotMeta(
      filePath: jsonFile.path,
      csvFilePath: writtenCsvPath,
      createdAt: now,
      truckCount: snapshot.totalTruckCount,
      goodCount: snapshot.totalGoodCount,
      reason: reason,
      seasons: snapshot.seasonKeys,
      kind: kind,
      sizeBytes: await jsonFile.length(),
    );
  }

  /// Creates an automatic daily backup (JSON + CSV) if one hasn't already been
  /// created for today's calendar day, keeping strictly the last 7 auto copies.
  ///
  /// Returns the created metadata, or `null` if today's backup already exists.
  Future<BackupSnapshotMeta?> runDailyAutoBackupIfNeeded({
    DatabaseService? db,
    SupplierSettlementStore? supplierStore,
    DateTime? now,
  }) async {
    final reference = now ?? DateTime.now();
    final todayKey = _dateKey(reference);

    final existingAuto = (await listBackups())
        .where((m) => m.kind == BackupKind.autoDaily)
        .toList();
    final alreadyDoneToday =
        existingAuto.any((m) => _dateKey(m.createdAt) == todayKey);
    if (alreadyDoneToday) return null;

    final data = await collectAllData(db: db, supplierStore: supplierStore);
    return saveLocalSnapshot(
      seasons: data.seasons,
      supplierPresets: data.supplierPresets,
      kind: BackupKind.autoDaily,
      reason: 'Automatyczna codzienna kopia (JSON + CSV)',
      alsoWriteCsv: true,
      timestamp: reference,
    );
  }

  /// Creates an immediate manual local backup (all seasons, JSON + CSV).
  Future<BackupSnapshotMeta> createManualBackup({
    DatabaseService? db,
    SupplierSettlementStore? supplierStore,
    String reason = 'Ręczna kopia z Ustawień',
    DateTime? now,
  }) async {
    final data = await collectAllData(db: db, supplierStore: supplierStore);
    return saveLocalSnapshot(
      seasons: data.seasons,
      supplierPresets: data.supplierPresets,
      kind: BackupKind.manual,
      reason: reason,
      alsoWriteCsv: true,
      timestamp: now,
    );
  }

  /// Exports all seasons (+ supplier presets) directly to [filePath] as either
  /// an `.xlsx` Excel workbook or a plain uncompressed `.json` file.
  Future<BackupSnapshot> exportBackupToFile({
    required String filePath,
    DatabaseService? db,
    SupplierSettlementStore? supplierStore,
    String reason = 'Eksport kopii zapasowej z Ustawień',
    DateTime? now,
  }) async {
    final data = await collectAllData(db: db, supplierStore: supplierStore);
    final createdAt = now ?? DateTime.now();
    final snapshot = BackupSnapshot(
      format: formatV2,
      createdAt: createdAt,
      reason: reason,
      kind: BackupKind.manual,
      seasons: data.seasons,
      supplierPresets: data.supplierPresets,
      sourceFilePath: filePath,
    );

    final targetFile = File(filePath);
    if (!await targetFile.parent.exists()) {
      await targetFile.parent.create(recursive: true);
    }

    if (filePath.toLowerCase().endsWith('.xlsx')) {
      final bytes = BackupExportFormatter.encodeXlsx(
        seasons: data.seasons,
        supplierPresets: data.supplierPresets,
      );
      await targetFile.writeAsBytes(bytes, flush: true);
    } else if (filePath.toLowerCase().endsWith('.csv')) {
      final csvText = BackupExportFormatter.encodeCsv(data.seasons);
      await targetFile.writeAsString(csvText, encoding: utf8, flush: true);
    } else {
      final jsonText = encodeSnapshotJson(snapshot);
      await targetFile.writeAsString(jsonText, encoding: utf8, flush: true);
    }

    return snapshot;
  }

  /// Loads and validates a `.json`, `.csv`, or `.xlsx` backup file.
  Future<BackupSnapshot> loadBackupFile(
    String filePath, {
    String fallbackSeason = SeasonHelper.defaultSeason,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw StateError('Wybrany plik kopii zapasowej nie istnieje.');
    }
    final lowerPath = filePath.toLowerCase();
    final modifiedAt = (await file.stat()).modified;

    if (lowerPath.endsWith('.xlsx')) {
      final bytes = await file.readAsBytes();
      return BackupExportFormatter.decodeXlsx(
        bytes,
        createdAt: modifiedAt,
        sourceFilePath: filePath,
        fallbackSeason: fallbackSeason,
      );
    }

    if (lowerPath.endsWith('.csv')) {
      final rawCsv = await file.readAsString(encoding: utf8);
      return BackupExportFormatter.decodeCsv(
        rawCsv,
        createdAt: modifiedAt,
        sourceFilePath: filePath,
        fallbackSeason: fallbackSeason,
      );
    }

    final rawText = await file.readAsString(encoding: utf8);
    final dynamic decoded = jsonDecode(rawText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Nieprawidłowy format pliku kopii zapasowej.');
    }

    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : file.path.split(Platform.pathSeparator).last;
    final createdAt =
        DateTime.tryParse(decoded['createdAt']?.toString() ?? '') ??
            (await file.stat()).modified;
    final reason = decoded['reason']?.toString() ?? 'Kopia zapasowa';
    final kind = BackupKind.fromStorage(
      decoded['kind']?.toString(),
      fileName: fileName,
    );

    Map<String, Map<String, dynamic>>? presets;
    final rawPresets = decoded['supplierPresets'];
    if (rawPresets is Map<String, dynamic>) {
      presets = {};
      for (final entry in rawPresets.entries) {
        if (entry.value is Map<String, dynamic>) {
          presets[entry.key] = entry.value as Map<String, dynamic>;
        }
      }
    }

    if (decoded['seasons'] is Map<String, dynamic>) {
      final seasonsMap = <String, List<Truck>>{};
      final rawSeasons = decoded['seasons'] as Map<String, dynamic>;
      for (final entry in rawSeasons.entries) {
        if (!SeasonHelper.isValidSeasonId(entry.key)) continue;
        final val = entry.value;
        if (val is Map<String, dynamic> && val['trucks'] is List) {
          seasonsMap[SeasonHelper.normalizeOrDefault(entry.key)] =
              (val['trucks'] as List)
                  .whereType<Map<String, dynamic>>()
                  .map(SyncConfigStore.truckFromBackupJson)
                  .toList();
        }
      }
      if (seasonsMap.isEmpty) {
        throw const FormatException(
          'Plik kopii zapasowej nie zawiera żadnych poprawnych sezonów.',
        );
      }
      return BackupSnapshot(
        format: decoded['format']?.toString() ?? formatV2,
        createdAt: createdAt,
        reason: reason,
        kind: kind,
        seasons: seasonsMap,
        supplierPresets: presets,
        isLegacyV1: false,
        sourceFilePath: filePath,
      );
    }

    // Legacy v1 single-season snapshot: `{ "trucks": [...] }`
    if (decoded['trucks'] is List) {
      final trucks = (decoded['trucks'] as List)
          .whereType<Map<String, dynamic>>()
          .map(SyncConfigStore.truckFromBackupJson)
          .toList();
      final rawSeason = decoded['season']?.toString();
      final seasonKey =
          (rawSeason != null && SeasonHelper.isValidSeasonId(rawSeason))
              ? SeasonHelper.normalizeOrDefault(rawSeason)
              : SeasonHelper.normalizeOrDefault(fallbackSeason);
      return BackupSnapshot(
        format: 'aps_backup_v1',
        createdAt: createdAt,
        reason: reason,
        kind: kind,
        seasons: {seasonKey: trucks},
        supplierPresets: presets,
        isLegacyV1: rawSeason == null || !SeasonHelper.isValidSeasonId(rawSeason),
        sourceFilePath: filePath,
      );
    }

    throw const FormatException(
      'Nie rozpoznano struktury pliku kopii zapasowej (brak sekcji "seasons" ani "trucks").',
    );
  }

  /// Lists all local backups (auto daily, manual, pre-import, pre-restore),
  /// sorted newest first.
  Future<List<BackupSnapshotMeta>> listBackups() async {
    final dir = backupsDirectory;
    if (!await dir.exists()) return const [];

    final files = await dir
        .list()
        .where((e) => e is File && e.path.toLowerCase().endsWith('.json'))
        .cast<File>()
        .toList();

    final metas = <BackupSnapshotMeta>[];
    for (final file in files) {
      try {
        final decoded = jsonDecode(await file.readAsString(encoding: utf8));
        if (decoded is! Map<String, dynamic>) continue;
        final fileName = file.uri.pathSegments.isNotEmpty
            ? file.uri.pathSegments.last
            : file.path.split(Platform.pathSeparator).last;
        final stat = await file.stat();
        final createdAt =
            DateTime.tryParse(decoded['createdAt']?.toString() ?? '') ??
                stat.modified;
        final seasons = <String>[];
        if (decoded['seasons'] is Map<String, dynamic>) {
          seasons.addAll(
            (decoded['seasons'] as Map<String, dynamic>).keys.where(
                  SeasonHelper.isValidSeasonId,
                ),
          );
          seasons.sort((a, b) => b.compareTo(a));
        } else if (decoded['season'] is String &&
            SeasonHelper.isValidSeasonId(decoded['season'] as String)) {
          seasons.add(decoded['season'] as String);
        }
        final pairedCsvPath =
            file.path.replaceFirst(RegExp(r'\.json$', caseSensitive: false), '.csv');
        final hasCsv = await File(pairedCsvPath).exists();

        metas.add(
          BackupSnapshotMeta(
            filePath: file.path,
            csvFilePath: hasCsv ? pairedCsvPath : null,
            createdAt: createdAt,
            truckCount: parseNullableInt(decoded['truckCount']) ?? 0,
            goodCount: parseNullableInt(decoded['goodCount']) ?? 0,
            reason: decoded['reason']?.toString() ?? 'Kopia zapasowa',
            seasons: seasons,
            kind: BackupKind.fromStorage(
              decoded['kind']?.toString(),
              fileName: fileName,
            ),
            sizeBytes: stat.size,
          ),
        );
      } catch (_) {
        // Ignore malformed files inside the backups folder.
      }
    }

    metas.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return metas;
  }

  /// Deletes a backup JSON file and its paired CSV file (if present).
  Future<void> deleteBackup(String jsonFilePath) async {
    final jsonFile = File(jsonFilePath);
    if (await jsonFile.exists()) {
      await jsonFile.delete();
    }
    final csvPath = jsonFilePath.replaceFirst(
      RegExp(r'\.json$', caseSensitive: false),
      '.csv',
    );
    final csvFile = File(csvPath);
    if (await csvFile.exists()) {
      await csvFile.delete();
    }
    notifyListeners();
  }

  /// Safely restores [seasonsToRestore] from [snapshot]:
  /// 1. Saves a pre-restore safety snapshot (JSON + CSV) of the current DB state
  ///    for the affected seasons.
  /// 2. Restores all selected seasons atomically in one MySQL transaction.
  /// 3. Optionally restores remembered supplier presets.
  Future<BackupSnapshotMeta> restoreBackup({
    required BackupSnapshot snapshot,
    required Set<String> seasonsToRestore,
    String? legacyTargetSeason,
    bool restoreSupplierPresets = false,
    DatabaseService? db,
    SupplierSettlementStore? supplierStore,
  }) async {
    final effectiveDb = db ?? DatabaseService.instance;
    final effectiveSuppliers = supplierStore ?? SupplierSettlementStore.instance;

    final payloadBySeason = <String, List<Truck>>{};
    if (snapshot.isLegacyV1 && legacyTargetSeason != null) {
      final target = SeasonHelper.normalizeOrDefault(legacyTargetSeason);
      final trucks = snapshot.seasons.values.isNotEmpty
          ? snapshot.seasons.values.first
          : const <Truck>[];
      payloadBySeason[target] = trucks;
    } else {
      for (final season in seasonsToRestore) {
        final trucks = snapshot.seasons[season];
        if (trucks != null) {
          payloadBySeason[SeasonHelper.normalizeOrDefault(season)] = trucks;
        }
      }
    }

    if (payloadBySeason.isEmpty) {
      throw ArgumentError('Nie wybrano żadnego sezonu do przywrócenia.');
    }

    // 1. Safety backup of the current database state before overwriting.
    final currentBySeason = <String, List<Truck>>{};
    for (final season in payloadBySeason.keys) {
      currentBySeason[season] = await effectiveDb.fetchAllTrucks(season: season);
    }
    final safetyMeta = await saveLocalSnapshot(
      seasons: currentBySeason,
      supplierPresets: effectiveSuppliers.exportPresetsJson(),
      kind: BackupKind.preRestore,
      reason:
          'Kopia bezpieczeństwa przed przywróceniem (${payloadBySeason.keys.join(', ')})',
      alsoWriteCsv: true,
    );

    // 2. Atomic multi-season restore inside one SQL transaction.
    await effectiveDb.restoreMultipleSeasonsSnapshot(payloadBySeason);

    // 3. Optionally restore supplier presets.
    if (restoreSupplierPresets && snapshot.hasSupplierPresets) {
      final nextPresets = <String, SupplierSettlementPreset>{};
      for (final entry in snapshot.supplierPresets!.entries) {
        nextPresets[entry.key] = SupplierSettlementPreset.fromJson(entry.value);
      }
      await effectiveSuppliers.replaceAllPresets(nextPresets);
    }

    notifyListeners();
    return safetyMeta;
  }

  Future<void> _pruneByKind(BackupKind kind) async {
    final limit = switch (kind) {
      BackupKind.autoDaily => maxAutoDailyBackups,
      BackupKind.manual => maxManualBackups,
      BackupKind.preRestore => maxPreRestoreBackups,
      BackupKind.preImport => 5,
    };

    final matching = (await listBackups())
        .where((m) => m.kind == kind)
        .toList();
    if (matching.length <= limit) return;

    for (final old in matching.skip(limit)) {
      try {
        await File(old.filePath).delete();
      } catch (_) {}
      if (old.csvFilePath != null) {
        try {
          await File(old.csvFilePath!).delete();
        } catch (_) {}
      }
    }
  }
}
