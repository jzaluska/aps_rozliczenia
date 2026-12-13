import '../models/sledzik.dart';
import '../models/truck.dart';
import 'formatters.dart';

/// Pure parsing, registration-plate matching, ETA calculation, and snapshot
/// aggregation helpers for Śledzik.
class SledzikParser {
  const SledzikParser._();

  static final RegExp _multiSpaceRegex = RegExp(r'\s+');
  static final RegExp _lineDashSeparatorRegex =
      RegExp(r'\s+[-–—]\s+|\s*[–—]\s*');
  static final RegExp _plateSplitterRegex = RegExp(r'[/;,\n\r|]+');
  static final RegExp _nonAlnumRegex = RegExp(r'[^A-Z0-9]');
  static final RegExp _hasLetterRegex = RegExp(r'[A-Z]');
  static final RegExp _hasDigitRegex = RegExp(r'[0-9]');

  static const Map<String, String> _charReplacements = {
    '\u00A0': ' ',
    '\u200B': '',
    '\uFEFF': '',
    '\u0307': '', // Combining dot above (e.g. from Turkish İ lowercase)
    'İ': 'i',
    'I': 'i',
    'ı': 'i',
    'Ş': 's',
    'ş': 's',
    'Ğ': 'g',
    'ğ': 'g',
    'Ç': 'c',
    'ç': 'c',
    'Ö': 'o',
    'ö': 'o',
    'Ü': 'u',
    'ü': 'u',
    'Ą': 'a',
    'ą': 'a',
    'Ć': 'c',
    'ć': 'c',
    'Ę': 'e',
    'ę': 'e',
    'Ł': 'l',
    'ł': 'l',
    'Ń': 'n',
    'ń': 'n',
    'Ó': 'o',
    'ó': 'o',
    'Ś': 's',
    'ś': 's',
    'Ź': 'z',
    'ź': 'z',
    'Ż': 'z',
    'ż': 'z',
    'Š': 's',
    'š': 's',
    'Č': 'c',
    'č': 'c',
    'Ž': 'z',
    'ž': 'z',
    'Á': 'a',
    'á': 'a',
    'É': 'e',
    'é': 'e',
    'Í': 'i',
    'í': 'i',
    'Ú': 'u',
    'ú': 'u',
    'Ů': 'u',
    'ů': 'u',
    'Ý': 'y',
    'ý': 'y',
    'Ř': 'r',
    'ř': 'r',
    'Ď': 'd',
    'ď': 'd',
    'Ť': 't',
    'ť': 't',
    'Ň': 'n',
    'ň': 'n',
  };

