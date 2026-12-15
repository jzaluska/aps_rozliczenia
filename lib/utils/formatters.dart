import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/truck.dart';
import 'price_calculator.dart';

/// Shared date, currency, quantity, pluralization, and error formatting helpers
/// used across tables, pages, and dialogs.
class AppFormatters {
  static final DateFormat displayDate = DateFormat('dd.MM.yyyy');
  static final DateFormat sqlDate = DateFormat('yyyy-MM-dd');
  static final RegExp _trailingZerosRegex = RegExp(r'0+$');
  static final RegExp _multiWhitespaceRegex = RegExp(r'\s+');
  static final RegExp _dashedDateRegex = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$');

  static const Set<String> dateColumns = {'data_zaladunku', 'data_rozladunku'};
  static const Set<String> boolColumns = {
    'dok',
    'sad',
    'zc_299_291',
    'dojechalo',
    'czy_kg',
    'vat_transport',
    'anulowane',
  };
  static const Set<String> goodsColumns = {
    'towar',
    'cena',
    'ilosc_palet',
    'ilosc_kg_w_op',
    'ilosc_opakowan',
    'ilosc_kg',
    'cena_opakowanie',
    'cena_pl',
  };

  /// Formats ISO/DateTime values for display (`dd.MM.yyyy`) only on known date columns
  /// so numeric strings like invoice numbers aren't accidentally parsed as dates.
  static String formatCellValue(String columnName, String rawValue) {
    if (rawValue.isEmpty) return '';
    if (dateColumns.contains(columnName)) {
      final parsed = DateTime.tryParse(rawValue);
      if (parsed != null) return displayDate.format(parsed.toLocal());
      final dashed = _dashedDateRegex.firstMatch(rawValue.trim());
      if (dashed != null) {
        return '${dashed.group(1)}.${dashed.group(2)}.${dashed.group(3)}';
      }
    }
    return rawValue;
  }

  static String formatDate(DateTime? date, {String fallback = 'Wybierz datę'}) {
    if (date == null) return fallback;
    return displayDate.format(date.toLocal());
  }

  static String formatDotDate(DateTime date) =>
      displayDate.format(date.toLocal());

