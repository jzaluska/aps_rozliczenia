import 'package:material_ui/material_ui.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';

import '../dialogs/show_truck.dart';
import '../models/truck.dart';
import '../state/truck_repository.dart';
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
  final TruckProduceSummary produceSummary;
  final String compactLabel;
  final String tooltipMessage;
}

/// Interactive month calendar showing truck unloading dates color-coded by status.
class CalendarWidget extends StatefulWidget {
  const CalendarWidget({
    super.key,
    required this.appointmentDisplayCount,
  });

  final int appointmentDisplayCount;

  @override
  State<CalendarWidget> createState() => _CalendarWidgetState();
}

class _CalendarWidgetState extends State<CalendarWidget> {
  List<Truck>? _cachedTrucks;
  _TruckCalendarDataSource? _cachedDataSource;

  @override
  void initState() {
    super.initState();
    TruckRepository.instance.loadTrucks();
  }

  _TruckCalendarDataSource _dataSourceFor(List<Truck> trucks) {
    if (_cachedDataSource != null && identical(_cachedTrucks, trucks)) {
      return _cachedDataSource!;
    }

    final events = <CarCalendarEvent>[];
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

      events.add(
        CarCalendarEvent(
          truckId: t.id,
          nrRejAuta: nrRej,
          producer: t.dostawca,
          unloadingDate: unloadingDate,
          goods: goodsSummary,
          goodsItems: t.goods,
          status: status,
          produceSummary: produceSummary,
          compactLabel: compactLabel,
          tooltipMessage: '$tooltipText (${status.label})',
        ),
      );
    }

    _cachedTrucks = trucks;
    _cachedDataSource = _TruckCalendarDataSource(events);
    return _cachedDataSource!;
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

        final dataSource = _dataSourceFor(repo.trucks);

        return RepaintBoundary(
          child: SfCalendar(
            view: CalendarView.month,
            dataSource: dataSource,
            headerHeight: 40,
            firstDayOfWeek: 1,
            showNavigationArrow: true,
            todayHighlightColor: scheme.primary,
            selectionDecoration: BoxDecoration(
              border: Border.all(color: scheme.primary, width: 1.5),
              borderRadius: BorderRadius.circular(6),
            ),
            headerStyle: CalendarHeaderStyle(
              backgroundColor: scheme.primaryContainer,
              textStyle: TextStyle(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
              textAlign: TextAlign.center,
            ),
            viewHeaderStyle: ViewHeaderStyle(
              dayTextStyle: TextStyle(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
            appointmentBuilder: (context, details) {
              final event = details.appointments.first as CarCalendarEvent;
              final produceSummary = event.produceSummary;
              final isCancelled = event.status == TruckStatus.cancelled;
              final bg = event.status.containerColor(scheme);
              final fg = event.status.onContainerColor(scheme);

              return Tooltip(
                message: event.tooltipMessage,
                child: Material(
                  color: bg,
                  borderRadius: BorderRadius.circular(6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (_) => ShowTruckDialog(truckId: event.truckId),
                      );
                    },
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final maxW = constraints.maxWidth;
                        final showIcons =
                            produceSummary.icons.isNotEmpty && maxW >= 46;
                        final maxIcons = maxW >= 104
                            ? 3
                            : (maxW >= 76 ? 2 : 1);
                        final iconSize = maxW >= 104 ? 15.0 : 13.0;
                        final hPad = maxW >= 36 ? 5.0 : 2.0;

                        final innerW =
                            (maxW - hPad * 2).clamp(0.0, double.infinity);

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
                                    decoration: isCancelled
                                        ? TextDecoration.lineThrough
                                        : null,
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
              );
            },
            monthViewSettings: MonthViewSettings(
              appointmentDisplayMode: MonthAppointmentDisplayMode.appointment,
              appointmentDisplayCount: widget.appointmentDisplayCount,
              monthCellStyle: MonthCellStyle(
                textStyle: TextStyle(fontSize: 13, color: scheme.onSurface),
                trailingDatesTextStyle: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
                leadingDatesTextStyle: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
