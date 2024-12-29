import 'package:aps_rozliczenia/helpers/calendar_widget.dart';
import 'package:aps_rozliczenia/helpers/truck_operations.dart';
import 'package:flutter/material.dart';

class CalendarPanel extends StatefulWidget {
  const CalendarPanel({super.key});

  @override
  _CalendarPanelState createState() => _CalendarPanelState();
}

class _CalendarPanelState extends State<CalendarPanel> with TruckOperations {

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: CalendarWidget(appointmentDisplayCount: 4),
    );
  }
}
