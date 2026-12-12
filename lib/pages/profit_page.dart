import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../dialogs/calculate_price.dart';
import '../dialogs/show_truck.dart';
import '../dialogs/truck_correction_dialog.dart';
import '../models/truck.dart';
import '../services/image_clipboard_service.dart';
import '../state/app_navigation.dart';
import '../state/pz_list_repository.dart';
import '../state/truck_repository.dart';
import '../utils/profit_calculator.dart';
import '../utils/pz_calculator.dart';
import '../widgets/profit_truck_card.dart';
import '../widgets/state_views.dart';
import 'active_prices_page.dart';

enum _ProfitBoardFilter {
  all,
  unsettled,
  withProfit,
  readyOnly,
  activeOrToday,
}

/// Dedicated profit calculation page for trucks and individual products.
///
/// Users enter the average gross selling price (`zł/kg` or `zł/op.`) per product;
/// entries auto-save to MySQL (`goods.cena_sprzedazy` and `goods.cena_sprzedazy_jednostka`)
/// and can be copied as clean mobile-friendly screenshots matching [ActivePricesPage].
class ProfitPage extends StatefulWidget {
  const ProfitPage({
    super.key,
    this.trucksOverride,
    this.todayOverride,
    this.onSaveSellingPriceOverride,
    this.onSaveCorrectionOverride,
    this.onCopyScreenshotOverride,
  });

  /// Optional truck list override used by widget tests.
  final List<Truck>? trucksOverride;

  /// Optional reference date override used by widget tests.
  final DateTime? todayOverride;

  /// Optional persistence override used by widget tests.
  final Future<void> Function(int goodId, String price, SellingPriceUnit unit)?
      onSaveSellingPriceOverride;

  /// Optional truck correction persistence override used by widget tests.
  final Future<void> Function(String truckId, String korektaPln, String notatka)?
      onSaveCorrectionOverride;

  /// Optional screenshot copy override used by widget tests.
  final Future<void> Function(BuildContext context, Widget screenshotWidget)?
      onCopyScreenshotOverride;

  @override
  State<ProfitPage> createState() => _ProfitPageState();
}

