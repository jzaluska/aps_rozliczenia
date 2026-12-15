import '../models/truck.dart';
import 'formatters.dart';

/// Controls which quantity column is multiplied by unit price to compute
/// a row's `Wartość PZ`.
enum PzValueQtyBasis {
  /// Matches the original Excel logic: `Ilość FV < Ilość PZ ? Ilość FV : Ilość PZ`.
  auto,

  /// Always multiplies `Ilość FV * Cena`.
  fv,

  /// Always multiplies `Ilość PZ * Cena`.
  pz,
}

/// A single WZ / invoice sales record fetched read-only from Symfonia for a PZ.
class PzSaleRow {
  const PzSaleRow({
    required this.index,
    required this.wz,
    required this.towar,
    required this.data,
    required this.iloscFv,
    required this.iloscPz,
    required this.cena,
    this.included = true,
    this.editedIloscPz,
    this.editedCena,
    this.qtyBasisOverride,
  });

  final int index;
  final String wz;
  final String towar;
  final String data;
  final double iloscFv;
  final double iloscPz;
  final double cena;

  /// Whether this row participates in the `SUMA` and `ŚREDNIA` calculation.
  final bool included;

  /// Optional user override for `Ilość PZ` when cleaning suspicious rows.
  final double? editedIloscPz;

  /// Optional user override for `Cena` when cleaning suspicious rows.
  final double? editedCena;

  /// Optional override for whether `Wartość PZ` uses FV or PZ quantity.
  final PzValueQtyBasis? qtyBasisOverride;

  double get effectiveIloscPz => editedIloscPz ?? iloscPz;
  double get effectiveCena => editedCena ?? cena;
  PzValueQtyBasis get effectiveBasis => qtyBasisOverride ?? PzValueQtyBasis.auto;

  static const double _eps = 0.0001;

  bool get isFvLessThanPz => iloscFv < effectiveIloscPz - _eps;
  bool get isFvGreaterThanPz => iloscFv > effectiveIloscPz + _eps;

  /// Value of this line matching the original Excel formula:
  /// `Ilość FV < Ilość PZ ? Ilość FV * Cena : Ilość PZ * Cena` (unless overridden).
  double get wartoscPz {
    return switch (effectiveBasis) {
      PzValueQtyBasis.fv => iloscFv * effectiveCena,
      PzValueQtyBasis.pz => effectiveIloscPz * effectiveCena,
      PzValueQtyBasis.auto =>
        isFvLessThanPz ? (iloscFv * effectiveCena) : (effectiveIloscPz * effectiveCena),
    };
  }

  bool get isModified =>
      !included ||
      editedIloscPz != null ||
      editedCena != null ||
      qtyBasisOverride != null;

  PzSaleRow copyWith({
    bool? included,
    double? editedIloscPz,
    bool clearEditedIloscPz = false,
    double? editedCena,
    bool clearEditedCena = false,
    PzValueQtyBasis? qtyBasisOverride,
    bool clearQtyBasisOverride = false,
  }) {
    return PzSaleRow(
      index: index,
      wz: wz,
      towar: towar,
      data: data,
      iloscFv: iloscFv,
      iloscPz: iloscPz,
      cena: cena,
      included: included ?? this.included,
      editedIloscPz:
          clearEditedIloscPz ? null : (editedIloscPz ?? this.editedIloscPz),
      editedCena: clearEditedCena ? null : (editedCena ?? this.editedCena),
      qtyBasisOverride: clearQtyBasisOverride
          ? null
          : (qtyBasisOverride ?? this.qtyBasisOverride),
    );
  }

  PzSaleRow resetEdits() {
    return PzSaleRow(
      index: index,
      wz: wz,
      towar: towar,
      data: data,
      iloscFv: iloscFv,
      iloscPz: iloscPz,
      cena: cena,
    );
  }
}

/// Suspicious-entry highlights and human-readable warnings for a single row.
class PzRowAnalysis {
  const PzRowAnalysis({
    required this.row,
    required this.duplicateWzInAll,
    required this.duplicateWzActive,
    required this.fvLessThanPz,
    required this.fvGreaterThanPz,
    required this.reasons,
  });

  final PzSaleRow row;

  /// True when the row's WZ code occurs more than once in the fetched table.
  final bool duplicateWzInAll;

  /// True when the row is included AND another included row shares its WZ code.
  final bool duplicateWzActive;

  /// Gray highlight on `Ilość PZ` and `Wartość PZ` (matches Excel `grey300`).
  final bool fvLessThanPz;

  /// Gray highlight on `Ilość FV` (matches Excel `grey300`).
  final bool fvGreaterThanPz;

