import 'package:material_ui/material_ui.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';

import '../dialogs/show_truck.dart';
import '../models/season.dart';
import '../models/truck.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import 'expressive.dart';
import 'produce_icon.dart';

/// DataSource adapter bridging [Truck] shipments into Syncfusion's [SfCalendar].
class _TruckCalendarDataSource extends CalendarDataSource {
  _TruckCalendarDataSource(List<CarCalendarEvent> source) {
    appointments = source;
  }

  @override
  DateTime getStartTime(int index) =>
      (appointments![index] as CarCalendarEvent).unloadingDate;

  @override
  DateTime getEndTime(int index) =>
      (appointments![index] as CarCalendarEvent).unloadingDate;

  @override
  String getSubject(int index) =>
      (appointments![index] as CarCalendarEvent).truckId;

  @override
  bool isAllDay(int index) => true;
}

class CarCalendarEvent {
  const CarCalendarEvent({
    required this.truckId,
    required this.nrRejAuta,
    required this.producer,
    required this.unloadingDate,
    required this.goods,
    required this.goodsItems,
    required this.status,
    this.isArrivedAwaitingAgencyDocs = false,
    required this.produceSummary,
    required this.compactLabel,
    required this.tooltipMessage,
  });

  final String truckId;
  final String nrRejAuta;
  final String producer;
  final DateTime unloadingDate;
  final String goods;
  final List<GoodItem> goodsItems;
  final TruckStatus status;
  final bool isArrivedAwaitingAgencyDocs;
  final TruckProduceSummary produceSummary;
  final String compactLabel;
  final String tooltipMessage;
}

/// Interactive month calendar showing truck unloading dates color-coded by status.
class CalendarWidget extends StatefulWidget {
  const CalendarWidget({
    super.key,
    required this.appointmentDisplayCount,
    this.settingsController,
  });

  final int appointmentDisplayCount;
  final AppSettingsController? settingsController;

  @override
  State<CalendarWidget> createState() => _CalendarWidgetState();
}

class _CalendarWidgetState extends State<CalendarWidget> {
  static const List<String> _polishMonths = [
    'Styczeń',
    'Luty',
    'Marzec',
    'Kwiecień',
    'Maj',
    'Czerwiec',
    'Lipiec',
    'Sierpień',
    'Wrzesień',
    'Październik',
    'Listopad',
    'Grudzień',
  ];

  final CalendarController _calendarController = CalendarController();
  List<Truck>? _cachedTrucks;
  _TruckCalendarDataSource? _cachedDataSource;
  Map<int, List<CarCalendarEvent>> _eventsByDayKey = const {};
  DateTime _displayedMonth = DateTime.now();
  String? _lastSyncedSeason;
  bool _pendingSeasonJump = false;

  static int _dayKey(DateTime date) =>
      date.year * 10000 + date.month * 100 + date.day;

  AppSettingsController get _settings =>
      widget.settingsController ?? AppSettingsController.instance;

  @override
  void initState() {
    super.initState();
    _lastSyncedSeason = _settings.activeSeason;
    final initialTarget = _resolveMonthForSeason(
      _settings.activeSeason,
      TruckRepository.instance.trucks,
    );
    _displayedMonth = initialTarget;
    _calendarController.displayDate = _displayedMonth;
    _settings.addListener(_onSeasonSettingsChanged);
    TruckRepository.instance.loadTrucks();
  }

  @override
  void dispose() {
    _settings.removeListener(_onSeasonSettingsChanged);
    _calendarController.dispose();
    super.dispose();
  }

  void _onSeasonSettingsChanged() {
    if (!mounted) return;
    final nextSeason = _settings.activeSeason;
    if (nextSeason != _lastSyncedSeason) {
      _lastSyncedSeason = nextSeason;
      _pendingSeasonJump = true;
      _syncMonthToSeason(nextSeason, TruckRepository.instance.trucks);
    }
  }

