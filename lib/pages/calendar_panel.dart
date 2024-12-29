import 'package:aps_rozliczenia/helpers/truck_operations.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';

import '../dialogs/show_truck.dart';
import '../helpers/calendar_data.dart';

class CalendarPanel extends StatefulWidget {
  const CalendarPanel({super.key});

  @override
  _CalendarPanelState createState() => _CalendarPanelState();
}

class _CalendarPanelState extends State<CalendarPanel> with TruckOperations {
  late final List<CarCalendarEvent> _calendarEvents = [];

  @override
  void initState() {
    super.initState();
    fetchTrucksData().then((_) => _loadCalendarData());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SfCalendar(
        view: CalendarView.month,
        dataSource: CalendarData(_calendarEvents),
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
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          );
        },
        monthViewSettings: const MonthViewSettings(
          appointmentDisplayMode: MonthAppointmentDisplayMode.appointment,
          appointmentDisplayCount: 4,
          monthCellStyle: MonthCellStyle(
            textStyle: TextStyle(fontSize: 14, color: Colors.black),
          ),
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
      setState(() {
        _calendarEvents.add(CarCalendarEvent(
          eventName: truck['id'],
          producer: truck['dostawca'],
          unloadingDate: truck['data_rozladunku'],
          goods: goodsString,
          background: Colors.blue,
        ));
      });
    }
  }
}
