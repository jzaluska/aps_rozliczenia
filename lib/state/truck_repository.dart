import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/season.dart';
import '../models/truck.dart';
import '../services/database_service.dart';
import '../utils/pz_calculator.dart';
import 'app_settings.dart';

/// Shared in-memory store for all screens so tab switches are instant and
/// edits in any dialog/table propagate across the dashboard, tables, and calendar.
class TruckRepository extends ChangeNotifier {
  TruckRepository({
    DatabaseService? db,
    this.minRefreshFeedbackDuration = defaultMinRefreshFeedbackDuration,
  }) : _db = db ?? DatabaseService.instance;

  static final TruckRepository instance = TruckRepository();

  static const Duration defaultBackgroundSyncInterval = Duration(seconds: 30);
  static const Duration defaultMinRefreshFeedbackDuration =
      Duration(milliseconds: 450);

  final DatabaseService _db;
  final Duration minRefreshFeedbackDuration;

  List<Truck> _trucks = const [];
  bool _isLoading = false;
  bool _isBackgroundChecking = false;
  bool _hasLoadedOnce = false;
  bool _disposed = false;
  String? _error;
  String? _lastUsedEurRate;
  DateTime? _lastSyncedAt;
  Future<void>? _inFlightLoad;
  Timer? _backgroundSyncTimer;
  bool _backgroundSyncPaused = false;

  List<Truck> get trucks => _trucks;
  bool get isLoading => _isLoading;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get error => _error;
  String? get lastUsedEurRate => _lastUsedEurRate;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  void rememberEurRate(String rate) {
    final trimmed = rate.trim();
    if (trimmed.isNotEmpty) {
      _lastUsedEurRate = trimmed;
    }
  }

  Truck? findById(String truckId) {
    for (final truck in _trucks) {
      if (truck.id == truckId) return truck;
    }
    return null;
  }

  /// Loads trucks from MySQL.
  ///
  /// - When [force] is false and data is already cached, returns immediately
  ///   without issuing redundant queries or rebuilding listeners.
  /// - Concurrent calls share the same in-flight future so startup preload and
  ///   initial page mounts never duplicate DB queries.
  Future<void> loadTrucks({
    bool force = false,
    bool showMinFeedback = false,
  }) {
    if (_hasLoadedOnce && !force) {
      return _inFlightLoad ?? Future<void>.value();
    }
    if (_inFlightLoad != null) {
      return _inFlightLoad!;
    }
    final future = _performLoad(showMinFeedback: showMinFeedback);
    _inFlightLoad = future;
    return future;
  }

