import 'package:flutter/foundation.dart';

import '../models/truck.dart';
import '../services/database_service.dart';

/// Shared in-memory store for all screens so tab switches are instant and
/// edits in any dialog/table propagate across the dashboard, tables, and calendar.
class TruckRepository extends ChangeNotifier {
  TruckRepository({DatabaseService? db}) : _db = db ?? DatabaseService.instance;

  static final TruckRepository instance = TruckRepository();

  final DatabaseService _db;

  List<Truck> _trucks = const [];
  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _error;
  String? _lastUsedEurRate;

  List<Truck> get trucks => _trucks;
  bool get isLoading => _isLoading;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get error => _error;
  String? get lastUsedEurRate => _lastUsedEurRate;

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

  /// Loads trucks from MySQL. When [force] is false and data is already cached,
  /// callers can reuse [_trucks] immediately without redundant queries.
  Future<void> loadTrucks({bool force = false}) async {
    if (_isLoading) return;
    if (_hasLoadedOnce && !force) return;

    _isLoading = true;
    _error = null;
    // Defer notification so calling loadTrucks() from initState() during a tab
    // switch never notifies listeners mid-build.
    await Future<void>.microtask(() {});
    notifyListeners();

    try {
      _trucks = await _db.fetchAllTrucks();
      _hasLoadedOnce = true;
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() => loadTrucks(force: true);

  Future<void> updateTruckField(String truckId, String columnName, dynamic value) async {
    await _db.updateTruckField(truckId, columnName, value);
    await refresh();
  }

  Future<void> updateGoodField(int goodId, String columnName, dynamic value) async {
    await _db.updateGoodField(goodId, columnName, value);
    await refresh();
  }

  Future<void> deleteTruck(String truckId) async {
    await _db.deleteTruck(truckId);
    _trucks = _trucks.where((t) => t.id != truckId).toList();
    notifyListeners();
  }
}
