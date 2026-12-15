import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../services/symfonia_pz_service.dart';
import '../utils/formatters.dart';
import '../utils/pz_calculator.dart';
import 'app_settings.dart';

/// Shared in-memory cache for Symfonia PZ autocomplete lists, ODBC config,
/// and session-level PZ details / sales query results.
///
/// Loaded once at app startup (non-blocking), scoped to the active season in
/// [AppSettingsController], and reused across tab switches until the user
/// explicitly clicks "Odśwież listy", changes season, or updates ODBC settings.
class PzListRepository extends ChangeNotifier {
  PzListRepository({
    SymfoniaPzClient? client,
    AppSettingsController? settingsController,
  })  : _client = client ?? SymfoniaPzService.instance,
        _settings = settingsController ?? AppSettingsController.instance {
    _observedSeason = _settings.activeSeason;
    _settings.addListener(_onSettingsChanged);
  }

  static final PzListRepository instance = PzListRepository();

  static const int _maxCachedDetails = 40;
  static const int _maxCachedSales = 80;

  final SymfoniaPzClient _client;
  final AppSettingsController _settings;

  SymfoniaOdbcConfig _config = const SymfoniaOdbcConfig();
  List<SymfoniaPzItem> _pzItems = const [];
  bool _isLoading = false;
  bool _hasAttemptedLoad = false;
  bool _hasLoadedOnce = false;
  String? _error;
  Future<void>? _inFlightLoad;
  late String _observedSeason;
  String? _loadedSeason;
  String? _inFlightSeason;
  int _loadGeneration = 0;
  bool _disposed = false;

  SymfoniaOdbcConfig get config => _config;
  List<SymfoniaPzItem> get pzItems => _pzItems;
  bool get isLoading => _isLoading;
  bool get hasAttemptedLoad => _hasAttemptedLoad;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get error => _error;
  String get activeSeason => _settings.activeSeason;
  String? get loadedSeason => _loadedSeason;

  final LinkedHashMap<String, SymfoniaMultiPzDetails> _detailsCache =
      LinkedHashMap();
  final LinkedHashMap<String, SymfoniaPzFetchResult> _salesCache =
      LinkedHashMap();

  static String _detailsCacheKey(List<String> pzCodes) {
    final normalized = pzCodes
        .map((c) => c.trim().toLowerCase())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return normalized.join('|');
  }

  static String _salesCacheKey(List<String> pzCodes, String towar) {
    return '${_detailsCacheKey(pzCodes)}::${towar.trim().toLowerCase()}';
  }

  /// Looks up cached PZ header + goods details for [pzCodes] (LRU touch).
  SymfoniaMultiPzDetails? getCachedDetails(List<String> pzCodes) {
    final key = _detailsCacheKey(pzCodes);
    if (key.isEmpty) return null;
    final hit = _detailsCache.remove(key);
    if (hit != null) {
      _detailsCache[key] = hit;
    }
    return hit;
  }

  /// Stores [details] in the session LRU cache.
  void cacheDetails(List<String> pzCodes, SymfoniaMultiPzDetails details) {
    final key = _detailsCacheKey(pzCodes);
    if (key.isEmpty) return;
    _detailsCache.remove(key);
    _detailsCache[key] = details;
    while (_detailsCache.length > _maxCachedDetails) {
      _detailsCache.remove(_detailsCache.keys.first);
    }
  }

  /// Looks up cached sales rows for ([pzCodes], [towar]) (LRU touch).
  SymfoniaPzFetchResult? getCachedSales(List<String> pzCodes, String towar) {
    final key = _salesCacheKey(pzCodes, towar);
    if (key.startsWith('::') || towar.trim().isEmpty) return null;
    final hit = _salesCache.remove(key);
    if (hit != null) {
      _salesCache[key] = hit;
    }
    return hit;
  }

  /// Stores [result] in the session LRU cache.
  void cacheSales(
    List<String> pzCodes,
    String towar,
    SymfoniaPzFetchResult result,
  ) {
    final key = _salesCacheKey(pzCodes, towar);
    if (key.startsWith('::') || towar.trim().isEmpty) return;
    _salesCache.remove(key);
    _salesCache[key] = result;
    while (_salesCache.length > _maxCachedSales) {
      _salesCache.remove(_salesCache.keys.first);
    }
  }

  /// Clears cached PZ details and sales results (called on manual refresh or ODBC change).
  void clearQueryCache() {
    _detailsCache.clear();
    _salesCache.clear();
  }

