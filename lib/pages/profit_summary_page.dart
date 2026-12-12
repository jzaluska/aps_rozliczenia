import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../state/app_navigation.dart';
import '../state/pz_list_repository.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/profit_calculator.dart';
import '../utils/profit_summary.dart';
import '../utils/pz_calculator.dart';
import '../widgets/produce_icon.dart';
import '../widgets/state_views.dart';

enum _SummaryViewMode { trucks, bySupplier, byProduct, byMonth }

/// Read-only analytical Profit Summary page ("Zestawienie zysków").
///
/// Focuses strictly on profit figures per truck, product, supplier, and month
/// without distracting operational fields (weight, packages, plates) or action
/// buttons ("Rozlicz", "Szczegóły auta"). Month, supplier, and product filters
/// can be toggled independently or combined freely, and an optional
/// "Tylko nierozliczone" toggle highlights trucks still missing selling prices.
class ProfitSummaryPage extends StatefulWidget {
  const ProfitSummaryPage({
    super.key,
    this.trucksOverride,
  });

  /// Optional truck list override used by widget tests.
  final List<Truck>? trucksOverride;

  @override
  State<ProfitSummaryPage> createState() => _ProfitSummaryPageState();
}

class _ProfitSummaryPageState extends State<ProfitSummaryPage> {
  final Set<ProfitMonthKey> _selectedMonths = {};
  final Set<String> _selectedSuppliers = {};
  final Set<String> _selectedProducts = {};

  ProfitSummarySort _sort = ProfitSummarySort.truckDesc;
  _SummaryViewMode _viewMode = _SummaryViewMode.trucks;
  bool _onlyUnsettled = false;

  // Memoization cache for buildProfitSummaryReport + unsettled truck list.
  List<Truck>? _memoTrucks;
  Set<ProfitMonthKey> _memoMonths = const {};
  Set<String> _memoSuppliers = const {};
  Set<String> _memoProducts = const {};
  ProfitSummarySort? _memoSort;
  ProfitSummaryReport? _memoReport;
  List<Truck> _memoUnsettledTrucks = const [];

  @override
  void initState() {
    super.initState();
    if (widget.trucksOverride == null) {
      TruckRepository.instance.loadTrucks();
    }
    AppNavigationController.instance.registerTabActions(
      AppTabIndex.profitSummary,
      onRefresh: () {
        if (mounted && widget.trucksOverride == null) {
          TruckRepository.instance.refresh();
        }
      },
    );
  }

