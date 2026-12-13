import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../utils/formatters.dart';

/// Returns true when [date] falls on the same local calendar day as [reference].
bool isSameCalendarDay(DateTime? date, DateTime reference) {
  if (date == null) return false;
  final local = date.toLocal();
  return local.year == reference.year &&
      local.month == reference.month &&
      local.day == reference.day;
}

/// Returns true when [date] falls strictly after the local calendar day of [reference].
bool isFutureCalendarDay(DateTime? date, DateTime reference) {
  if (date == null) return false;
  final local = date.toLocal();
  final refDay = DateTime(reference.year, reference.month, reference.day);
  final dateDay = DateTime(local.year, local.month, local.day);
  return dateDay.isAfter(refDay);
}

/// Returns true when a non-cancelled truck has an unloading date on [reference].
bool isTruckFromToday(Truck truck, {DateTime? now}) {
  if (truck.anulowane) return false;
  final today = (now ?? DateTime.now()).toLocal();
  return isSameCalendarDay(truck.dataRozladunku, today);
}

/// Returns true when a non-cancelled truck is still en route for price-board display:
/// either its unloading date is still in the future (even if dok, SAD, ZC, and
/// arrival are already completed) or its customs/arrival completion is still pending.
bool isTruckInTransitForPrices(Truck truck, {DateTime? now}) {
  if (truck.anulowane) return false;
  final today = (now ?? DateTime.now()).toLocal();
  return isFutureCalendarDay(truck.dataRozladunku, today) || truck.isInTransit;
}

/// Returns true for non-cancelled trucks that are currently in transit (future unloading date
/// or pending customs clearance) or unloading today.
bool isTruckActiveOrToday(Truck truck, {DateTime? now}) {
  if (truck.anulowane) return false;
  return isTruckInTransitForPrices(truck, now: now) ||
      isTruckFromToday(truck, now: now);
}

/// Unified unloading date + Polish weekday strip using harmonized shades of the
/// same color family so both pieces visually belong together.
class UnloadingScheduleBanner extends StatelessWidget {
  const UnloadingScheduleBanner({
    super.key,
    required this.date,
    required this.isToday,
    required this.expanded,
    this.onDarkHeaderColor,
  });

  final DateTime date;
  final bool isToday;
  final bool expanded;
  final Color? onDarkHeaderColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onDark = onDarkHeaderColor != null;

    final Color outerBg;
    final Color outerBorder;
    final Color weekdayBg;
    final Color fg;

    if (onDark) {
      fg = onDarkHeaderColor!;
      outerBg = fg.withValues(alpha: 0.13);
      outerBorder = fg.withValues(alpha: isToday ? 0.34 : 0.22);
      weekdayBg = fg.withValues(alpha: isToday ? 0.26 : 0.18);
    } else {
      fg = scheme.onPrimaryContainer;
      outerBg = scheme.surface.withValues(alpha: isToday ? 0.82 : 0.65);
      outerBorder = scheme.primary.withValues(alpha: isToday ? 0.36 : 0.18);
      weekdayBg = scheme.primaryContainer.withValues(alpha: isToday ? 1.0 : 0.8);
    }

    final dateText = AppFormatters.formatDotDate(date);
    final fontSize = expanded ? 16.0 : 13.5;

    final datePart = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.event_outlined,
          size: expanded ? 18 : 15,
          color: fg.withValues(alpha: 0.85),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Rozł. ',
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w500,
                    color: fg.withValues(alpha: 0.78),
                  ),
                ),
                TextSpan(
                  text: dateText,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    final weekdayTag = Container(
      padding: expanded
          ? const EdgeInsets.symmetric(horizontal: 11, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: weekdayBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _polishWeekday(date),
        style: TextStyle(
          fontSize: expanded ? 15 : 13,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );

    return Container(
      padding: expanded
          ? const EdgeInsets.fromLTRB(12, 7, 7, 7)
          : const EdgeInsets.fromLTRB(11, 5, 5, 5),
      decoration: BoxDecoration(
        color: outerBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: outerBorder),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment:
            expanded ? MainAxisAlignment.spaceBetween : MainAxisAlignment.start,
        children: [
          if (expanded) Expanded(child: datePart) else Flexible(child: datePart),
          SizedBox(width: expanded ? 12 : 8),
          weekdayTag,
        ],
      ),
    );
  }
}

String _polishWeekday(DateTime date) {
  return switch (date.toLocal().weekday) {
    DateTime.monday => 'Poniedziałek',
    DateTime.tuesday => 'Wtorek',
    DateTime.wednesday => 'Środa',
    DateTime.thursday => 'Czwartek',
    DateTime.friday => 'Piątek',
    DateTime.saturday => 'Sobota',
    DateTime.sunday => 'Niedziela',
    _ => '',
  };
}
