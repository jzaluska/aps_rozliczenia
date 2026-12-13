import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../dialogs/add_truck.dart';
import '../dialogs/calculate_price.dart';
import '../dialogs/edit_goods.dart';
import '../models/truck.dart';
import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import 'custom_cell.dart';
import 'expressive.dart';
import 'state_views.dart';

class _TableColumnSpec {
  const _TableColumnSpec({
    required this.minWidth,
    required this.baseWidth,
    required this.wideWidth,
    required this.maxWidth,
    required this.flex,
    this.isFixed = false,
    this.sampleContent = false,
  });

  final double minWidth;
  final double baseWidth;
  final double wideWidth;
  final double maxWidth;
  final double flex;
  final bool isFixed;
  final bool sampleContent;
}

/// Shared virtualized desktop data table used by both `Auta` and `Zakup` views.
/// Reads cached shipments from [TruckRepository] and supports live search,
/// status filtering, content-aware column sizing presets, manual column
/// resizing, and inline cell editing.
class CustomDataTable extends StatefulWidget {
  const CustomDataTable({
    super.key,
    required this.columnNames,
    this.title = 'Auta',
    this.tableId = 'trucks',
    this.showStatusFilters = true,
    this.useProduceIconsForGoods = false,
    this.tabIndex,
    this.settingsController,
  });

  final Map<String, String> columnNames;
  final String title;
  final String tableId;
  final bool showStatusFilters;
  final bool useProduceIconsForGoods;
  final int? tabIndex;
  final AppSettingsController? settingsController;

  @override
  State<CustomDataTable> createState() => _CustomDataTableState();
}

class _CustomDataTableState extends State<CustomDataTable> {
  static const double _rowHorizontalPadding = 8.0;
  static const double _columnGap = 4.0;
  static const double _headerHeight = 48.0;

  static const _TableColumnSpec _defaultSpec = _TableColumnSpec(
    minWidth: 90,
    baseWidth: 120,
    wideWidth: 160,
    maxWidth: 260,
    flex: 1.0,
    sampleContent: true,
  );