  final List<String> reasons;

  bool get isSuspicious => duplicateWzInAll || fvLessThanPz || fvGreaterThanPz;

  bool get hasActiveWarning =>
      row.included && (duplicateWzActive || fvLessThanPz || fvGreaterThanPz);
}

/// Aggregated settlement metrics matching the RW / SUMA / ŚREDNIA block
/// from the original `aps_pz` spreadsheet, live-computed in memory.
class PzSettlementSummary {
  const PzSettlementSummary({
    required this.pz,
    required this.towar,
    required this.totalPzFromDb,
    required this.rows,
    required this.sumActiveIloscPz,
    required this.autoRw,
    required this.effectiveRw,
    required this.isRwOverridden,
    required this.sumQuantity,
    required this.sumValue,
    required this.averagePrice,
    required this.averageSoldOnlyPrice,
    required this.includedCount,
    required this.excludedCount,
    required this.modifiedCount,
    required this.suspiciousCount,
    required this.activeDuplicateWzCount,
    required this.activeMismatchCount,
  });

  final String pz;
  final String towar;
  final double totalPzFromDb;
  final List<PzRowAnalysis> rows;
  final double sumActiveIloscPz;
  final double autoRw;
  final double effectiveRw;
  final bool isRwOverridden;
  final double sumQuantity;
  final double sumValue;
  final double? averagePrice;
  final double? averageSoldOnlyPrice;
  final int includedCount;
  final int excludedCount;
  final int modifiedCount;
  final int suspiciousCount;
  final int activeDuplicateWzCount;
  final int activeMismatchCount;

  bool get hasAnyEdits => modifiedCount > 0 || isRwOverridden;
}

/// Evaluates suspicious rows, RW delta, totals, and weighted average selling price.
PzSettlementSummary calculatePzSettlement({
  required String pz,
  required String towar,
  required double totalPzFromDb,
  required List<PzSaleRow> rows,
  double? manualRwOverride,
}) {
  final allWzCounts = <String, int>{};
  final activeWzCounts = <String, int>{};

  for (final row in rows) {
    final key = row.wz.trim().toLowerCase();
    if (key.isEmpty) continue;
    allWzCounts[key] = (allWzCounts[key] ?? 0) + 1;
    if (row.included) {
      activeWzCounts[key] = (activeWzCounts[key] ?? 0) + 1;
    }
  }

  final analyzed = <PzRowAnalysis>[];
  var sumActiveIloscPz = 0.0;
  var sumValue = 0.0;
  var includedCount = 0;
  var excludedCount = 0;
  var modifiedCount = 0;
  var suspiciousCount = 0;
  var activeDuplicateWzCount = 0;
  var activeMismatchCount = 0;

  for (final row in rows) {
    final wzKey = row.wz.trim().toLowerCase();
    final duplicateAll = wzKey.isNotEmpty && (allWzCounts[wzKey] ?? 0) > 1;
    final duplicateActive =
        row.included && wzKey.isNotEmpty && (activeWzCounts[wzKey] ?? 0) > 1;
    final fvLess = row.isFvLessThanPz;
    final fvGreater = row.isFvGreaterThanPz;

    final reasons = <String>[];
    if (duplicateActive) {
      reasons.add('Zdublowany numer WZ — sprawdź czy wiersz nie powtarza sprzedaży');
    } else if (duplicateAll && !row.included) {
      reasons.add('Zdublowany numer WZ (wykluczony z wyliczenia)');
    } else if (duplicateAll) {
      reasons.add('Zdublowany numer WZ (pozostałe duplikaty zostały wykluczone)');
    }
    if (fvLess) {
      reasons.add(
        'Ilość FV jest mniejsza niż Ilość PZ — wartość policzono z Ilości FV',
      );
    } else if (fvGreater) {
      reasons.add(
        'Ilość FV jest większa niż Ilość PZ — wartość policzono z Ilości PZ',
      );
    }

    final item = PzRowAnalysis(
      row: row,
      duplicateWzInAll: duplicateAll,
      duplicateWzActive: duplicateActive,
      fvLessThanPz: fvLess,
      fvGreaterThanPz: fvGreater,
      reasons: reasons,
    );
    analyzed.add(item);

    if (row.included) {
      includedCount++;
      sumActiveIloscPz += row.effectiveIloscPz;
      sumValue += row.wartoscPz;
      if (duplicateActive) activeDuplicateWzCount++;
      if (fvLess || fvGreater) activeMismatchCount++;
    } else {
      excludedCount++;
    }
    if (row.isModified) modifiedCount++;
    if (item.isSuspicious) suspiciousCount++;
  }

  final autoRw = totalPzFromDb - sumActiveIloscPz;
  final effectiveRw = manualRwOverride ?? autoRw;
  final sumQuantity = sumActiveIloscPz + effectiveRw;
  final averagePrice = sumQuantity > 0.0001 ? (sumValue / sumQuantity) : null;
  final averageSoldOnly =
      sumActiveIloscPz > 0.0001 ? (sumValue / sumActiveIloscPz) : null;

  return PzSettlementSummary(
    pz: pz,
    towar: towar,
    totalPzFromDb: totalPzFromDb,
    rows: analyzed,
    sumActiveIloscPz: sumActiveIloscPz,
    autoRw: autoRw,
    effectiveRw: effectiveRw,
    isRwOverridden: manualRwOverride != null,
    sumQuantity: sumQuantity,
    sumValue: sumValue,
    averagePrice: averagePrice,
    averageSoldOnlyPrice: averageSoldOnly,
    includedCount: includedCount,
    excludedCount: excludedCount,
    modifiedCount: modifiedCount,
    suspiciousCount: suspiciousCount,
    activeDuplicateWzCount: activeDuplicateWzCount,
    activeMismatchCount: activeMismatchCount,
  );
}