  static String formatTimeHms(DateTime date) {
    final local = date.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  static String? toSqlDate(DateTime? date) {
    if (date == null) return null;
    return sqlDate.format(date);
  }

  /// Formats an integer with Polish space thousands separators (e.g. `12 345`).
  static String formatGroupedInt(int number) {
    final sign = number < 0 ? '-' : '';
    final digits = number.abs().toString();
    final buffer = StringBuffer(sign);
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buffer.write(' ');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  /// Formats a decimal with Polish comma separator and space thousands grouping.
  static String formatDecimal(double value, {int decimals = 2}) {
    final absParts = value.abs().toStringAsFixed(decimals).split('.');
    final whole = int.parse(absParts[0]);
    final frac = decimals > 0 && absParts.length > 1 ? absParts[1] : '';
    final isNegativeZero =
        whole == 0 && (frac.isEmpty || frac.runes.every((c) => c == 48));
    final sign = (value < 0 && !isNegativeZero) ? '-' : '';
    return decimals > 0
        ? '$sign${formatGroupedInt(whole)},$frac'
        : '$sign${formatGroupedInt(whole)}';
  }

  static String formatPln(double value) => '${formatDecimal(value)} zł';

  static String formatSignedPln(double value) {
    final prefix = value > 0 ? '+' : '';
    return '$prefix${formatDecimal(value)} zł';
  }

  static String formatSignedPerUnit(double value, String unit) {
    final prefix = value > 0 ? '+' : '';
    return '$prefix${formatDecimal(value)} $unit';
  }

  static String formatSignedPercent(double value) {
    final prefix = value > 0 ? '+' : '';
    return '$prefix${formatDecimal(value, decimals: 1)}%';
  }

  static String formatKg(double kg) {
    if (kg == kg.roundToDouble()) {
      return '${formatGroupedInt(kg.round())} kg';
    }
    return '${formatDecimal(kg, decimals: 1)} kg';
  }

  static String formatQuantity(double value) {
    if (value == value.roundToDouble()) {
      return formatGroupedInt(value.round());
    }
    return formatDecimal(value, decimals: 1);
  }

  static String formatEurPrice(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return '—';
    final normalized = cleaned.replaceAll(',', '.');
    final parsed = double.tryParse(normalized);
    if (parsed == null) return '$cleaned €';
    if (parsed <= 0) return '—';
    return '${formatDecimal(parsed, decimals: 2)} €';
  }

  static String? formatTransportEur(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    final value = parseDecimalInput(cleaned);
    if (value <= 0) return null;
    if (value == value.roundToDouble()) {
      return '${formatGroupedInt(value.round())} €';
    }
    return '${formatDecimal(value, decimals: 2)} €';
  }

  static String formatEurRate(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return '—';
    final parsed = parseDecimalInput(cleaned);
    if (parsed <= 0) return '—';
    final fixed4 = parsed.toStringAsFixed(4);
    var trimmed = fixed4.replaceFirst(_trailingZerosRegex, '');
    if (trimmed.endsWith('.')) {
      trimmed = '${trimmed}00';
    } else if (trimmed.split('.').last.length < 2) {
      trimmed = parsed.toStringAsFixed(2);
    }
    return '${trimmed.replaceAll('.', ',')} zł';
  }

  static String formatPalettes(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return '—';
    final parsed = parseDecimalInput(cleaned);
    if (parsed <= 0) return cleaned;
    if (parsed == parsed.roundToDouble()) {
      return '${parsed.round()} pal.';
    }
    return '${parsed.toStringAsFixed(1).replaceAll('.', ',')} pal.';
  }

  static String formatGoodKg(GoodItem good) {
    var value = parseDecimalInput(good.iloscKg);
    // Fall back to legacy kg-per-package * package count if total kg wasn't saved yet.
    if (value <= 0) {
      final legacyKgPerOp = parseDecimalInput(good.iloscKgWOp);
      final legacyOps = parseDecimalInput(good.iloscOpakowan);
      if (legacyKgPerOp > 0 && legacyOps > 0) {
        value = legacyKgPerOp * legacyOps;
      }
    }
    if (value <= 0) return '—';
    return formatKg(value);
  }

  /// Returns the Polish plural form for [count] (e.g. `1 auto`, `2 auta`, `5 aut`).
  static String pluralizePl(
    int count, {
    required String one,
    required String few,
    required String many,
  }) {
    final absCount = count.abs();
    if (absCount == 1) return one;
    final mod100 = absCount % 100;
    final mod10 = absCount % 10;
    if (mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14)) {
      return few;
    }
    return many;
  }

  /// Strips standard Dart exception class prefixes for clean Polish UI banners.
  static String cleanErrorMessage(Object error) {
    return error
        .toString()
        .replaceFirst('Bad state: ', '')
        .replaceFirst('Invalid argument(s): ', '')
        .replaceFirst('Unsupported operation: ', '')
        .replaceFirst('FormatException: ', '')
        .replaceFirst('Exception: ', '');
  }

  /// Collapses consecutive whitespace characters into single spaces.
  static String collapseWhitespace(String value) =>
      value.trim().replaceAll(_multiWhitespaceRegex, ' ');

  /// Returns true when [truck] has goods, no manual profit override, and at
  /// least one good is missing a saved selling price (`cenaSprzedazy`).
  static bool isTruckUnsettled(Truck truck) {
    if (truck.anulowane || truck.goods.isEmpty) return false;
    if (truck.zyskReczny.trim().isNotEmpty) return false;
    return truck.goods.any((g) => g.cenaSprzedazy.trim().isEmpty);
  }
}

/// Normalizes decimal commas to dots, strips pasted whitespace (e.g. `1 250,50`),
/// and restricts input to a valid numeric pattern.
class NumberInputFormatter extends TextInputFormatter {
  const NumberInputFormatter({
    this.allowDecimal = true,
    this.allowNegative = false,
  });

  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _decimalPattern = RegExp(r'^[0-9]*\.?[0-9]*$');
  static final RegExp _signedDecimalPattern = RegExp(r'^-?[0-9]*\.?[0-9]*$');
  static final RegExp _integerPattern = RegExp(r'^[0-9]*$');
  static final RegExp _signedIntegerPattern = RegExp(r'^-?[0-9]*$');

  final bool allowDecimal;
  final bool allowNegative;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    final normalized =
        raw.replaceAll(',', '.').replaceAll(_whitespaceRegex, '');
    final pattern = allowDecimal
        ? (allowNegative ? _signedDecimalPattern : _decimalPattern)
        : (allowNegative ? _signedIntegerPattern : _integerPattern);
    if (!pattern.hasMatch(normalized)) {
      return oldValue;
    }
    if (normalized == raw) {
      return newValue;
    }

    final base = newValue.selection.baseOffset.clamp(0, raw.length);
    final extent = newValue.selection.extentOffset.clamp(0, raw.length);
    final removedBeforeBase =
        _whitespaceRegex.allMatches(raw.substring(0, base)).fold<int>(
              0,
              (sum, m) => sum + (m.end - m.start),
            );
    final removedBeforeExtent =
        _whitespaceRegex.allMatches(raw.substring(0, extent)).fold<int>(
              0,
              (sum, m) => sum + (m.end - m.start),
            );

    return TextEditingValue(
      text: normalized,
      selection: TextSelection(
        baseOffset: (base - removedBeforeBase).clamp(0, normalized.length),
        extentOffset:
            (extent - removedBeforeExtent).clamp(0, normalized.length),
      ),
    );
  }
}

extension StringCapitalizeExtension on String {
  String capitalizeFirst() {
    final trimmed = trim();
    if (trimmed.isEmpty) return '';
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }
}