  static const Map<String, _TableColumnSpec> _columnSpecs = {
    'dok': _TableColumnSpec(
      minWidth: 50,
      baseWidth: 54,
      wideWidth: 58,
      maxWidth: 58,
      flex: 0,
      isFixed: true,
    ),
    'sad': _TableColumnSpec(
      minWidth: 50,
      baseWidth: 54,
      wideWidth: 58,
      maxWidth: 58,
      flex: 0,
      isFixed: true,
    ),
    'zc_299_291': _TableColumnSpec(
      minWidth: 62,
      baseWidth: 66,
      wideWidth: 70,
      maxWidth: 70,
      flex: 0,
      isFixed: true,
    ),
    'dojechalo': _TableColumnSpec(
      minWidth: 74,
      baseWidth: 78,
      wideWidth: 84,
      maxWidth: 84,
      flex: 0,
      isFixed: true,
    ),
    'vat_transport': _TableColumnSpec(
      minWidth: 68,
      baseWidth: 72,
      wideWidth: 78,
      maxWidth: 78,
      flex: 0,
      isFixed: true,
    ),
    'akcje': _TableColumnSpec(
      minWidth: 82,
      baseWidth: 88,
      wideWidth: 94,
      maxWidth: 94,
      flex: 0,
      isFixed: true,
    ),
    'edytuj_towary': _TableColumnSpec(
      minWidth: 64,
      baseWidth: 68,
      wideWidth: 72,
      maxWidth: 72,
      flex: 0,
      isFixed: true,
    ),
    'rozlicz': _TableColumnSpec(
      minWidth: 60,
      baseWidth: 64,
      wideWidth: 68,
      maxWidth: 68,
      flex: 0,
      isFixed: true,
    ),
    'id': _TableColumnSpec(
      minWidth: 68,
      baseWidth: 78,
      wideWidth: 90,
      maxWidth: 110,
      flex: 0.15,
    ),
    'data_zaladunku': _TableColumnSpec(
      minWidth: 92,
      baseWidth: 100,
      wideWidth: 112,
      maxWidth: 120,
      flex: 0.15,
    ),
    'data_rozladunku': _TableColumnSpec(
      minWidth: 92,
      baseWidth: 100,
      wideWidth: 112,
      maxWidth: 120,
      flex: 0.15,
    ),
    'ilosc_palet': _TableColumnSpec(
      minWidth: 62,
      baseWidth: 70,
      wideWidth: 82,
      maxWidth: 96,
      flex: 0.2,
    ),
    'ilosc_opakowan': _TableColumnSpec(
      minWidth: 66,
      baseWidth: 74,
      wideWidth: 86,
      maxWidth: 100,
      flex: 0.2,
    ),
    'ilosc_kg': _TableColumnSpec(
      minWidth: 70,
      baseWidth: 80,
      wideWidth: 94,
      maxWidth: 110,
      flex: 0.25,
    ),
    'cena': _TableColumnSpec(
      minWidth: 74,
      baseWidth: 84,
      wideWidth: 96,
      maxWidth: 116,
      flex: 0.25,
    ),
    'kurs_eur': _TableColumnSpec(
      minWidth: 74,
      baseWidth: 84,
      wideWidth: 96,
      maxWidth: 112,
      flex: 0.2,
    ),
    'stawka_za_fracht_euro': _TableColumnSpec(
      minWidth: 82,
      baseWidth: 94,
      wideWidth: 108,
      maxWidth: 124,
      flex: 0.3,
    ),
    'koszt_agencji': _TableColumnSpec(
      minWidth: 82,
      baseWidth: 94,
      wideWidth: 108,
      maxWidth: 124,
      flex: 0.3,
    ),
    'cena_pl': _TableColumnSpec(
      minWidth: 102,
      baseWidth: 114,
      wideWidth: 128,
      maxWidth: 144,
      flex: 0.35,
    ),
    'cena_opakowanie': _TableColumnSpec(
      minWidth: 102,
      baseWidth: 114,
      wideWidth: 128,
      maxWidth: 144,
      flex: 0.35,
    ),
    'nr_rej_auta': _TableColumnSpec(
      minWidth: 96,
      baseWidth: 118,
      wideWidth: 146,
      maxWidth: 190,
      flex: 0.85,
      sampleContent: true,
    ),
    'fv_za_transport': _TableColumnSpec(
      minWidth: 92,
      baseWidth: 116,
      wideWidth: 146,
      maxWidth: 200,
      flex: 0.8,
      sampleContent: true,
    ),
    'fv_od_agencji': _TableColumnSpec(
      minWidth: 90,
      baseWidth: 114,
      wideWidth: 142,
      maxWidth: 190,
      flex: 0.8,
      sampleContent: true,
    ),
    'agencja_celna': _TableColumnSpec(
      minWidth: 90,
      baseWidth: 118,
      wideWidth: 148,
      maxWidth: 200,
      flex: 0.85,
      sampleContent: true,
    ),
    'dostawca': _TableColumnSpec(
      minWidth: 115,
      baseWidth: 156,
      wideWidth: 215,
      maxWidth: 260,
      flex: 1.5,
      sampleContent: true,
    ),
    'firma_transportowa': _TableColumnSpec(
      minWidth: 115,
      baseWidth: 152,
      wideWidth: 210,
      maxWidth: 250,
      flex: 1.4,
      sampleContent: true,
    ),
    'towar': _TableColumnSpec(
      minWidth: 115,
      baseWidth: 170,
      wideWidth: 240,
      maxWidth: 290,
      flex: 1.6,
      sampleContent: true,
    ),
    'uwagi': _TableColumnSpec(
      minWidth: 135,
      baseWidth: 215,
      wideWidth: 320,
      maxWidth: 380,
      flex: 2.3,
      sampleContent: true,
    ),
  };

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();

  Timer? _searchDebounce;
  String _searchQuery = '';
  TruckStatus? _statusFilter;
  bool _onlyInTransit = false;