  DateTime _resolveMonthForSeason(String season, List<Truck> trucks) {
    final now = DateTime.now();
    if (SeasonHelper.isDateInSeason(now, season)) {
      return DateTime(now.year, now.month, 1);
    }
    DateTime? latestUnloading;
    for (final t in trucks) {
      final unloading = t.dataRozladunku;
      if (unloading == null) continue;
      if (!SeasonHelper.isDateInSeason(unloading, season)) continue;
      if (latestUnloading == null || unloading.isAfter(latestUnloading)) {
        latestUnloading = unloading;
      }
    }
    if (latestUnloading != null) {
      return DateTime(latestUnloading.year, latestUnloading.month, 1);
    }
    final startYear =
        SeasonHelper.parseStartYear(season) ?? SeasonHelper.parseStartYear(SeasonHelper.defaultSeason)!;
    return DateTime(startYear, 9, 1);
  }

  void _syncMonthToSeason(String season, List<Truck> trucks) {
    final target = _resolveMonthForSeason(season, trucks);
    if (_displayedMonth.year == target.year &&
        _displayedMonth.month == target.month) {
      if (trucks.isNotEmpty) _pendingSeasonJump = false;
      return;
    }
    setState(() => _displayedMonth = target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _calendarController.displayDate = target;
      }
    });
    if (trucks.isNotEmpty) {
      _pendingSeasonJump = false;
    }
  }

  Future<void> _openMonthYearPicker() async {
    final picked = await showAppDialog<DateTime>(
      context: context,
      builder: (_) => _MonthYearPickerDialog(
        initialMonth: _displayedMonth,
        monthNames: _polishMonths,
      ),
    );
    if (picked == null || !mounted) return;
    _calendarController.displayDate = picked;
    setState(() => _displayedMonth = picked);
  }

  _TruckCalendarDataSource _dataSourceFor(List<Truck> trucks) {
    if (_cachedDataSource != null && identical(_cachedTrucks, trucks)) {
      return _cachedDataSource!;
    }

    final events = <CarCalendarEvent>[];
    final byDay = <int, List<CarCalendarEvent>>{};
    for (final t in trucks) {
      final unloadingDate = t.dataRozladunku;
      if (unloadingDate == null) continue;

      final nrRej = t.nrRejAuta.trim();
      final goodsSummary = t.goodsSummary;
      final status = t.status;
      final produceSummary = TruckProduceSummary.fromGoods(t.goods);

      final compactLabel = [
        t.id,
        if (t.dostawca.isNotEmpty) t.dostawca,
        if (produceSummary.unknownNames.isNotEmpty)
          produceSummary.unknownNames.join(', '),
      ].join(' • ');

      final tooltipText = [
        t.id,
        if (nrRej.isNotEmpty) nrRej,
        if (t.dostawca.isNotEmpty) t.dostawca,
        if (goodsSummary.isNotEmpty) goodsSummary,
      ].join(' • ');

      final event = CarCalendarEvent(
        truckId: t.id,
        nrRejAuta: nrRej,
        producer: t.dostawca,
        unloadingDate: unloadingDate,
        goods: goodsSummary,
        goodsItems: t.goods,
        status: status,
        isArrivedAwaitingAgencyDocs: t.isArrivedAwaitingAgencyDocs,
        produceSummary: produceSummary,
        compactLabel: compactLabel,
        tooltipMessage: '$tooltipText (${t.visualStatusLabel})',
      );
      events.add(event);
      byDay.putIfAbsent(_dayKey(unloadingDate), () => []).add(event);
    }

    _cachedTrucks = trucks;
    _eventsByDayKey = byDay;
    _cachedDataSource = _TruckCalendarDataSource(events);
    return _cachedDataSource!;
  }

  Widget _monthNavArrow({
    required String tooltip,
    required IconData icon,
    required Color foreground,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      tooltip: tooltip,
      style: IconButton.styleFrom(
        fixedSize: const Size(32, 32),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        foregroundColor: foreground,
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 22),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        if (repo.isLoading && !repo.hasLoadedOnce) {
          return const Center(child: CircularProgressIndicator());
        }

        if (_pendingSeasonJump && repo.trucks.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pendingSeasonJump) {
              _syncMonthToSeason(_settings.activeSeason, repo.trucks);
            }
          });
        }

        final isDark = scheme.brightness == Brightness.dark;
        final dataSource = _dataSourceFor(repo.trucks);
        final monthLabel =
            '${_polishMonths[_displayedMonth.month - 1]} ${_displayedMonth.year}';

        return RepaintBoundary(
          child: Column(
            children: [
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _monthNavArrow(
                      tooltip: 'Poprzedni miesiąc',
                      icon: Icons.chevron_left_rounded,
                      foreground: scheme.onPrimaryContainer,
                      onPressed: () => _calendarController.backward?.call(),
                    ),
                    const SizedBox(width: 4),
                    Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('calendar_month_picker_button'),
                        onTap: _openMonthYearPicker,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Text(
                            monthLabel,
                            style: TextStyle(
                              color: scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _monthNavArrow(
                      tooltip: 'Następny miesiąc',
                      icon: Icons.chevron_right_rounded,
                      foreground: scheme.onPrimaryContainer,
                      onPressed: () => _calendarController.forward?.call(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SfCalendar(
                  controller: _calendarController,
                  view: CalendarView.month,
                  dataSource: dataSource,
                  headerHeight: 0,
                  firstDayOfWeek: 1,
                  showNavigationArrow: false,
                  showTodayButton: false,
                  showDatePickerButton: false,
                  todayHighlightColor: scheme.primary,
                  onViewChanged: (details) {
                    if (details.visibleDates.isEmpty) return;
                    final midDate =
                        details.visibleDates[details.visibleDates.length ~/ 2];
                    if (midDate.year != _displayedMonth.year ||
                        midDate.month != _displayedMonth.month) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          setState(() => _displayedMonth = midDate);
                        }
                      });
                    }
                  },
                  selectionDecoration: BoxDecoration(
                    border: Border.all(color: scheme.primary, width: 1.5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  viewHeaderStyle: ViewHeaderStyle(
                    dayTextStyle: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  monthCellBuilder: (context, details) {
                    final date = details.date;
                    final now = DateTime.now();
                    final isToday = date.year == now.year &&
                        date.month == now.month &&
                        date.day == now.day;
                    final isOutsideMonth = date.year != _displayedMonth.year ||
                        date.month != _displayedMonth.month;
                    final dayEvents =
                        _eventsByDayKey[_dayKey(date)] ?? const [];

                    return _CalendarDayCell(
                      key: ValueKey('calendar_day_${_dayKey(date)}'),
                      date: date,
                      isToday: isToday,
                      isOutsideMonth: isOutsideMonth,
                      events: dayEvents,
                      isDark: isDark,
                    );
                  },
                  monthViewSettings: MonthViewSettings(
                    appointmentDisplayMode: MonthAppointmentDisplayMode.none,
                    showTrailingAndLeadingDates: true,
                    monthCellStyle: MonthCellStyle(
                      textStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                      todayBackgroundColor: scheme.primaryContainer.withValues(
                        alpha: isDark ? 0.24 : 0.32,
                      ),
                      leadingDatesBackgroundColor: scheme
                          .surfaceContainerHighest
                          .withValues(alpha: isDark ? 0.36 : 0.56),
                      trailingDatesBackgroundColor: scheme
                          .surfaceContainerHighest
                          .withValues(alpha: isDark ? 0.36 : 0.56),
                      trailingDatesTextStyle: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.38),
                      ),
                      leadingDatesTextStyle: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.38),
                      ),
                    ),
                  ),
            ),
          ),
            ],
          ),
        );
      },
    );
  }
}