  @override
  void dispose() {
    AppNavigationController.instance
        .unregisterTabActions(AppTabIndex.profitSummary);
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _selectedMonths.isNotEmpty ||
      _selectedSuppliers.isNotEmpty ||
      _selectedProducts.isNotEmpty ||
      _onlyUnsettled;

  void _clearAllFilters() {
    setState(() {
      _selectedMonths.clear();
      _selectedSuppliers.clear();
      _selectedProducts.clear();
      _onlyUnsettled = false;
    });
  }

  ({ProfitSummaryReport report, List<Truck> unsettledTrucks}) _computeMemoized(
    List<Truck> sourceTrucks,
  ) {
    final cacheHit = _memoReport != null &&
        identical(_memoTrucks, sourceTrucks) &&
        _memoSort == _sort &&
        setEquals(_memoMonths, _selectedMonths) &&
        setEquals(_memoSuppliers, _selectedSuppliers) &&
        setEquals(_memoProducts, _selectedProducts);

    if (cacheHit) {
      return (report: _memoReport!, unsettledTrucks: _memoUnsettledTrucks);
    }

    final report = buildProfitSummaryReport(
      trucks: sourceTrucks,
      selectedMonths: _selectedMonths,
      selectedSupplierKeys: _selectedSuppliers,
      selectedProductKeys: _selectedProducts,
      sort: _sort,
    );

    final unsettled = <Truck>[];
    for (final truck in sourceTrucks) {
      if (truck.anulowane || !AppFormatters.isTruckUnsettled(truck)) continue;

      if (_selectedMonths.isNotEmpty) {
        final date = resolveTruckProfitDate(truck)?.toLocal();
        final mk =
            date != null ? ProfitMonthKey(date.year, date.month) : null;
        if (mk == null || !_selectedMonths.contains(mk)) continue;
      }

      if (_selectedSuppliers.isNotEmpty) {
        final supLabel =
            formatProfitFilterLabel(truck.dostawca, fallback: 'Brak dostawcy');
        if (!_selectedSuppliers.contains(normalizeProfitFilterKey(supLabel))) {
          continue;
        }
      }

      if (_selectedProducts.isNotEmpty) {
        final matchesAnyProduct = truck.goods.any((g) {
          final prodLabel =
              formatProfitFilterLabel(g.towar, fallback: 'Inny towar');
          return _selectedProducts
              .contains(normalizeProfitFilterKey(prodLabel));
        });
        if (!matchesAnyProduct) continue;
      }

      unsettled.add(truck);
    }
    unsettled.sort((a, b) => compareTruckIdsDesc(a.id, b.id));

    _memoTrucks = sourceTrucks;
    _memoMonths = Set<ProfitMonthKey>.of(_selectedMonths);
    _memoSuppliers = Set<String>.of(_selectedSuppliers);
    _memoProducts = Set<String>.of(_selectedProducts);
    _memoSort = _sort;
    _memoReport = report;
    _memoUnsettledTrucks = unsettled;

    return (report: report, unsettledTrucks: unsettled);
  }

  Future<void> _openMultiSelectDialog<T>({
    required String title,
    required IconData icon,
    required List<({T value, String label, int? count})> options,
    required Set<T> currentSelection,
    required ValueChanged<Set<T>> onApply,
  }) async {
    final result = await showDialog<Set<T>>(
      context: context,
      builder: (context) => _MultiSelectFilterDialog<T>(
        title: title,
        icon: icon,
        options: options,
        initialSelection: currentSelection,
      ),
    );
    if (result != null && mounted) {
      onApply(result);
    }
  }

  String _filterButtonLabel({
    required String prefix,
    required String allLabel,
    required int selectedCount,
    required String? singleSelectedLabel,
  }) {
    if (selectedCount == 0) return '$prefix: $allLabel';
    if (selectedCount == 1 && singleSelectedLabel != null) {
      return '$prefix: $singleSelectedLabel';
    }
    return '$prefix ($selectedCount)';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final sourceTrucks = widget.trucksOverride ?? repo.trucks;
        final computed = _computeMemoized(sourceTrucks);
        final report = computed.report;
        final unsettledTrucks = computed.unsettledTrucks;

        final supplierLabelByKey = {
          for (final o in report.availableSuppliers) o.key: o.label,
        };
        final productLabelByKey = {
          for (final o in report.availableProducts) o.key: o.label,
        };

        return Column(
          children: [
            _buildHeaderAndFilters(
              context: context,
              scheme: scheme,
              repo: repo,
              report: report,
              unsettledCount: unsettledTrucks.length,
              supplierLabelByKey: supplierLabelByKey,
              productLabelByKey: productLabelByKey,
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: _buildBody(
                context: context,
                scheme: scheme,
                repo: repo,
                report: report,
                unsettledTrucks: unsettledTrucks,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeaderAndFilters({
    required BuildContext context,
    required ColorScheme scheme,
    required TruckRepository repo,
    required ProfitSummaryReport report,
    required int unsettledCount,
    required Map<String, String> supplierLabelByKey,
    required Map<String, String> productLabelByKey,
  }) {
    final monthSingleLabel =
        _selectedMonths.length == 1 ? _selectedMonths.first.label : null;
    final supplierSingleLabel = _selectedSuppliers.length == 1
        ? supplierLabelByKey[_selectedSuppliers.first]
        : null;
    final productSingleLabel = _selectedProducts.length == 1
        ? productLabelByKey[_selectedProducts.first]
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top title bar
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.analytics_rounded,
                  color: scheme.onPrimaryContainer,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Zestawienie zysków',
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'Przegląd i analiza zysków na autach, dostawcach, towarach i miesiącach',
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Odśwież (F5)',
                onPressed: widget.trucksOverride != null || repo.isLoading
                    ? null
                    : () => repo.refresh(),
                icon: repo.isLoading && widget.trucksOverride == null
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Filter & view bar
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Independent Month filter
              _FilterTriggerButton(
                icon: Icons.calendar_month_outlined,
                label: _filterButtonLabel(
                  prefix: 'Miesiąc',
                  allLabel: 'Wszystkie',
                  selectedCount: _selectedMonths.length,
                  singleSelectedLabel: monthSingleLabel,
                ),
                isActive: _selectedMonths.isNotEmpty,
                onPressed: report.availableMonths.isEmpty
                    ? null
                    : () => _openMultiSelectDialog<ProfitMonthKey>(
                          title: 'Filtruj miesiące',
                          icon: Icons.calendar_month_outlined,
                          options: [
                            for (final m in report.availableMonths)
                              (value: m, label: m.label, count: null),
                          ],
                          currentSelection: _selectedMonths,
                          onApply: (next) => setState(() {
                            _selectedMonths
                              ..clear()
                              ..addAll(next);
                          }),
                        ),
              ),

              // Independent Supplier filter
              _FilterTriggerButton(
                icon: Icons.business_outlined,
                label: _filterButtonLabel(
                  prefix: 'Dostawca',
                  allLabel: 'Wszyscy',
                  selectedCount: _selectedSuppliers.length,
                  singleSelectedLabel: supplierSingleLabel,
                ),
                isActive: _selectedSuppliers.isNotEmpty,
                onPressed: report.availableSuppliers.isEmpty
                    ? null
                    : () => _openMultiSelectDialog<String>(
                          title: 'Filtruj dostawców',
                          icon: Icons.business_outlined,
                          options: [
                            for (final s in report.availableSuppliers)
                              (value: s.key, label: s.label, count: s.count),
                          ],
                          currentSelection: _selectedSuppliers,
                          onApply: (next) => setState(() {
                            _selectedSuppliers
                              ..clear()
                              ..addAll(next);
                          }),
                        ),
              ),

              // Independent Product filter
              _FilterTriggerButton(
                icon: Icons.eco_outlined,
                label: _filterButtonLabel(
                  prefix: 'Towar',
                  allLabel: 'Wszystkie',
                  selectedCount: _selectedProducts.length,
                  singleSelectedLabel: productSingleLabel,
                ),
                isActive: _selectedProducts.isNotEmpty,
                onPressed: report.availableProducts.isEmpty
                    ? null
                    : () => _openMultiSelectDialog<String>(
                          title: 'Filtruj towary',
                          icon: Icons.eco_outlined,
                          options: [
                            for (final p in report.availableProducts)
                              (value: p.key, label: p.label, count: p.count),
                          ],
                          currentSelection: _selectedProducts,
                          onApply: (next) => setState(() {
                            _selectedProducts
                              ..clear()
                              ..addAll(next);
                          }),
                        ),
              ),

              FilterChip(
                avatar: Icon(
                  Icons.pending_actions_outlined,
                  size: 16,
                  color: _onlyUnsettled
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant,
                ),
                label: Text('Tylko nierozliczone ($unsettledCount)'),
                selected: _onlyUnsettled,
                onSelected: (selected) =>
                    setState(() => _onlyUnsettled = selected),
              ),

              // Sort dropdown (only relevant for the per-truck profit view)
              if (!_onlyUnsettled && _viewMode == _SummaryViewMode.trucks)
                Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.8),
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<ProfitSummarySort>(
                      value: _sort,
                      isDense: true,
                      icon: const Icon(Icons.sort_rounded, size: 18),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                      items: [
                        for (final opt in ProfitSummarySort.values)
                          DropdownMenuItem(
                            value: opt,
                            child: Text('Sortuj: ${opt.label}'),
                          ),
                      ],
                      onChanged: (next) {
                        if (next != null) {
                          setState(() => _sort = next);
                        }
                      },
                    ),
                  ),
                ),

              // Analysis grouping mode selector
              if (!_onlyUnsettled)
                SegmentedButton<_SummaryViewMode>(
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStateProperty.all(
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: _SummaryViewMode.trucks,
                      icon: Icon(Icons.local_shipping_outlined, size: 16),
                      label: Text('Auta'),
                    ),
                    ButtonSegment(
                      value: _SummaryViewMode.bySupplier,
                      icon: Icon(Icons.business_outlined, size: 16),
                      label: Text('Wg dostawcy'),
                    ),
                    ButtonSegment(
                      value: _SummaryViewMode.byProduct,
                      icon: Icon(Icons.eco_outlined, size: 16),
                      label: Text('Wg towaru'),
                    ),
                    ButtonSegment(
                      value: _SummaryViewMode.byMonth,
                      icon: Icon(Icons.calendar_month_outlined, size: 16),
                      label: Text('Wg miesiąca'),
                    ),
                  ],
                  selected: {_viewMode},
                  onSelectionChanged: (next) {
                    setState(() => _viewMode = next.first);
                  },
                ),
            ],
          ),

          // Active filter chips for fast inspection and individual removal
          if (_hasActiveFilters) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_onlyUnsettled)
                  InputChip(
                    avatar:
                        const Icon(Icons.pending_actions_outlined, size: 16),
                    label: const Text('Tylko nierozliczone'),
                    onDeleted: () => setState(() => _onlyUnsettled = false),
                  ),
                for (final month in _selectedMonths.toList()..sort())
                  InputChip(
                    avatar: const Icon(Icons.calendar_month_outlined, size: 16),
                    label: Text(month.label),
                    onDeleted: () =>
                        setState(() => _selectedMonths.remove(month)),
                  ),
                for (final key in _selectedSuppliers)
                  InputChip(
                    avatar: const Icon(Icons.business_outlined, size: 16),
                    label: Text(supplierLabelByKey[key] ?? key),
                    onDeleted: () =>
                        setState(() => _selectedSuppliers.remove(key)),
                  ),
                for (final key in _selectedProducts)
                  InputChip(
                    avatar: const Icon(Icons.eco_outlined, size: 16),
                    label: Text(productLabelByKey[key] ?? key),
                    onDeleted: () =>
                        setState(() => _selectedProducts.remove(key)),
                  ),
                TextButton.icon(
                  onPressed: _clearAllFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                  label: const Text('Wyczyść filtry'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _openTruckInPz(Truck truck) {
    final codes = parseStoredPzCodes(truck.nrPz).isNotEmpty
        ? parseStoredPzCodes(truck.nrPz)
        : PzListRepository.instance.findPzCodesForTruckId(truck.id);
    if (codes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Nie znaleziono numeru PZ dla auta ${truck.id}.',
          ),
        ),
      );
      return;
    }
    AppNavigationController.instance.openPzForCodes(codes);
  }

  Widget _buildBody({
    required BuildContext context,
    required ColorScheme scheme,
    required TruckRepository repo,
    required ProfitSummaryReport report,
    required List<Truck> unsettledTrucks,
  }) {
    if (widget.trucksOverride == null && repo.isLoading && !repo.hasLoadedOnce) {
      return const Center(child: CircularProgressIndicator());
    }

    if (widget.trucksOverride == null &&
        repo.error != null &&
        repo.trucks.isEmpty) {
      return DatabaseErrorView(
        message: repo.error!,
        onRetry: () => repo.refresh(),
      );
    }

    if (_onlyUnsettled) {
      if (unsettledTrucks.isEmpty) {
        return EmptyStateView(
          icon: Icons.check_circle_outline_rounded,
          title: 'Brak nierozliczonych aut dla wybranych filtrów.',
          subtitle:
              'Wszystkie pasujące auta mają uzupełnione ceny sprzedaży.',
          action: FilledButton.tonalIcon(
            onPressed: () => setState(() => _onlyUnsettled = false),
            icon: const Icon(Icons.analytics_outlined),
            label: const Text('Wróć do zestawienia zysków'),
          ),
        );
      }

      return CustomScrollView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(800),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
            sliver: SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.pending_actions_outlined,
                      size: 20,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${unsettledTrucks.length} ${AppFormatters.pluralizePl(unsettledTrucks.length, one: 'auto wymaga', few: 'auta wymagają', many: 'aut wymaga')} uzupełnienia cen sprzedaży.',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
            sliver: SliverList.separated(
              itemCount: unsettledTrucks.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final truck = unsettledTrucks[index];
                return _UnsettledSummaryCard(
                  key: ValueKey('summary_unsettled_${truck.id}'),
                  truck: truck,
                  onOpenProfit: () => AppNavigationController.instance
                      .openProfitForTruck(truck.id),
                  onOpenPz: () => _openTruckInPz(truck),
                );
              },
            ),
          ),
        ],
      );
    }

    if (report.totalTrucksWithCalculatedProfit == 0) {
      return const EmptyStateView(
        icon: Icons.analytics_outlined,
        title: 'Brak wyliczonych zysków do zestawienia.',
        subtitle:
            'Wpisz średnie ceny sprzedaży brutto w zakładce „Zysk”, aby pojawiły się tutaj.',
      );
    }

    if (report.entries.isEmpty) {
      return EmptyStateView(
        icon: Icons.filter_alt_off_outlined,
        title: 'Brak wyników dla wybranych filtrów.',
        action: FilledButton.tonalIcon(
          onPressed: _clearAllFilters,
          icon: const Icon(Icons.clear_all),
          label: const Text('Pokaż wszystkie zyski'),
        ),
      );
    }

    return CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
      slivers: [
        // Top KPI overview strip
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
          sliver: SliverToBoxAdapter(
            child: _SummaryKpiBar(report: report),
          ),
        ),

        // Main analytical view
        switch (_viewMode) {
          _SummaryViewMode.trucks => SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
              sliver: SliverList.separated(
                itemCount: report.entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _TruckSummaryCard(
                  key: ValueKey('summary_truck_${report.entries[index].truck.id}'),
                  entry: report.entries[index],
                ),
              ),
            ),
          _SummaryViewMode.bySupplier => _buildGroupedSliver(
              groups: report.bySupplier,
              icon: Icons.business_outlined,
              countUnitSingular: 'auto',
              onTapGroup: (group) {
                setState(() {
                  _selectedSuppliers
                    ..clear()
                    ..add(group.key);
                  _viewMode = _SummaryViewMode.trucks;
                });
              },
            ),
          _SummaryViewMode.byProduct => _buildGroupedSliver(
              groups: report.byProduct,
              icon: Icons.eco_outlined,
              countUnitSingular: 'pozycja',
              showProduceIcon: true,
              onTapGroup: (group) {
                setState(() {
                  _selectedProducts
                    ..clear()
                    ..add(group.key);
                  _viewMode = _SummaryViewMode.trucks;
                });
              },
            ),
          _SummaryViewMode.byMonth => _buildGroupedSliver(
              groups: report.byMonth,
              icon: Icons.calendar_month_outlined,
              countUnitSingular: 'auto',
              onTapGroup: (group) {
                if (group.monthKey == null) return;
                setState(() {
                  _selectedMonths
                    ..clear()
                    ..add(group.monthKey!);
                  _viewMode = _SummaryViewMode.trucks;
                });
              },
            ),
        },
      ],
    );
  }

  Widget _buildGroupedSliver({
    required List<ProfitGroupAggregate> groups,
    required IconData icon,
    required String countUnitSingular,
    required ValueChanged<ProfitGroupAggregate> onTapGroup,
    bool showProduceIcon = false,
  }) {
    var maxAbsProfit = 0.0;
    for (final g in groups) {
      final abs = g.profitPln.abs();
      if (abs > maxAbsProfit) maxAbsProfit = abs;
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
      sliver: SliverList.separated(
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final group = groups[index];
          return _GroupAggregateCard(
            key: ValueKey('summary_group_${group.key}'),
            group: group,
            icon: icon,
            maxAbsProfit: maxAbsProfit,
            showProduceIcon: showProduceIcon,
            onTap: () => onTapGroup(group),
          );
        },
      ),
    );
  }
}

