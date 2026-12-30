import 'dart:convert';
import 'dart:io';

import '../utils/price_calculator.dart';
import 'app_data_paths.dart';

/// Remembered settlement defaults for a specific supplier.
class SupplierSettlementPreset {
  const SupplierSettlementPreset({
    required this.vatTransport,
    required this.includeProduceVat,
    required this.currency,
    required this.unit,
    required this.kosztAgencji,
    this.updatedAt,
  });

  final bool vatTransport;
  final bool includeProduceVat;
  final SettlementPriceCurrency currency;
  final SettlementPriceUnit unit;
  final String kosztAgencji;
  final DateTime? updatedAt;

  Map<String, dynamic> toJson() => {
        'vatTransport': vatTransport,
        'includeProduceVat': includeProduceVat,
        'currency': currency.name,
        'unit': unit.name,
        'kosztAgencji': kosztAgencji.trim(),
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory SupplierSettlementPreset.fromJson(Map<String, dynamic> json) {
    final rawCurrency = json['currency']?.toString();
    final currency = rawCurrency == SettlementPriceCurrency.pln.name
        ? SettlementPriceCurrency.pln
        : SettlementPriceCurrency.eur;

    final rawUnit = json['unit']?.toString();
    final unit = rawUnit == SettlementPriceUnit.perOp.name
        ? SettlementPriceUnit.perOp
        : SettlementPriceUnit.perKg;

    return SupplierSettlementPreset(
      vatTransport: (json['vatTransport'] ?? json['czyWnt']) == true,
      includeProduceVat: json['includeProduceVat'] == true,
      currency: currency,
      unit: unit,
      kosztAgencji: json['kosztAgencji']?.toString().trim() ?? '',
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }
}

/// Persists per-supplier settlement preferences (transport VAT, 5% produce VAT,
/// price currency/unit, and customs agency cost) locally in `%APPDATA%/APS Rozliczenia`.
class SupplierSettlementStore {
  SupplierSettlementStore({
    Directory? baseDirectory,
    this.persistToDisk = true,
  }) : _overrideBaseDir = baseDirectory;

  static final SupplierSettlementStore instance = SupplierSettlementStore();

  static const String _fileName = 'supplier_settlement_presets.json';

  final Directory? _overrideBaseDir;
  final bool persistToDisk;
  final Map<String, SupplierSettlementPreset> _presets = {};

  static final RegExp _whitespaceRegex = RegExp(r'\s+');

  static String normalizeSupplierKey(String supplier) =>
      supplier.trim().replaceAll(_whitespaceRegex, ' ').toLowerCase();

  File get _file =>
      AppDataPaths.configFile(_fileName, overrideBaseDir: _overrideBaseDir);

  Map<String, SupplierSettlementPreset> get presets =>
      Map<String, SupplierSettlementPreset>.unmodifiable(_presets);

  SupplierSettlementPreset? getForSupplier(String supplier) {
    final key = normalizeSupplierKey(supplier);
    if (key.isEmpty) return null;
    return _presets[key];
  }

  Future<void> load() async {
    if (!persistToDisk) return;
    try {
      final file = _file;
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return;

      final rawMap = decoded['suppliers'];
      if (rawMap is! Map<String, dynamic>) return;

      _presets.clear();
      for (final entry in rawMap.entries) {
        final key = normalizeSupplierKey(entry.key);
        if (key.isEmpty || entry.value is! Map<String, dynamic>) continue;
        _presets[key] = SupplierSettlementPreset.fromJson(
          entry.value as Map<String, dynamic>,
        );
      }
    } catch (_) {
      // Fall back silently if the local presets file is unreadable.
    }
  }

  Future<void> saveForSupplier(
    String supplier,
    SupplierSettlementPreset preset,
  ) async {
    final key = normalizeSupplierKey(supplier);
    if (key.isEmpty) return;
    _presets[key] = preset;
    await _persist();
  }

  /// Replaces all remembered supplier presets (used when restoring a backup).
  Future<void> replaceAllPresets(
    Map<String, SupplierSettlementPreset> next,
  ) async {
    _presets.clear();
    for (final entry in next.entries) {
      final key = normalizeSupplierKey(entry.key);
      if (key.isEmpty) continue;
      _presets[key] = entry.value;
    }
    await _persist();
  }

  /// Serializes current supplier presets for embedding in a backup JSON file.
  Map<String, Map<String, dynamic>> exportPresetsJson() => {
        for (final entry in _presets.entries) entry.key: entry.value.toJson(),
      };

  Future<void> _persist() async {
    if (!persistToDisk) return;
    try {
      final dir =
          AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final payload = <String, dynamic>{
        'version': 1,
        'suppliers': {
          for (final entry in _presets.entries) entry.key: entry.value.toJson(),
        },
      };
      await _file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
      );
    } catch (_) {
      // Non-fatal: keep presets in memory even if disk write fails.
    }
  }
}
