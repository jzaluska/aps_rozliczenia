import 'package:aps_rozliczenia/pages/panel.dart';
import 'package:aps_rozliczenia/pages/trucks.dart';
import 'package:flutter/material.dart';
import 'package:calendar_view/calendar_view.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return CalendarControllerProvider(
        controller: EventController(),
        child: MaterialApp(
          title: 'Flutter Demo',
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            // Dark theme
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.blue,
              // brightness: Brightness.dark, // Use dark brightness
            ),
            useMaterial3: true,
          ),
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.system,
          home: const MyHomePage(title: 'APS'),
        ));
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _selectedIndex = 0;

  final List<Widget> _destinationWidgets = [

    const PanelWidget(),
    const Trucks(),
    const Center(child: Text('Kalendarz', style: TextStyle(fontSize: 24))),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            leading: const SizedBox(height: 10.0),
            labelType: NavigationRailLabelType.all,
            selectedIndex: _selectedIndex,
            onDestinationSelected: (int index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            destinations: const <NavigationRailDestination>[
              NavigationRailDestination(
                icon: Icon(Icons.dashboard),
                label: Text('Panel'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.list_rounded),
                label: Text('Auta'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.calendar_month_rounded),
                label: Text('Kalendarz'),
              ),
            ],
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(
              // Display the widget corresponding to the selected index
              child: _destinationWidgets[_selectedIndex],
          ),
        ],
      ),
      // floatingActionButton: FloatingActionButton(
      //   tooltip: 'Dodaj',
      //   onPressed: () {
      //     final event = CalendarEventData(
      //       date: DateTime(2024, 12, 16),
      //       title: 'Tescik',
      //     );
      //
      //     CalendarControllerProvider.of(context).controller.add(event);
      //   },
      //   child: const Icon(Icons.add),
      // ),
    );
  }
}