  final Map<String, double> _columnWidthOverrides = {};

  List<Truck>? _cachedTrucks;
  String? _cachedQuery;
  TruckStatus? _cachedStatusFilter;
  bool? _cachedOnlyInTransit;
  List<Truck> _cachedFilteredRows = const [];

  List<Truck>? _cachedSampledRows;
  Map<String, String>? _cachedSampledColumns;
  Map<String, double> _cachedContentWidths = const {};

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
    _searchDebounce?.cancel();
    final tabIndex = widget.tabIndex;
    if (tabIndex != null) {
      AppNavigationController.instance.unregisterTabActions(tabIndex);
    }
    _searchFocusNode.dispose();
    _searchController.dispose();
    _verticalController.dispose();
    _horizontalController.dispose();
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

  static _TableColumnSpec _specFor(String key) =>
      _columnSpecs[key] ?? _defaultSpec;

  Map<String, double> _computeSampledContentWidths(List<Truck> rows) {
    if (identical(_cachedSampledRows, rows) &&
        identical(_cachedSampledColumns, widget.columnNames)) {
      return _cachedContentWidths;
    }

    final sampleCount = math.min(rows.length, 150);
    final result = <String, double>{};

    for (final entry in widget.columnNames.entries) {
      final key = entry.key;
      final spec = _specFor(key);
      if (!spec.sampleContent || spec.isFixed || sampleCount == 0) {
        result[key] = spec.baseWidth;
        continue;
      }

      if (widget.useProduceIconsForGoods && key == 'towar') {
        result[key] = 112.0;
        continue;
      }

      final lengths = <int>[];
      final isGoodCol = AppFormatters.goodsColumns.contains(key);
      for (var i = 0; i < sampleCount; i++) {
        final truck = rows[i];
        if (isGoodCol) {
          var maxLen = 0;
          for (final g in truck.goods) {
            final len = g.valueForColumn(key).trim().length;
            if (len > maxLen) maxLen = len;
          }
          lengths.add(maxLen);
        } else {
          lengths.add(truck.valueForColumn(key).trim().length);
        }
      }

      lengths.sort();
      final p90Idx = ((lengths.length - 1) * 0.90).round();
      final p90Chars = lengths[p90Idx];
      final headerChars = entry.value.length;
      final effectiveChars = math.max(p90Chars, headerChars);
      final estimated = (effectiveChars * 7.6 + 26.0)
          .clamp(spec.minWidth, spec.maxWidth);
      result[key] = math.max(spec.minWidth, estimated);
    }

    _cachedSampledRows = rows;
    _cachedSampledColumns = widget.columnNames;
    _cachedContentWidths = result;
    return result;
  }