  /// Finds cached PZ codes whose `opis` matches [truckId] (including split
  /// descriptions such as `A-21A`, `A-21B`, or prefixed descriptions such as
  /// `AUTO A-21` / `A 21` for truck `A-21`).
  List<String> findPzCodesForTruckId(String truckId) {
    final targetId = truckId.trim().toLowerCase();
    if (targetId.isEmpty) return const [];

    final exactPattern = RegExp(
      '(^|[^a-z0-9])${RegExp.escape(targetId)}(?:[^0-9]|\$)',
    );
    final matched = <String>[];
    final seen = <String>{};

    void collectWith(RegExp pattern) {
      for (final item in _pzItems) {
        final opis = item.opis.trim().toLowerCase();
        if (opis.isEmpty) continue;
        if ((opis == targetId || pattern.hasMatch(opis)) &&
            seen.add(item.kod.toLowerCase())) {
          matched.add(item.kod);
          if (matched.length >= maxCombinedPzCount) break;
        }
      }
    }

    collectWith(exactPattern);

    if (matched.isEmpty) {
      final parts = RegExp(r'^([a-z]+)-(\d+[a-z]*)$').firstMatch(targetId);
      if (parts != null) {
        final letters = RegExp.escape(parts.group(1)!);
        final rest = RegExp.escape(parts.group(2)!);
        final relaxedPattern = RegExp(
          '(^|[^a-z0-9])$letters[\\s-]?$rest(?:[^0-9]|\$)',
        );
        collectWith(relaxedPattern);
      }
    }

    return matched;
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() {
    if (_disposed) return;
    final nextSeason = _settings.activeSeason;
    if (nextSeason == _observedSeason) return;
    _observedSeason = nextSeason;

    final shouldReload = _hasAttemptedLoad || _inFlightLoad != null;
    _loadGeneration++;
    _inFlightLoad = null;
    _inFlightSeason = null;
    _pzItems = const [];
    _loadedSeason = null;
    _hasAttemptedLoad = false;
    _hasLoadedOnce = false;
    _isLoading = false;
    _error = null;
    clearQueryCache();
    notifyListeners();

    if (shouldReload) {
      unawaited(ensureLoaded(force: true));
    }
  }

  /// Ensures PZ lists have been loaded at least once for the active season.
  ///
  /// - When [force] is false and data has loaded (or failed with no retryable error
  ///   while already loaded) for the same season, returns immediately without
  ///   querying Symfonia again.
  /// - When a startup warmup previously failed (`!hasLoadedOnce && error != null`),
  ///   subsequent calls automatically retry.
  /// - When a load is already in progress for the active season, joins the existing
  ///   in-flight future instead of issuing duplicate ODBC queries.
  Future<void> ensureLoaded({
    bool force = false,
    Duration initialDelay = Duration.zero,
  }) {
    final requestedSeason = _settings.activeSeason;
    final seasonMismatch =
        _loadedSeason != null && _loadedSeason != requestedSeason;

    if (force || seasonMismatch) {
      clearQueryCache();
    }
    if (!force &&
        !seasonMismatch &&
        _hasAttemptedLoad &&
        (_hasLoadedOnce || _error == null) &&
        _inFlightLoad == null) {
      return Future<void>.value();
    }
    if (_inFlightLoad != null && _inFlightSeason == requestedSeason) {
      return _inFlightLoad!;
    }
    final generation = ++_loadGeneration;
    _inFlightSeason = requestedSeason;
    final future = _performLoad(
      requestedSeason: requestedSeason,
      generation: generation,
      initialDelay: initialDelay,
    );
    _inFlightLoad = future;
    return future;
  }

  /// Explicitly reloads PZ lists and clears cached PZ query results ("Odśwież listy").
  Future<void> refresh() => ensureLoaded(force: true);

  /// Clears stored config reference, autocomplete list, and cached query results.
  void clearConfigAndCache() {
    _loadGeneration++;
    _inFlightLoad = null;
    _inFlightSeason = null;
    _loadedSeason = null;
    _isLoading = false;
    _config = const SymfoniaOdbcConfig();
    _pzItems = const [];
    _hasAttemptedLoad = false;
    _hasLoadedOnce = false;
    _error = null;
    clearQueryCache();
    notifyListeners();
  }

  /// Saves updated ODBC config and immediately refreshes the cached PZ list.
  Future<void> updateConfigAndRefresh(SymfoniaOdbcConfig updated) async {
    await _client.saveConfig(updated);
    _config = updated;
    clearQueryCache();
    notifyListeners();
    // Wait for any in-flight load to finish before starting a fresh one with new config.
    if (_inFlightLoad != null) {
      try {
        await _inFlightLoad;
      } catch (_) {}
    }
    await ensureLoaded(force: true);
  }

  Future<void> _performLoad({
    required String requestedSeason,
    required int generation,
    Duration initialDelay = Duration.zero,
  }) async {
    _isLoading = true;
    _hasAttemptedLoad = true;
    _error = null;
    // Defer notification so calling ensureLoaded() from initState() during a
    // tab switch never notifies listeners synchronously mid-build.
    await Future<void>.microtask(() {});
    if (_disposed ||
        generation != _loadGeneration ||
        _settings.activeSeason != requestedSeason) {
      return;
    }
    notifyListeners();

    try {
      if (initialDelay > Duration.zero) {
        await Future<void>.delayed(initialDelay);
        if (_disposed ||
            generation != _loadGeneration ||
            _settings.activeSeason != requestedSeason) {
          return;
        }
      }
      final loadedConfig = await _client.loadConfig();
      if (_disposed ||
          generation != _loadGeneration ||
          _settings.activeSeason != requestedSeason) {
        return;
      }
      _config = loadedConfig;
      final data = await _client.fetchAutocompleteLists(
        season: requestedSeason,
        config: loadedConfig,
      );
      if (_disposed ||
          generation != _loadGeneration ||
          _settings.activeSeason != requestedSeason) {
        return;
      }
      final wasSeasonChange = _loadedSeason != requestedSeason;
      if (!_hasLoadedOnce ||
          wasSeasonChange ||
          !_pzItemsEquals(_pzItems, data.pzItems)) {
        _pzItems = data.pzItems;
      }
      _loadedSeason = requestedSeason;
      _hasLoadedOnce = true;
      _error = null;
    } catch (e) {
      if (_disposed ||
          generation != _loadGeneration ||
          _settings.activeSeason != requestedSeason) {
        return;
      }
      _error = AppFormatters.cleanErrorMessage(e);
    } finally {
      if (!_disposed && generation == _loadGeneration) {
        _isLoading = false;
        _inFlightLoad = null;
        _inFlightSeason = null;
        notifyListeners();
      }
    }
  }

  static bool _pzItemsEquals(
    List<SymfoniaPzItem> a,
    List<SymfoniaPzItem> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].kod != b[i].kod ||
          a[i].dostawca != b[i].dostawca ||
          a[i].opis != b[i].opis) {
        return false;
      }
    }
    return true;
  }
}
