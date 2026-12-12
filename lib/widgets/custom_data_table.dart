import 'package:data_table_2/data_table_2.dart';
import 'package:material_ui/material_ui.dart';

import '../dialogs/add_truck.dart';
import '../dialogs/calculate_price.dart';
import '../dialogs/edit_goods.dart';
import '../models/truck.dart';
import '../state/app_navigation.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import 'custom_cell.dart';
import 'expressive.dart';
import 'state_views.dart';

/// Shared desktop data table used by both `Auta` and `Zakup` views.
/// Reads cached shipments from [TruckRepository] and supports live search,
/// status filtering, resizable columns, and inline cell editing.
class CustomDataTable extends StatefulWidget {
  const CustomDataTable({
    super.key,
    required this.columnNames,
    this.title = 'Auta',
    this.showStatusFilters = true,
    this.useProduceIconsForGoods = false,
    this.tabIndex,
  });

  final Map<String, String> columnNames;
  final String title;
  final bool showStatusFilters;
  final bool useProduceIconsForGoods;
  final int? tabIndex;

  @override
  State<CustomDataTable> createState() => _CustomDataTableState();
}

class _CustomDataTableState extends State<CustomDataTable> {
  static const Set<String> _smallColumns = {
    'id',
    'cena',
    'usun',
    'anuluj',
    'edytuj_towary',
    'rozlicz',
    'ilosc_palet',
    'ilosc_kg_w_op',
    'ilosc_opakowan',
    'ilosc_kg',
    'ilosc_kg_auto',
    'koszt_agencji',
    'kurs_eur',
    'cena_pl',
    'cena_opakowanie',
  };

  static const Set<String> _actionColumns = {
    'usun',
    'anuluj',
    'edytuj_towary',
    'rozlicz',
  };

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  double _minWidth = 1500;
  String _searchQuery = '';
  TruckStatus? _statusFilter;
  bool _onlyInTransit = false;

  List<Truck>? _cachedTrucks;
  String? _cachedQuery;
  TruckStatus? _cachedStatusFilter;
  bool? _cachedOnlyInTransit;
  List<Truck> _cachedFilteredRows = const [];

  Map<String, String>? _cachedColumnNames;
  List<DataColumn2> _cachedColumns = const [];

  @override
  void initState() {
    super.initState();
    TruckRepository.instance.loadTrucks();
    final tabIndex = widget.tabIndex;
    if (tabIndex != null) {
      AppNavigationController.instance.registerTabActions(
        tabIndex,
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
  }

  @override
  void dispose() {
    final tabIndex = widget.tabIndex;
    if (tabIndex != null) {
      AppNavigationController.instance.unregisterTabActions(tabIndex);
    }
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<DataColumn2> _columnsFor(Map<String, String> columnNames) {
    if (identical(_cachedColumnNames, columnNames)) {
      return _cachedColumns;
    }
    _cachedColumnNames = columnNames;
    _cachedColumns = columnNames.entries.map((entry) {
      final isAction = _actionColumns.contains(entry.key);
      final size = entry.key == 'uwagi'
          ? ColumnSize.L
          : (AppFormatters.boolColumns.contains(entry.key) ||
                  _smallColumns.contains(entry.key)
              ? ColumnSize.S
              : ColumnSize.M);

      return DataColumn2(
        label: Text(entry.value, textAlign: TextAlign.center),
        size: size,
        fixedWidth: isAction ? 68 : null,
        isResizable: !isAction,
        headingRowAlignment: MainAxisAlignment.center,
      );
    }).toList(growable: false);
    return _cachedColumns;
  }

  List<Truck> _filterTrucks(List<Truck> trucks) {
    if (identical(_cachedTrucks, trucks) &&
        _cachedQuery == _searchQuery &&
        _cachedStatusFilter == _statusFilter &&
        _cachedOnlyInTransit == _onlyInTransit) {
      return _cachedFilteredRows;
    }

    final q = _searchQuery.trim().toLowerCase();
    final filtered = trucks.where((truck) {
      if (_onlyInTransit && !truck.isInTransit) return false;
      if (_statusFilter != null && truck.status != _statusFilter) return false;
      if (q.isEmpty) return true;

      return truck.id.toLowerCase().contains(q) ||
          truck.dostawca.toLowerCase().contains(q) ||
          truck.firmaTransportowa.toLowerCase().contains(q) ||
          truck.nrRejAuta.toLowerCase().contains(q) ||
          truck.uwagi.toLowerCase().contains(q) ||
          truck.goodsSummary.toLowerCase().contains(q);
    }).toList();

    _cachedTrucks = trucks;
    _cachedQuery = _searchQuery;
    _cachedStatusFilter = _statusFilter;
    _cachedOnlyInTransit = _onlyInTransit;
    _cachedFilteredRows = filtered;
    return filtered;
  }

  Future<void> _editTruckCell(Truck truck, String columnName) async {
    final currentValue = truck.valueForColumn(columnName);
    String? newValue;

    if (AppFormatters.boolColumns.contains(columnName)) {
      newValue = currentValue == '1' ? '0' : '1';
    } else if (AppFormatters.dateColumns.contains(columnName)) {
      final initialDate = DateTime.tryParse(currentValue) ?? DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: DateTime(2000),
        lastDate: DateTime(2101),
      );
      if (picked != null) {
        newValue = AppFormatters.toSqlDate(picked);
      }
    } else {
      newValue = await _showTextEditDialog(
        title: widget.columnNames[columnName] ?? columnName,
        subtitle: 'Auto ${truck.id}',
        initialValue: currentValue,
      );
    }

    if (newValue == null || newValue == currentValue) return;

    try {
      await TruckRepository.instance.updateTruckField(truck.id, columnName, newValue);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Błąd zapisu: $e')),
        );
      }
    }
  }