class _CalendarDayCell extends StatefulWidget {
  const _CalendarDayCell({
    super.key,
    required this.date,
    required this.isToday,
    required this.isOutsideMonth,
    required this.events,
    required this.isDark,
  });

  final DateTime date;
  final bool isToday;
  final bool isOutsideMonth;
  final List<CarCalendarEvent> events;
  final bool isDark;

  @override
  State<_CalendarDayCell> createState() => _CalendarDayCellState();
}

class _CalendarDayCellState extends State<_CalendarDayCell> {
  final ScrollController _scrollController = ScrollController();
  bool _hovered = false;
  bool _hasMoreBelow = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateOverflow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateOverflow());
  }

  @override
  void didUpdateWidget(covariant _CalendarDayCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.events.length != widget.events.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateOverflow());
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateOverflow);
    _scrollController.dispose();
    super.dispose();
  }

  void _updateOverflow() {
    if (!mounted || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final more = pos.maxScrollExtent > 2 && pos.pixels < pos.maxScrollExtent - 2;
    if (more != _hasMoreBelow) {
      setState(() => _hasMoreBelow = more);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final events = widget.events;

    final cellBg = widget.isToday
        ? scheme.primaryContainer.withValues(alpha: widget.isDark ? 0.24 : 0.32)
        : (widget.isOutsideMonth
            ? scheme.surfaceContainerHighest
                .withValues(alpha: widget.isDark ? 0.36 : 0.56)
            : Colors.transparent);

    final dayTextColor = widget.isToday
        ? scheme.onPrimary
        : (widget.isOutsideMonth
            ? scheme.onSurfaceVariant.withValues(alpha: 0.45)
            : scheme.onSurface);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        decoration: BoxDecoration(
          color: cellBg,
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.28),
            width: 0.5,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(3, 3, 3, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Prominent day number + subtle truck-icon count when >= 2 trucks
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: widget.isToday
                        ? BoxDecoration(
                            color: scheme.primary,
                            borderRadius: BorderRadius.circular(999),
                          )
                        : (!widget.isOutsideMonth
                            ? BoxDecoration(
                                color: scheme.surfaceContainerHigh
                                    .withValues(alpha: widget.isDark ? 0.9 : 0.8),
                                borderRadius: BorderRadius.circular(7),
                              )
                            : null),
                    child: Text(
                      '${widget.date.day}',
                      style: TextStyle(
                        fontSize: widget.isOutsideMonth ? 11.5 : 13.5,
                        fontWeight: widget.isOutsideMonth
                            ? FontWeight.w600
                            : FontWeight.w700,
                        color: dayTextColor,
                        height: 1.0,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (events.length >= 2)
                    Tooltip(
                      message:
                          '${events.length} aut${_hasMoreBelow ? ' • przewiń kółkiem, aby zobaczyć więcej' : ''}',
                      child: Padding(
                        padding: const EdgeInsets.only(right: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.local_shipping_outlined,
                              size: 12.5,
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: _hasMoreBelow ? 0.72 : 0.5,
                              ),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '${events.length}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: _hasMoreBelow ? 0.76 : 0.52,
                                ),
                                height: 1.0,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Expanded(
              child: events.isEmpty
                  ? const SizedBox.shrink()
                  : Stack(
                      children: [
                        NotificationListener<ScrollMetricsNotification>(
                          onNotification: (_) {
                            WidgetsBinding.instance.addPostFrameCallback(
                              (_) => _updateOverflow(),
                            );
                            return false;
                          },
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context)
                                .copyWith(scrollbars: false),
                            child: Scrollbar(
                              controller: _scrollController,
                              thumbVisibility: _hovered && _hasMoreBelow,
                              thickness: 4,
                              radius: const Radius.circular(4),
                              child: ListView.separated(
                                controller: _scrollController,
                                primary: false,
                                physics: const ClampingScrollPhysics(),
                                padding: EdgeInsets.only(
                                  right: _hovered && _hasMoreBelow ? 5 : 0,
                                  bottom: 2,
                                ),
                                itemCount: events.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 2),
                                itemBuilder: (context, index) =>
                                    _CalendarTruckPill(
                                  event: events[index],
                                  isOutsideMonth: widget.isOutsideMonth,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_hasMoreBelow)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: IgnorePointer(
                              child: Container(
                                height: 14,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      scheme.surface.withValues(alpha: 0.0),
                                      scheme.surface.withValues(alpha: 0.72),
                                    ],
                                  ),
                                ),
                                alignment: Alignment.bottomCenter,
                                child: Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 13,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalendarTruckPill extends StatelessWidget {
  const _CalendarTruckPill({
    required this.event,
    required this.isOutsideMonth,
  });

  final CarCalendarEvent event;
  final bool isOutsideMonth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final produceSummary = event.produceSummary;
    final isCancelled = event.status == TruckStatus.cancelled;
    final bg = event.isArrivedAwaitingAgencyDocs
        ? Truck.arrivedAwaitingAgencyBg(scheme)
        : event.status.containerColor(scheme);
    final fg = event.isArrivedAwaitingAgencyDocs
        ? Truck.arrivedAwaitingAgencyFg(scheme)
        : event.status.onContainerColor(scheme);

    final tile = Tooltip(
      message: event.tooltipMessage,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        child: InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () {
            showAppDialog(
              context: context,
              builder: (_) => ShowTruckDialog(truckId: event.truckId),
            );
          },
          child: SizedBox(
            height: 20,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxW = constraints.maxWidth;
                final showIcons = produceSummary.icons.isNotEmpty && maxW >= 46;
                final maxIcons = maxW >= 104 ? 3 : (maxW >= 76 ? 2 : 1);
                final iconSize = maxW >= 104 ? 14.0 : 12.5;
                final hPad = maxW >= 36 ? 4.0 : 2.0;
                final innerW = (maxW - hPad * 2).clamp(0.0, double.infinity);

                final iconsWidget = ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: innerW * 0.55),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: TruckProduceIconsRow(
                      goods: event.goodsItems,
                      iconSize: iconSize,
                      spacing: 2,
                      showUnknownChips: false,
                      enableTooltips: false,
                      maxIcons: maxIcons,
                    ),
                  ),
                );

                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  child: Row(
                    children: [
                      if (showIcons && innerW > 20) ...[
                        if (isCancelled)
                          Opacity(opacity: 0.45, child: iconsWidget)
                        else
                          iconsWidget,
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          event.compactLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: fg,
                            height: 1.0,
                            decoration:
                                isCancelled ? TextDecoration.lineThrough : null,
                            decorationColor: fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    if (isOutsideMonth) {
      return Opacity(opacity: 0.45, child: tile);
    }
    return tile;
  }
}

class _MonthYearPickerDialog extends StatefulWidget {
  const _MonthYearPickerDialog({
    required this.initialMonth,
    required this.monthNames,
  });

  final DateTime initialMonth;
  final List<String> monthNames;

  @override
  State<_MonthYearPickerDialog> createState() => _MonthYearPickerDialogState();
}

class _MonthYearPickerDialogState extends State<_MonthYearPickerDialog> {
  late int _year = widget.initialMonth.year;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();

    return AlertDialog(
      title: Row(
        children: [
          Text(
            'Wybierz miesiąc',
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Poprzedni rok',
            onPressed: () => setState(() => _year--),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text(
            '$_year',
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: scheme.primary,
            ),
          ),
          IconButton(
            tooltip: 'Następny rok',
            onPressed: () => setState(() => _year++),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: GridView.builder(
          shrinkWrap: true,
          itemCount: 12,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.35,
          ),
          itemBuilder: (context, index) {
            final month = index + 1;
            final isSelected = _year == widget.initialMonth.year &&
                month == widget.initialMonth.month;
            final isCurrent = _year == now.year && month == now.month;

            return Material(
              color: isSelected
                  ? scheme.primary
                  : (isCurrent
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerLow),
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).pop(DateTime(_year, month)),
                child: Center(
                  child: Text(
                    widget.monthNames[index],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected || isCurrent
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: isSelected
                          ? scheme.onPrimary
                          : (isCurrent
                              ? scheme.onPrimaryContainer
                              : scheme.onSurface),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
      ],
    );
  }
}
