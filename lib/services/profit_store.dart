import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../utils/profit_calculator.dart';

/// Persisted average gross selling price + unit for a single good item.
class ProfitEntry {
  const ProfitEntry({
    this.price = '',
    this.unit = SellingPriceUnit.perKg,
  });

  final String price;
  final SellingPriceUnit unit;

  bool get isEmpty => price.trim().isEmpty;

  GoodSellingInput toInput() => GoodSellingInput(rawPrice: price, unit: unit);

  Map<String, dynamic> toJson() => {
        'price': price,
        'unit': unit.storageKey,
      };

  factory ProfitEntry.fromJson(Map<String, dynamic> json) {
    return ProfitEntry(
      price: json['price']?.toString() ?? '',
      unit: SellingPriceUnit.fromStorageKey(json['unit']?.toString()),
    );
  }

  ProfitEntry copyWith({
    String? price,
    SellingPriceUnit? unit,
  }) {
    return ProfitEntry(
      price: price ?? this.price,
      unit: unit ?? this.unit,
    );
  }
}

/// Locally persists user-entered average gross selling prices per product in
/// `%APPDATA%/aps_rozliczenia/profit_entries.json` (no MySQL schema changes).
class ProfitStore extends ChangeNotifier {
  ProfitStore({
    Directory? baseDirectory,
    this.persistToDisk = true,
  }) : _overrideBaseDir = baseDirectory;

  static final ProfitStore instance = ProfitStore();

  final Directory? _overrideBaseDir;
  final bool persistToDisk;

  final Map<String, ProfitEntry> _entries = {};
  bool _loaded = false;

  bool get isLoaded => _loaded;

  Directory _resolveBaseDir() {
    if (_overrideBaseDir != null) return _overrideBaseDir;
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return Directory('$appData${Platform.pathSeparator}aps_rozliczenia');
    }
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    return Directory('$home${Platform.pathSeparator}.aps_rozliczenia');
  }

  File get _file => File(
        '${_resolveBaseDir().path}${Platform.pathSeparator}profit_entries.json',
      );

  Future<void> load() async {
    if (!persistToDisk) {
      _loaded = true;
      return;
    }
    try {
      final file = _file;
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, dynamic>) {
          _entries.clear();
          final rawEntries = decoded['entries'];
          if (rawEntries is Map<String, dynamic>) {
            for (final entry in rawEntries.entries) {
              if (entry.value is Map<String, dynamic>) {
                _entries[entry.key] =
                    ProfitEntry.fromJson(entry.value as Map<String, dynamic>);
              }
            }
          }
        }
      }
    } catch (_) {
      // Ignore corrupt/unreadable file and fall back cleanly to empty state.
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  ProfitEntry entryFor(String key) => _entries[key] ?? const ProfitEntry();

  List<GoodSellingInput> inputsForTruck(Truck truck) {
    return [
      for (var i = 0; i < truck.goods.length; i++)
        entryFor(profitGoodStorageKey(truck, truck.goods[i], i)).toInput(),
    ];
  }

  bool hasAnyPriceForTruck(Truck truck) {
    for (var i = 0; i < truck.goods.length; i++) {
      final entry = _entries[profitGoodStorageKey(truck, truck.goods[i], i)];
      if (entry != null && entry.price.trim().isNotEmpty) return true;
    }
    return false;
  }

  Future<void> setEntry(String key, ProfitEntry entry) async {
    final prev = _entries[key];
    if (prev != null &&
        prev.price == entry.price &&
        prev.unit == entry.unit) {
      return;
    }

    if (entry.price.trim().isEmpty && entry.unit == SellingPriceUnit.perKg) {
      _entries.remove(key);
    } else {
      _entries[key] = entry;
    }
    notifyListeners();
    await _persist();
  }

  Future<void> clearTruckEntries(Truck truck) async {
    var removedAny = false;
    for (var i = 0; i < truck.goods.length; i++) {
      final key = profitGoodStorageKey(truck, truck.goods[i], i);
      if (_entries.remove(key) != null) {
        removedAny = true;
      }
    }
    if (!removedAny) return;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    if (!persistToDisk) return;
    try {
      final dir = _resolveBaseDir();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final payload = <String, dynamic>{
        'version': 1,
        'entries': {
          for (final e in _entries.entries) e.key: e.value.toJson(),
        },
      };
      await _file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
      );
    } catch (_) {
      // Non-fatal: keep in-memory state working even if disk write fails.
    }
  }
}