  Future<void> _performLoad({bool showMinFeedback = false}) async {
    _isLoading = true;
    _error = null;
    final requestedSeason = AppSettingsController.instance.activeSeason;
    if (showMinFeedback) {
      if (!_disposed) notifyListeners();
    } else {
      // Defer notification so calling loadTrucks() from initState() during a tab
      // switch never notifies listeners mid-build.
      await Future<void>.microtask(() {});
      if (!_disposed) notifyListeners();
    }

    final startedAt = DateTime.now();
    try {
      final fresh = await _db.fetchAllTrucks(season: requestedSeason);
      if (_disposed) return;
      if (AppSettingsController.instance.activeSeason != requestedSeason) {
        return;
      }
      await _syncSeasonsFromDbSafe();
      if (showMinFeedback && minRefreshFeedbackDuration > Duration.zero) {
        final remaining =
            minRefreshFeedbackDuration - DateTime.now().difference(startedAt);
        if (remaining > Duration.zero) {
          await Future<void>.delayed(remaining);
        }
      }
      if (_disposed) return;
      if (!_hasLoadedOnce || !trucksDataEquals(_trucks, fresh)) {
        _trucks = fresh;
      }
      _hasLoadedOnce = true;
      _lastSyncedAt = DateTime.now();
      _error = null;
    } catch (e) {
      if (_disposed) return;
      _error = e.toString();
    } finally {
      _isLoading = false;
      _inFlightLoad = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refresh() => loadTrucks(force: true, showMinFeedback: true);

  /// Silently fetches registered seasons from MySQL and merges them into
  /// [AppSettingsController]. Swallows transient/mock errors safely.
  Future<void> _syncSeasonsFromDbSafe() async {
    try {
      final dbSeasons = await _db.fetchSeasons();
      if (dbSeasons.isNotEmpty) {
        await AppSettingsController.instance.mergeDatabaseSeasons(dbSeasons);
      }
    } catch (_) {
      // Ignore errors in widget tests or mocks that don't implement fetchSeasons.
    }
  }

  /// Switches the active season and reloads trucks for that season.
  Future<void> switchSeason(String season) async {
    if (!SeasonHelper.isValidSeasonId(season)) return;
    final normalized = SeasonHelper.normalizeOrDefault(season);
    final previousSeason = AppSettingsController.instance.activeSeason;
    await AppSettingsController.instance.setActiveSeason(normalized);
    if (previousSeason != normalized) {
      _inFlightLoad = null;
      _trucks = const [];
      _hasLoadedOnce = false;
      _error = null;
      notifyListeners();
    }
    await loadTrucks(force: true, showMinFeedback: true);
  }

  /// Creates a new season (forward or backward in time), registers it in
  /// MySQL when online, and optionally switches to it immediately.
  Future<void> createSeason(String season, {bool switchToNew = true}) async {
    if (!SeasonHelper.isValidSeasonId(season)) {
      throw ArgumentError.value(
        season,
        'season',
        'Nieprawidłowy identyfikator sezonu (oczekiwano RRRR-RRRR).',
      );
    }
    final normalized = SeasonHelper.normalizeOrDefault(season);
    try {
      await _db.createSeason(normalized);
    } catch (_) {
      // Keep local season creation working even when MySQL is temporarily offline.
    }
    await AppSettingsController.instance.addSeason(
      normalized,
      select: switchToNew,
    );
    if (switchToNew) {
      _inFlightLoad = null;
      _trucks = const [];
      _hasLoadedOnce = false;
      _error = null;
      notifyListeners();
      await loadTrucks(force: true, showMinFeedback: true);
    }
  }

  /// Silently checks MySQL in the background and notifies UI listeners ONLY if
  /// the fetched truck/goods dataset actually differs from the cached copy.
  ///
  /// Returns `true` when the cached data changed and listeners were notified.
  Future<bool> checkForUpdatesInBackground() async {
    if (_isLoading || _isBackgroundChecking || _inFlightLoad != null) {
      return false;
    }

    _isBackgroundChecking = true;
    final requestedSeason = AppSettingsController.instance.activeSeason;
    try {
      final fresh = await _db.fetchAllTrucks(season: requestedSeason);
      if (_disposed) return false;
      if (AppSettingsController.instance.activeSeason != requestedSeason) {
        return false;
      }
      await _syncSeasonsFromDbSafe();
      final hadError = _error != null;
      final dataChanged = !_hasLoadedOnce || !trucksDataEquals(_trucks, fresh);
      _hasLoadedOnce = true;
      _lastSyncedAt = DateTime.now();

      if (!dataChanged && !hadError) {
        return false;
      }

      if (dataChanged) {
        _trucks = fresh;
      }
      _error = null;
      notifyListeners();
      return dataChanged;
    } catch (e) {
      if (_disposed) return false;
      // Preserve valid cached data on transient network errors; only surface
      // the error if we have never successfully loaded yet.
      if (!_hasLoadedOnce && _error != e.toString()) {
        _error = e.toString();
        notifyListeners();
      }
      return false;
    } finally {
      _isBackgroundChecking = false;
    }
  }

  /// Starts periodic silent background synchronization against MySQL.
  void startBackgroundSync({
    Duration interval = defaultBackgroundSyncInterval,
  }) {
    _backgroundSyncTimer?.cancel();
    _backgroundSyncTimer = Timer.periodic(interval, (_) {
      if (_backgroundSyncPaused) return;
      unawaited(checkForUpdatesInBackground());
    });
  }

  /// Pauses/resumes background sync polling (e.g. when desktop window is minimized).
  void setBackgroundSyncPaused(bool paused) {
    if (_backgroundSyncPaused == paused) return;
    _backgroundSyncPaused = paused;
    if (!paused && _backgroundSyncTimer != null) {
      final last = _lastSyncedAt;
      if (last == null ||
          DateTime.now().difference(last) >= const Duration(seconds: 15)) {
        unawaited(checkForUpdatesInBackground());
      }
    }
  }

  /// Stops periodic background synchronization.
  void stopBackgroundSync() {
    _backgroundSyncTimer?.cancel();
    _backgroundSyncTimer = null;
  }

  @override
  void dispose() {
    _disposed = true;
    stopBackgroundSync();
    super.dispose();
  }

  /// Optimistically updates a single truck field in memory for instant UI feedback,
  /// then persists to MySQL (rolling back if the write fails).
  Future<void> updateTruckField(
    String truckId,
    String columnName,
    dynamic value,
  ) async {
    final previous = _trucks;
    var found = false;
    final optimistic = [
      for (final truck in _trucks)
        if (truck.id == truckId) ...[
          (() {
            found = true;
            return truck.withColumnValue(columnName, value);
          })(),
        ] else
          truck,
    ];

    if (found) {
      _trucks = optimistic;
      notifyListeners();
    }

    try {
      await _db.updateTruckField(truckId, columnName, value);
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      if (found) {
        _trucks = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Optimistically updates a single good field in memory for instant UI feedback,
  /// then persists to MySQL (rolling back if the write fails).
  Future<void> updateGoodField(
    int goodId,
    String columnName,
    dynamic value,
  ) async {
    final previous = _trucks;
    var found = false;
    final optimistic = <Truck>[];
    for (final truck in _trucks) {
      var truckChanged = false;
      final nextGoods = <GoodItem>[];
      for (final good in truck.goods) {
        if (good.id == goodId) {
          found = true;
          truckChanged = true;
          nextGoods.add(good.withColumnValue(columnName, value));
        } else {
          nextGoods.add(good);
        }
      }
      optimistic.add(truckChanged ? truck.copyWith(goods: nextGoods) : truck);
    }

    if (found) {
      _trucks = optimistic;
      notifyListeners();
    }

    try {
      await _db.updateGoodField(goodId, columnName, value);
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      if (found) {
        _trucks = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Optimistically saves a good's average gross selling price and unit to MySQL
  /// and updates the cached truck list immediately (rolling back on error).
  Future<void> updateGoodSellingPrice({
    required int goodId,
    required String cenaSprzedazy,
    required String jednostka,
  }) async {
    final normalizedUnit = jednostka == 'op' ? 'op' : 'kg';
    final normalizedPrice = cenaSprzedazy.trim();

    final previous = _trucks;
    var changed = false;
    final optimistic = <Truck>[];
    for (final truck in _trucks) {
      var truckChanged = false;
      final nextGoods = <GoodItem>[];
      for (final good in truck.goods) {
        if (good.id == goodId) {
          truckChanged = true;
          changed = true;
          nextGoods.add(
            good.copyWith(
              cenaSprzedazy: normalizedPrice,
              cenaSprzedazyJednostka: normalizedUnit,
            ),
          );
        } else {
          nextGoods.add(good);
        }
      }
      optimistic.add(truckChanged ? truck.copyWith(goods: nextGoods) : truck);
    }

    if (changed) {
      _trucks = optimistic;
      notifyListeners();
    }

    try {
      await _db.updateGoodSellingPrice(
        goodId: goodId,
        cenaSprzedazy: normalizedPrice,
        jednostka: normalizedUnit,
      );
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      if (changed) {
        _trucks = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Saves a whole-truck profit correction (in PLN) and optional note to MySQL,
  /// updating the cached truck list optimistically and rolling back on error.
  Future<void> updateTruckCorrection({
    required String truckId,
    required String korekta,
    required String notatka,
  }) async {
    final normalizedAmount = korekta.trim().replaceAll(',', '.');
    final trimmedNote = notatka.trim();
    final limitedNote =
        trimmedNote.length > 255 ? trimmedNote.substring(0, 255) : trimmedNote;

    final previous = _trucks;
    var found = false;
    final optimistic = [
      for (final truck in _trucks)
        if (truck.id == truckId) ...[
          (() {
            found = true;
            return truck.copyWith(
              korekta: normalizedAmount,
              korektaNotatka: limitedNote,
            );
          })(),
        ] else
          truck,
    ];

    if (found) {
      _trucks = optimistic;
      notifyListeners();
    }

    try {
      await _db.updateTruckCorrection(
        truckId: truckId,
        korekta: normalizedAmount,
        notatka: limitedNote,
      );
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      if (found) {
        _trucks = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Saves a whole-truck manual profit override (signed PLN) and optional short
  /// description to MySQL, updating memory optimistically and rolling back on error.
  Future<void> updateTruckManualProfit({
    required String truckId,
    required String zyskReczny,
    required String notatka,
  }) async {
    final normalizedAmount = zyskReczny.trim().replaceAll(',', '.');
    final trimmedNote = notatka.trim();
    final limitedNote =
        trimmedNote.length > 255 ? trimmedNote.substring(0, 255) : trimmedNote;

    final previous = _trucks;
    var found = false;
    final optimistic = [
      for (final truck in _trucks)
        if (truck.id == truckId) ...[
          (() {
            found = true;
            return truck.copyWith(
              zyskReczny: normalizedAmount,
              zyskRecznyNotatka: limitedNote,
            );
          })(),
        ] else
          truck,
    ];

    if (found) {
      _trucks = optimistic;
      notifyListeners();
    }

    try {
      await _db.updateTruckManualProfit(
        truckId: truckId,
        zyskReczny: normalizedAmount,
        notatka: limitedNote,
      );
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      if (found) {
        _trucks = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Marks a truck as cancelled (`anulowane = 1`) or restores it (`anulowane = 0`).
  Future<void> setTruckCancelled(String truckId, bool cancelled) =>
      updateTruckField(truckId, 'anulowane', cancelled ? '1' : '0');

  /// Finds the first non-cancelled truck currently linked to [nrPz] (case-insensitive),
  /// including trucks storing multiple combined PZ codes (`pz1, pz2`).
  Truck? findByPz(String nrPz) {
    final codes = parseStoredPzCodes(nrPz);
    if (codes.isEmpty) return null;
    for (final truck in _trucks) {
      if (truck.anulowane) continue;
      if (truckMatchesAnyPz(truck, codes)) return truck;
    }
    return null;
  }

  /// Atomically saves a PZ-derived average gross selling price on [goodId]
  /// and optionally links [nrPz] to [truckId], updating in-memory state
  /// optimistically and rolling back on DB failure.
  Future<void> savePzSellingPrice({
    required String truckId,
    required int goodId,
    required String cenaSprzedazy,
    required String jednostka,
    String? nrPz,
  }) async {
    final normalizedUnit = jednostka == 'op' ? 'op' : 'kg';
    final normalizedPrice = cenaSprzedazy.trim();
    final normalizedPz = nrPz?.trim();

    final previous = _trucks;
    var changed = false;
    final optimistic = <Truck>[];
    for (final truck in _trucks) {
      if (truck.id != truckId) {
        optimistic.add(truck);
        continue;
      }
      changed = true;
      final nextGoods = [
        for (final good in truck.goods)
          if (good.id == goodId)
            good.copyWith(
              cenaSprzedazy: normalizedPrice,
              cenaSprzedazyJednostka: normalizedUnit,
            )
          else
            good,
      ];
      optimistic.add(
        truck.copyWith(
          nrPz: normalizedPz ?? truck.nrPz,
          goods: nextGoods,
        ),
      );
    }

    if (changed) {
      _trucks = optimistic;
      notifyListeners();
    }

    try {
      await _db.savePzSellingPrice(
        truckId: truckId,
        goodId: goodId,
        cenaSprzedazy: normalizedPrice,
        jednostka: normalizedUnit,
        nrPz: normalizedPz,
      );
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      if (changed) {
        _trucks = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Optimistically updates `data_rozladunku` ("Planowane rozładowanie") for
  /// multiple trucks in memory and persists them in one DB transaction.
  Future<void> updateTrucksPlannedUnloadingDates(
    Map<String, DateTime> datesByTruckId,
  ) async {
    final normalized = <String, DateTime>{};
    for (final entry in datesByTruckId.entries) {
      final id = entry.key.trim();
      if (id.isEmpty) continue;
      final d = entry.value;
      normalized[id] = DateTime(d.year, d.month, d.day);
    }
    if (normalized.isEmpty) return;

    final previous = _trucks;
    var found = false;
    final optimistic = <Truck>[];
    for (final truck in _trucks) {
      final updatedDate = normalized[truck.id];
      if (updatedDate != null) {
        found = true;
        optimistic.add(truck.copyWith(dataRozladunku: updatedDate));
      } else {
        optimistic.add(truck);
      }
    }

    if (found) {
      _trucks = optimistic;
      notifyListeners();
    }

    try {
      await _db.updateTrucksPlannedUnloadingDates(normalized);
      _lastSyncedAt = DateTime.now();
    } catch (_) {
      if (found) {
        _trucks = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> deleteTruck(String truckId) async {
    await _db.deleteTruck(truckId);
    _trucks = _trucks.where((t) => t.id != truckId).toList();
    notifyListeners();
  }

  /// Replaces in-memory repository state cleanly for deterministic widget tests
  /// without opening real MySQL TCP sockets against `%APPDATA%`.
  @visibleForTesting
  void setTestState({
    List<Truck> trucks = const [],
    bool hasLoadedOnce = true,
    bool isLoading = false,
    String? error,
  }) {
    stopBackgroundSync();
    _inFlightLoad = null;
    _trucks = trucks;
    _hasLoadedOnce = hasLoadedOnce;
    _isLoading = isLoading;
    _error = error;
    _lastSyncedAt = hasLoadedOnce ? DateTime.now() : null;
    notifyListeners();
  }
}
