import 'package:material_ui/material_ui.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'pages/active_prices_page.dart';
import 'pages/calendar_panel.dart';
import 'pages/panel.dart';
import 'pages/prices.dart';
import 'pages/profit_page.dart';
import 'pages/settings_page.dart';
import 'pages/sync_page.dart';
import 'pages/trucks.dart';
import 'services/profit_store.dart';
import 'state/app_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // Allow app startup even if .env is absent; DatabaseService surfaces a clear error state.
  }
  await Future.wait([
    AppSettingsController.instance.load(),
    ProfitStore.instance.load(),
  ]);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.settingsController});

  final AppSettingsController? settingsController;

  @override
  Widget build(BuildContext context) {
    final settings = settingsController ?? AppSettingsController.instance;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        return MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [
            Locale('pl', 'PL'),
          ],
          locale: const Locale('pl', 'PL'),
          title: 'APS Rozliczenia',
          themeMode: settings.themeMode,
          theme: settings.lightTheme,
          darkTheme: settings.darkTheme,
          // Avoid multi-frame ThemeData.lerp rebuilds across heavy tables & calendars.
          themeAnimationDuration: Duration.zero,
          debugShowCheckedModeBanner: false,
          home: MyHomePage(settingsController: settings),
        );
      },
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({
    super.key,
    this.settingsController,
  });

  final AppSettingsController? settingsController;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _selectedIndex = 0;
  bool _showingSettings = false;

  void _openSettings() {
    if (_showingSettings) return;
    setState(() => _showingSettings = true);
  }

  Widget _buildActivePage() {
    if (_showingSettings) {
      return SettingsPage(settingsController: widget.settingsController);
    }
    return switch (_selectedIndex) {
      0 => const PanelWidget(),
      1 => const TrucksPage(),
      2 => const TruckPricesPage(),
      3 => const ActivePricesPage(),
      4 => const ProfitPage(),
      5 => const CalendarPanel(),
      6 => SyncPage(onOpenSettings: _openSettings),
      _ => const PanelWidget(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            minWidth: 76,
            backgroundColor: scheme.surfaceContainerLow,
            indicatorShape: const StadiumBorder(),
            leading: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 12),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  'APS',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _showingSettings
                      ? IconButton.filled(
                          tooltip: 'Ustawienia',
                          onPressed: _openSettings,
                          icon: const Icon(Icons.settings),
                        )
                      : IconButton.filledTonal(
                          tooltip: 'Ustawienia',
                          onPressed: _openSettings,
                          icon: const Icon(Icons.settings_outlined),
                        ),
                ),
              ),
            ),
            labelType: NavigationRailLabelType.all,
            selectedIndex: _showingSettings ? null : _selectedIndex,
            onDestinationSelected: (index) {
              setState(() {
                _showingSettings = false;
                _selectedIndex = index;
              });
            },
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard),
                label: Text('Panel'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.local_shipping_outlined),
                selectedIcon: Icon(Icons.local_shipping),
                label: Text('Auta'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.monetization_on_outlined),
                selectedIcon: Icon(Icons.monetization_on),
                label: Text('Zakup'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.sell_outlined),
                selectedIcon: Icon(Icons.sell),
                label: Text('Cennik'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.trending_up_outlined),
                selectedIcon: Icon(Icons.trending_up),
                label: Text('Zysk'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.calendar_month_outlined),
                selectedIcon: Icon(Icons.calendar_month),
                label: Text('Kalend.'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.sync_outlined),
                selectedIcon: Icon(Icons.sync),
                label: Text('Arkusz'),
              ),
            ],
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(
            child: _buildActivePage(),
          ),
        ],
      ),
    );
  }
}
