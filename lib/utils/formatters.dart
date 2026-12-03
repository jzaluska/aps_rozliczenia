import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Shared date and numeric formatting helpers used across tables and dialogs.
class AppFormatters {
  static final DateFormat displayDate = DateFormat('dd-MM-yyyy');
  static final DateFormat sqlDate = DateFormat('yyyy-MM-dd');

  static const Set<String> dateColumns = {'data_zaladunku', 'data_rozladunku'};
  static const Set<String> boolColumns = {'dok', 'sad', 'zc_299_291', 'czy_kg', 'czy_wnt'};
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

  /// Formats ISO/DateTime values for display (`dd-MM-yyyy`) only on known date columns
  /// so numeric strings like invoice numbers aren't accidentally parsed as dates.
  static String formatCellValue(String columnName, String rawValue) {
    if (rawValue.isEmpty) return '';
    if (dateColumns.contains(columnName)) {
      final parsed = DateTime.tryParse(rawValue);
      if (parsed != null) return displayDate.format(parsed);
    }
    return rawValue;
  }

  static String formatDate(DateTime? date, {String fallback = 'Wybierz datę'}) {
    if (date == null) return fallback;
    return displayDate.format(date.toLocal());
  }

  static String? toSqlDate(DateTime? date) {
    if (date == null) return null;
    return sqlDate.format(date);
  }
}

/// Normalizes decimal commas to dots and restricts input to a single decimal point.
class NumberInputFormatter extends TextInputFormatter {
  const NumberInputFormatter({this.allowDecimal = true});

  final bool allowDecimal;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final normalized = newValue.text.replaceAll(',', '.');
    final pattern = allowDecimal ? RegExp(r'^[0-9]*\.?[0-9]*$') : RegExp(r'^[0-9]*$');
    if (pattern.hasMatch(normalized)) {
      return newValue.copyWith(text: normalized);
    }
    return oldValue;
  }
}

extension StringCapitalizeExtension on String {
  String capitalizeFirst() {
    if (isEmpty) return this;
    return '${this[0].toUpperCase()}${substring(1)}';
  }
}