/// Safely parses numeric values returned as strings or numbers by ODBC.
double parsePzNumber(dynamic value) {
  if (value == null) return 0.0;
  if (value is num) return value.toDouble();
  final cleaned = value.toString().trim().replaceAll(' ', '').replaceAll(',', '.');
  return double.tryParse(cleaned) ?? 0.0;
}

/// Formats numeric quantities cleanly with Polish thousands spacing and
/// without unnecessary trailing zeros.
String formatPzQuantity(double value) {
  final rounded = (value * 100).round() / 100;
  if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
    return AppFormatters.formatGroupedInt(rounded.round());
  }
  return AppFormatters.formatDecimal(rounded, decimals: 2);
}

/// Formats a decimal string without fractional digits when it represents a whole
/// number (e.g. `12500.00` -> `12500`), keeping minimal Polish decimals when non-zero
/// (e.g. `12500.50` -> `12500,5`, `12500.25` -> `12500,25`).
String formatCompactDecimalText(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final parsed = double.tryParse(
    trimmed.replaceAll(' ', '').replaceAll(',', '.'),
  );
  if (parsed == null) return trimmed;
  final rounded = (parsed * 100).round() / 100;
  if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
    return rounded.round().toString();
  }
  final fixed = rounded.toStringAsFixed(2);
  final clean =
      fixed.endsWith('0') ? fixed.substring(0, fixed.length - 1) : fixed;
  return clean.replaceAll('.', ',');
}

/// Floors [value] down to 2 decimal places (grosze), with a tiny epsilon so
/// exact IEEE-754 decimals like `12.00` or `50.38` never drop a grosz.
double floorPzPriceTo2Decimals(double value) {
  if (!value.isFinite) return 0.0;
  return ((value * 100.0) + 1e-9).floorToDouble() / 100.0;
}

/// Formats PLN prices/amounts using Polish comma decimal notation and space
/// thousands separators.
String formatPzPln(double value) {
  return AppFormatters.formatDecimal(value, decimals: 2);
}

/// Extracts the integer sequence number before the first `/` of a PZ code
/// (e.g. `292/12/26/PZ` -> `292`).
int? parsePzLeadingNumber(String pzCode) {
  final trimmed = pzCode.trim();
  final slashIdx = trimmed.indexOf('/');
  if (slashIdx <= 0) return null;
  return int.tryParse(trimmed.substring(0, slashIdx).trim());
}

/// Extracts the trailing suffix starting from the 2nd `/`
/// (e.g. `292/12/26/PZ` -> `/26/PZ`) to distinguish same-number PZs across years.
String? parsePzYearSuffix(String pzCode) {
  final trimmed = pzCode.trim();
  final firstSlash = trimmed.indexOf('/');
  if (firstSlash < 0) return null;
  final secondSlash = trimmed.indexOf('/', firstSlash + 1);
  if (secondSlash < 0) return null;
  return trimmed.substring(secondSlash).toLowerCase();
}