class _FilterTriggerButton extends StatelessWidget {
  const _FilterTriggerButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (isActive) {
      return FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: Icon(icon, size: 17),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            const SizedBox(width: 4),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      );
    }

    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
  }
}

class _MultiSelectFilterDialog<T> extends StatefulWidget {
  const _MultiSelectFilterDialog({
    required this.title,
    required this.icon,
    required this.options,
    required this.initialSelection,
  });

  final String title;
  final IconData icon;
  final List<({T value, String label, int? count})> options;
  final Set<T> initialSelection;

  @override
  State<_MultiSelectFilterDialog<T>> createState() =>
      _MultiSelectFilterDialogState<T>();
}

class _MultiSelectFilterDialogState<T>
    extends State<_MultiSelectFilterDialog<T>> {
  late final Set<T> _selected = Set<T>.from(widget.initialSelection);
  final TextEditingController _queryController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.options
        : widget.options
            .where((o) => o.label.toLowerCase().contains(q))
            .toList();

    return AlertDialog(
      title: Row(
        children: [
          Icon(widget.icon, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(widget.title)),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.options.length > 6) ...[
              TextField(
                controller: _queryController,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Szukaj...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () {
                            _queryController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 10),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'Brak pasujących pozycji',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final opt = filtered[index];
                        final checked = _selected.contains(opt.value);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            opt.label,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          secondary: opt.count != null
                              ? Text(
                                  '${opt.count}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                )
                              : null,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selected.add(opt.value);
                              } else {
                                _selected.remove(opt.value);
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (_selected.isNotEmpty)
          TextButton(
            onPressed: () => setState(() => _selected.clear()),
            child: const Text('Wyczyść'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selected),
          child: const Text('Zastosuj'),
        ),
      ],
    );
  }
}

class _SummaryKpiBar extends StatelessWidget {
  const _SummaryKpiBar({required this.report});

  final ProfitSummaryReport report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = _summarySemanticColors(scheme, report.isProfitable);

    return LayoutBuilder(
      builder: (context, constraints) {
        final heroCard = Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: colors.container,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.border, width: 1.4),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: colors.badgeBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  report.isProfitable
                      ? Icons.trending_up_rounded
                      : Icons.trending_down_rounded,
                  color: colors.onContainer,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      report.isProfitable ? 'ŁĄCZNY ZYSK' : 'ŁĄCZNA STRATA',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: colors.onContainer.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        AppFormatters.formatSignedPln(report.totalProfitPln),
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          height: 1.08,
                          color: colors.onContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${report.profitableTruckCount} zyskownych • ${report.lossTruckCount} stratnych'
                      '${report.marginPercent != null ? ' • Marża ${AppFormatters.formatSignedPercent(report.marginPercent!)}' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.onContainer.withValues(alpha: 0.85),
                      ),
                    ),
                    if (report.hasCorrection) ...[
                      const SizedBox(height: 5),
                      _SummaryCorrectionPill(
                        label:
                            'Korekty ${AppFormatters.formatSignedPln(report.totalKorektaPln)}',
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );

        final avgCard = _KpiTile(
          icon: Icons.local_shipping_outlined,
          label: 'ŚREDNI ZYSK / AUTO',
          value: AppFormatters.formatSignedPln(report.avgProfitPerTruck),
          subtitle:
              '${report.truckCount} ${AppFormatters.pluralizePl(report.truckCount, one: 'auto', few: 'auta', many: 'aut')} • '
              '${report.itemCount} ${AppFormatters.pluralizePl(report.itemCount, one: 'pozycja', few: 'pozycje', many: 'pozycji')}',
        );

        final revenueCard = _KpiTile(
          icon: Icons.payments_outlined,
          label: 'ŁĄCZNY PRZYCHÓD',
          value: AppFormatters.formatPln(report.totalRevenuePln),
          subtitle: 'Koszt zakupu: ${AppFormatters.formatPln(report.totalCostPln)}',
        );

        if (constraints.maxWidth >= 960) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: heroCard),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: avgCard),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: revenueCard),
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heroCard,
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: avgCard),
                  const SizedBox(width: 10),
                  Expanded(child: revenueCard),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.subtitle,
  });

  final IconData icon;
  final String label;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.45,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean, read-only truck profit card omitting weight, packages, plates, and edit actions.