  Map<String, double> _resolveColumnWidths({
    required List<Truck> rows,
    required TableLayoutPreset preset,
    required double viewportWidth,
  }) {
    final columnKeys = widget.columnNames.keys.toList(growable: false);
    final gapsWidth = columnKeys.length > 1
        ? (columnKeys.length - 1) * _columnGap
        : 0.0;
    final availableForCols = math.max(
      200.0,
      viewportWidth - (_rowHorizontalPadding * 2) - gapsWidth - 14.0,
    );

    final sampled = preset == TableLayoutPreset.fitContent
        ? _computeSampledContentWidths(rows)
        : const <String, double>{};

    final widths = <String, double>{};
    for (final key in columnKeys) {
      final spec = _specFor(key);
      final override = _columnWidthOverrides[key];
      if (override != null) {
        widths[key] = override.clamp(spec.minWidth, 560.0);
        continue;
      }
      widths[key] = switch (preset) {
        TableLayoutPreset.fitScreen => spec.minWidth,
        TableLayoutPreset.fitContent => sampled[key] ?? spec.baseWidth,
        TableLayoutPreset.wide => spec.wideWidth,
      };
    }

    final currentTotal = widths.values.fold<double>(0.0, (a, b) => a + b);
    final flexSum = columnKeys.fold<double>(0.0, (sum, key) {
      final spec = _specFor(key);
      if (spec.isFixed || _columnWidthOverrides.containsKey(key)) return sum;
      return sum + spec.flex;
    });

    if (currentTotal < availableForCols && flexSum > 0) {
      final extra = availableForCols - currentTotal;
      for (final key in columnKeys) {
        final spec = _specFor(key);
        if (spec.isFixed || _columnWidthOverrides.containsKey(key)) continue;
        if (spec.flex <= 0) continue;
        final share = extra * (spec.flex / flexSum);
        final next = widths[key]! + share;
        widths[key] = preset == TableLayoutPreset.fitScreen
            ? next
            : math.min(next, spec.maxWidth + 80.0);
      }
    }

    return widths;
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

      return truck.matchesSearch(q, includeTransportAndNotes: true);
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
      await TruckRepository.instance.updateTruckField(
        truck.id,
        columnName,
        newValue,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Błąd zapisu: ${AppFormatters.cleanErrorMessage(e)}',
              ),
            ),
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
      await TruckRepository.instance.updateGoodField(
        goodId,
        columnName,
        newValue,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Błąd zapisu towaru: ${AppFormatters.cleanErrorMessage(e)}',
              ),
            ),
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
      return await showAppDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: ExpressiveDialogHeader(
            icon: isMultiline ? Icons.notes_outlined : Icons.edit_outlined,
            title: title,
            subtitle: subtitle,
          ),
          content: ResponsiveDialogContent(
            preferredWidth: 400,
            scrollable: true,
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
                  onSubmitted: isMultiline
                      ? null
                      : (value) => Navigator.pop(context, value),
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

  Future<void> _openTruckActionDialog(Truck truck) async {
    final scheme = Theme.of(context).colorScheme;
    final isCancelled = truck.anulowane;
    var confirmingDelete = false;

    final action = await showAppDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: ExpressiveDialogHeader(
              icon: confirmingDelete
                  ? Icons.delete_forever_outlined
                  : (isCancelled
                      ? Icons.restore_rounded
                      : Icons.rule_folder_outlined),
              title: confirmingDelete
                  ? 'Usunąć auto ${truck.id}?'
                  : 'Akcja dla auta ${truck.id}',
              subtitle: confirmingDelete
                  ? 'Ta operacja usunie auto oraz wszystkie jego towary na stałe'
                  : (truck.dostawca.isNotEmpty
                      ? 'Dostawca: ${truck.dostawca}'
                      : 'Wybierz, czy chcesz anulować czy usunąć wpis'),
              badgeColor: confirmingDelete
                  ? scheme.errorContainer
                  : (isCancelled
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest),
              badgeIconColor: confirmingDelete
                  ? scheme.onErrorContainer
                  : (isCancelled
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant),
            ),
            content: ResponsiveDialogContent(
              preferredWidth: 440,
              scrollable: true,
              child: confirmingDelete
                  ? Text(
                      truck.dostawca.isNotEmpty
                          ? 'Dostawca: ${truck.dostawca}\nCzy na pewno chcesz trwale usunąć to auto z bazy danych?'
                          : 'Czy na pewno chcesz trwale usunąć ten wpis z bazy danych?',
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Material(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(14),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => Navigator.pop(context, 'toggle_cancel'),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Icon(
                                    isCancelled
                                        ? Icons.restore_rounded
                                        : Icons.cancel_outlined,
                                    color: isCancelled
                                        ? scheme.primary
                                        : scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isCancelled
                                              ? 'Przywróć auto'
                                              : 'Anuluj auto',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          isCancelled
                                              ? 'Przywróci auto do cennika i kalkulacji zysku'
                                              : 'Wyszarza auto na listach oraz ukrywa w cenniku i zyskach (bez usuwania)',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Material(
                          color: scheme.errorContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(14),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => setDialogState(
                              () => confirmingDelete = true,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.delete_outline,
                                    color: scheme.error,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Usuń trwale z bazy',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: scheme.error,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Nieodwracalnie usuwa auto oraz wszystkie jego towary',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            actions: confirmingDelete
                ? [
                    TextButton(
                      onPressed: () =>
                          setDialogState(() => confirmingDelete = false),
                      child: const Text('Wróć'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                      onPressed: () => Navigator.pop(context, 'delete'),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Usuń auto'),
                    ),
                  ]
                : [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Zamknij'),
                    ),
                  ],
          );
        },
      ),
    );

    if (action == 'delete') {
      await _deleteTruck(truck);
    } else if (action == 'toggle_cancel') {
      await _toggleTruckCancelled(truck);
    }
  }

  Future<void> _deleteTruck(Truck truck) async {
    try {
      await TruckRepository.instance.deleteTruck(truck.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Usunięto auto ${truck.id}')),
          );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Nie udało się usunąć auta: ${AppFormatters.cleanErrorMessage(e)}',
              ),
            ),
          );
      }
    }
  }

  Future<void> _toggleTruckCancelled(Truck truck) async {
    final nextCancelled = !truck.anulowane;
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
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Nie udało się zmienić statusu auta: ${AppFormatters.cleanErrorMessage(e)}',
              ),
            ),
          );
      }
    }
  }

  void _openEditGoods(Truck truck) {
    showAppDialog(
      context: context,
      builder: (_) => EditGoodsDialog(truck: truck),
    );
  }

  void _openCalculatePrice(Truck truck, {int? highlightedGoodIndex}) {
    showAppDialog(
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
    final settings = widget.settingsController ?? AppSettingsController.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([repo, settings]),
      builder: (context, _) {
        final filtered = _filterTrucks(repo.trucks);
        final preset = settings.tablePresetFor(widget.tableId);

        return Column(
          children: [
            _buildToolbar(context, scheme, repo),
            const Divider(height: 1),
            Expanded(
              child: _buildBody(context, scheme, repo, filtered, preset),
            ),
            const Divider(height: 1),
            _buildBottomBar(
              context,
              scheme,
              repo.trucks.length,
              filtered.length,
              preset,
              settings,
            ),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    ColorScheme scheme,
    TruckRepository repo,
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
                () => _statusFilter =
                    v ? TruckStatus.missingTransportInvoice : null,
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
              showAppDialog(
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
    TableLayoutPreset preset,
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
                  _searchDebounce?.cancel();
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

    final columnKeys = widget.columnNames.keys.toList(growable: false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final columnWidths = _resolveColumnWidths(
          rows: rows,
          preset: preset,
          viewportWidth: constraints.maxWidth,
        );
        final gapsTotal = columnKeys.length > 1
            ? (columnKeys.length - 1) * _columnGap
            : 0.0;
        final contentWidth = _rowHorizontalPadding * 2 +
            gapsTotal +
            columnWidths.values.fold<double>(0.0, (a, b) => a + b);
        final tableWidth = math.max(constraints.maxWidth, contentWidth);

        return Scrollbar(
          controller: _verticalController,
          thumbVisibility: true,
          notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
          child: Scrollbar(
            controller: _horizontalController,
            thumbVisibility: true,
            notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
              controller: _horizontalController,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: tableWidth,
                height: constraints.maxHeight,
                child: Column(
                  children: [
                    _buildHeaderRow(scheme, columnKeys, columnWidths),
                    Expanded(
                      child: ListView.builder(
                        controller: _verticalController,
                        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final truck = rows[index];
                          final rowHeight = truck.goods.length >= 3
                              ? (truck.goods.length * 36.0).clamp(84.0, 220.0)
                              : 84.0;
                          return _VirtualTableRow(
                            key: ValueKey('table_row_${widget.tableId}_${truck.id}'),
                            index: index,
                            rowHeight: rowHeight,
                            horizontalPadding: _rowHorizontalPadding,
                            columnGap: _columnGap,
                            truck: truck,
                            columnKeys: columnKeys,
                            columnWidths: columnWidths,
                            useProduceIconsForGoods:
                                widget.useProduceIconsForGoods,
                            onEditTruckCell: (col) => _editTruckCell(truck, col),
                            onEditGoodCell: (good, col) =>
                                _editGoodCell(truck, good, col),
                            onOpenEditGoods: () => _openEditGoods(truck),
                            onOpenCalculatePrice: (goodIndex) =>
                                _openCalculatePrice(
                              truck,
                              highlightedGoodIndex: goodIndex,
                            ),
                            onOpenActionDialog: () =>
                                _openTruckActionDialog(truck),
                          );
                        },
                      ),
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

  Widget _buildHeaderRow(
    ColorScheme scheme,
    List<String> columnKeys,
    Map<String, double> columnWidths,
  ) {
    return Container(
      height: _headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: _rowHorizontalPadding),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.72),
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant, width: 0.8),
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < columnKeys.length; i++) ...[
            if (i > 0) const SizedBox(width: _columnGap),
            _buildHeaderCell(
              scheme: scheme,
              columnKey: columnKeys[i],
              label: widget.columnNames[columnKeys[i]] ?? columnKeys[i],
              width: columnWidths[columnKeys[i]]!,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeaderCell({
    required ColorScheme scheme,
    required String columnKey,
    required String label,
    required double width,
  }) {
    final spec = _specFor(columnKey);
    final resizable = !spec.isFixed;

    return SizedBox(
      width: width,
      height: _headerHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (resizable)
            Positioned(
              right: 0,
              top: 6,
              bottom: 6,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (details) {
                    setState(() {
                      final current =
                          _columnWidthOverrides[columnKey] ?? width;
                      _columnWidthOverrides[columnKey] =
                          (current + details.delta.dx)
                              .clamp(spec.minWidth, 560.0);
                    });
                  },
                  onDoubleTap: () {
                    setState(() => _columnWidthOverrides.remove(columnKey));
                  },
                  child: Container(
                    width: 6,
                    alignment: Alignment.center,
                    child: Container(
                      width: 1,
                      height: 20,
                      color: scheme.onPrimaryContainer.withValues(alpha: 0.18),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
    ColorScheme scheme,
    int totalCount,
    int visibleCount,
    TableLayoutPreset preset,
    AppSettingsController settings,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      color: scheme.surface,
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            visibleCount == totalCount
                ? 'Wyświetlono: $totalCount aut'
                : 'Wyświetlono: $visibleCount z $totalCount aut',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Układ kolumn:',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(width: 10),
              SegmentedButton<TableLayoutPreset>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: WidgetStateProperty.all(
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  ),
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return scheme.secondaryContainer;
                    }
                    return scheme.surfaceContainerLow;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return scheme.onSecondaryContainer;
                    }
                    return scheme.onSurfaceVariant;
                  }),
                  side: WidgetStateProperty.all(
                    BorderSide(color: scheme.outlineVariant),
                  ),
                ),
                segments: [
                  for (final option in TableLayoutPreset.values)
                    ButtonSegment(
                      value: option,
                      label: Text(option.label),
                    ),
                ],
                selected: {preset},
                onSelectionChanged: (next) {
                  if (next.isEmpty) return;
                  setState(() => _columnWidthOverrides.clear());
                  settings.setTablePresetFor(widget.tableId, next.first);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VirtualTableRow extends StatefulWidget {
  const _VirtualTableRow({
    super.key,
    required this.index,
    required this.rowHeight,
    required this.horizontalPadding,
    required this.columnGap,
    required this.truck,
    required this.columnKeys,
    required this.columnWidths,
    required this.useProduceIconsForGoods,
    required this.onEditTruckCell,
    required this.onEditGoodCell,
    required this.onOpenEditGoods,
    required this.onOpenCalculatePrice,
    required this.onOpenActionDialog,
  });

  final int index;
  final double rowHeight;
  final double horizontalPadding;
  final double columnGap;
  final Truck truck;
  final List<String> columnKeys;
  final Map<String, double> columnWidths;
  final bool useProduceIconsForGoods;
  final ValueChanged<String> onEditTruckCell;
  final void Function(GoodItem good, String columnName) onEditGoodCell;
  final VoidCallback onOpenEditGoods;
  final ValueChanged<int?> onOpenCalculatePrice;
  final VoidCallback onOpenActionDialog;

  @override
  State<_VirtualTableRow> createState() => _VirtualTableRowState();
}

class _VirtualTableRowState extends State<_VirtualTableRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final truck = widget.truck;
    final isCancelled = truck.anulowane;

    final hoverTint = scheme.primary.withValues(alpha: 0.07);
    final baseColor = isCancelled
        ? (isDark ? const Color(0xFF282A2F) : const Color(0xFFE7E9EC))
        : (widget.index.isOdd ? scheme.surfaceContainerLow : scheme.surface);
    final rowBg = _hovered ? Color.alphaBlend(hoverTint, baseColor) : baseColor;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        height: widget.rowHeight,
        padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
        decoration: BoxDecoration(
          color: rowBg,
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.55),
              width: 0.6,
            ),
          ),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(fontSize: 14, color: scheme.onSurface),
          child: Row(
            children: [
              for (var i = 0; i < widget.columnKeys.length; i++) ...[
                if (i > 0) SizedBox(width: widget.columnGap),
                SizedBox(
                  width: widget.columnWidths[widget.columnKeys[i]]!,
                  height: widget.rowHeight,
                  child: _buildCell(scheme, widget.columnKeys[i]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCell(ColorScheme scheme, String columnName) {
    final truck = widget.truck;
    final isCancelled = truck.anulowane;

    if (columnName == 'akcje') {
      return Material(
        type: MaterialType.transparency,
        child: Center(
          child: IconButton(
            tooltip: 'Anuluj lub usuń auto ${truck.id}',
            icon: Icon(
              isCancelled
                  ? Icons.restore_rounded
                  : Icons.cancel_outlined,
              color: isCancelled ? scheme.primary : scheme.error,
            ),
            onPressed: widget.onOpenActionDialog,
          ),
        ),
      );
    }

    if (columnName == 'edytuj_towary') {
      return Material(
        type: MaterialType.transparency,
        child: Center(
          child: Opacity(
            opacity: isCancelled ? 0.45 : 1.0,
            child: IconButton(
              tooltip: 'Edytuj towary (${truck.id})',
              icon: const Icon(Icons.edit_note),
              onPressed: widget.onOpenEditGoods,
            ),
          ),
        ),
      );
    }

    if (columnName == 'rozlicz') {
      return Material(
        type: MaterialType.transparency,
        child: Center(
          child: Opacity(
            opacity: isCancelled ? 0.45 : 1.0,
            child: IconButton.filledTonal(
              tooltip: 'Rozlicz ceny auta ${truck.id}',
              icon: const Icon(Icons.calculate_outlined, size: 20),
              onPressed: () => widget.onOpenCalculatePrice(null),
            ),
          ),
        ),
      );
    }

    if (AppFormatters.goodsColumns.contains(columnName)) {
      if (truck.goods.isEmpty) return const SizedBox.shrink();
      return Column(
        children: [
          for (var goodIndex = 0;
              goodIndex < truck.goods.length;
              goodIndex++)
            Expanded(
              child: CustomCellWidget(
                data: truck.goods[goodIndex].valueForColumn(columnName),
                columnName: columnName,
                rowId: truck.id,
                useProduceIcons: widget.useProduceIconsForGoods,
                isCancelled: isCancelled,
                onEdit: (columnName == 'cena_pl' ||
                        columnName == 'cena_opakowanie')
                    ? () => widget.onOpenCalculatePrice(goodIndex)
                    : () =>
                        widget.onEditGoodCell(truck.goods[goodIndex], columnName),
              ),
            ),
        ],
      );
    }

    return CustomCellWidget(
      data: truck.valueForColumn(columnName),
      columnName: columnName,
      rowId: truck.id,
      isCancelled: isCancelled,
      onEdit: () => widget.onEditTruckCell(columnName),
    );
  }
}
