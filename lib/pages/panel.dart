import 'package:material_ui/material_ui.dart';

import '../dialogs/add_truck.dart';
import '../dialogs/show_truck.dart';
import '../models/truck.dart';
import '../state/app_navigation.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../widgets/calendar_widget.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import '../widgets/state_views.dart';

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
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(isSelected ? 12 : 18);

    final countWidget = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: Text(
        '$count',
        key: ValueKey(count),
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: onContainerColor,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
      ),
    );

    return Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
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
                  ? const EdgeInsets.symmetric(horizontal: 18, vertical: 15)
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: inlineLayout
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 20, color: onContainerColor),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: onContainerColor,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(width: 12),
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
  const PanelWidget({super.key});

  @override
  State<PanelWidget> createState() => _PanelWidgetState();
}

class _PanelWidgetState extends State<PanelWidget> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  _DashboardFilter _filter = _DashboardFilter.all;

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
    AppNavigationController.instance.unregisterTabActions(AppTabIndex.panel);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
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
        _DashboardFilter.inTransit => t.isInTransit,
        _DashboardFilter.missingDocs => t.status == TruckStatus.missingDocs,
        _DashboardFilter.missingTransportInvoice =>
          t.status == TruckStatus.missingTransportInvoice,
        _DashboardFilter.readyInTransit => t.status == TruckStatus.readyInTransit,
      };
      if (!matchesStatus) return false;
      if (q.isEmpty) return true;

      return t.id.toLowerCase().contains(q) ||
          t.nrRejAuta.toLowerCase().contains(q) ||
          t.dostawca.toLowerCase().contains(q) ||
          t.goodsSummary.toLowerCase().contains(q);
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
    final repo = TruckRepository.instance;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final trucks = repo.trucks;
        final kpis = _computeKpis(trucks);
        final autaWDrodze = kpis.autaWDrodze;
        final brakDokumentow = kpis.brakDokumentow;
        final brakFvZaTransport = kpis.brakFvZaTransport;
        final gotoweWDrodze = kpis.gotoweWDrodze;

        final visibleTrucks = _applyFilters(trucks);

        return Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              // Left column: searchable shipment list
              Expanded(
                flex: 5,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            focusNode: _searchFocusNode,
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Szukaj auta, nr rej., dostawcy lub towaru...',
                              prefixIcon: const Icon(Icons.search, size: 20),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Wyczyść',
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    )
                                  : null,
                            ),
                            onChanged: (v) => setState(() => _searchQuery = v),
                          ),
                        ),
                        const SizedBox(width: 8),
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
                            showDialog(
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
                          onDeleted: () => setState(() => _filter = _DashboardFilter.all),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Expanded(
                      child: _buildTruckList(context, scheme, repo, visibleTrucks),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              // Right column: KPI cards + unloading calendar
              Expanded(
                flex: 6,
                child: Column(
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
                          onTap: () => _toggleFilter(_DashboardFilter.inTransit),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InfoCard(
                            title: 'Brak FV za transport',
                            count: brakFvZaTransport,
                            icon: TruckStatus.missingTransportInvoice.icon,
                            containerColor:
                                TruckStatus.missingTransportInvoice.containerColor(scheme),
                            onContainerColor:
                                TruckStatus.missingTransportInvoice.onContainerColor(scheme),
                            isSelected:
                                _filter == _DashboardFilter.missingTransportInvoice,
                            onTap: () =>
                                _toggleFilter(_DashboardFilter.missingTransportInvoice),
                          ),
                          const SizedBox(width: 10),
                          InfoCard(
                            title: 'Niewysłane dokumenty',
                            count: brakDokumentow,
                            icon: TruckStatus.missingDocs.icon,
                            containerColor: TruckStatus.missingDocs.containerColor(scheme),
                            onContainerColor:
                                TruckStatus.missingDocs.onContainerColor(scheme),
                            isSelected: _filter == _DashboardFilter.missingDocs,
                            onTap: () => _toggleFilter(_DashboardFilter.missingDocs),
                          ),
                          const SizedBox(width: 10),
                          InfoCard(
                            title: 'Gotowe, w drodze',
                            count: gotoweWDrodze,
                            icon: TruckStatus.readyInTransit.icon,
                            containerColor:
                                TruckStatus.readyInTransit.containerColor(scheme),
                            onContainerColor:
                                TruckStatus.readyInTransit.onContainerColor(scheme),
                            isSelected: _filter == _DashboardFilter.readyInTransit,
                            onTap: () => _toggleFilter(_DashboardFilter.readyInTransit),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Expanded(
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        elevation: 2,
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                        ),
                        child: CalendarWidget(appointmentDisplayCount: 3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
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

        return Material(
          color: rowBg,
          shape: RoundedRectangleBorder(borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              showDialog(
                context: context,
                builder: (_) => ShowTruckDialog(truckId: truck.id),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Tooltip(
                    message: status.label,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: status.containerColor(scheme),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        status.icon,
                        size: 20,
                        color: status.onContainerColor(scheme),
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
        );
      },
    );
  }
}