  Future<void> _editGoodCell(Truck truck, GoodItem good, String columnName) async {
    final goodId = good.id;
    if (goodId == null) return;

    final currentValue = good.valueForColumn(columnName);
    final newValue = await _showTextEditDialog(
      title: widget.columnNames[columnName] ?? columnName,
      subtitle: 'Auto ${truck.id} • ${good.towar}',
      initialValue: currentValue,
    );

    if (newValue == null || newValue == currentValue) return;

    try {
      await TruckRepository.instance.updateGoodField(goodId, columnName, newValue);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Błąd zapisu towaru: $e')),
        );
      }
    }
  }

  Future<String?> _showTextEditDialog({
    required String title,
    required String subtitle,
    required String initialValue,
  }) async {
    final controller = TextEditingController(text: initialValue);
    final isMultiline = title.toLowerCase().contains('uwagi');
    try {
      return await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: ExpressiveDialogHeader(
            icon: isMultiline ? Icons.notes_outlined : Icons.edit_outlined,
            title: title,
            subtitle: subtitle,
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  maxLines: isMultiline ? 4 : 1,
                  decoration: InputDecoration(
                    labelText: 'Wartość',
                    hintText: 'Wpisz lub popraw treść',
                    suffixIcon: IconButton(
                      tooltip: 'Wyczyść pole',
                      icon: const Icon(Icons.backspace_outlined, size: 18),
                      onPressed: () => controller.clear(),
                    ),
                  ),
                  onSubmitted: isMultiline ? null : (value) => Navigator.pop(context, value),
                ),
                if (!isMultiline) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Wskazówka: naciśnij Enter, aby szybko zapisać.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: const Text('Anuluj'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, controller.text),
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Zapisz'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _confirmAndDeleteTruck(Truck truck) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.delete_forever_outlined,
          title: 'Usunąć auto ${truck.id}?',
          subtitle: 'Ta operacja usunie auto oraz wszystkie jego towary',
          badgeColor: scheme.errorContainer,
          badgeIconColor: scheme.onErrorContainer,
        ),
        content: Text(
          truck.dostawca.isNotEmpty
              ? 'Dostawca: ${truck.dostawca}\nCzy na pewno chcesz kontynuować?'
              : 'Czy na pewno chcesz trwale usunąć ten wpis?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Usuń auto'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await TruckRepository.instance.deleteTruck(truck.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Usunięto auto ${truck.id}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Nie udało się usunąć auta: $e')),
        );
      }
    }
  }

  Future<void> _confirmAndToggleCancelled(Truck truck) async {
    final scheme = Theme.of(context).colorScheme;
    final nextCancelled = !truck.anulowane;

    if (nextCancelled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: ExpressiveDialogHeader(
            icon: Icons.cancel_outlined,
            title: 'Anulować auto ${truck.id}?',
            subtitle:
                'Auto zostanie wyszarzone na listach i ukryte w cenniku oraz zyskach',
            badgeColor: TruckStatus.cancelled.containerColor(scheme),
            badgeIconColor: TruckStatus.cancelled.onContainerColor(scheme),
          ),
          content: Text(
            truck.dostawca.isNotEmpty
                ? 'Dostawca: ${truck.dostawca}\nMożesz później przywrócić to auto w dowolnym momencie.'
                : 'Możesz później przywrócić to auto w dowolnym momencie.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Nie'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text('Anuluj auto'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    try {
      await TruckRepository.instance.setTruckCancelled(truck.id, nextCancelled);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              nextCancelled
                  ? 'Anulowano auto ${truck.id}'
                  : 'Przywrócono auto ${truck.id}',
            ),
            action: SnackBarAction(
              label: 'Cofnij',
              onPressed: () {
                TruckRepository.instance
                    .setTruckCancelled(truck.id, !nextCancelled);
              },
            ),
          ),
        );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Nie udało się zmienić statusu auta: $e')),
        );
      }
    }
  }

  void _openEditGoods(Truck truck) {
    showDialog(
      context: context,
      builder: (_) => EditGoodsDialog(truck: truck),
    );
  }

  void _openCalculatePrice(Truck truck, {int? highlightedGoodIndex}) {
    showDialog(
      context: context,
      builder: (_) => CalculatePriceDialog(
        truck: truck,
        highlightedGoodIndex: highlightedGoodIndex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final filtered = _filterTrucks(repo.trucks);

        return Column(
          children: [
            _buildToolbar(context, scheme, repo, filtered.length),
            const Divider(height: 1),
            Expanded(
              child: _buildBody(context, scheme, repo, filtered),
            ),
            const Divider(height: 1),
            _buildBottomBar(context, scheme, repo.trucks.length, filtered.length),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    ColorScheme scheme,
    TruckRepository repo,
    int filteredCount,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: scheme.surface,
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            widget.title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          SizedBox(
            width: 280,
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Szukaj ID, dostawcy, towaru, uwag...',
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
              onChanged: (value) => setState(() => _searchQuery = value),
            ),
          ),
          if (widget.showStatusFilters) ...[
            FilterChip(
              label: const Text('W drodze'),
              selected: _onlyInTransit,
              onSelected: (v) => setState(() => _onlyInTransit = v),
            ),
            ChoiceChip(
              label: const Text('Brak dok.'),
              selected: _statusFilter == TruckStatus.missingDocs,
              onSelected: (v) => setState(
                () => _statusFilter = v ? TruckStatus.missingDocs : null,
              ),
            ),
            ChoiceChip(
              label: const Text('Brak FV'),
              selected: _statusFilter == TruckStatus.missingTransportInvoice,
              onSelected: (v) => setState(
                () => _statusFilter = v ? TruckStatus.missingTransportInvoice : null,
              ),
            ),
          ],
          IconButton(
            tooltip: 'Odśwież dane z bazy (F5)',
            onPressed: repo.isLoading ? null : () => repo.refresh(),
            icon: repo.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
          FilledButton.icon(
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => const AddTruckDialog(),
              );
            },
            icon: const Icon(Icons.add),
            label: const Text('Dodaj auto'),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ColorScheme scheme,
    TruckRepository repo,
    List<Truck> rows,
  ) {
    if (repo.isLoading && !repo.hasLoadedOnce) {
      return const Center(child: CircularProgressIndicator());
    }

    if (repo.error != null && repo.trucks.isEmpty) {
      return DatabaseErrorView(
        title: 'Nie udało się połączyć z bazą danych',
        message: repo.error!,
        onRetry: () => repo.refresh(),
      );
    }

    if (rows.isEmpty) {
      final hasFilters =
          _searchQuery.isNotEmpty || _onlyInTransit || _statusFilter != null;
      return EmptyStateView(
        icon: Icons.inbox_outlined,
        title: repo.trucks.isEmpty
            ? 'Brak aut w bazie danych'
            : 'Brak wyników pasujących do filtrów',
        action: hasFilters
            ? FilledButton.tonalIcon(
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                    _onlyInTransit = false;
                    _statusFilter = null;
                  });
                },
                icon: const Icon(Icons.filter_alt_off_outlined),
                label: const Text('Wyczyść filtry'),
              )
            : null,
      );
    }

    final isDark = scheme.brightness == Brightness.dark;
    final hoverTint = scheme.primary.withValues(alpha: 0.07);
    final oddHoverTint = Color.alphaBlend(hoverTint, scheme.surfaceContainerLow);
    final cancelledBase =
        isDark ? const Color(0xFF282A2F) : const Color(0xFFE7E9EC);
    final cancelledHover = Color.alphaBlend(hoverTint, cancelledBase);
    final evenRowColor = WidgetStateProperty.resolveWith<Color?>(
      (states) => states.contains(WidgetState.hovered) ? hoverTint : null,
    );
    final oddRowColor = WidgetStateProperty.resolveWith<Color?>(
      (states) => states.contains(WidgetState.hovered)
          ? oddHoverTint
          : scheme.surfaceContainerLow,
    );
    final cancelledRowColor = WidgetStateProperty.resolveWith<Color?>(
      (states) =>
          states.contains(WidgetState.hovered) ? cancelledHover : cancelledBase,
    );
    final columnKeys = widget.columnNames.keys.toList(growable: false);

    return RepaintBoundary(
      child: DataTable2(
        minWidth: _minWidth,
        isHorizontalScrollBarVisible: true,
        isVerticalScrollBarVisible: true,
        fixedTopRows: 1,
        horizontalMargin: 8,
        headingRowHeight: 48,
        dataRowHeight: 84,
        columnSpacing: 4,
        dividerThickness: 0.6,
        dataTextStyle: TextStyle(fontSize: 14, color: scheme.onSurface),
        headingTextStyle: TextStyle(
          fontSize: 13,
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
        headingRowColor: WidgetStatePropertyAll(
          scheme.primaryContainer.withValues(alpha: 0.7),
        ),
        columns: _columnsFor(widget.columnNames),
        rows: List<DataRow2>.generate(
          rows.length,
          (index) {
            final truck = rows[index];
            final isCancelled = truck.anulowane;
            return DataRow2(
              color: isCancelled
                  ? cancelledRowColor
                  : (index.isOdd ? oddRowColor : evenRowColor),
              cells: [
                for (final columnName in columnKeys)
                  if (columnName == 'usun')
                    DataCell(
                      Material(
                        type: MaterialType.transparency,
                        child: Center(
                          child: IconButton(
                            tooltip: 'Usuń auto ${truck.id}',
                            icon: Icon(
                              Icons.delete_outline,
                              color: isCancelled
                                  ? scheme.error.withValues(alpha: 0.65)
                                  : scheme.error,
                            ),
                            onPressed: () => _confirmAndDeleteTruck(truck),
                          ),
                        ),
                      ),
                    )
                  else if (columnName == 'anuluj')
                    DataCell(
                      Material(
                        type: MaterialType.transparency,
                        child: Center(
                          child: IconButton(
                            tooltip: isCancelled
                                ? 'Przywróć auto ${truck.id}'
                                : 'Anuluj auto ${truck.id}',
                            icon: Icon(
                              isCancelled
                                  ? Icons.restore_rounded
                                  : Icons.cancel_outlined,
                              color: isCancelled
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            onPressed: () => _confirmAndToggleCancelled(truck),
                          ),
                        ),
                      ),
                    )
                  else if (columnName == 'edytuj_towary')
                    DataCell(
                      Material(
                        type: MaterialType.transparency,
                        child: Center(
                          child: Opacity(
                            opacity: isCancelled ? 0.45 : 1.0,
                            child: IconButton(
                              tooltip: 'Edytuj towary (${truck.id})',
                              icon: const Icon(Icons.edit_note),
                              onPressed: () => _openEditGoods(truck),
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (columnName == 'rozlicz')
                    DataCell(
                      Material(
                        type: MaterialType.transparency,
                        child: Center(
                          child: Opacity(
                            opacity: isCancelled ? 0.45 : 1.0,
                            child: IconButton.filledTonal(
                              tooltip: 'Rozlicz ceny auta ${truck.id}',
                              icon: const Icon(Icons.calculate_outlined, size: 20),
                              onPressed: () => _openCalculatePrice(truck),
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (AppFormatters.goodsColumns.contains(columnName))
                    DataCell(
                      truck.goods.isEmpty
                          ? const SizedBox.shrink()
                          : Column(
                              children: [
                                for (var goodIndex = 0;
                                    goodIndex < truck.goods.length;
                                    goodIndex++)
                                  Expanded(
                                    child: CustomCellWidget(
                                      data: truck.goods[goodIndex]
                                          .valueForColumn(columnName),
                                      columnName: columnName,
                                      rowId: truck.id,
                                      useProduceIcons:
                                          widget.useProduceIconsForGoods,
                                      isCancelled: isCancelled,
                                      onEdit: (columnName == 'cena_pl' ||
                                              columnName == 'cena_opakowanie')
                                          ? () => _openCalculatePrice(
                                                truck,
                                                highlightedGoodIndex: goodIndex,
                                              )
                                          : () => _editGoodCell(
                                                truck,
                                                truck.goods[goodIndex],
                                                columnName,
                                              ),
                                    ),
                                  ),
                              ],
                            ),
                    )
                  else
                    DataCell(
                      CustomCellWidget(
                        data: truck.valueForColumn(columnName),
                        columnName: columnName,
                        rowId: truck.id,
                        isCancelled: isCancelled,
                        onEdit: () => _editTruckCell(truck, columnName),
                      ),
                    ),
              ],
            );
          },
          growable: false,
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
    ColorScheme scheme,
    int totalCount,
    int visibleCount,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: scheme.surfaceContainerLowest,
      child: Row(
        children: [
          Text(
            visibleCount == totalCount
                ? 'Wyświetlono: $totalCount aut'
                : 'Wyświetlono: $visibleCount z $totalCount aut',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const Spacer(),
          Text(
            'Szerokość tabeli:',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          SizedBox(
            width: 220,
            child: Slider(
              value: _minWidth,
              min: 1200,
              max: 2900,
              divisions: 17,
              label: '${_minWidth.round()} px',
              onChanged: (value) => setState(() => _minWidth = value),
            ),
          ),
        ],
      ),
    );
  }
}