/// Steps the numeric prefix before the first `/` of [currentPz] by [delta] (`+1` / `-1`).
///
/// Prefers matching an existing code in [knownCodes] (matching the same year suffix
/// first) so month boundaries like `291/12/26/PZ` -> `290/11/26/PZ` resolve accurately.
/// Falls back to replacing the prefix before the first `/` while preserving any zero-padding.
String? stepPzCode(
  String currentPz,
  int delta, {
  Iterable<String> knownCodes = const [],
}) {
  final trimmed = currentPz.trim();
  if (trimmed.isEmpty) {
    return knownCodes.isNotEmpty ? knownCodes.first : null;
  }

  final slashIdx = trimmed.indexOf('/');
  if (slashIdx <= 0) return null;

  final prefixRaw = trimmed.substring(0, slashIdx).trim();
  final currentNum = int.tryParse(prefixRaw);
  if (currentNum == null) return null;

  final targetNum = currentNum + delta;
  if (targetNum < 1) return null;

  final currentYearSuffix = parsePzYearSuffix(trimmed);

  String? fallbackMatch;
  for (final candidate in knownCodes) {
    if (parsePzLeadingNumber(candidate) != targetNum) continue;
    if (currentYearSuffix != null &&
        parsePzYearSuffix(candidate) == currentYearSuffix) {
      return candidate;
    }
    fallbackMatch ??= candidate;
  }
  if (fallbackMatch != null) return fallbackMatch;

  final rest = trimmed.substring(slashIdx);
  final formattedPrefix = prefixRaw.length > 1 && prefixRaw.startsWith('0')
      ? targetNum.toString().padLeft(prefixRaw.length, '0')
      : targetNum.toString();
  return '$formattedPrefix$rest';
}

/// Maximum number of PZ documents that can be combined into a single settlement.
const int maxCombinedPzCount = 10;

final RegExp _storedPzSeparatorRegex = RegExp(r'[,;+]');
final RegExp _pzBaseCodeRegex = RegExp(r'(?:^|[^A-Z0-9])([A-Z]+-\d+)');
final RegExp _pzWhitespaceRegex = RegExp(r'\s+');

/// Splits a stored `trucks.nr_pz` string (single or comma/semicolon/plus-separated)
/// into unique, trimmed PZ codes preserving original order.
List<String> parseStoredPzCodes(String raw) {
  if (raw.trim().isEmpty) return const [];
  final seen = <String>{};
  final result = <String>[];
  for (final part in raw.split(_storedPzSeparatorRegex)) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final key = trimmed.toLowerCase();
    if (seen.add(key)) {
      result.add(trimmed);
    }
  }
  return result;
}

/// Normalizes and formats one or more PZ codes into a canonical comma-separated
/// string for display and persistence in `trucks.nr_pz`.
String formatCombinedPzCodes(Iterable<String> codes) {
  final seen = <String>{};
  final unique = <String>[];
  for (final raw in codes) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed.toLowerCase())) {
      unique.add(trimmed);
    }
  }
  return unique.join(', ');
}

/// Returns true when [truck.nrPz] contains the exact same set of PZ codes as [activePzCodes].
bool truckMatchesExactPzSet(Truck truck, Iterable<String> activePzCodes) {
  final targetSet = activePzCodes
      .map((c) => c.trim().toLowerCase())
      .where((c) => c.isNotEmpty)
      .toSet();
  if (targetSet.isEmpty) return false;
  final storedSet =
      parseStoredPzCodes(truck.nrPz).map((c) => c.toLowerCase()).toSet();
  return storedSet.length == targetSet.length &&
      storedSet.containsAll(targetSet);
}

/// Returns true when [truck.nrPz] shares at least one PZ code with [activePzCodes].
bool truckMatchesAnyPz(Truck truck, Iterable<String> activePzCodes) {
  final targetSet = activePzCodes
      .map((c) => c.trim().toLowerCase())
      .where((c) => c.isNotEmpty)
      .toSet();
  if (targetSet.isEmpty) return false;
  final stored = parseStoredPzCodes(truck.nrPz);
  return stored.any((c) => targetSet.contains(c.toLowerCase()));
}

