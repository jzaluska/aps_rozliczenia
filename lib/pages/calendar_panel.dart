import 'package:aps_rozliczenia/helpers/truck_operations.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';

import '../helpers/calendar_data.dart';

class CalendarPanel extends StatefulWidget {
  const CalendarPanel({Key? key}) : super(key: key);

  @override
  _CalendarPanelState createState() => _CalendarPanelState();
}

class _CalendarPanelState extends State<CalendarPanel> with TruckOperations {
  List<CarCalendarEvent> _calendarEvents = []; // Calendar events

  @override
  void initState() {
    super.initState();
    fetchTrucksData();

    for (var id in trucksData.keys) {
      final truck = trucksData[id]!;
      setState(() {
        _calendarEvents.add(CarCalendarEvent(
          eventName: truck['id'],
          unloadingDate: truck['data_rozladunku'],
          background: Colors.red,
        ));
      });
    }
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
        monthViewSettings: const MonthViewSettings(
          appointmentDisplayMode: MonthAppointmentDisplayMode.appointment,
          appointmentDisplayCount: 5,
          monthCellStyle: MonthCellStyle(
            textStyle: TextStyle(fontSize: 14, color: Colors.black),
          ),
        ),
      ),
    );
  }
}