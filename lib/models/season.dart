/// Helpers for agricultural/import settlement seasons.
///
/// Every season runs from **1 September** (`01.09.YYYY`) through
/// **31 August** (`31.08.(YYYY+1)`), identified as `'YYYY-(YYYY+1)'`,
/// e.g. `'2026-2027'`.
class SeasonHelper {
  const SeasonHelper._();

  static const String defaultSeason = '2026-2027';
  static const int minStartYear = 2000;
  static const int maxStartYear = 2100;

  static final RegExp _seasonRegex = RegExp(r'^(\d{4})-(\d{4})$');

  /// Parses the starting year of a `'YYYY-YYYY'` season ID (e.g. `2026` for
  /// `'2026-2027'`), returning `null` if malformed or out of range.
  static int? parseStartYear(String raw) {
    final trimmed = raw.trim();
    final match = _seasonRegex.firstMatch(trimmed);
    if (match == null) return null;
    final startYear = int.tryParse(match.group(1)!);
    final endYear = int.tryParse(match.group(2)!);
    if (startYear == null || endYear == null) return null;
    if (endYear != startYear + 1) return null;
    if (startYear < minStartYear || startYear > maxStartYear) return null;
    return startYear;
  }

  /// Returns `true` when [raw] is a valid consecutive-year season identifier.
  static bool isValidSeasonId(String raw) => parseStartYear(raw) != null;

  /// Formats a canonical `'YYYY-(YYYY+1)'` season identifier.
  static String formatSeason(int startYear) => '$startYear-${startYear + 1}';

  /// Normalizes [raw] or falls back to [defaultSeason] if invalid.
  static String normalizeOrDefault(String? raw) {
    if (raw == null) return defaultSeason;
    final startYear = parseStartYear(raw);
    if (startYear == null) return defaultSeason;
    return formatSeason(startYear);
  }

  /// Resolves the season ID containing [date] (starting in September).
  static String seasonForDate(DateTime date) {
    final startYear = date.month >= 9 ? date.year : date.year - 1;
    return formatSeason(startYear);
  }

  /// Returns the immediately preceding season (e.g. `'2025-2026'` for `'2026-2027'`).
  static String previousSeason(String season) {
    final startYear =
        parseStartYear(season) ?? parseStartYear(defaultSeason)!;
    return formatSeason((startYear - 1).clamp(minStartYear, maxStartYear));
  }

  /// Returns the immediately following season (e.g. `'2027-2028'` for `'2026-2027'`).
  static String nextSeason(String season) {
    final startYear =
        parseStartYear(season) ?? parseStartYear(defaultSeason)!;
    return formatSeason((startYear + 1).clamp(minStartYear, maxStartYear));
  }

  /// Inclusive calendar range `[01.09.startYear 00:00:00 .. 31.08.(startYear+1) 23:59:59]`.
  static ({DateTime start, DateTime end}) dateRangeForSeason(String season) {
    final startYear =
        parseStartYear(season) ?? parseStartYear(defaultSeason)!;
    return (
      start: DateTime(startYear, 9, 1),
      end: DateTime(startYear + 1, 8, 31, 23, 59, 59),
    );
  }

  /// Returns `true` when [date] falls within [season]'s `01.09 – 31.08` span.
  static bool isDateInSeason(DateTime date, String season) {
    final range = dateRangeForSeason(season);
    return !date.isBefore(range.start) && !date.isAfter(range.end);
  }

  /// Deduplicates valid season IDs and orders them newest-first.
  /// Always falls back to `[defaultSeason]` if no valid seasons remain.
  static List<String> sortSeasonsDesc(Iterable<String> seasons) {
    final byStartYear = <int, String>{};
    for (final raw in seasons) {
      final year = parseStartYear(raw);
      if (year != null) {
        byStartYear[year] = formatSeason(year);
      }
    }
    if (byStartYear.isEmpty) {
      return const [defaultSeason];
    }
    final years = byStartYear.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final year in years) byStartYear[year]!];
  }

  /// A season is archived (completed) iff a strictly newer season exists in
  /// [availableSeasons].
  static bool isSeasonArchived(
    String selectedSeason,
    Iterable<String> availableSeasons,
  ) {
    final selectedYear = parseStartYear(selectedSeason);
    if (selectedYear == null) return false;
    for (final raw in availableSeasons) {
      final candidateYear = parseStartYear(raw);
      if (candidateYear != null && candidateYear > selectedYear) {
        return true;
      }
    }
    return false;
  }
}
