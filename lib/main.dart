import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'pages/active_prices_page.dart';
import 'pages/calendar_panel.dart';
import 'pages/panel.dart';
import 'pages/prices.dart';
import 'pages/profit_page.dart';
import 'pages/profit_summary_page.dart';
import 'pages/pz_page.dart';
import 'pages/settings_page.dart';
import 'pages/sync_page.dart';
import 'pages/trucks.dart';
import 'services/database_config_store.dart';
import 'services/supplier_settlement_store.dart';
import 'state/app_navigation.dart';
import 'state/app_settings.dart';
import 'state/pz_list_repository.dart';
import 'state/truck_repository.dart';
import 'utils/formatters.dart';
import 'widgets/smooth_scroll_behavior.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettingsController.instance.load();
  await DatabaseConfigStore.instance.load();
  await SupplierSettlementStore.instance.load();
  // Warm up MySQL shipments asynchronously and poll silently for external changes.
  unawaited(TruckRepository.instance.loadTrucks());
  TruckRepository.instance.startBackgroundSync();
  // Warm up Symfonia PZ autocomplete lists once off the UI thread at startup.
  unawaited(PzListRepository.instance.ensureLoaded());
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({
    super.key,
    this.settingsController,
    this.navigationController,
  });

  final AppSettingsController? settingsController;
  final AppNavigationController? navigationController;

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
          scrollBehavior: const AppScrollBehavior(),
          themeMode: settings.themeMode,
          theme: settings.lightTheme,
          darkTheme: settings.darkTheme,
          // Avoid multi-frame ThemeData.lerp rebuilds across heavy tables & calendars.
          themeAnimationDuration: Duration.zero,
          debugShowCheckedModeBanner: false,
          home: MyHomePage(
            settingsController: settings,
            navigationController: navigationController,
          ),
        );
      },
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({
    super.key,
    this.settingsController,
    this.navigationController,
  });

  final AppSettingsController? settingsController;
  final AppNavigationController? navigationController;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  // Lazily instantiate each tab once on first visit and keep it mounted in
  // IndexedStack so tab switching is instant with preserved scroll/filter state.
  final List<Widget?> _tabPages =
      List<Widget?>.filled(AppTabIndex.totalCount, null);

  AppNavigationController get _nav =>
      widget.navigationController ?? AppNavigationController.instance;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    super.dispose();
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    // Do not hijack shortcuts while a modal dialog or popup menu is open.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final kb = HardwareKeyboard.instance;
    final isCtrlOnly = kb.isControlPressed &&
        !kb.isAltPressed &&
        !kb.isShiftPressed &&
        !kb.isMetaPressed;
    final hasNoModifiers = !kb.isControlPressed &&
        !kb.isAltPressed &&
        !kb.isShiftPressed &&
        !kb.isMetaPressed;

    if (isCtrlOnly &&
        (event.logicalKey == LogicalKeyboardKey.keyF ||
            event.physicalKey == PhysicalKeyboardKey.keyF)) {
      return _nav.triggerFocusSearchForActiveTab();
    }

    if (hasNoModifiers && event.logicalKey == LogicalKeyboardKey.f5) {
      final handled = _nav.triggerRefreshForActiveTab();
      if (!handled && !TruckRepository.instance.isLoading) {
        TruckRepository.instance.refresh();
      }
      return true;
    }

    return false;
  }

  @override
  void didUpdateWidget(covariant MyHomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settingsController != widget.settingsController &&
        _tabPages[AppTabIndex.settings] != null) {
      _tabPages[AppTabIndex.settings] = _createPage(AppTabIndex.settings);
    }
  }

  Widget _createPage(int index) {
    return switch (index) {
      AppTabIndex.panel => const PanelWidget(),
      AppTabIndex.trucks => const TrucksPage(),
      AppTabIndex.prices => const TruckPricesPage(),
      AppTabIndex.activePrices => const ActivePricesPage(),
      AppTabIndex.profit => const ProfitPage(),
      AppTabIndex.profitSummary => const ProfitSummaryPage(),
      AppTabIndex.pz => const PzPage(),
      AppTabIndex.calendar => const CalendarPanel(),
      AppTabIndex.sync => SyncPage(onOpenSettings: _nav.openSettings),
      AppTabIndex.settings =>
        SettingsPage(settingsController: widget.settingsController),
      _ => const PanelWidget(),
    };
  }

  Widget _buildTabStack(int activeIndex) {
    _tabPages[activeIndex] ??= _createPage(activeIndex);

    return IndexedStack(
      index: activeIndex,
      children: [
        for (final page in _tabPages) page ?? const SizedBox.shrink(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final nav = _nav;

    return ListenableBuilder(
      listenable: nav,
      builder: (context, _) {
        return Scaffold(
          body: Row(
            children: [
              _GroupedNavigationRail(
                selectedIndex: nav.showingSettings ? null : nav.selectedIndex,
                showingSettings: nav.showingSettings,
                onSelectTab: nav.selectTab,
                onOpenSettings: nav.openSettings,
              ),
              const VerticalDivider(thickness: 1, width: 1),
              Expanded(
                child: _buildTabStack(nav.activeTabIndex),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RailDestination {
  const _RailDestination({
    required this.tabIndex,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final int tabIndex;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

class _RailSection {
  const _RailSection({
    required this.title,
    required this.destinations,
  });

  final String title;
  final List<_RailDestination> destinations;
}

const List<_RailSection> _railSections = [
  _RailSection(
    title: 'Operacje',
    destinations: [
      _RailDestination(
        tabIndex: AppTabIndex.panel,
        icon: Icons.dashboard_outlined,
        selectedIcon: Icons.dashboard,
        label: 'Panel',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.trucks,
        icon: Icons.local_shipping_outlined,
        selectedIcon: Icons.local_shipping,
        label: 'Auta',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.calendar,
        icon: Icons.calendar_month_outlined,
        selectedIcon: Icons.calendar_month,
        label: 'Kalend.',
      ),
    ],
  ),
  _RailSection(
    title: 'Rozliczenia',
    destinations: [
      _RailDestination(
        tabIndex: AppTabIndex.prices,
        icon: Icons.monetization_on_outlined,
        selectedIcon: Icons.monetization_on,
        label: 'Zakup',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.activePrices,
        icon: Icons.sell_outlined,
        selectedIcon: Icons.sell,
        label: 'Cennik',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.profit,
        icon: Icons.trending_up_outlined,
        selectedIcon: Icons.trending_up,
        label: 'Zysk',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.profitSummary,
        icon: Icons.analytics_outlined,
        selectedIcon: Icons.analytics,
        label: 'Zestaw.',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.pz,
        icon: Icons.receipt_long_outlined,
        selectedIcon: Icons.receipt_long,
        label: 'PZ',
      ),
    ],
  ),
  _RailSection(
    title: 'Narzędzia',
    destinations: [
      _RailDestination(
        tabIndex: AppTabIndex.sync,
        icon: Icons.sync_outlined,
        selectedIcon: Icons.sync,
        label: 'Arkusz',
      ),
    ],
  ),
];

/// Compact desktop navigation rail organized into logical sections with a
/// live MySQL sync indicator and settings shortcut pinned at the bottom.
class _GroupedNavigationRail extends StatelessWidget {
  const _GroupedNavigationRail({
    required this.selectedIndex,
    required this.showingSettings,
    required this.onSelectTab,
    required this.onOpenSettings,
  });

  final int? selectedIndex;
  final bool showingSettings;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: 84,
      color: scheme.surfaceContainerLow,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 10),
                      child: Tooltip(
                        message: 'APS Rozliczenia',
                        child: Container(
                          key: const ValueKey('sidebar_aps_logo'),
                          width: 58,
                          height: 52,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: scheme.brightness == Brightness.dark
                                ? Colors.white.withValues(alpha: 0.95)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: scheme.brightness == Brightness.dark
                                    ? 0.35
                                    : 0.7,
                              ),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Image.asset(
                            'assets/images/aps_logo.png',
                            fit: BoxFit.contain,
                            cacheWidth: 168,
                            filterQuality: FilterQuality.medium,
                            semanticLabel: 'APS Logo',
                          ),
                        ),
                      ),
                    ),
                    for (var s = 0; s < _railSections.length; s++) ...[
                      if (s > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          child: Divider(
                            height: 1,
                            color: scheme.outlineVariant.withValues(alpha: 0.7),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 4),
                        child: Text(
                          _railSections[s].title.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color:
                                scheme.onSurfaceVariant.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                      for (final dest in _railSections[s].destinations)
                        _RailItem(
                          destination: dest,
                          selected: selectedIndex == dest.tabIndex,
                          onTap: () => onSelectTab(dest.tabIndex),
                        ),
                    ],
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _SyncStatusIndicator(),
                          const SizedBox(height: 8),
                          showingSettings
                              ? IconButton.filled(
                                  tooltip: 'Ustawienia',
                                  onPressed: onOpenSettings,
                                  icon: const Icon(Icons.settings),
                                )
                              : IconButton.filledTonal(
                                  tooltip: 'Ustawienia',
                                  onPressed: onOpenSettings,
                                  icon: const Icon(Icons.settings_outlined),
                                ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _RailDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 54,
                  height: 30,
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.secondaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 21,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Discreet live indicator in the sidebar footer displaying MySQL sync state,
/// last synchronization time in its tooltip, and manual refresh on click.
class _SyncStatusIndicator extends StatelessWidget {
  const _SyncStatusIndicator();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final repo = TruckRepository.instance;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final isLoading = repo.isLoading;
        final hasError = repo.error != null;
        final syncedAt = repo.lastSyncedAt;

        final Color bgColor;
        final Color fgColor;
        final String tooltip;
        final Widget icon;

        if (isLoading) {
          bgColor = scheme.primaryContainer.withValues(alpha: 0.7);
          fgColor = scheme.onPrimaryContainer;
          tooltip = 'Synchronizacja z bazą MySQL...';
          icon = SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: fgColor,
            ),
          );
        } else if (hasError) {
          bgColor = scheme.errorContainer.withValues(alpha: 0.85);
          fgColor = scheme.onErrorContainer;
          tooltip = 'Błąd synchronizacji z bazą\nKliknij, aby ponowić (F5)';
          icon = Icon(Icons.cloud_off_outlined, size: 17, color: fgColor);
        } else if (syncedAt != null || repo.hasLoadedOnce) {
          bgColor = isDark
              ? const Color(0xFF143D22)
              : const Color(0xFFDDF5E4);
          fgColor = isDark
              ? const Color(0xFF81E09B)
              : const Color(0xFF146C2E);
          final timeLabel = syncedAt != null
              ? '\nOstatnia synchronizacja: ${AppFormatters.formatTimeHms(syncedAt)}'
              : '';
          tooltip =
              'Baza zsynchronizowana$timeLabel\nKliknij, aby odświeżyć (F5)';
          icon = Icon(Icons.cloud_done_outlined, size: 17, color: fgColor);
        } else {
          bgColor = scheme.surfaceContainerHighest.withValues(alpha: 0.75);
          fgColor = scheme.onSurfaceVariant;
          tooltip = 'Połączenie z bazą MySQL\nKliknij, aby odświeżyć (F5)';
          icon = Icon(Icons.cloud_queue_outlined, size: 17, color: fgColor);
        }

        return Tooltip(
          message: tooltip,
          child: Material(
            key: const ValueKey('sidebar_sync_indicator'),
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: isLoading ? null : () => repo.refresh(),
              child: SizedBox(
                width: 38,
                height: 30,
                child: Center(child: icon),
              ),
            ),
          ),
        );
      },
    );
  }
}
