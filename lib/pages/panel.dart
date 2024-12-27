import 'package:aps_rozliczenia/dialogs/show_truck.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:mysql1/mysql1.dart';

import '../helpers/calendar_data.dart';

// Elevation
const double cardElevation = 5.0;

// BorderRadius
const BorderRadius cardBorderRadius = BorderRadius.all(Radius.circular(24.0));
const BorderRadius buttonBorderRadius = BorderRadius.all(Radius.circular(16.0));

// Font size
const double cardFontSizeTitle = 24.0;
const double cardFontSizeSubtitle = 16.0;

class InfoCard extends StatelessWidget {
  final String title;
  final String count;
  final Color color;

  const InfoCard({
    required this.title,
    required this.count,
    required this.color,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        clipBehavior: Clip.antiAliasWithSaveLayer,
        color: color,
        elevation: 5.0,
        margin: const EdgeInsets.all(0),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24.0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5.0),
              child: Text(
                title,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontSize: 18.0,
                      fontWeight: FontWeight.w500,
                    ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              count,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontSize: 30.0,
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class PanelWidget extends StatefulWidget {
  const PanelWidget({super.key});

  @override
  State<PanelWidget> createState() => _PanelWidgetState();
}
class _PanelWidgetState extends State<PanelWidget> {
  List<Map<String, dynamic>> _trucks = [];
  List<CarCalendarEvent> _calendarEvents = []; // Calendar events

  int _autaWDrodze = 0;
  int _brakDokumentow = 0;
  int _brakFvZaTransport = 0;
  int _gotoweWDrodze = 0;

  @override
  void initState() {
    super.initState();
    fetchTrucksData();
  }

  Future<void> fetchTrucksData() async {
    final settings = ConnectionSettings(
      host: dotenv.env['DB_HOST']!,
      port: int.parse(dotenv.env['DB_PORT']!),
      user: dotenv.env['DB_USER']!,
      password: dotenv.env['DB_PASSWORD']!,
      db: dotenv.env['DB_NAME']!,
      characterSet: CharacterSet.UTF8MB4,
    );

    final conn = await MySqlConnection.connect(settings);
    final truckResults = await conn.query('''
    SELECT id, dostawca, data_rozladunku, fv_za_transport, dok, sad, zc_299_291 
    FROM trucks
  ''');
    final List<Map<String, dynamic>> trucks = [];

    int autaWDrodze = 0;
    int brakDokumentow = 0;
    int brakFvZaTransport = 0;
    int gotoweWDrodze = 0;

    for (var truckRow in truckResults) {
      final truckId = truckRow['id'];
      final goodsResults =
          await conn.query('SELECT towar FROM goods WHERE truck_id = ?', [truckId]);
      final List<String> towary = goodsResults.map((row) => row['towar'].toString()).toList();

      final dok = int.tryParse(truckRow['dok'].toString()) ?? 0;
      final sad = int.tryParse(truckRow['sad'].toString()) ?? 0;
      final zc299291 = int.tryParse(truckRow['zc_299_291'].toString()) ?? 0;

      trucks.add({
        'id': truckRow['id'],
        'dostawca': truckRow['dostawca'],
        'towary': towary.join(', '),
        'data_rozladunku': truckRow['data_rozladunku'],
        'fv_za_transport': truckRow['fv_za_transport'],
        'dok': dok,
        'sad': sad,
        'zc_299_291': zc299291,
      });

      // Update counts for InfoCards
      if (sad == 0 || zc299291 == 0) {
        autaWDrodze++;
        if (dok == 0) {
          brakDokumentow++;
        }
        if (truckRow['fv_za_transport'] == null || truckRow['fv_za_transport'].isEmpty) {
          brakFvZaTransport++;
        }
        if (dok != 0 &&
            truckRow['fv_za_transport'] != null &&
            !truckRow['fv_za_transport'].isEmpty) {
          gotoweWDrodze++;
        }
      }

      // Create and add calendar event -------------------------------------------------------------
      if (truckRow['data_rozladunku'] != null && mounted) {
        _calendarEvents.add(CarCalendarEvent(
          eventName: 'Rozładunek: ${truckRow['id']}',
          unloadingDate: truckRow['data_rozladunku'],
          background: Colors.green,
        ));
      }
    }

    await conn.close();

    setState(() {
      _trucks = trucks;
      _trucks.sort((a, b) {
        final numA = int.tryParse(a['id'].split(' ').first.split('-').last) ?? 0;
        final numB = int.tryParse(b['id'].split(' ').first.split('-').last) ?? 0;
        return numB.compareTo(numA); // Sort descending
      });

      _autaWDrodze = autaWDrodze;
      _brakDokumentow = brakDokumentow;
      _brakFvZaTransport = brakFvZaTransport;
      _gotoweWDrodze = gotoweWDrodze;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        top: true,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            mainAxisSize: MainAxisSize.max,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ListView.builder(
                    clipBehavior: Clip.none,
                    scrollDirection: Axis.vertical,
                    itemCount: _trucks.length,
                    itemBuilder: (BuildContext context, int index) {
                      final itemData = _trucks[index];
                      final truckId = itemData['id']?.toString() ?? '';
                      final dostawca = itemData['dostawca'] ?? '';
                      final towary = itemData['towary'] ?? '';

                      return Column(
                        children: [
                          GestureDetector(
                            onTap: () {
                              showDialog(
                                  context: context,
                                  builder: (context) => ShowTruckDialog(truckId: truckId),
                              );
                            },
                            child: ListTile(
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                              tileColor: Theme.of(context).colorScheme.primaryContainer,
                              leading: Icon(Icons.fire_truck,
                                  color: Theme.of(context).colorScheme.primary),
                              trailing: const Icon(Icons.arrow_forward_ios, color: Colors.blue),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                              title: Text('$truckId - $dostawca'),
                              subtitle: Text(towary),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          InfoCard(
                            title: 'Auta w drodze',
                            count: '$_autaWDrodze',
                            color: Colors.blue,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Expanded(
                      child: Row(
                        children: [
                          InfoCard(
                            title: 'Brak fv za transport',
                            count: '$_brakFvZaTransport',
                            color: Colors.yellow,
                          ),
                          const SizedBox(width: 20),
                          InfoCard(
                            title: 'Niewysłane dokumenty',
                            count: '$_brakDokumentow',
                            color: Colors.red,
                          ),
                          const SizedBox(width: 20),
                          InfoCard(
                            title: 'Gotowe, w drodze',
                            count: '$_gotoweWDrodze',
                            color: Colors.green,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Expanded(
                      flex: 4,
                      child: Card(
                        clipBehavior: Clip.antiAliasWithSaveLayer,
                        elevation: 5.0,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(Radius.circular(24.0)),
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: SfCalendar(
                                view: CalendarView.month,
                                dataSource: CalendarData(_calendarEvents),
                                headerHeight: 30,
                                headerStyle: CalendarHeaderStyle(
                                    backgroundColor: Theme.of(context).colorScheme.primary,
                                    textStyle: const TextStyle(color: Colors.white),
                                    textAlign: TextAlign.center
                                ),
                                firstDayOfWeek: 1,
                                todayTextStyle: const TextStyle(fontSize: 10),
                                monthViewSettings: const MonthViewSettings(
                                    appointmentDisplayMode: MonthAppointmentDisplayMode.appointment,
                                    appointmentDisplayCount: 3,
                                    monthCellStyle: MonthCellStyle(
                                      textStyle: TextStyle(fontSize: 10, color: Colors.black),
                                      trailingDatesTextStyle: TextStyle(fontSize: 10),
                                      leadingDatesTextStyle: TextStyle(fontSize: 10),
                                    ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
