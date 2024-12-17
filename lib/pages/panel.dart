import 'package:flutter/material.dart';
import 'package:calendar_view/calendar_view.dart';
import 'package:mysql1/mysql1.dart';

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
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24.0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: Text(
                title,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontSize: 16.0,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ),
            Text(
              count,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontSize: 24.0,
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

  @override
  void initState() {
    super.initState();
    fetchTrucksData();
  }

  Future<void> fetchTrucksData() async {
    final settings = ConnectionSettings(
      host: 'localhost',
      port: 3306,
      user: 'flutter_user',
      db: 'rozliczenia',
    );

    final conn = await MySqlConnection.connect(settings);
    final truckResults = await conn.query('SELECT id, dostawca FROM trucks');
    final List<Map<String, dynamic>> trucks = [];

    for (var truckRow in truckResults) {
      final truckId = truckRow['id'];
      final goodsResults = await conn
          .query('SELECT towar FROM goods WHERE truck_id = ?', [truckId]);
      final List<String> towary =
          goodsResults.map((row) => row['towar'].toString()).toList();

      trucks.add({
        'id': truckRow['id'],
        'dostawca': truckRow['dostawca'],
        'towary': towary.join(', '),
      });
    }

    await conn.close();

    setState(() {
      _trucks = trucks;
      _trucks.sort((a, b) {
        final numA = int.tryParse(a['id'].split(' ').first.split('-').last) ?? 0;
        final numB = int.tryParse(b['id'].split(' ').first.split('-').last) ?? 0;
        return numB.compareTo(numA); // Sort descending
      });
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
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16.0, vertical: 12.0),
                            tileColor:
                                Theme.of(context).colorScheme.primaryContainer,
                            leading: Icon(Icons.fire_truck,
                                color: Theme.of(context).colorScheme.primary),
                            trailing: const Icon(Icons.arrow_forward_ios,
                                color: Colors.blue),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                            title: Text('$truckId - $dostawca'),
                            subtitle: Text(towary),
                          ),
                          const SizedBox(height: 10),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 20),
              const Expanded(
                child: Column(mainAxisSize: MainAxisSize.max, children: [
                  Expanded(
                    child: Row(
                      children: [
                        InfoCard(
                          title: 'Auta w drodze',
                          count: '7',
                          color: Colors.blue,
                        ),
                        SizedBox(width: 20),
                        InfoCard(
                          title: 'Brak dokumentów',
                          count: '2',
                          color: Colors.red,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      children: [
                        InfoCard(
                          title: 'Brak fv transport',
                          count: '4',
                          color: Colors.yellow,
                        ),
                        SizedBox(width: 20),
                        InfoCard(
                          title: 'Gotowe, w drodze',
                          count: '3',
                          color: Colors.green,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 20),
                  Expanded(
                    flex: 4,
                    child: Card(
                      clipBehavior: Clip.antiAliasWithSaveLayer,
                      elevation: 5.0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(24.0)),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: MonthView(
                              cellAspectRatio: 1.34,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