class _TruckSummaryCard extends StatelessWidget {
  const _TruckSummaryCard({
    super.key,
    required this.entry,
  });

  final ProfitSummaryTruckEntry entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final colors = _summarySemanticColors(scheme, entry.isProfitable);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      clipBehavior: Clip.antiAlias,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: colors.border,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean truck header: ID, supplier, month/date, and whole-truck profit pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer.withValues(alpha: 0.7),
              border: Border(
                bottom: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final leftSide = Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        entry.truck.id,
                        style: textTheme.titleSmall?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            entry.supplierLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (entry.date != null)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.calendar_today_outlined,
                                      size: 13,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 4),
                                      Text(
                                        '${AppFormatters.formatDotDate(entry.date!)} • ${entry.monthKey!.label}',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                if (entry.isFilteredSubset)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.secondaryContainer,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'Filtr towaru (${entry.goods.length}/${entry.totalCalculatedGoodsOnTruck})',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onSecondaryContainer,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  final profitBadge = Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.container,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          entry.isProfitable
                              ? Icons.trending_up_rounded
                              : Icons.trending_down_rounded,
                          size: 20,
                          color: colors.onContainer,
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              AppFormatters.formatSignedPln(
                                  entry.totalProfitPln),
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                height: 1.05,
                                color: colors.onContainer,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (entry.marginPercent != null)
                              Text(
                                'Marża ${AppFormatters.formatSignedPercent(entry.marginPercent!)}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onContainer
                                      .withValues(alpha: 0.85),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            if (entry.hasCorrection) ...[
                              const SizedBox(height: 4),
                              _SummaryCorrectionPill(
                                label:
                                    'Korekta ${AppFormatters.formatSignedPln(entry.korektaPln)}',
                                tooltip: entry.korektaNotatka.isNotEmpty
                                    ? 'Korekta: ${entry.korektaNotatka}'
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  );

                  if (constraints.maxWidth >= 620) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: leftSide),
                        const SizedBox(width: 14),
                        profitBadge,
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      leftSide,
                      const SizedBox(height: 10),
                      profitBadge,
                    ],
                  );
                },
              ),
            ),

            // Product profit lines (clean, no weight/packages/palettes clutter)
            for (var i = 0; i < entry.goods.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 18,
                  endIndent: 18,
                  color: scheme.outlineVariant.withValues(alpha: 0.55),
                ),
              _ProductSummaryRow(goodResult: entry.goods[i]),
            ],
          ],
        ),
      );
    }
  }

