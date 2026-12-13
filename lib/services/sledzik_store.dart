import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/sledzik.dart';
import 'app_data_paths.dart';

/// Persists Śledzik IMAP credentials (encrypted via Windows DPAPI),
/// editable sender/location/ETA rules, and the last local scan snapshot
/// in `%APPDATA%\aps_rozliczenia\`.
class SledzikStore with ChangeNotifier {
  SledzikStore({
    Directory? baseDirectory,
    this.persistToDisk = true,
  }) : _overrideBaseDir = baseDirectory;

  static final SledzikStore instance = SledzikStore();

  static const String configFileName = 'sledzik_config.json';
  static const String cacheFileName = 'sledzik_cache.json';

  final Directory? _overrideBaseDir;
  final bool persistToDisk;

  SledzikConfig _config = SledzikConfig.defaults();
  SledzikSnapshot? _snapshot;
  bool _loaded = false;

  SledzikConfig get config => _config;
  SledzikSnapshot? get snapshot => _snapshot;
  bool get isLoaded => _loaded;
  bool get isImapConfigured => _config.imap.isConfigured;

  File get configFile =>
      AppDataPaths.configFile(configFileName, overrideBaseDir: _overrideBaseDir);

  File get cacheFile =>
      AppDataPaths.configFile(cacheFileName, overrideBaseDir: _overrideBaseDir);

  Future<SledzikConfig> load() async {
    if (!persistToDisk) {
      _loaded = true;
      return _config;
    }

    try {
      final file = configFile;
      if (file.existsSync()) {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is Map<String, dynamic>) {
          _config = SledzikConfig.fromProtectedJson(decoded);
        }
      }
    } catch (_) {
      // Keep default config on corrupt file.
    }

    try {
      final cFile = cacheFile;
      if (cFile.existsSync()) {
        final decoded = jsonDecode(cFile.readAsStringSync());
        if (decoded is Map<String, dynamic>) {
          _snapshot = SledzikSnapshot.fromJson(decoded);
        }
      }
    } catch (_) {
      _snapshot = null;
    }

    _loaded = true;
    notifyListeners();
    return _config;
  }

  Future<void> saveConfig(SledzikConfig config) async {
    _config = config;
    _loaded = true;
    if (persistToDisk) {
      final dir =
          AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      configFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(config.toProtectedJson()),
      );
    }
    notifyListeners();
  }

  /// Clears IMAP login/server credentials while preserving custom sender and ETA rules.
  Future<void> clearImapCredentials() async {
    await saveConfig(
      _config.copyWith(
        imap: SledzikImapConfig(
          maxLookbackDays: _config.imap.maxLookbackDays,
        ),
      ),
    );
  }

  Future<void> saveSnapshot(SledzikSnapshot snapshot) async {
    _snapshot = snapshot;
    if (persistToDisk) {
      try {
        final dir =
            AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);
        if (!dir.existsSync()) {
          dir.createSync(recursive: true);
        }
        cacheFile.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(snapshot.toJson()),
        );
      } catch (_) {
        // Keep snapshot in memory even if cache write fails.
      }
    }
    notifyListeners();
  }

  Future<void> updateSelectedTruckIds(Set<String> selectedIds) async {
    final current = _snapshot;
    if (current == null) return;
    final ordered = [
      for (final entry in current.matchedEntries)
        if (entry.truckId != null &&
            entry.effectivePlannedUnloadingDate != null &&
            selectedIds.contains(entry.truckId))
          entry.truckId!,
    ];
    await saveSnapshot(current.copyWith(selectedTruckIds: ordered));
  }

  /// Sets or resets the per-truck manual `Planowane rozładowanie` override.
  Future<void> updatePlannedUnloadingDate(
    String truckId,
    DateTime? customDate,
  ) async {
    final current = _snapshot;
    if (current == null) return;

    final normalizedDate = customDate == null
        ? null
        : DateTime(customDate.year, customDate.month, customDate.day);
    final selectedSet = current.selectedTruckIds.toSet();
    final updatedEntries = <SledzikTrackingEntry>[];

    for (final entry in current.matchedEntries) {
      if (entry.truckId == truckId) {
        final next = normalizedDate == null
            ? entry.copyWith(clearPlannedUnloadingOverride: true)
            : entry.copyWith(plannedUnloadingOverride: normalizedDate);
        updatedEntries.add(next);
        if (normalizedDate != null) {
          selectedSet.add(truckId);
        } else if (next.defaultPlannedUnloadingDate == null) {
          selectedSet.remove(truckId);
        }
      } else {
        updatedEntries.add(entry);
      }
    }

    final orderedSelected = [
      for (final entry in updatedEntries)
        if (entry.truckId != null &&
            entry.effectivePlannedUnloadingDate != null &&
            selectedSet.contains(entry.truckId))
          entry.truckId!,
    ];

    await saveSnapshot(
      current.copyWith(
        matchedEntries: updatedEntries,
        selectedTruckIds: orderedSelected,
      ),
    );
  }

  Future<void> markPlannedDatesSaved(
    Map<String, DateTime> savedDates,
    DateTime syncedAt,
  ) async {
    final current = _snapshot;
    if (current == null) return;
    final updatedEntries = [
      for (final entry in current.matchedEntries)
        if (entry.truckId != null && savedDates.containsKey(entry.truckId))
          entry.copyWith(dataRozladunku: savedDates[entry.truckId]!)
        else
          entry,
    ];
    await saveSnapshot(
      current.copyWith(
        matchedEntries: updatedEntries,
        lastDbSyncAt: syncedAt,
      ),
    );
  }

  Future<void> clearSnapshot() async {
    _snapshot = null;
    if (persistToDisk) {
      try {
        final cFile = cacheFile;
        if (cFile.existsSync()) {
          cFile.deleteSync();
        }
      } catch (_) {}
    }
    notifyListeners();
  }
}
