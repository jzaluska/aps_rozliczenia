import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../dialogs/add_truck.dart';
import '../dialogs/show_truck.dart';
import '../models/truck.dart';
import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../widgets/calendar_widget.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import '../widgets/state_views.dart';
import '../widgets/truck_context_menu.dart';

/// Clickable summary card on the dashboard that displays a count and optionally
/// filters the shipment list on the left.
class InfoCard extends StatelessWidget {
  const InfoCard({
    required this.title,
    required this.count,
    required this.containerColor,
    required this.onContainerColor,
    required this.icon,
    this.isSelected = false,
    this.inlineLayout = false,
    this.compact = false,
    this.onTap,
    super.key,
  });

  final String title;
  final int count;
  final Color containerColor;
  final Color onContainerColor;
  final IconData icon;
  final bool isSelected;
  final bool inlineLayout;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(isSelected ? 12 : (compact ? 14 : 18));

    final countWidget = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: Text(
        '$count',
        key: ValueKey(count),
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: onContainerColor,
              fontWeight: FontWeight.w800,
              height: 1.05,
            ),
      ),
    );

    return Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: containerColor,
          borderRadius: radius,
          border: Border.all(
            color: isSelected ? scheme.primary : Colors.transparent,
            width: 2.5,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: inlineLayout
                  ? (compact
                      ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
                      : const EdgeInsets.symmetric(horizontal: 14, vertical: 8))
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: inlineLayout
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 18, color: onContainerColor),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            title,
                            maxLines: compact ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: onContainerColor,
                                  fontWeight: FontWeight.w700,
                                  height: 1.15,
                                ),
                          ),
                        ),
                        SizedBox(width: compact ? 8 : 10),
                        countWidget,
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 17, color: onContainerColor),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                      color: onContainerColor,
                                      fontWeight: FontWeight.w600,
                                      height: 1.2,
                                    ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        countWidget,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _DashboardFilter {
  all,
  inTransit,
  missingDocs,
  missingTransportInvoice,
  readyInTransit,
}

/// Main desktop dashboard showing active shipments, status KPI cards, and calendar.
class PanelWidget extends StatefulWidget {
  const PanelWidget({
    super.key,
    this.settingsController,
  });

  final AppSettingsController? settingsController;

  @override
  State<PanelWidget> createState() => _PanelWidgetState();
}