class _ProductSummaryRow extends StatelessWidget {
  const _ProductSummaryRow({required this.goodResult});

  final GoodProfitResult goodResult;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = _summarySemanticColors(scheme, goodResult.isProfitable);
    final good = goodResult.good;
    final title =
        formatProfitFilterLabel(good.towar, fallback: 'Inny towar');
    final produceTypes = resolveProduceTypes(good.towar);

    final unitLabel = goodResult.unit.shortLabel;
    final buyRate = goodResult.unit == SellingPriceUnit.perKg
        ? goodResult.costPerKg
        : goodResult.costPerOp;
    final sellRate = goodResult.sellingPriceEntered;
    final unitProfit = goodResult.unit == SellingPriceUnit.perKg
        ? goodResult.profitPerKg
        : goodResult.profitPerOp;

    final priceComparison = (buyRate != null && sellRate != null)
        ? 'Zakup ${AppFormatters.formatDecimal(buyRate)} → Sprzedaż ${AppFormatters.formatDecimal(sellRate)} $unitLabel'
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            alignment: Alignment.center,
            child: produceTypes.isEmpty
                ? Icon(Icons.eco_outlined, size: 20, color: scheme.primary)
                : ProduceIcon(type: produceTypes.first, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: scheme.onSurface,
                      ),
                ),
                if (priceComparison != null) ...[
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 10,
                    runSpacing: 2,
                    children: [
                      Text(
                        priceComparison,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (unitProfit != null)
                        Text(
                          AppFormatters.formatSignedPerUnit(
                              unitProfit, unitLabel),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: colors.onContainer,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppFormatters.formatSignedPln(goodResult.profitPln!),
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                  color: colors.onContainer,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '${goodResult.marginPercent != null ? 'Marża ${AppFormatters.formatSignedPercent(goodResult.marginPercent!)} • ' : ''}'
                'Przychód ${AppFormatters.formatPln(goodResult.revenuePln!)}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GroupAggregateCard extends StatelessWidget {
  const _GroupAggregateCard({
    super.key,
    required this.group,
    required this.icon,
    required this.maxAbsProfit,
    required this.onTap,
    this.showProduceIcon = false,
  });

  final ProfitGroupAggregate group;
  final IconData icon;
  final double maxAbsProfit;
  final VoidCallback onTap;
  final bool showProduceIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = _summarySemanticColors(scheme, group.isProfitable);
    final barRatio = maxAbsProfit > 0
        ? (group.profitPln.abs() / maxAbsProfit).clamp(0.04, 1.0)
        : 0.0;
    final produceTypes =
        showProduceIcon ? resolveProduceTypes(group.label) : const <ProduceType>[];

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      clipBehavior: Clip.antiAlias,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: produceTypes.isNotEmpty
                        ? ProduceIcon(type: produceTypes.first, size: 28)
                        : Icon(icon, size: 21, color: scheme.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          group.label,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${group.truckCount} ${AppFormatters.pluralizePl(group.truckCount, one: 'auto', few: 'auta', many: 'aut')} • '
                          '${group.itemCount} ${AppFormatters.pluralizePl(group.itemCount, one: 'pozycja', few: 'pozycje', many: 'pozycji')} • '
                          'Przychód ${AppFormatters.formatPln(group.revenuePln)} • '
                          'Koszt ${AppFormatters.formatPln(group.costPln)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.container,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          AppFormatters.formatSignedPln(group.profitPln),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            height: 1.05,
                            color: colors.onContainer,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (group.marginPercent != null)
                          Text(
                            'Marża ${AppFormatters.formatSignedPercent(group.marginPercent!)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color:
                                  colors.onContainer.withValues(alpha: 0.85),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        if (group.hasCorrection) ...[
                          const SizedBox(height: 4),
                          _SummaryCorrectionPill(
                            label:
                                'Korekty ${AppFormatters.formatSignedPln(group.korektaPln)}',
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: barRatio,
                  minHeight: 6,
                  backgroundColor:
                      scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  valueColor: AlwaysStoppedAnimation<Color>(colors.barColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnsettledSummaryCard extends StatelessWidget {
  const _UnsettledSummaryCard({
    super.key,
    required this.truck,
    required this.onOpenProfit,
    required this.onOpenPz,
  });

  final Truck truck;
  final VoidCallback onOpenProfit;
  final VoidCallback onOpenPz;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final date = resolveTruckProfitDate(truck);
    final supplier =
        formatProfitFilterLabel(truck.dostawca, fallback: 'Brak dostawcy');
    final missingGoods =
        truck.goods.where((g) => g.cenaSprzedazy.trim().isEmpty).toList();
    final totalGoods = truck.goods.length;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    truck.id,
                    style: textTheme.titleSmall?.copyWith(
                      color: scheme.onPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        supplier,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${date != null ? '${AppFormatters.formatDotDate(date)} • ' : ''}'
                        'Brak ceny dla ${missingGoods.length} z $totalGoods '
                        '${AppFormatters.pluralizePl(totalGoods, one: 'towaru', few: 'towarów', many: 'towarów')}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: onOpenPz,
                      icon: const Icon(Icons.receipt_long_outlined, size: 16),
                      label: const Text('Otwórz w PZ'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: onOpenProfit,
                      icon: const Icon(Icons.trending_up_rounded, size: 16),
                      label: const Text('Otwórz w Zysku'),
                    ),
                  ],
                ),
              ],
            ),
            if (missingGoods.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final good in missingGoods)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.error.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        formatProfitFilterLabel(
                          good.towar,
                          fallback: 'Inny towar',
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

({
  Color container,
  Color onContainer,
  Color border,
  Color badgeBg,
  Color barColor,
}) _summarySemanticColors(ColorScheme scheme, bool isProfitable) {
  final isDark = scheme.brightness == Brightness.dark;
  if (isProfitable) {
    final container =
        isDark ? const Color(0xFF143D22) : const Color(0xFFDDF5E4);
    final onContainer =
        isDark ? const Color(0xFFB5F0C1) : const Color(0xFF0A431B);
    return (
      container: container,
      onContainer: onContainer,
      border: onContainer.withValues(alpha: isDark ? 0.30 : 0.25),
      badgeBg: onContainer.withValues(alpha: isDark ? 0.16 : 0.11),
      barColor: isDark ? const Color(0xFF53C876) : const Color(0xFF1B8A3C),
    );
  }

  return (
    container: scheme.errorContainer,
    onContainer: scheme.onErrorContainer,
    border: scheme.error.withValues(alpha: 0.35),
    badgeBg: scheme.onErrorContainer.withValues(alpha: 0.12),
    barColor: scheme.error,
  );
}

class _SummaryCorrectionPill extends StatelessWidget {
  const _SummaryCorrectionPill({
    required this.label,
    this.tooltip,
  });

  final String label;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF194E2B) : const Color(0xFFC5EED2);
    final fg = isDark ? const Color(0xFFB5F0C1) : const Color(0xFF0A431B);
    final border = isDark
        ? const Color(0xFF53C876).withValues(alpha: 0.48)
        : const Color(0xFF1B8A3C).withValues(alpha: 0.42);

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: fg,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: pill);
    }
    return pill;
  }
}
