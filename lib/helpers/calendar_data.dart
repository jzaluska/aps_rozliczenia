import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';

class CalendarData extends CalendarDataSource {
  CalendarData(List<CarCalendarEvent> source){
    appointments = source;
  }

  @override
  DateTime getStartTime(int index) {
    return appointments![index].unloadingDate;
  }

  @override
  DateTime getEndTime(int index) {
    return appointments![index].unloadingDate;
  }

  @override
  String getSubject(int index) {
    return appointments![index].eventName;
  }

  @override
  Color getColor(int index) {
    return appointments![index].background;
  }

  @override
  bool isAllDay(int index) {
    return true;
  }
}

class CarCalendarEvent {
  CarCalendarEvent({
    required this.eventName,
    required this.unloadingDate,
    required this.background,
  });

  String eventName;
  DateTime unloadingDate;
  Color background;
}