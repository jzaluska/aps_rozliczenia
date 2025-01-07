import 'package:aps_rozliczenia/pages/calendar_panel.dart';
import 'package:aps_rozliczenia/pages/panel.dart';
import 'package:aps_rozliczenia/pages/prices.dart';
import 'package:aps_rozliczenia/pages/trucks.dart';
import 'package:flutter/material.dart';
import 'package:calendar_view/calendar_view.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

Future main() async {
  await dotenv.load(fileName: ".env");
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
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('pl', 'PL'), // Polish locale
          ],
          locale: const Locale('pl', 'PL'), // Set the locale to Polish
          title: 'Flutter Demo',
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF263180)),
            brightness: Brightness.light,
          ),
          debugShowCheckedModeBanner: false,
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
    const TruckPrices(),
    const CalendarPanel(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            minWidth: 26.0,
            leading: const SizedBox(height: 10.0),
            labelType: NavigationRailLabelType.all,
            selectedIndex: _selectedIndex,
            onDestinationSelected: (int index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            destinations: <NavigationRailDestination>[
              CustomNavigationRailDestination(
                icon: Icons.dashboard,
                label: 'Panel',
              ),
              CustomNavigationRailDestination(
                icon: Icons.fire_truck,
                label: 'Auta',
              ),
              CustomNavigationRailDestination(
                icon: Icons.monetization_on,
                label: 'Zakup',
              ),
              CustomNavigationRailDestination(
                icon: Icons.calendar_month_rounded,
                label: 'Kalend.',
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
    );
  }
}

class CustomNavigationRailDestination extends NavigationRailDestination {
  CustomNavigationRailDestination({
    required IconData icon,
    required String label,
  }) : super(
    padding: const EdgeInsets.symmetric(horizontal: 6.0),
    icon: Icon(icon, size: 20,),
    label: Text(label, style: const TextStyle(fontSize: 12.0)),
  );
}
