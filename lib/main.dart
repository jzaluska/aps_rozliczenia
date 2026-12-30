import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'dialogs/add_truck.dart';
import 'dialogs/app_update_dialog.dart';
import 'dialogs/quick_jump_dialog.dart';
import 'pages/active_prices_page.dart';
import 'pages/panel.dart';
import 'pages/prices.dart';
import 'pages/profit_page.dart';
import 'pages/profit_summary_page.dart';
import 'pages/pz_page.dart';
import 'pages/settings_page.dart';
import 'pages/sledzik_page.dart';
import 'pages/sync_page.dart';
import 'pages/trucks.dart';
import 'services/app_update_service.dart';
import 'services/database_backup_service.dart';
import 'services/database_config_store.dart';
import 'services/sledzik_store.dart';
import 'services/supplier_settlement_store.dart';
import 'state/app_navigation.dart';
import 'state/app_settings.dart';
import 'state/pz_list_repository.dart';
import 'state/truck_repository.dart';
import 'utils/formatters.dart';
import 'widgets/expressive.dart';
import 'widgets/smooth_scroll_behavior.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettingsController.instance.load();
  await DatabaseConfigStore.instance.load();
  await SupplierSettlementStore.instance.load();
  await SledzikStore.instance.load();
  // Warm up MySQL shipments asynchronously, run daily JSON+CSV backup once
  // ready, and poll silently for external changes.
  unawaited(
    TruckRepository.instance.loadTrucks().then((_) {
      if (DatabaseConfigStore.instance.current.isConfigured &&
          TruckRepository.instance.hasLoadedOnce) {
        unawaited(
          DatabaseBackupService.instance
              .runDailyAutoBackupIfNeeded()
              .catchError((_) => null),
        );
      }
    }),
  );
  TruckRepository.instance.startBackgroundSync();
  // Wait 1 second after startup before querying Symfonia ODBC so startup and
  // primary MySQL warm-up finish cleanly without transient ODBC errors.
  unawaited(
    PzListRepository.instance.ensureLoaded(
      initialDelay: const Duration(seconds: 1),
    ),
  );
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