class _PanelWidgetState extends State<PanelWidget> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  String _searchQuery = '';
  _DashboardFilter _filter = _DashboardFilter.all;
  double? _dragSplitRatio;
  bool _isDividerHovered = false;
  bool _isDraggingDivider = false;

  List<Truck>? _cachedKpiTrucks;
  ({int autaWDrodze, int brakDokumentow, int brakFvZaTransport, int gotoweWDrodze})?
      _cachedKpis;

  List<Truck>? _cachedFilterTrucks;
  _DashboardFilter? _cachedFilter;
  String? _cachedQuery;
  List<Truck> _cachedVisibleTrucks = const [];

  @override
  void initState() {
    super.initState();
    TruckRepository.instance.loadTrucks();
    AppNavigationController.instance.registerTabActions(
      AppTabIndex.panel,
      onFocusSearch: () {
        if (!mounted) return;
        _searchFocusNode.requestFocus();
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      },
      onRefresh: () {
        if (mounted) TruckRepository.instance.refresh();
      },
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    AppNavigationController.instance.unregisterTabActions(AppTabIndex.panel);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchInputChanged(String value) {
    _searchDebounce?.cancel();
    if (value.isEmpty || TruckRepository.instance.trucks.length <= 60) {
      if (_searchQuery != value) {
        setState(() => _searchQuery = value);
      } else {
        setState(() {});
      }
      return;
    }
    setState(() {});
    _searchDebounce = Timer(const Duration(milliseconds: 140), () {
      if (mounted && _searchQuery != value) {
        setState(() => _searchQuery = value);
      }
    });
  }

  void _toggleFilter(_DashboardFilter target) {
    setState(() {
      _filter = _filter == target ? _DashboardFilter.all : target;
    });
  }

  ({int autaWDrodze, int brakDokumentow, int brakFvZaTransport, int gotoweWDrodze})
      _computeKpis(List<Truck> trucks) {
    if (_cachedKpis != null && identical(_cachedKpiTrucks, trucks)) {
      return _cachedKpis!;
    }
    int autaWDrodze = 0;
    int brakDokumentow = 0;
    int brakFvZaTransport = 0;
    int gotoweWDrodze = 0;

    for (final t in trucks) {
      if (t.isArrivedAwaitingAgencyDocs) continue;
      switch (t.status) {
        case TruckStatus.missingDocs:
          autaWDrodze++;
          brakDokumentow++;
        case TruckStatus.missingTransportInvoice:
          autaWDrodze++;
          brakFvZaTransport++;
        case TruckStatus.readyInTransit:
          autaWDrodze++;
          gotoweWDrodze++;
        case TruckStatus.completed:
        case TruckStatus.cancelled:
          break;
      }
    }

    _cachedKpiTrucks = trucks;
    _cachedKpis = (
      autaWDrodze: autaWDrodze,
      brakDokumentow: brakDokumentow,
      brakFvZaTransport: brakFvZaTransport,
      gotoweWDrodze: gotoweWDrodze,
    );
    return _cachedKpis!;
  }

  List<Truck> _applyFilters(List<Truck> trucks) {
    if (identical(_cachedFilterTrucks, trucks) &&
        _cachedFilter == _filter &&
        _cachedQuery == _searchQuery) {
      return _cachedVisibleTrucks;
    }

    final q = _searchQuery.trim().toLowerCase();
    final filtered = trucks.where((t) {
      final matchesStatus = switch (_filter) {
        _DashboardFilter.all => true,
        _DashboardFilter.inTransit =>
          t.isInTransit && !t.isArrivedAwaitingAgencyDocs,
        _DashboardFilter.missingDocs => t.status == TruckStatus.missingDocs,
        _DashboardFilter.missingTransportInvoice =>
          t.status == TruckStatus.missingTransportInvoice,
        _DashboardFilter.readyInTransit =>
          t.status == TruckStatus.readyInTransit &&
              !t.isArrivedAwaitingAgencyDocs,
      };
      if (!matchesStatus) return false;
      if (q.isEmpty) return true;

      return t.matchesSearch(q);
    }).toList();

    _cachedFilterTrucks = trucks;
    _cachedFilter = _filter;
    _cachedQuery = _searchQuery;
    _cachedVisibleTrucks = filtered;
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final sem = AppSemanticColors.of(context);
    final repo = TruckRepository.instance;
    final settings = widget.settingsController ?? AppSettingsController.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([repo, settings]),
      builder: (context, _) {
        final trucks = repo.trucks;
        final kpis = _computeKpis(trucks);
        final autaWDrodze = kpis.autaWDrodze;
        final brakDokumentow = kpis.brakDokumentow;
        final brakFvZaTransport = kpis.brakFvZaTransport;
        final gotoweWDrodze = kpis.gotoweWDrodze;

        final visibleTrucks = _applyFilters(trucks);
        final splitRatio = _dragSplitRatio ?? settings.panelSplitRatio;
        final isArchived = settings.isArchivedSeason;

        final leftColumn = Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText:
                          'Szukaj auta, nr rej., dostawcy lub towaru...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Wyczyść',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchDebounce?.cancel();
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                    ),
                    onChanged: _onSearchInputChanged,
                  ),
                ),
                const SizedBox(width: 8),
                if (!isArchived) ...[
                  Tooltip(
                    message:
                        'Aktywny sezon rozliczeniowy (kliknij, aby zmienić w Ustawieniach)',
                    child: ActionChip(
                      key: const ValueKey('panel_active_season_badge'),
                      avatar: Icon(
                        Icons.date_range_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                      label: Text(
                        'Sezon ${settings.activeSeason}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          AppNavigationController.instance.openSettings(),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                IconButton.filledTonal(
                  tooltip: 'Odśwież (F5)',
                  onPressed: repo.isLoading ? null : () => repo.refresh(),
                  icon: repo.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () {
                    showAppDialog(
                      context: context,
                      builder: (_) => const AddTruckDialog(),
                    );
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Dodaj'),
                ),
              ],
            ),
            if (_filter != _DashboardFilter.all) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  label: Text('Filtr aktywny (${visibleTrucks.length})'),
                  onDeleted: () =>
                      setState(() => _filter = _DashboardFilter.all),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: _buildTruckList(context, scheme, repo, visibleTrucks),
            ),
          ],
        );

        return Padding(
          padding: const EdgeInsets.all(20),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const handleWidth = 18.0;
              final totalWidth = constraints.maxWidth;
              final totalHeight = constraints.maxHeight;
              final displayAppointments = totalHeight >= 860 ? 4 : 3;

              final rightColumn = Column(
                children: [
                  Row(
                    children: [
                      InfoCard(
                        title: 'Auta w drodze',
                        count: autaWDrodze,
                        icon: Icons.local_shipping_outlined,
                        containerColor: scheme.primaryContainer,
                        onContainerColor: scheme.onPrimaryContainer,
                        isSelected: _filter == _DashboardFilter.inTransit,
                        inlineLayout: true,
                        compact: true,
                        onTap: () => _toggleFilter(_DashboardFilter.inTransit),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InfoCard(
                          title: 'Brak FV za transport',
                          count: brakFvZaTransport,
                          icon: TruckStatus.missingTransportInvoice.icon,
                          containerColor: TruckStatus.missingTransportInvoice
                              .containerColor(scheme),
                          onContainerColor: TruckStatus.missingTransportInvoice
                              .onContainerColor(scheme),
                          isSelected:
                              _filter == _DashboardFilter.missingTransportInvoice,
                          inlineLayout: true,
                          compact: true,
                          onTap: () => _toggleFilter(
                            _DashboardFilter.missingTransportInvoice,
                          ),
                        ),
                        const SizedBox(width: 6),
                        InfoCard(
                          title: 'Niewysłane dokumenty',
                          count: brakDokumentow,
                          icon: TruckStatus.missingDocs.icon,
                          containerColor:
                              TruckStatus.missingDocs.containerColor(scheme),
                          onContainerColor:
                              TruckStatus.missingDocs.onContainerColor(scheme),
                          isSelected: _filter == _DashboardFilter.missingDocs,
                          inlineLayout: true,
                          compact: true,
                          onTap: () =>
                              _toggleFilter(_DashboardFilter.missingDocs),
                        ),
                        const SizedBox(width: 6),
                        InfoCard(
                          title: 'Gotowe, w drodze',
                          count: gotoweWDrodze,
                          icon: TruckStatus.readyInTransit.icon,
                          containerColor:
                              TruckStatus.readyInTransit.containerColor(scheme),
                          onContainerColor: TruckStatus.readyInTransit
                              .onContainerColor(scheme),
                          isSelected:
                              _filter == _DashboardFilter.readyInTransit,
                          inlineLayout: true,
                          compact: true,
                          onTap: () =>
                              _toggleFilter(_DashboardFilter.readyInTransit),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      elevation: 2,
                      margin: EdgeInsets.zero,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(20)),
                      ),
                      child: CalendarWidget(
                        appointmentDisplayCount: displayAppointments,
                        settingsController: widget.settingsController,
                      ),
                    ),
                  ),
                ],
              );

              final usableWidth =
                  (totalWidth - handleWidth).clamp(200.0, double.infinity);
              final leftWidth = usableWidth * splitRatio;
              final rightWidth = usableWidth - leftWidth;

              final mainColumns = Row(
                children: [
                  SizedBox(width: leftWidth, child: leftColumn),
                  _PanelSplitHandle(
                    key: const ValueKey('panel_split_handle'),
                    width: handleWidth,
                    isActive: _isDividerHovered || _isDraggingDivider,
                    onHoverChanged: (hovered) {
                      if (_isDividerHovered != hovered) {
                        setState(() => _isDividerHovered = hovered);
                      }
                    },
                    onDragStart: () {
                      setState(() {
                        _isDraggingDivider = true;
                        _dragSplitRatio = settings.panelSplitRatio;
                      });
                    },
                    onDragUpdate: (dx) {
                      if (usableWidth <= 0) return;
                      final current =
                          _dragSplitRatio ?? settings.panelSplitRatio;
                      final next = (current + dx / usableWidth).clamp(
                        AppSettingsController.minPanelSplitRatio,
                        AppSettingsController.maxPanelSplitRatio,
                      );
                      setState(() => _dragSplitRatio = next);
                    },
                    onDragEnd: () {
                      final finalRatio = _dragSplitRatio;
                      setState(() {
                        _isDraggingDivider = false;
                        _dragSplitRatio = null;
                      });
                      if (finalRatio != null) {
                        settings.setPanelSplitRatio(finalRatio);
                      }
                    },
                    onReset: () {
                      setState(() {
                        _isDraggingDivider = false;
                        _dragSplitRatio = null;
                      });
                      settings.setPanelSplitRatio(
                        AppSettingsController.defaultPanelSplitRatio,
                      );
                    },
                  ),
                  SizedBox(width: rightWidth, child: rightColumn),
                ],
              );

              if (!isArchived) return mainColumns;

              final warnBg = sem.warningContainer;
              final warnFg = sem.onWarningContainer;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    key: const ValueKey('panel_archived_season_banner'),
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: warnBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: warnFg.withValues(alpha: 0.35),
                        width: 1.5,
                      ),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: warnFg.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                Icons.inventory_2_rounded,
                                color: warnFg,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'SEZON ARCHIWALNY: ${settings.activeSeason} (ZAKOŃCZONY)',
                                    style: textTheme.titleSmall?.copyWith(
                                      color: warnFg,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Przeglądasz dane zakończonego sezonu. Aktualny sezon to ${settings.latestSeason}.',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: warnFg.withValues(alpha: 0.9),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  AppNavigationController.instance.openSettings(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: warnFg,
                                side: BorderSide(
                                  color: warnFg.withValues(alpha: 0.45),
                                ),
                              ),
                              icon: const Icon(Icons.settings_outlined, size: 17),
                              label: const Text('Ustawienia sezonu'),
                            ),
                            FilledButton.icon(
                              onPressed: () {
                                if (widget.settingsController != null) {
                                  widget.settingsController!.setActiveSeason(
                                    settings.latestSeason,
                                  );
                                } else {
                                  TruckRepository.instance.switchSeason(
                                    settings.latestSeason,
                                  );
                                }
                              },
                              icon: const Icon(
                                Icons.fast_forward_rounded,
                                size: 18,
                              ),
                              label: Text('Wróć do ${settings.latestSeason}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: mainColumns),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildTruckList(
    BuildContext context,
    ColorScheme scheme,
    TruckRepository repo,
    List<Truck> visibleTrucks,
  ) {
    if (repo.isLoading && !repo.hasLoadedOnce) {
      return const Center(child: CircularProgressIndicator());
    }

    if (repo.error != null && repo.trucks.isEmpty) {
      return DatabaseErrorView(
        message: repo.error!,
        selectableMessage: true,
        onRetry: () => repo.refresh(),
      );
    }

    if (visibleTrucks.isEmpty) {
      final hasFilter = _searchQuery.isNotEmpty || _filter != _DashboardFilter.all;
      return EmptyStateView(
        icon: Icons.inbox_outlined,
        title: 'Brak aut do wyświetlenia',
        action: hasFilter
            ? FilledButton.tonalIcon(
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                    _filter = _DashboardFilter.all;
                  });
                },
                icon: const Icon(Icons.filter_alt_off_outlined),
                label: const Text('Pokaż wszystkie'),
              )
            : null,
      );
    }

    return ListView.separated(
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      itemCount: visibleTrucks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final truck = visibleTrucks[index];
        final status = truck.status;
        final isCancelled = truck.anulowane;
        final isDark = scheme.brightness == Brightness.dark;
        final radius = segmentedItemRadius(index, visibleTrucks.length);
        final plate = truck.nrRejAuta.trim();
        final mutedText = scheme.onSurfaceVariant.withValues(alpha: 0.72);
        final rowBg = isCancelled
            ? (isDark
                ? const Color(0xFF26282C)
                : const Color(0xFFECEEF1))
            : scheme.surfaceContainerLow;

        return TruckContextMenuRegion(
          truck: truck,
          showEdit: false,
          child: Material(
            color: rowBg,
            shape: RoundedRectangleBorder(borderRadius: radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
            onTap: () {
              showAppDialog(
                context: context,
                builder: (_) => ShowTruckDialog(truckId: truck.id),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Tooltip(
                    message: truck.visualStatusLabel,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: truck.visualStatusContainerColor(scheme),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        truck.visualStatusIcon,
                        size: 20,
                        color: truck.visualStatusOnContainerColor(scheme),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: truck.id,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: isCancelled ? mutedText : null,
                                            decoration: isCancelled
                                                ? TextDecoration.lineThrough
                                                : null,
                                            decorationColor: mutedText,
                                          ),
                                    ),
                                    if (truck.dostawca.isNotEmpty)
                                      TextSpan(
                                        text: '  •  ${truck.dostawca}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              color: isCancelled
                                                  ? scheme.onSurfaceVariant
                                                      .withValues(alpha: 0.58)
                                                  : scheme.onSurfaceVariant,
                                            ),
                                      ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (isCancelled) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: status.containerColor(scheme),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Anulowane',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: status.onContainerColor(scheme),
                                  ),
                                ),
                              ),
                            ],
                            if (truck.dataRozladunku != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest
                                      .withValues(alpha: isCancelled ? 0.65 : 1),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  AppFormatters.formatDate(truck.dataRozladunku),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: isCancelled
                                        ? scheme.onSurfaceVariant
                                            .withValues(alpha: 0.65)
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Opacity(
                          opacity: isCancelled ? 0.5 : 1.0,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final maxIconsWidth =
                                  (constraints.maxWidth * 0.45).clamp(40.0, 185.0);
                              return Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: plate.isNotEmpty
                                          ? Tooltip(
                                              message: plate,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: scheme.surfaceContainerHighest,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                    color: scheme.outlineVariant
                                                        .withValues(alpha: 0.9),
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.directions_car_outlined,
                                                      size: 14,
                                                      color: isCancelled
                                                          ? scheme.onSurfaceVariant
                                                          : scheme.primary,
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Flexible(
                                                      child: Text(
                                                        plate,
                                                        maxLines: 1,
                                                        overflow:
                                                            TextOverflow.ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          letterSpacing: 0.25,
                                                          color: isCancelled
                                                              ? scheme
                                                                  .onSurfaceVariant
                                                              : scheme.onSurface,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            )
                                          : Text(
                                              'Brak nr rejestracyjnego',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: scheme.onSurfaceVariant
                                                        .withValues(alpha: 0.7),
                                                    fontStyle: FontStyle.italic,
                                                  ),
                                            ),
                                    ),
                                  ),
                                  if (truck.goods.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    ConstrainedBox(
                                      constraints:
                                          BoxConstraints(maxWidth: maxIconsWidth),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: TruckProduceIconsRow(
                                          goods: truck.goods,
                                          iconSize: 22,
                                          spacing: 4,
                                          maxIcons: 4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right,
                    color: scheme.onSurfaceVariant
                        .withValues(alpha: isCancelled ? 0.45 : 1.0),
                  ),
                ],
              ),
            ),
          ),
        ),
        );
      },
    );
  }
}

class _PanelSplitHandle extends StatelessWidget {
  const _PanelSplitHandle({
    super.key,
    required this.width,
    required this.isActive,
    required this.onHoverChanged,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onReset,
  });

  final double width;
  final bool isActive;
  final ValueChanged<bool> onHoverChanged;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Przeciągnij, aby zmienić szerokość (dwuklik resetuje)',
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => onHoverChanged(true),
        onExit: (_) => onHoverChanged(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => onDragStart(),
          onHorizontalDragUpdate: (details) => onDragUpdate(details.delta.dx),
          onHorizontalDragEnd: (_) => onDragEnd(),
          onHorizontalDragCancel: onDragEnd,
          onDoubleTap: onReset,
          child: SizedBox(
            width: width,
            height: double.infinity,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                width: isActive ? 4 : 3,
                height: isActive ? 54 : 34,
                decoration: BoxDecoration(
                  color: isActive
                      ? scheme.primary.withValues(alpha: 0.72)
                      : scheme.outlineVariant.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