class _ProfitPageState extends State<ProfitPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final Map<String, GoodSellingInput> _draftInputs = {};
  final Map<String, ({String korekta, String notatka})> _correctionOverrides =
      {};
  final Map<String, Timer> _saveTimers = {};
  final Map<String, ({int goodId, GoodSellingInput input})> _pendingSaves = {};
  final Set<String> _savingKeys = {};

  String _searchQuery = '';
  _ProfitBoardFilter _filter = _ProfitBoardFilter.all;
  String? _copyingTruckId;
  int _draftPresenceVersion = 0;

  List<Truck>? _cachedCountsTrucks;
  int? _cachedCountsDayKey;
  int _cachedCountsDraftVersion = -1;
  ({int total, int unsettled, int withProfit, int ready, int active})?
      _cachedCounts;

  List<Truck>? _cachedListTrucks;
  int? _cachedListDayKey;
  int _cachedListDraftVersion = -1;
  _ProfitBoardFilter? _cachedListFilter;
  String? _cachedListQuery;
  List<Truck> _cachedVisibleTrucks = const [];

  @override
  void initState() {
    super.initState();
    if (widget.trucksOverride == null) {
      TruckRepository.instance.loadTrucks();
    }
    AppNavigationController.instance.addListener(_onNavigationChanged);
    AppNavigationController.instance.registerTabActions(
      AppTabIndex.profit,
      onFocusSearch: () {
        if (!mounted) return;
        _searchFocusNode.requestFocus();
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      },
      onRefresh: () {
        if (mounted && widget.trucksOverride == null) {
          _refreshFromDatabase(TruckRepository.instance);
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consumePendingProfitTruck();
    });
  }

  @override
  void dispose() {
    AppNavigationController.instance.removeListener(_onNavigationChanged);
    AppNavigationController.instance.unregisterTabActions(AppTabIndex.profit);
    for (final timer in _saveTimers.values) {
      timer.cancel();
    }
    _saveTimers.clear();
    // Flush any unsaved valid edits before leaving the page.
    final remainingKeys = _pendingSaves.keys.toList();
    for (final key in remainingKeys) {
      unawaited(_flushSave(key));
    }
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onNavigationChanged() {
    if (!mounted) return;
    if (AppNavigationController.instance.activeTabIndex == AppTabIndex.profit) {
      _consumePendingProfitTruck();
    }
  }

  void _consumePendingProfitTruck() {
    final targetId = AppNavigationController.instance.takePendingProfitTruckId();
    if (targetId == null || targetId.isEmpty) return;

    setState(() {
      _filter = _ProfitBoardFilter.all;
      _searchQuery = targetId;
      _searchController.value = TextEditingValue(
        text: targetId,
        selection: TextSelection.collapsed(offset: targetId.length),
      );
    });
  }

  void _openTruckInPz(Truck truck) {
    final linkedCodes = parseStoredPzCodes(truck.nrPz);
    final codes = linkedCodes.isNotEmpty
        ? linkedCodes
        : PzListRepository.instance.findPzCodesForTruckId(truck.id);
    AppNavigationController.instance.openPzForCodes(codes);
  }

  GoodSellingInput _inputForGood(Truck truck, GoodItem good, int index) {
    final key = profitGoodStorageKey(truck, good, index);
    final draft = _draftInputs[key];
    if (draft != null) return draft;
    return GoodSellingInput(
      rawPrice: good.cenaSprzedazy,
      unit: SellingPriceUnit.fromStorageKey(good.cenaSprzedazyJednostka),
    );
  }

  List<GoodSellingInput> _inputsForTruck(Truck truck) {
    return [
      for (var i = 0; i < truck.goods.length; i++)
        _inputForGood(truck, truck.goods[i], i),
    ];
  }

  bool _hasAnyPriceForTruck(Truck truck) {
    for (var i = 0; i < truck.goods.length; i++) {
      if (_inputForGood(truck, truck.goods[i], i).rawPrice.trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  /// True when a truck has at least one good without a selling price yet.
  bool _isTruckUnsettled(Truck truck) {
    if (truck.goods.isEmpty) return false;
    for (var i = 0; i < truck.goods.length; i++) {
      if (_inputForGood(truck, truck.goods[i], i).rawPrice.trim().isEmpty) {
        return true;
      }
    }
    return false;
  }

  String? _normalizePersistablePrice(
    String raw, {
    required bool allowTrailingSeparator,
  }) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    final hasTrailingSep = trimmed.endsWith(',') || trimmed.endsWith('.');
    if (hasTrailingSep) {
      if (!allowTrailingSeparator) return null;
      trimmed = trimmed.substring(0, trimmed.length - 1).trim();
      if (trimmed.isEmpty) return '';
    }

    final parsed = double.tryParse(trimmed.replaceAll(',', '.'));
    if (parsed == null || parsed < 0) return null;
    return trimmed;
  }

  void _handleGoodInputChanged({
    required String storageKey,
    required GoodItem good,
    required GoodSellingInput input,
    bool immediate = false,
  }) {
    final prevRaw = _draftInputs[storageKey]?.rawPrice ?? good.cenaSprzedazy;
    final presenceChanged =
        prevRaw.trim().isEmpty != input.rawPrice.trim().isEmpty;

    setState(() {
      _draftInputs[storageKey] = input;
      if (presenceChanged) {
        _draftPresenceVersion++;
      }
    });

    final goodId = good.id;
    if (goodId == null) return;

    _saveTimers.remove(storageKey)?.cancel();

    final normalized = _normalizePersistablePrice(
      input.rawPrice,
      allowTrailingSeparator: immediate,
    );
    if (normalized == null) {
      _pendingSaves.remove(storageKey);
      return;
    }

    _pendingSaves[storageKey] = (
      goodId: goodId,
      input: GoodSellingInput(rawPrice: normalized, unit: input.unit),
    );

    if (immediate) {
      unawaited(_flushSave(storageKey));
    } else {
      _saveTimers[storageKey] = Timer(
        const Duration(milliseconds: 450),
        () => unawaited(_flushSave(storageKey)),
      );
    }
  }

  Future<void> _flushSave(String storageKey) async {
    _saveTimers.remove(storageKey)?.cancel();
    final pending = _pendingSaves.remove(storageKey);
    if (pending == null) return;

    if (mounted) {
      setState(() => _savingKeys.add(storageKey));
    }

    try {
      if (widget.onSaveSellingPriceOverride != null) {
        await widget.onSaveSellingPriceOverride!(
          pending.goodId,
          pending.input.rawPrice,
          pending.input.unit,
        );
      } else {
        await TruckRepository.instance.updateGoodSellingPrice(
          goodId: pending.goodId,
          cenaSprzedazy: pending.input.rawPrice,
          jednostka: pending.input.unit.storageKey,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Nie udało się zapisać ceny sprzedaży: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _savingKeys.remove(storageKey));
      }
    }
  }

  Future<void> _refreshFromDatabase(TruckRepository repo) async {
    // Discard clean local drafts so fresh database values show up after reload.
    final beforeCount = _draftInputs.length;
    _draftInputs.removeWhere(
      (key, _) => !_pendingSaves.containsKey(key) && !_savingKeys.contains(key),
    );
    _correctionOverrides.clear();
    if (_draftInputs.length != beforeCount) {
      _draftPresenceVersion++;
    }
    await repo.refresh();
  }

  Truck _effectiveTruck(Truck truck) {
    final override = _correctionOverrides[truck.id];
    if (override == null) return truck;
    return truck.copyWith(
      korekta: override.korekta,
      korektaNotatka: override.notatka,
    );
  }

  Future<void> _openCorrectionDialog(Truck truck) async {
    final result = await showDialog<({String korekta, String notatka})>(
      context: context,
      builder: (_) => TruckCorrectionDialog(
        truck: truck,
        onSaveOverride: widget.onSaveCorrectionOverride,
      ),
    );
    if (result == null || !mounted) return;

    if (widget.trucksOverride != null) {
      setState(() {
        _correctionOverrides[truck.id] = result;
      });
    }

    final hasValue = result.korekta.trim().isNotEmpty;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          hasValue
              ? 'Zapisano korektę dla auta ${truck.id}'
              : 'Usunięto korektę z auta ${truck.id}',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _copyTruckProfitScreenshot(
    TruckProfitResult result,
    DateTime today,
  ) async {
    if (_copyingTruckId != null) return;
    setState(() => _copyingTruckId = result.truck.id);

    try {
      final scheme = Theme.of(context).colorScheme;
      final screenshotWidget = Container(
        color: scheme.brightness == Brightness.dark
            ? scheme.surface
            : const Color(0xFFF3F5FA),
        padding: const EdgeInsets.all(16),
        child: TruckProfitScreenshotCard(
          result: result,
          today: today,
        ),
      );

      if (widget.onCopyScreenshotOverride != null) {
        await widget.onCopyScreenshotOverride!(context, screenshotWidget);
      } else {
        await ImageClipboardService.copyWidgetScreenshotToClipboard(
          context: context,
          widget: screenshotWidget,
          logicalWidth: 500,
          pixelRatio: 2.5,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Skopiowano screen zysku auta ${result.truck.id} do schowka',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nie udało się skopiować screena: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _copyingTruckId = null);
      }
    }
  }

  int _dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  ({int total, int unsettled, int withProfit, int ready, int active}) _computeCounts(
    List<Truck> sourceTrucks,
    DateTime today,
  ) {
    final dayKey = _dayKey(today);
    if (_cachedCounts != null &&
        identical(_cachedCountsTrucks, sourceTrucks) &&
        _cachedCountsDayKey == dayKey &&
        _cachedCountsDraftVersion == _draftPresenceVersion) {
      return _cachedCounts!;
    }

    var total = 0;
    var unsettled = 0;
    var withProfit = 0;
    var ready = 0;
    var active = 0;
    for (final truck in sourceTrucks) {
      if (truck.anulowane) continue;
      total++;
      if (_isTruckUnsettled(truck)) unsettled++;
      if (_hasAnyPriceForTruck(truck)) withProfit++;
      if (isTruckReadyForProfit(truck)) ready++;
      if (isTruckActiveOrToday(truck, now: today)) active++;
    }

    _cachedCountsTrucks = sourceTrucks;
    _cachedCountsDayKey = dayKey;
    _cachedCountsDraftVersion = _draftPresenceVersion;
    _cachedCounts = (
      total: total,
      unsettled: unsettled,
      withProfit: withProfit,
      ready: ready,
      active: active,
    );
    return _cachedCounts!;
  }

  List<Truck> _selectAndSortTrucks(List<Truck> allTrucks, DateTime today) {
    final dayKey = _dayKey(today);
    if (identical(_cachedListTrucks, allTrucks) &&
        _cachedListDayKey == dayKey &&
        _cachedListDraftVersion == _draftPresenceVersion &&
        _cachedListFilter == _filter &&
        _cachedListQuery == _searchQuery) {
      return _cachedVisibleTrucks;
    }

    final q = _searchQuery.trim().toLowerCase();

    final filtered = allTrucks.where((truck) {
      if (truck.anulowane) return false;
      final matchesScope = switch (_filter) {
        _ProfitBoardFilter.all => true,
        _ProfitBoardFilter.unsettled => _isTruckUnsettled(truck),
        _ProfitBoardFilter.withProfit => _hasAnyPriceForTruck(truck),
        _ProfitBoardFilter.readyOnly => isTruckReadyForProfit(truck),
        _ProfitBoardFilter.activeOrToday =>
          isTruckActiveOrToday(truck, now: today),
      };
      if (!matchesScope) return false;
      if (q.isEmpty) return true;

      return truck.id.toLowerCase().contains(q) ||
          truck.nrRejAuta.toLowerCase().contains(q) ||
          truck.dostawca.toLowerCase().contains(q) ||
          truck.goodsSummary.toLowerCase().contains(q) ||
          truck.nrPz.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) => compareTruckIdsDesc(a.id, b.id));

    _cachedListTrucks = allTrucks;
    _cachedListDayKey = dayKey;
    _cachedListDraftVersion = _draftPresenceVersion;
    _cachedListFilter = _filter;
    _cachedListQuery = _searchQuery;
    _cachedVisibleTrucks = filtered;
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;
    final today = (widget.todayOverride ?? DateTime.now()).toLocal();

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final sourceTrucks = widget.trucksOverride ?? repo.trucks;
        final counts = _computeCounts(sourceTrucks, today);
        final totalCount = counts.total;
        final unsettledCount = counts.unsettled;
        final withProfitCount = counts.withProfit;
        final readyCount = counts.ready;
        final activeCount = counts.active;

        final visibleTrucks = _selectAndSortTrucks(sourceTrucks, today);

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                          Icons.trending_up_rounded,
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
                              'Kalkulator zysku',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Zysk na aucie i produkcie ze średniej ceny sprzedaży (brutto)',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 300,
                        child: TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Szukaj auta, dostawcy, towaru...',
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
                      const SizedBox(width: 10),
                      IconButton.filledTonal(
                        tooltip: 'Odśwież (F5)',
                        onPressed:
                            widget.trucksOverride != null || repo.isLoading
                                ? null
                                : () => _refreshFromDatabase(repo),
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
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ChoiceChip(
                        label: Text('Wszystkie ($totalCount)'),
                        selected: _filter == _ProfitBoardFilter.all,
                        onSelected: (_) =>
                            setState(() => _filter = _ProfitBoardFilter.all),
                      ),
                      ChoiceChip(
                        label: Text('Tylko nierozliczone ($unsettledCount)'),
                        selected: _filter == _ProfitBoardFilter.unsettled,
                        onSelected: (_) => setState(
                          () => _filter = _ProfitBoardFilter.unsettled,
                        ),
                      ),
                      ChoiceChip(
                        label: Text('Z wyliczonym zyskiem ($withProfitCount)'),
                        selected: _filter == _ProfitBoardFilter.withProfit,
                        onSelected: (_) => setState(
                          () => _filter = _ProfitBoardFilter.withProfit,
                        ),
                      ),
                      ChoiceChip(
                        label: Text('Rozliczone ($readyCount)'),
                        selected: _filter == _ProfitBoardFilter.readyOnly,
                        onSelected: (_) => setState(
                          () => _filter = _ProfitBoardFilter.readyOnly,
                        ),
                      ),
                      ChoiceChip(
                        label: Text('W drodze / dzisiaj ($activeCount)'),
                        selected: _filter == _ProfitBoardFilter.activeOrToday,
                        onSelected: (_) => setState(
                          () => _filter = _ProfitBoardFilter.activeOrToday,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: _buildBody(context, scheme, repo, visibleTrucks, today),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    ColorScheme scheme,
    TruckRepository repo,
    List<Truck> visibleTrucks,
    DateTime today,
  ) {
    if (widget.trucksOverride == null && repo.isLoading && !repo.hasLoadedOnce) {
      return const Center(child: CircularProgressIndicator());
    }

    if (widget.trucksOverride == null &&
        repo.error != null &&
        repo.trucks.isEmpty) {
      return DatabaseErrorView(
        message: repo.error!,
        onRetry: () => _refreshFromDatabase(repo),
      );
    }

    if (visibleTrucks.isEmpty) {
      final emptyMsg = switch (_filter) {
        _ProfitBoardFilter.unsettled =>
          'Wszystkie auta mają już wpisane ceny sprzedaży.',
        _ProfitBoardFilter.withProfit =>
          'Brak aut z wpisaną ceną sprzedaży — wpisz średnią cenę przy dowolnym aucie.',
        _ProfitBoardFilter.readyOnly =>
          'Brak aut z rozliczoną ceną zakupu (Cena PL).',
        _ProfitBoardFilter.activeOrToday =>
          'Brak aut w drodze ani z dzisiejszego dnia.',
        _ProfitBoardFilter.all => _searchQuery.isNotEmpty
            ? 'Brak aut pasujących do wyszukiwania.'
            : 'Brak aut w bazie danych.',
      };

      return EmptyStateView(
        icon: Icons.trending_up_rounded,
        title: emptyMsg,
      );
    }

    return ListView.separated(
      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
      itemCount: visibleTrucks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 18),
      itemBuilder: (context, index) {
        final truck = _effectiveTruck(visibleTrucks[index]);
        final inputs = _inputsForTruck(truck);
        final profitResult = calculateTruckProfit(truck: truck, inputs: inputs);

        return TruckProfitCard(
          key: ValueKey('profit_truck_${truck.id}'),
          result: profitResult,
          inputs: inputs,
          savingKeys: _savingKeys,
          today: today,
          isCopying: _copyingTruckId == truck.id,
          onGoodInputChanged: (goodIndex, updated, {bool immediate = false}) {
            final good = truck.goods[goodIndex];
            final storageKey = profitGoodStorageKey(truck, good, goodIndex);
            _handleGoodInputChanged(
              storageKey: storageKey,
              good: good,
              input: updated,
              immediate: immediate,
            );
          },
          onEditCorrection: () => _openCorrectionDialog(truck),
          onCopyScreenshot: () =>
              _copyTruckProfitScreenshot(profitResult, today),
          onOpenDetails: () => showDialog(
            context: context,
            builder: (_) => ShowTruckDialog(truckId: truck.id),
          ),
          onOpenCalculator: (goodIndex) => showDialog(
            context: context,
            builder: (_) => CalculatePriceDialog(
              truck: truck,
              highlightedGoodIndex: goodIndex,
            ),
          ),
          onOpenPz: () => _openTruckInPz(truck),
        );
      },
    );
  }
}
