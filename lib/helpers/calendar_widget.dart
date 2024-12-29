import 'package:aps_rozliczenia/helpers/truck_operations.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';

import '../dialogs/show_truck.dart';
import '../helpers/calendar_data.dart';

class CalendarWidget extends StatefulWidget {
  const CalendarWidget({
    super.key,
    required this.appointmentDisplayCount,
  });

  final int appointmentDisplayCount;

  @override
  _CalendarWidgetState createState() => _CalendarWidgetState();
}

class _CalendarWidgetState extends State<CalendarWidget> with TruckOperations {
  late final List<CarCalendarEvent> _calendarEvents = [];

  @override
  void initState() {
    super.initState();
    fetchTrucksData().then((_) => _loadCalendarData());
  }

  @override
  Widget build(BuildContext context) {
    return SfCalendar(
        view: CalendarView.month,
        dataSource: CalendarData(_calendarEvents),
        headerHeight: 30,
        headerStyle: CalendarHeaderStyle(
            backgroundColor: Theme.of(context).colorScheme.primary,
            textStyle: const TextStyle(color: Colors.white),
            textAlign: TextAlign.center),
        firstDayOfWeek: 1,
        appointmentBuilder: (context, details) {
          final event = details.appointments.first as CarCalendarEvent;
          final eventName = '${event.eventName} - ${event.producer} ${event.goods}';
          return GestureDetector(
              onTap: () {
            showDialog(
              context: context,
              builder: (context) => ShowTruckDialog(truckId: event.eventName),
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(
              color: event.background,
              borderRadius: BorderRadius.circular(5), // Rounded corners
            ),
            child: Center(
              child: Text(
                eventName,
                style: const TextStyle(fontWeight: FontWeight.w500),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          );
        },
        monthViewSettings: MonthViewSettings(
          appointmentDisplayMode: MonthAppointmentDisplayMode.appointment,
          appointmentDisplayCount: widget.appointmentDisplayCount,
          monthCellStyle: const MonthCellStyle(
            textStyle: TextStyle(fontSize: 14, color: Colors.black),
          ),
        ),
    );
  }

  void _loadCalendarData() {
    for (var id in trucksData.keys) {
      if (trucksData[id]!['data_rozladunku'] == null) {
        continue;
      }
      final truck = trucksData[id]!;
      String goodsString = truck['towar']!.join(', ');

      Color background = Colors.grey;
      if (truck['sad'] != 1 || truck['zc_299_291'] != 1) {
        if (truck['dok'] == 0) {
          background = Colors.red;
        }
        if (truck['fv_za_transport'] == null || truck['fv_za_transport'].isEmpty) {
          background = Colors.yellow;
        }
        if (truck['dok'] != 0 &&
            truck['fv_za_transport'] != null &&
            !truck['fv_za_transport'].isEmpty) {
          background = Colors.green;
        }
      }

      setState(() {
        _calendarEvents.add(CarCalendarEvent(
          eventName: truck['id'],
          producer: truck['dostawca'],
          unloadingDate: truck['data_rozladunku'],
          goods: goodsString,
          background: background,
        ));
      });
    }
  }
}