  /// Normalizes Turkish, Polish, and Slovak/Czech characters + NBSP into
  /// lowercase ASCII for reliable keyword and supplier matching.
  static String normalizeSearchText(String input) {
    if (input.isEmpty) return '';
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      buffer.write(_charReplacements[ch] ?? ch);
    }
    return buffer
        .toString()
        .toLowerCase()
        .replaceAll(_multiSpaceRegex, ' ')
        .trim();
  }

  /// Extracts normalized alphanumeric license plate tokens (e.g. `31FH383`).
  static List<String> extractPlateTokens(String raw) {
    if (raw.trim().isEmpty) return const [];
    final normalizedUpper = normalizeSearchText(raw).toUpperCase();
    final seen = <String>{};
    final result = <String>[];
    for (final segment in normalizedUpper.split(_plateSplitterRegex)) {
      final cleaned = segment.replaceAll(_nonAlnumRegex, '');
      if (cleaned.length < 4) continue;
      if (!_hasLetterRegex.hasMatch(cleaned) ||
          !_hasDigitRegex.hasMatch(cleaned)) {
        continue;
      }
      if (seen.add(cleaned)) {
        result.add(cleaned);
      }
    }
    return result;
  }

  /// Parses truck location lines from a decoded email body.
  static List<SledzikParsedLine> parseEmailBody(String bodyText) {
    if (bodyText.trim().isEmpty) return const [];
    final normalizedBody = bodyText
        .replaceAll('\u00A0', ' ')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');

    final parsed = <SledzikParsedLine>[];
    for (final rawLine in normalizedBody.split('\n')) {
      final line = rawLine.replaceAll(_multiSpaceRegex, ' ').trim();
      if (line.isEmpty) continue;
      if (line.startsWith('>') || line == '--') continue;

      final lower = line.toLowerCase();
      if (lower == 'hi,' ||
          lower == 'hi' ||
          lower == 'hello,' ||
          lower == 'hello' ||
          lower.startsWith('truck location')) {
        continue;
      }

      final segments = line.split(_lineDashSeparatorRegex);
      if (segments.length < 2) continue;

      final plateText = segments[0].trim();
      final plateTokens = extractPlateTokens(plateText);
      if (plateTokens.isEmpty) continue;

      String emailSupplier = '';
      String emailReceiver = '';
      String rawLocation;

      if (segments.length >= 3) {
        final partyRaw = segments[1].trim();
        final slashIdx = partyRaw.indexOf('/');
        if (slashIdx >= 0) {
          emailSupplier = partyRaw.substring(0, slashIdx).trim();
          emailReceiver = partyRaw.substring(slashIdx + 1).trim();
        } else {
          emailSupplier = partyRaw;
        }
        rawLocation = segments.sublist(2).join(' - ').trim();
      } else {
        rawLocation = segments[1].trim();
      }

      rawLocation = rawLocation.replaceFirst(RegExp(r'\.+$'), '').trim();
      if (rawLocation.isEmpty) continue;

      parsed.add(
        SledzikParsedLine(
          rawLine: line,
          plateText: plateText,
          plateTokens: plateTokens,
          emailSupplier: emailSupplier,
          emailReceiver: emailReceiver,
          rawLocation: rawLocation,
        ),
      );
    }
    return parsed;
  }

  /// Matches [rawLocation] against configured [rules] using word boundaries
  /// so short codes like `RO` never match inside `border` or `road`.
  static SledzikLocationRule? matchLocationRule(
    String rawLocation,
    List<SledzikLocationRule> rules,
  ) {
    final normLoc = normalizeSearchText(rawLocation);
    if (normLoc.isEmpty) return null;

    for (final rule in rules) {
      for (final rawKw in rule.keywords) {
        final normKw = normalizeSearchText(rawKw);
        if (normKw.isEmpty) continue;
        final pattern = RegExp(
          '(?<![a-z0-9])${RegExp.escape(normKw)}(?![a-z0-9])',
        );
        if (pattern.hasMatch(normLoc)) {
          return rule;
        }
      }
    }
    return null;
  }

  /// Computes ETA days, target dates, and any applicable supplier offset
  /// (e.g. Akan `-1 dzień` for stages after Turkey Border).
  static ({
    int? etaMinDays,
    int? etaMaxDays,
    DateTime? etaDateFrom,
    DateTime? etaDateTo,
    int supplierOffsetDays,
    String? supplierOffsetLabel,
  }) computeEta({
    required SledzikLocationRule? rule,
    required String supplierText,
    required DateTime reportDate,
    required List<SledzikSupplierOffsetRule> offsetRules,
  }) {
    if (rule == null || rule.minDays == null) {
      return (
        etaMinDays: null,
        etaMaxDays: null,
        etaDateFrom: null,
        etaDateTo: null,
        supplierOffsetDays: 0,
        supplierOffsetLabel: null,
      );
    }

    var minD = rule.minDays!;
    var maxD = rule.maxDays ?? rule.minDays!;
    var appliedOffset = 0;
    String? offsetLabel;

    final normSupplier = normalizeSearchText(supplierText);
    if (normSupplier.isNotEmpty) {
      for (final offsetRule in offsetRules) {
        final normKw = normalizeSearchText(offsetRule.supplierKeyword);
        if (normKw.isEmpty || offsetRule.daysOffset == 0) continue;
        if (!normSupplier.contains(normKw)) continue;
        if (!offsetRule.appliedLocationIds.contains(rule.id)) continue;

        final clampMin = offsetRule.minClampedDays;
        minD = (minD + offsetRule.daysOffset).clamp(clampMin, 99).toInt();
        maxD = (maxD + offsetRule.daysOffset).clamp(minD, 99).toInt();
        appliedOffset = offsetRule.daysOffset;
        final absDays = appliedOffset.abs();
        final unit = AppFormatters.pluralizePl(
          absDays,
          one: 'dzień',
          few: 'dni',
          many: 'dni',
        );
        final sign = appliedOffset > 0 ? '+' : '';
        offsetLabel =
            '${offsetRule.supplierKeyword.trim().capitalizeFirst()} ($sign$appliedOffset $unit)';
        break;
      }
    }

    final baseDay = DateTime(reportDate.year, reportDate.month, reportDate.day);
    return (
      etaMinDays: minD,
      etaMaxDays: maxD,
      etaDateFrom: baseDay.add(Duration(days: minD)),
      etaDateTo: baseDay.add(Duration(days: maxD)),
      supplierOffsetDays: appliedOffset,
      supplierOffsetLabel: offsetLabel,
    );
  }

  /// Finds the best active, non-cancelled, non-arrived truck in [trucks]
  /// matching the registration plate tokens in [line].
  static Truck? matchTruckForLine(
    SledzikParsedLine line,
    List<Truck> trucks,
  ) {
    final lineSet = line.plateTokens.toSet();
    if (lineSet.isEmpty) return null;

    final normEmailSupplier = normalizeSearchText(line.emailSupplier);

    Truck? bestTruck;
    var bestScore = -1;

    for (final truck in trucks) {
      if (truck.anulowane || truck.dojechalo) continue;

      final truckTokens = extractPlateTokens(truck.nrRejAuta);
      if (truckTokens.isEmpty) continue;
      final truckSet = truckTokens.toSet();

      final overlapCount = lineSet.intersection(truckSet).length;
      if (overlapCount == 0) continue;

      final isFullMatch =
          (lineSet.length >= 2 && overlapCount == lineSet.length) ||
              (truckSet.length >= 2 && overlapCount == truckSet.length) ||
              (lineSet.length == 1 &&
                  truckSet.length == 1 &&
                  overlapCount == 1);

      var score = (isFullMatch ? 100 : 0) + overlapCount * 50;

      final normDbSupplier = normalizeSearchText(truck.dostawca);
      if (normEmailSupplier.isNotEmpty && normDbSupplier.isNotEmpty) {
        if (normEmailSupplier == normDbSupplier ||
            normEmailSupplier.contains(normDbSupplier) ||
            normDbSupplier.contains(normEmailSupplier)) {
          score += 20;
        }
      }

      if (bestTruck == null ||
          score > bestScore ||
          (score == bestScore &&
              compareTruckIdsDesc(truck.id, bestTruck.id) < 0)) {
        bestTruck = truck;
        bestScore = score;
      }
    }

    return bestTruck;
  }

  /// Builds a complete [SledzikSnapshot] from fetched emails and cached trucks.
  /// By default all matched active trucks are selected for optional DB sync.
  static SledzikSnapshot buildSnapshot({
    required List<SledzikEmailMessage> emails,
    required List<Truck> trucks,
    required SledzikConfig config,
    required int usedDaysBack,
    DateTime? now,
    DateTime? existingLastDbSyncAt,
  }) {
    final sortedEmails = [...emails]
      ..sort((a, b) => b.sentAt.compareTo(a.sentAt));

    final matchedByKey = <String, SledzikTrackingEntry>{};
    final unmatchedByKey = <String, SledzikTrackingEntry>{};
    final matchedHistory = <String, List<SledzikHistoryEntry>>{};
    final unmatchedHistory = <String, List<SledzikHistoryEntry>>{};

    for (final email in sortedEmails) {
      final lines = parseEmailBody(email.bodyText);
      final reportDay =
          DateTime(email.sentAt.year, email.sentAt.month, email.sentAt.day);

      for (final line in lines) {
        final truck = matchTruckForLine(line, trucks);
        final locRule =
            matchLocationRule(line.rawLocation, config.locationRules);

        final supplierDisplay = truck != null && truck.dostawca.trim().isNotEmpty
            ? truck.dostawca.trim()
            : line.emailSupplier;
        final supplierForOffset = [
          supplierDisplay,
          line.emailSupplier,
        ].where((s) => s.trim().isNotEmpty).join(' ');

        final eta = computeEta(
          rule: locRule,
          supplierText: supplierForOffset,
          reportDate: reportDay,
          offsetRules: config.supplierOffsetRules,
        );

        final goodsLabels = truck == null
            ? const <String>[]
            : truck.goods
                .where((g) => g.towar.trim().isNotEmpty)
                .map((g) {
                  final pal = g.iloscPalet.trim();
                  return pal.isNotEmpty
                      ? '${g.towar.trim()} ($pal pal.)'
                      : g.towar.trim();
                })
                .toList(growable: false);

        final towarySummary = goodsLabels.join(', ');

        if (truck != null) {
          final key = truck.id;
          if (!matchedByKey.containsKey(key)) {
            matchedByKey[key] = SledzikTrackingEntry(
              trackingKey: key,
              truckId: truck.id,
              nrRejAuta: truck.nrRejAuta.trim().isNotEmpty
                  ? truck.nrRejAuta.trim()
                  : line.plateText,
              dostawca: supplierDisplay,
              towarySummary: towarySummary,
              goodsLabels: goodsLabels,
              dataRozladunku: truck.dataRozladunku,
              rawLocation: line.rawLocation,
              matchedRuleId: locRule?.id,
              matchedRuleName: locRule?.name,
              etaMinDays: eta.etaMinDays,
              etaMaxDays: eta.etaMaxDays,
              etaDateFrom: eta.etaDateFrom,
              etaDateTo: eta.etaDateTo,
              isImminent: locRule?.highlightImminent ?? false,
              supplierOffsetDays: eta.supplierOffsetDays,
              supplierOffsetLabel: eta.supplierOffsetLabel,
              reportDate: reportDay,
              emailSentAt: email.sentAt,
              emailSender: email.sender,
              emailSubject: email.subject,
            );
          } else {
            final primary = matchedByKey[key]!;
            final histList =
                matchedHistory.putIfAbsent(key, () => <SledzikHistoryEntry>[]);
            final isDuplicatePrimary =
                _sameCalendarDay(primary.reportDate, reportDay) &&
                    normalizeSearchText(primary.rawLocation) ==
                        normalizeSearchText(line.rawLocation);
            if (!isDuplicatePrimary && histList.length < 5) {
              histList.add(
                SledzikHistoryEntry(
                  reportDate: reportDay,
                  rawLocation: line.rawLocation,
                  matchedRuleName: locRule?.name,
                ),
              );
            }
          }
        } else {
          final sortedTokens = [...line.plateTokens]..sort();
          final key = sortedTokens.join('/');
          if (!unmatchedByKey.containsKey(key)) {
            unmatchedByKey[key] = SledzikTrackingEntry(
              trackingKey: key,
              truckId: null,
              nrRejAuta: line.plateText,
              dostawca: line.emailSupplier,
              towarySummary: '',
              goodsLabels: const [],
              dataRozladunku: null,
              rawLocation: line.rawLocation,
              matchedRuleId: locRule?.id,
              matchedRuleName: locRule?.name,
              etaMinDays: eta.etaMinDays,
              etaMaxDays: eta.etaMaxDays,
              etaDateFrom: eta.etaDateFrom,
              etaDateTo: eta.etaDateTo,
              isImminent: locRule?.highlightImminent ?? false,
              supplierOffsetDays: eta.supplierOffsetDays,
              supplierOffsetLabel: eta.supplierOffsetLabel,
              reportDate: reportDay,
              emailSentAt: email.sentAt,
              emailSender: email.sender,
              emailSubject: email.subject,
            );
          } else {
            final primary = unmatchedByKey[key]!;
            final histList = unmatchedHistory.putIfAbsent(
              key,
              () => <SledzikHistoryEntry>[],
            );
            final isDuplicatePrimary =
                _sameCalendarDay(primary.reportDate, reportDay) &&
                    normalizeSearchText(primary.rawLocation) ==
                        normalizeSearchText(line.rawLocation);
            if (!isDuplicatePrimary && histList.length < 5) {
              histList.add(
                SledzikHistoryEntry(
                  reportDate: reportDay,
                  rawLocation: line.rawLocation,
                  matchedRuleName: locRule?.name,
                ),
              );
            }
          }
        }
      }
    }

    final matchedEntries = [
      for (final entry in matchedByKey.values)
        entry.copyWith(
          previousSightings: matchedHistory[entry.trackingKey] ?? const [],
        ),
    ]..sort((a, b) {
        if (a.isImminent != b.isImminent) return a.isImminent ? -1 : 1;
        final etaA = a.etaMinDays ?? 999;
        final etaB = b.etaMinDays ?? 999;
        final etaCmp = etaA.compareTo(etaB);
        if (etaCmp != 0) return etaCmp;
        return compareTruckIdsDesc(a.truckId ?? '', b.truckId ?? '');
      });

    final unmatchedEntries = [
      for (final entry in unmatchedByKey.values)
        entry.copyWith(
          previousSightings: unmatchedHistory[entry.trackingKey] ?? const [],
        ),
    ]..sort((a, b) {
        if (a.isImminent != b.isImminent) return a.isImminent ? -1 : 1;
        final etaA = a.etaMinDays ?? 999;
        final etaB = b.etaMinDays ?? 999;
        final etaCmp = etaA.compareTo(etaB);
        if (etaCmp != 0) return etaCmp;
        return b.emailSentAt.compareTo(a.emailSentAt);
      });

    final selectedIds = [
      for (final entry in matchedEntries)
        if (entry.truckId != null && entry.effectivePlannedUnloadingDate != null)
          entry.truckId!,
    ];

    return SledzikSnapshot(
      checkedAt: now ?? DateTime.now(),
      lastDbSyncAt: existingLastDbSyncAt,
      scannedEmailCount: sortedEmails.length,
      usedDaysBack: usedDaysBack,
      matchedEntries: matchedEntries,
      unmatchedEntries: unmatchedEntries,
      selectedTruckIds: selectedIds,
    );
  }

  static bool _sameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