class _MyHomePageState extends State<MyHomePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // Lazily instantiate each tab once on first visit and keep it mounted in
  // IndexedStack so tab switching is instant with preserved scroll/filter state.
  final List<Widget?> _tabPages =
      List<Widget?>.filled(AppTabIndex.totalCount, null);

  late final AnimationController _tabTransitionController;
  late final Animation<double> _tabFadeAnimation;
  late final Animation<Offset> _tabSlideAnimation;
  int? _lastActiveTabIndex;
  Timer? _updateCheckTimer;
  bool _updateDialogShown = false;

  AppNavigationController get _nav =>
      widget.navigationController ?? AppNavigationController.instance;
  AppSettingsController get _settings =>
      widget.settingsController ?? AppSettingsController.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    _tabTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      value: 1.0,
    );
    final curved = CurvedAnimation(
      parent: _tabTransitionController,
      curve: Curves.easeOutCubic,
    );
    _tabFadeAnimation = Tween<double>(begin: 0.94, end: 1.0).animate(curved);
    _tabSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.008),
      end: Offset.zero,
    ).animate(curved);
    _lastActiveTabIndex = _nav.activeTabIndex;
    _scheduleStartupUpdateCheck();
  }

  void _scheduleStartupUpdateCheck() {
    if (!Platform.isWindows || Platform.environment['FLUTTER_TEST'] == 'true') {
      return;
    }
    _updateCheckTimer = Timer(const Duration(seconds: 3), () async {
      final updater = AppUpdateService.instance;
      await updater.loadPreferences();
      if (!mounted || !updater.autoCheckEnabled) return;
      final result = await updater.checkForUpdates(manual: false);
      if (!mounted || !result.hasUpdate || _updateDialogShown) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
      _updateDialogShown = true;
      await showAppDialog<bool>(
        context: context,
        builder: (_) => AppUpdateDialog(info: result.update!),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    TruckRepository.instance.setBackgroundSyncPaused(paused);
  }

  @override
  void dispose() {
    _updateCheckTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _tabTransitionController.dispose();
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

    if (isCtrlOnly &&
        (event.logicalKey == LogicalKeyboardKey.keyK ||
            event.physicalKey == PhysicalKeyboardKey.keyK)) {
      showAppDialog(
        context: context,
        builder: (_) => const QuickJumpDialog(),
      );
      return true;
    }

    if (isCtrlOnly &&
        (event.logicalKey == LogicalKeyboardKey.keyN ||
            event.physicalKey == PhysicalKeyboardKey.keyN)) {
      final active = _nav.activeTabIndex;
      if (active == AppTabIndex.panel || active == AppTabIndex.trucks) {
        showAppDialog(
          context: context,
          builder: (_) => const AddTruckDialog(),
        );
        return true;
      }
    }

    if (isCtrlOnly) {
      final targetTab = switch (event.logicalKey) {
        LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 =>
          AppTabIndex.panel,
        LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 =>
          AppTabIndex.trucks,
        LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 =>
          _settings.isArchivedSeason ? null : AppTabIndex.sledzik,
        LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 =>
          AppTabIndex.prices,
        LogicalKeyboardKey.digit5 || LogicalKeyboardKey.numpad5 =>
          AppTabIndex.activePrices,
        LogicalKeyboardKey.digit6 || LogicalKeyboardKey.numpad6 =>
          AppTabIndex.pz,
        LogicalKeyboardKey.digit7 || LogicalKeyboardKey.numpad7 =>
          AppTabIndex.profit,
        LogicalKeyboardKey.digit8 || LogicalKeyboardKey.numpad8 =>
          AppTabIndex.profitSummary,
        LogicalKeyboardKey.digit9 || LogicalKeyboardKey.numpad9 =>
          AppTabIndex.sync,
        _ => null,
      };
      if (targetTab != null) {
        _nav.selectTab(targetTab);
        return true;
      }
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
      AppTabIndex.panel => PanelWidget(
          settingsController: widget.settingsController,
        ),
      AppTabIndex.trucks => TrucksPage(
          settingsController: widget.settingsController,
        ),
      AppTabIndex.sledzik => const SledzikPage(),
      AppTabIndex.prices => TruckPricesPage(
          settingsController: widget.settingsController,
        ),
      AppTabIndex.activePrices => const ActivePricesPage(),
      AppTabIndex.pz => PzPage(
          settingsController: widget.settingsController,
        ),
      AppTabIndex.profit => const ProfitPage(),
      AppTabIndex.profitSummary => const ProfitSummaryPage(),
      AppTabIndex.sync => SyncPage(onOpenSettings: _nav.openSettings),
      AppTabIndex.settings =>
        SettingsPage(settingsController: widget.settingsController),
      _ => PanelWidget(
          settingsController: widget.settingsController,
        ),
    };
  }

  Widget _buildTabStack(int activeIndex) {
    _tabPages[activeIndex] ??= _createPage(activeIndex);
    if (_lastActiveTabIndex != activeIndex) {
      _lastActiveTabIndex = activeIndex;
      final disableAnimations =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disableAnimations) {
        _tabTransitionController.value = 1.0;
      } else {
        _tabTransitionController.forward(from: 0.0);
      }
    }

    final stack = IndexedStack(
      index: activeIndex,
      children: [
        for (final page in _tabPages) page ?? const SizedBox.shrink(),
      ],
    );

    return FadeTransition(
      opacity: _tabFadeAnimation,
      child: SlideTransition(
        position: _tabSlideAnimation,
        child: stack,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nav = _nav;
    final settings = _settings;

    return ListenableBuilder(
      listenable: Listenable.merge([nav, settings]),
      builder: (context, _) {
        final isArchived = settings.isArchivedSeason;
        if (isArchived) {
          _tabPages[AppTabIndex.sledzik] = null;
        }
        if (isArchived &&
            !nav.showingSettings &&
            nav.selectedIndex == AppTabIndex.sledzik) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _settings.isArchivedSeason &&
                !_nav.showingSettings &&
                _nav.selectedIndex == AppTabIndex.sledzik) {
              _nav.selectTab(AppTabIndex.panel);
            }
          });
        }

        final effectiveSelectedIndex =
            (isArchived && nav.selectedIndex == AppTabIndex.sledzik)
                ? AppTabIndex.panel
                : nav.selectedIndex;
        final effectiveActiveTabIndex = nav.showingSettings
            ? AppTabIndex.settings
            : effectiveSelectedIndex;

        return Scaffold(
          body: Row(
            children: [
              _GroupedNavigationRail(
                selectedIndex:
                    nav.showingSettings ? null : effectiveSelectedIndex,
                showingSettings: nav.showingSettings,
                showingSync:
                    !nav.showingSettings && effectiveSelectedIndex == AppTabIndex.sync,
                activeSeason: settings.activeSeason,
                isArchivedSeason: isArchived,
                onSelectTab: nav.selectTab,
                onOpenSync: nav.openSync,
                onOpenSettings: nav.openSettings,
              ),
              const VerticalDivider(thickness: 1, width: 1),
              Expanded(
                child: _buildTabStack(effectiveActiveTabIndex),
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
    this.tooltip,
  });

  final int tabIndex;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String? tooltip;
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
        tooltip: 'Panel główny (Ctrl+1)',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.trucks,
        icon: Icons.local_shipping_outlined,
        selectedIcon: Icons.local_shipping,
        label: 'Auta',
        tooltip: 'Baza aut (Ctrl+2)',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.sledzik,
        icon: Icons.travel_explore_outlined,
        selectedIcon: Icons.travel_explore,
        label: 'Śledzik',
        tooltip: 'Śledzik aut tureckich (Ctrl+3)',
      ),
    ],
  ),
  _RailSection(
    title: 'Ceny',
    destinations: [
      _RailDestination(
        tabIndex: AppTabIndex.prices,
        icon: Icons.monetization_on_outlined,
        selectedIcon: Icons.monetization_on,
        label: 'Zakup',
        tooltip: 'Zakup i kalkulacja cen (Ctrl+4)',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.activePrices,
        icon: Icons.sell_outlined,
        selectedIcon: Icons.sell,
        label: 'Cennik',
        tooltip: 'Cennik bieżący (Ctrl+5)',
      ),
    ],
  ),
  _RailSection(
    title: 'Wynik',
    destinations: [
      _RailDestination(
        tabIndex: AppTabIndex.pz,
        icon: Icons.receipt_long_outlined,
        selectedIcon: Icons.receipt_long,
        label: 'PZ',
        tooltip: 'Rozliczanie PZ — Symfonia (Ctrl+6)',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.profit,
        icon: Icons.trending_up_outlined,
        selectedIcon: Icons.trending_up,
        label: 'Zysk',
        tooltip: 'Kalkulator zysku (Ctrl+7)',
      ),
      _RailDestination(
        tabIndex: AppTabIndex.profitSummary,
        icon: Icons.analytics_outlined,
        selectedIcon: Icons.analytics,
        label: 'Zestaw.',
        tooltip: 'Zestawienie zysków (Ctrl+8)',
      ),
    ],
  ),
];

/// Compact desktop navigation rail organized into logical sections with a
/// live MySQL sync indicator and Arkusz + Ustawienia shortcuts pinned at the bottom.
class _GroupedNavigationRail extends StatelessWidget {
  const _GroupedNavigationRail({
    required this.selectedIndex,
    required this.showingSettings,
    required this.showingSync,
    required this.activeSeason,
    required this.isArchivedSeason,
    required this.onSelectTab,
    required this.onOpenSync,
    required this.onOpenSettings,
  });

  final int? selectedIndex;
  final bool showingSettings;
  final bool showingSync;
  final String activeSeason;
  final bool isArchivedSeason;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onOpenSync;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = AppSemanticColors.of(context);
    final seasonBg = isArchivedSeason
        ? sem.warningContainer
        : scheme.secondaryContainer.withValues(alpha: 0.78);
    final seasonFg =
        isArchivedSeason ? sem.onWarningContainer : scheme.onSecondaryContainer;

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
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Tooltip(
                        message: isArchivedSeason
                            ? 'Sezon archiwalny: $activeSeason (kliknij, aby zmienić)'
                            : 'Aktualny sezon: $activeSeason (kliknij, aby zmienić)',
                        child: Material(
                          key: const ValueKey('sidebar_season_badge'),
                          color: seasonBg,
                          borderRadius: BorderRadius.circular(10),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onOpenSettings,
                            child: Container(
                              width: 70,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 3,
                              ),
                              decoration: isArchivedSeason
                                  ? BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: seasonFg.withValues(alpha: 0.45),
                                      ),
                                    )
                                  : null,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isArchivedSeason) ...[
                                      Icon(
                                        Icons.inventory_2_outlined,
                                        size: 11,
                                        color: seasonFg,
                                      ),
                                      const SizedBox(width: 2),
                                    ],
                                    Text(
                                      activeSeason,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: seasonFg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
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
                        if (!isArchivedSeason ||
                            dest.tabIndex != AppTabIndex.sledzik)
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
                          _FooterRailIconButton(
                            buttonKey: const ValueKey(
                              'sidebar_sync_page_button',
                            ),
                            tooltip: 'Arkusz (Synchronizacja)',
                            selected: showingSync,
                            icon: Icons.sync_outlined,
                            selectedIcon: Icons.sync,
                            onPressed: onOpenSync,
                          ),
                          const SizedBox(height: 6),
                          ListenableBuilder(
                            listenable: AppUpdateService.instance,
                            builder: (context, _) {
                              final update =
                                  AppUpdateService.instance.availableUpdate;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  _FooterRailIconButton(
                                    tooltip: update != null
                                        ? 'Ustawienia (dostępna aktualizacja v${update.version})'
                                        : 'Ustawienia',
                                    selected: showingSettings,
                                    icon: Icons.settings_outlined,
                                    selectedIcon: Icons.settings,
                                    onPressed: onOpenSettings,
                                  ),
                                  if (update != null)
                                    Positioned(
                                      top: -1,
                                      right: -1,
                                      child: IgnorePointer(
                                        child: Container(
                                          key: const ValueKey(
                                            'sidebar_update_dot',
                                          ),
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerLow,
                                              width: 1.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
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

class _FooterRailIconButton extends StatelessWidget {
  const _FooterRailIconButton({
    this.buttonKey,
    required this.tooltip,
    required this.selected,
    required this.icon,
    required this.selectedIcon,
    required this.onPressed,
  });

  final Key? buttonKey;
  final String tooltip;
  final bool selected;
  final IconData icon;
  final IconData selectedIcon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final style = IconButton.styleFrom(
      fixedSize: const Size(38, 38),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
    );

    if (selected) {
      return IconButton.filled(
        key: buttonKey,
        tooltip: tooltip,
        style: style,
        onPressed: onPressed,
        icon: Icon(selectedIcon, size: 20),
      );
    }

    return IconButton.filledTonal(
      key: buttonKey,
      tooltip: tooltip,
      style: style,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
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

    final item = Padding(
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

    final tooltip = destination.tooltip;
    if (tooltip == null || tooltip.isEmpty) return item;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 450),
      child: item,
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