/// Best-effort pre-selection of a [Truck] based on a Symfonia PZ description
/// (`HM.MG.opis`, e.g. `A-23 1 CZ.`, `A-15`, `A-28A`).
///
/// Uses alphanumeric token boundaries so `A-2` never falsely matches `A-23`,
/// prefers the longest matching truck ID, and falls back to extracting a base
/// `<LETTERS>-<DIGITS>` prefix (e.g. `A-28` from `A-28A`) when needed.
int? suggestTruckIndexForPzOpis(List<Truck> trucks, String pzOpis) {
  final normOpis = pzOpis.trim().toUpperCase();
  if (normOpis.isEmpty || trucks.isEmpty) return null;

  int? bestIndex;
  var bestLength = -1;

  for (var i = 0; i < trucks.length; i++) {
    final idNorm = trucks[i].id.trim().toUpperCase();
    if (idNorm.isEmpty) continue;

    if (normOpis == idNorm) {
      return i;
    }

    final pattern = RegExp(
      '(^|[^A-Z0-9])${RegExp.escape(idNorm)}(\$|[^A-Z0-9])',
    );
    if (pattern.hasMatch(normOpis) && idNorm.length > bestLength) {
      bestLength = idNorm.length;
      bestIndex = i;
    }
  }

  if (bestIndex != null) return bestIndex;

  // Fallback: extract base code like `A-28` from `A-28A` when DB stores `A-28`.
  final baseMatch = _pzBaseCodeRegex.firstMatch(normOpis);
  if (baseMatch != null) {
    final baseCode = baseMatch.group(1)!;
    for (var i = 0; i < trucks.length; i++) {
      if (trucks[i].id.trim().toUpperCase() == baseCode) {
        return i;
      }
    }
  }

  return null;
}

/// Best-effort pre-selection of a single [Truck] across one or more PZ descriptions
/// (e.g. `['A-21A', 'A-21B']` -> truck `A-21`). Prefers the truck matched most
/// frequently across the combined PZs, breaking ties by earliest occurrence.
int? suggestTruckIndexForPzDescriptions(
  List<Truck> trucks,
  Iterable<String> descriptions,
) {
  if (trucks.isEmpty) return null;
  final votes = <int, int>{};
  final firstOrder = <int>[];
  for (final opis in descriptions) {
    if (opis.trim().isEmpty) continue;
    final idx = suggestTruckIndexForPzOpis(trucks, opis);
    if (idx == null) continue;
    if (!votes.containsKey(idx)) {
      firstOrder.add(idx);
    }
    votes[idx] = (votes[idx] ?? 0) + 1;
  }
  if (firstOrder.isEmpty) return null;

  var bestIdx = firstOrder.first;
  var bestVotes = votes[bestIdx]!;
  for (final idx in firstOrder.skip(1)) {
    final count = votes[idx]!;
    if (count > bestVotes) {
      bestVotes = count;
      bestIdx = idx;
    }
  }
  return bestIdx;
}

/// Best-effort pre-selection of a truck's [GoodItem] matching a Symfonia product name.
/// Returns `null` when the truck has no goods or multiple ambiguous goods.
int? suggestGoodIndexForSymfoniaProduct(Truck truck, String symfoniaProduct) {
  if (truck.goods.isEmpty) return null;
  if (truck.goods.length == 1) return 0;

  final target = _normalizeMatchText(symfoniaProduct);
  if (target.isEmpty) return null;

  // 1. Exact normalized match.
  for (var i = 0; i < truck.goods.length; i++) {
    if (_normalizeMatchText(truck.goods[i].towar) == target) {
      return i;
    }
  }

  // 2. Substring match (either direction, e.g. "Pomidor" vs "Pomidor malinowy 6kg").
  final targetTokens = target.split(' ').where((t) => t.length >= 3).toSet();
  int? bestIndex;
  var bestScore = 0;

  for (var i = 0; i < truck.goods.length; i++) {
    final candidate = _normalizeMatchText(truck.goods[i].towar);
    if (candidate.isEmpty) continue;

    var score = 0;
    if (target.contains(candidate) || candidate.contains(target)) {
      score += 100;
    }
    final candTokens = candidate.split(' ').where((t) => t.length >= 3).toSet();
    for (final token in candTokens) {
      if (targetTokens.any((t) => t.startsWith(token) || token.startsWith(t))) {
        score += 20;
      }
    }

    if (score > bestScore) {
      bestScore = score;
      bestIndex = i;
    }
  }

  return bestScore > 0 ? bestIndex : null;
}

String _normalizeMatchText(String input) {
  const map = {
    'ą': 'a',
    'ć': 'c',
    'ę': 'e',
    'ł': 'l',
    'ń': 'n',
    'ó': 'o',
    'ś': 's',
    'ź': 'z',
    'ż': 'z',
  };
  final lower = input.trim().toLowerCase();
  final buffer = StringBuffer();
  for (var i = 0; i < lower.length; i++) {
    final ch = lower[i];
    final mapped = map[ch] ?? ch;
    final code = mapped.codeUnitAt(0);
    final isAlphaNum =
        (code >= 97 && code <= 122) || (code >= 48 && code <= 57);
    buffer.write(isAlphaNum ? mapped : ' ');
  }
  return buffer.toString().replaceAll(_pzWhitespaceRegex, ' ').trim();
}
