import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dialogs/edit_pz_row_dialog.dart';
import '../dialogs/save_pz_to_truck_dialog.dart';
import '../dialogs/show_truck.dart';
import '../dialogs/symfonia_config_dialog.dart';
import '../models/truck.dart';
import '../services/symfonia_pz_service.dart';
import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../state/pz_list_repository.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/profit_calculator.dart';
import '../utils/pz_calculator.dart';
import '../widgets/expressive.dart';

enum _PzTableFilter { all, suspicious }

/// Read-only Symfonia PZ sales settlement page.
///
/// Replaces the standalone Excel export from `aps_pz` with an interactive
/// table that highlights suspicious rows (gray for FV/PZ quantity mismatches,
/// red for duplicate WZ codes), computes RW / SUMA / ŚREDNIA live, and saves
/// the resulting gross selling price + `trucks.nr_pz` link into MySQL.
class PzPage extends StatefulWidget {
  const PzPage({
    super.key,
    this.symfoniaClient,
    this.pzListRepository,
    this.settingsController,
    this.trucksOverride,
    this.onSavePzSellingPriceOverride,
  });

  /// Optional Symfonia ODBC client override used in tests.
  final SymfoniaPzClient? symfoniaClient;

  /// Optional PZ autocomplete list repository override used in tests.
  final PzListRepository? pzListRepository;

  /// Optional app settings controller override (for active season).
  final AppSettingsController? settingsController;

  /// Optional truck list override used in tests.
  final List<Truck>? trucksOverride;

  /// Optional persistence callback override used in tests.
  final Future<void> Function({
    required String truckId,
    required int goodId,
    required String cenaSprzedazy,
    required String jednostka,
    String? nrPz,
  })? onSavePzSellingPriceOverride;

  @override
  State<PzPage> createState() => _PzPageState();
}

/// Controller subclass that can nudge `RawAutocomplete` to re-run
/// `optionsBuilder` when async options finish loading while focused.
class _RefreshableTextEditingController extends TextEditingController {
  void notifyOptionsChanged() {
    // RawAutocomplete skips updating `_options` whenever `value.text == _lastFieldText`.
    // Synchronously toggling text and restoring `saved` bumps `_onChangedCallId`
    // so the transient call is discarded and the restored value refreshes `_options`.
    final saved = value;
    value = TextEditingValue(
      text: '${saved.text}\u200B',
      selection: const TextSelection.collapsed(offset: 0),
    );
    value = saved;
  }
}

class _PzSlot {
  _PzSlot()
      : controller = _RefreshableTextEditingController(),
        focusNode = FocusNode();

  final _RefreshableTextEditingController controller;
  final FocusNode focusNode;

  void dispose() {
    controller.dispose();
    focusNode.dispose();
  }
}

class _PzPageState extends State<PzPage> {
  static const SymfoniaPzItem _loadingAutocompleteSentinel =
      SymfoniaPzItem(kod: '');

  SymfoniaPzClient get _symfonia =>
      widget.symfoniaClient ?? SymfoniaPzService.instance;

  late final PzListRepository _listRepo;
  late final bool _ownsListRepo;
  late String _lastSeason;

  final List<_PzSlot> _pzSlots = [_PzSlot()];

  SymfoniaOdbcConfig _odbcConfig = const SymfoniaOdbcConfig();
  List<SymfoniaPzItem> _pzItems = const [];
  final Map<String, String> _supplierByPz = {};
  final Map<String, String> _opisByPz = {};
  List<String> _goodsOnSelectedPz = const [];

  bool _isLoadingLists = false;
  bool _isLoadingPzGoods = false;
  bool _isFetchingSales = false;
  bool _hasLoadedGoodsForCurrentPz = false;
  String? _listsError;
  String? _fetchError;

  // Monotonically increasing request counter to ignore stale async completions.
  int _requestSeq = 0;
  Timer? _stepLookupTimer;
  final ScrollController _tableHorizontalController = ScrollController();

  // Currently selected / loaded dataset
  String? _selectedTowar;
  String? _loadedPz;
  String? _loadedTowar;
  double _totalPzFromDb = 0.0;
  List<PzSaleRow>? _rows;
  double? _manualRwOverride;
  _PzTableFilter _tableFilter = _PzTableFilter.all;

  // Local test-mode truck state when trucksOverride is provided.
  List<Truck>? _localTrucksOverride;

  List<Truck> get _trucks =>
      _localTrucksOverride ??
      widget.trucksOverride ??
      TruckRepository.instance.trucks;

  @override
  void initState() {
    super.initState();
    _localTrucksOverride = widget.trucksOverride;
    if (widget.trucksOverride == null) {
      TruckRepository.instance.loadTrucks();
    }

    if (widget.pzListRepository != null) {
      _listRepo = widget.pzListRepository!;
      _ownsListRepo = false;
    } else if (widget.symfoniaClient != null ||
        (widget.settingsController != null &&
            !identical(
              widget.settingsController,
              AppSettingsController.instance,
            ))) {
      _listRepo = PzListRepository(
        client: widget.symfoniaClient,
        settingsController: widget.settingsController,
      );
      _ownsListRepo = true;
    } else {
      _listRepo = PzListRepository.instance;
      _ownsListRepo = false;
    }
    _lastSeason = _listRepo.activeSeason;

    _syncFromListRepo();
    _listRepo.addListener(_onPzListRepoChanged);
    _listRepo.ensureLoaded();

    AppNavigationController.instance.addListener(_onNavigationChanged);
    AppNavigationController.instance.registerTabActions(
      AppTabIndex.pz,
      onFocusSearch: () {
        if (!mounted || _pzSlots.isEmpty) return;
        final slot = _pzSlots.first;
        slot.focusNode.requestFocus();
        slot.controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: slot.controller.text.length,
        );
      },
      onRefresh: () {
        if (!mounted) return;
        if (_activePzCodes().isNotEmpty) {
          _loadActivePzs(preferredTowar: _selectedTowar, bypassCache: true);
        } else if (!_isLoadingLists) {
          _refreshAutocompleteLists();
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consumePendingNavigationPzCodes();
    });
  }

  @override
  void didUpdateWidget(covariant PzPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trucksOverride != oldWidget.trucksOverride) {
      _localTrucksOverride = widget.trucksOverride;
    }
  }

  @override
  void dispose() {
    _stepLookupTimer?.cancel();
    _tableHorizontalController.dispose();
    AppNavigationController.instance.removeListener(_onNavigationChanged);
    AppNavigationController.instance.unregisterTabActions(AppTabIndex.pz);
    _listRepo.removeListener(_onPzListRepoChanged);
    if (_ownsListRepo) {
      _listRepo.dispose();
    }
    for (final slot in _pzSlots) {
      slot.dispose();
    }
    super.dispose();
  }

  void _onNavigationChanged() {
    if (!mounted) return;
    if (AppNavigationController.instance.activeTabIndex == AppTabIndex.pz) {
      _consumePendingNavigationPzCodes();
    }
  }

  void _consumePendingNavigationPzCodes() {
    final nav = AppNavigationController.instance;
    final codes = nav.takePendingPzCodes();
    final truckId = nav.takePendingPzTruckId();
    if (codes != null && codes.isNotEmpty) {
      _applyAndLoadPzCodes(codes);
      return;
    }
    if (truckId != null && truckId.isNotEmpty) {
      unawaited(_resolveAndLoadPzForTruckId(truckId));
    }
  }

  void _applyAndLoadPzCodes(List<String> codes) {
    final limited = codes.take(maxCombinedPzCount).toList();
    setState(() {
      while (_pzSlots.length < limited.length) {
        _pzSlots.add(_PzSlot());
      }
      while (_pzSlots.length > limited.length && _pzSlots.length > 1) {
        _pzSlots.removeLast().dispose();
      }
      for (var i = 0; i < limited.length; i++) {
        final code = limited[i];
        _pzSlots[i].controller.value = TextEditingValue(
          text: code,
          selection: TextSelection.collapsed(offset: code.length),
        );
      }
    });
    _loadActivePzs();
  }

  Future<void> _resolveAndLoadPzForTruckId(String truckId) async {
    final seq = ++_requestSeq;
    var matched = _listRepo.findPzCodesForTruckId(truckId);
    if (matched.isEmpty) {
      await _listRepo.ensureLoaded(force: _listRepo.hasLoadedOnce);
      if (!mounted || seq != _requestSeq) return;
      matched = _listRepo.findPzCodesForTruckId(truckId);
    }
    if (!mounted || seq != _requestSeq) return;
    if (matched.isNotEmpty) {
      _applyAndLoadPzCodes(matched);
      return;
    }
    if (_listsError == null) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Nie znaleziono dokumentu PZ dla auta $truckId w sezonie ${_listRepo.activeSeason}.',
            ),
          ),
        );
    }
  }

  void _syncFromListRepo() {
    _odbcConfig = _listRepo.config;
    _pzItems = _listRepo.pzItems;
    _isLoadingLists = _listRepo.isLoading;
    _listsError = _listRepo.error;
    for (final item in _pzItems) {
      _rememberPzMeta(
        item.kod,
        supplier: item.dostawca,
        opis: item.opis,
      );
    }
  }

  void _onPzListRepoChanged() {
    if (!mounted) return;
    final hadItems = _pzItems.isNotEmpty;
    final wasLoading = _isLoadingLists;
    final seasonChanged = _listRepo.activeSeason != _lastSeason;
    setState(() {
      if (seasonChanged) {
        _lastSeason = _listRepo.activeSeason;
        _stepLookupTimer?.cancel();
        _requestSeq++;
        _supplierByPz.clear();
        _opisByPz.clear();
        while (_pzSlots.length > 1) {
          _pzSlots.removeLast().dispose();
        }
        if (_pzSlots.isNotEmpty) {
          _pzSlots.first.controller.clear();
        }
        _goodsOnSelectedPz = const [];
        _hasLoadedGoodsForCurrentPz = false;
        _selectedTowar = null;
        _loadedPz = null;
        _loadedTowar = null;
        _rows = null;
        _manualRwOverride = null;
        _fetchError = null;
        _isLoadingPzGoods = false;
        _isFetchingSales = false;
      }
      _syncFromListRepo();
    });

    // If the user already focused a PZ field while lists were loading,
    // immediately refresh RawAutocomplete so the dropdown opens with real items.
    if ((wasLoading && !_isLoadingLists) || (!hadItems && _pzItems.isNotEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final slot in _pzSlots) {
          if (slot.focusNode.hasFocus) {
            slot.controller.notifyOptionsChanged();
          }
        }
      });
    }
  }

  List<String> _activePzCodes() {
    final seen = <String>{};
    final result = <String>[];
    for (final slot in _pzSlots) {
      final trimmed = slot.controller.text.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed.toLowerCase())) {
        result.add(trimmed);
      }
    }
    return result;
  }

  String _supplierForPz(String pz) {
    final key = pz.trim().toLowerCase();
    if (key.isEmpty) return '';
    return _supplierByPz[key] ?? '';
  }

  String _opisForPz(String pz) {
    final key = pz.trim().toLowerCase();
    if (key.isEmpty) return '';
    return _opisByPz[key] ?? '';
  }

  List<String> _uniqueDescriptionsForPzs(Iterable<String> pzCodes) {
    final seen = <String>{};
    final result = <String>[];
    for (final code in pzCodes) {
      final opis = _opisForPz(code).trim();
      if (opis.isEmpty) continue;
      if (seen.add(opis.toLowerCase())) {
        result.add(opis);
      }
    }
    return result;
  }

  List<String> _uniqueSuppliersForPzs(Iterable<String> pzCodes) {
    final seen = <String>{};
    final result = <String>[];
    for (final code in pzCodes) {
      final supplier = _supplierForPz(code).trim();
      if (supplier.isEmpty) continue;
      if (seen.add(supplier.toLowerCase())) {
        result.add(supplier);
      }
    }
    return result;
  }

  void _rememberPzMeta(String pz, {String? supplier, String? opis}) {
    final key = pz.trim().toLowerCase();
    if (key.isEmpty) return;
    final trimmedSupplier = supplier?.trim() ?? '';
    if (trimmedSupplier.isNotEmpty) {
      _supplierByPz[key] = trimmedSupplier;
    }
    final trimmedOpis = opis?.trim() ?? '';
    if (trimmedOpis.isNotEmpty) {
      _opisByPz[key] = trimmedOpis;
    }
  }

  void _addPzSlot() {
    if (_pzSlots.length >= maxCombinedPzCount) return;
    final newSlot = _PzSlot();
    setState(() {
      _pzSlots.add(newSlot);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pzSlots.contains(newSlot)) {
        newSlot.focusNode.requestFocus();
      }
    });
  }

  Future<void> _removePzSlot(int index) async {
    if (_pzSlots.length <= 1 || index < 0 || index >= _pzSlots.length) return;
    final hadText = _pzSlots[index].controller.text.trim().isNotEmpty;
    final removed = _pzSlots.removeAt(index);
    removed.dispose();
    setState(() {});
    if (hadText) {
      await _loadActivePzs(preferredTowar: _selectedTowar);
    }
  }

  Future<void> _refreshAutocompleteLists() {
    return _listRepo.refresh();
  }

  String _stepBaseCodeForSlot(int slotIndex) {
    final current = _pzSlots[slotIndex].controller.text.trim();
    if (current.isNotEmpty) return current;
    // For empty extra slots, step relative to the nearest preceding non-empty slot.
    for (var i = slotIndex - 1; i >= 0; i--) {
      final prev = _pzSlots[i].controller.text.trim();
      if (prev.isNotEmpty) return prev;
    }
    return '';
  }

  bool _canStepPzAt(int slotIndex, int delta) {
    final base = _stepBaseCodeForSlot(slotIndex);
    if (base.isEmpty) return _pzItems.isNotEmpty;
    final num = parsePzLeadingNumber(base);
    if (num == null) return false;
    return (num + delta) >= 1;
  }

  Future<void> _stepPzAt(int slotIndex, int delta) async {
    if (slotIndex < 0 || slotIndex >= _pzSlots.length) return;
    final slot = _pzSlots[slotIndex];
    final base = _stepBaseCodeForSlot(slotIndex);
    slot.focusNode.unfocus();

    if (base.isEmpty) {
      if (_pzItems.isEmpty) return;
      await _setSlotAndLoadPz(
        slotIndex,
        _pzItems.first.kod,
        knownSupplier: _pzItems.first.dostawca,
        knownOpis: _pzItems.first.opis,
      );
      return;
    }

    final currentNum = parsePzLeadingNumber(base);
    if (currentNum == null) return;
    final targetNum = currentNum + delta;
    if (targetNum < 1) return;

    final yearSuffix = parsePzYearSuffix(base);

    _stepLookupTimer?.cancel();

    // 1. Check cached recent PZs first (handles month boundaries instantly).
    SymfoniaPzItem? cachedMatch;
    for (final item in _pzItems) {
      if (parsePzLeadingNumber(item.kod) != targetNum) continue;
      if (yearSuffix != null && parsePzYearSuffix(item.kod) == yearSuffix) {
        cachedMatch = item;
        break;
      }
      cachedMatch ??= item;
    }

    if (cachedMatch != null) {
      await _setSlotAndLoadPz(
        slotIndex,
        cachedMatch.kod,
        knownSupplier: cachedMatch.dostawca,
        knownOpis: cachedMatch.opis,
      );
      return;
    }

    // 2. Debounce rapid clicks before querying Symfonia remotely.
    final seq = ++_requestSeq;
    setState(() {
      _isLoadingPzGoods = true;
      _fetchError = null;
      _rows = null;
      _loadedPz = null;
      _loadedTowar = null;
      _selectedTowar = null;
      _goodsOnSelectedPz = const [];
      _hasLoadedGoodsForCurrentPz = false;
    });

    _stepLookupTimer = Timer(const Duration(milliseconds: 180), () async {
      if (!mounted || seq != _requestSeq || slotIndex >= _pzSlots.length) {
        return;
      }

      SymfoniaPzItem? remoteMatch;
      try {
        remoteMatch = await _symfonia.findPzBySequenceNumber(
          targetNum,
          preferredYearSuffix: yearSuffix,
          season: _listRepo.activeSeason,
          config: _odbcConfig,
        );
      } catch (_) {
        // Fall back to prefix replacement below.
      }

      if (!mounted || seq != _requestSeq || slotIndex >= _pzSlots.length) {
        return;
      }

      if (remoteMatch != null) {
        _rememberPzMeta(
          remoteMatch.kod,
          supplier: remoteMatch.dostawca,
          opis: remoteMatch.opis,
        );
        await _setSlotAndLoadPz(
          slotIndex,
          remoteMatch.kod,
          knownSupplier: remoteMatch.dostawca,
          knownOpis: remoteMatch.opis,
        );
        return;
      }

      // 3. Fallback: increment/decrement number before the first slash directly.
      final fallbackCode = stepPzCode(
        base,
        delta,
        knownCodes: _pzItems.map((e) => e.kod),
      );
      if (fallbackCode != null) {
        await _setSlotAndLoadPz(slotIndex, fallbackCode);
      } else if (mounted) {
        setState(() => _isLoadingPzGoods = false);
      }
    });
  }

  Future<void> _setSlotAndLoadPz(
    int slotIndex,
    String pz, {
    String? knownSupplier,
    String? knownOpis,
    String? preferredTowar,
  }) async {
    _stepLookupTimer?.cancel();
    if (slotIndex < 0 || slotIndex >= _pzSlots.length) return;
    final trimmed = pz.trim();
    final controller = _pzSlots[slotIndex].controller;

    if (controller.text != trimmed) {
      controller.value = TextEditingValue(
        text: trimmed,
        selection: TextSelection.collapsed(offset: trimmed.length),
      );
    }

    if (trimmed.isNotEmpty) {
      _rememberPzMeta(
        trimmed,
        supplier: knownSupplier,
        opis: knownOpis,
      );
    }

    await _loadActivePzs(preferredTowar: preferredTowar ?? _selectedTowar);
  }

  void _clearResultsState() {
    _stepLookupTimer?.cancel();
    _requestSeq++;
    setState(() {
      _goodsOnSelectedPz = const [];
      _hasLoadedGoodsForCurrentPz = false;
      _selectedTowar = null;
      _loadedPz = null;
      _loadedTowar = null;
      _rows = null;
      _manualRwOverride = null;
      _fetchError = null;
      _isLoadingPzGoods = false;
      _isFetchingSales = false;
    });
  }

  Future<void> _loadActivePzs({
    String? preferredTowar,
    bool bypassCache = false,
  }) async {
    _stepLookupTimer?.cancel();
    final activeCodes = _activePzCodes();
    if (activeCodes.isEmpty) {
      _clearResultsState();
      return;
    }

    final seq = ++_requestSeq;
    final cachedDetails =
        bypassCache ? null : _listRepo.getCachedDetails(activeCodes);

    if (cachedDetails != null) {
      for (final header in cachedDetails.headers) {
        _rememberPzMeta(
          header.kod,
          supplier: header.dostawca,
          opis: header.opis,
        );
      }

      if (cachedDetails.goods.isEmpty) {
        setState(() {
          _goodsOnSelectedPz = const [];
          _hasLoadedGoodsForCurrentPz = true;
          _isLoadingPzGoods = false;
          _isFetchingSales = false;
          _fetchError = null;
          _selectedTowar = null;
          _loadedPz = null;
          _loadedTowar = null;
          _rows = null;
          _manualRwOverride = null;
        });
        return;
      }

      final nextTowar = (preferredTowar != null &&
              cachedDetails.goods.contains(preferredTowar))
          ? preferredTowar
          : cachedDetails.goods.first;

      setState(() {
        _goodsOnSelectedPz = cachedDetails.goods;
        _hasLoadedGoodsForCurrentPz = true;
        _isLoadingPzGoods = false;
        _fetchError = null;
        _selectedTowar = nextTowar;
      });

      await _fetchSalesData(
        pzCodes: activeCodes,
        towar: nextTowar,
        requestSeq: seq,
        bypassCache: bypassCache,
      );
      return;
    }

    setState(() {
      _isLoadingPzGoods = true;
      _isFetchingSales = false;
      _hasLoadedGoodsForCurrentPz = false;
      _fetchError = null;
      _goodsOnSelectedPz = const [];
      _selectedTowar = null;
      _loadedPz = null;
      _loadedTowar = null;
      _rows = null;
      _manualRwOverride = null;
    });

    try {
      if (_symfonia is SymfoniaBundledPzClient) {
        final bundled =
            await (_symfonia as SymfoniaBundledPzClient).fetchMultiPzBundle(
          activeCodes,
          preferredTowar: preferredTowar,
          config: _odbcConfig,
        );
        if (!mounted || seq != _requestSeq) return;

        final details = bundled.details;
        _listRepo.cacheDetails(activeCodes, details);
        for (final header in details.headers) {
          _rememberPzMeta(
            header.kod,
            supplier: header.dostawca,
            opis: header.opis,
          );
        }

        if (details.goods.isEmpty) {
          setState(() {
            _goodsOnSelectedPz = const [];
            _hasLoadedGoodsForCurrentPz = true;
            _isLoadingPzGoods = false;
          });
          return;
        }

        final nextTowar = (preferredTowar != null &&
                details.goods.contains(preferredTowar))
            ? preferredTowar
            : details.goods.first;

        final initialSales = bundled.initialSales;
        if (initialSales != null &&
            initialSales.towar.trim().toLowerCase() ==
                nextTowar.trim().toLowerCase()) {
          _listRepo.cacheSales(activeCodes, nextTowar, initialSales);
          setState(() {
            _goodsOnSelectedPz = details.goods;
            _hasLoadedGoodsForCurrentPz = true;
            _isLoadingPzGoods = false;
            _isFetchingSales = false;
            _fetchError = null;
            _selectedTowar = nextTowar;
            _loadedPz = initialSales.pz;
            _loadedTowar = initialSales.towar;
            _totalPzFromDb = initialSales.totalPzQuantity;
            _rows = initialSales.rows;
            _manualRwOverride = null;
            _tableFilter = _PzTableFilter.all;
          });
          return;
        }

        if (bundled.initialSalesError != null) {
          setState(() {
            _goodsOnSelectedPz = details.goods;
            _hasLoadedGoodsForCurrentPz = true;
            _isLoadingPzGoods = false;
            _isFetchingSales = false;
            _selectedTowar = nextTowar;
            _fetchError =
                AppFormatters.cleanErrorMessage(bundled.initialSalesError!);
          });
          return;
        }

        setState(() {
          _goodsOnSelectedPz = details.goods;
          _hasLoadedGoodsForCurrentPz = true;
          _isLoadingPzGoods = false;
          _selectedTowar = nextTowar;
        });

        await _fetchSalesData(
          pzCodes: activeCodes,
          towar: nextTowar,
          requestSeq: seq,
          bypassCache: bypassCache,
        );
        return;
      }

      final details = await _symfonia.fetchMultiPzDetails(
        activeCodes,
        config: _odbcConfig,
      );
      if (!mounted || seq != _requestSeq) return;

      _listRepo.cacheDetails(activeCodes, details);
      for (final header in details.headers) {
        _rememberPzMeta(
          header.kod,
          supplier: header.dostawca,
          opis: header.opis,
        );
      }

      if (details.goods.isEmpty) {
        setState(() {
          _goodsOnSelectedPz = const [];
          _hasLoadedGoodsForCurrentPz = true;
          _isLoadingPzGoods = false;
        });
        return;
      }

      final nextTowar = (preferredTowar != null &&
              details.goods.contains(preferredTowar))
          ? preferredTowar
          : details.goods.first;

      setState(() {
        _goodsOnSelectedPz = details.goods;
        _hasLoadedGoodsForCurrentPz = true;
        _isLoadingPzGoods = false;
        _selectedTowar = nextTowar;
      });

      await _fetchSalesData(
        pzCodes: activeCodes,
        towar: nextTowar,
        requestSeq: seq,
        bypassCache: bypassCache,
      );
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _isLoadingPzGoods = false;
        _hasLoadedGoodsForCurrentPz = true;
        _fetchError = AppFormatters.cleanErrorMessage(e);
      });
    }
  }

  Future<void> _fetchSalesData({
    required List<String> pzCodes,
    required String towar,
    int? requestSeq,
    bool bypassCache = false,
  }) async {
    final cleanedCodes = pzCodes
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    final trimmedTowar = towar.trim();

    if (cleanedCodes.isEmpty || trimmedTowar.isEmpty) {
      setState(() {
        _fetchError = 'Wybierz numer PZ i towar z listy.';
      });
      return;
    }

    final seq = requestSeq ?? ++_requestSeq;
    final cachedResult = bypassCache
        ? null
        : _listRepo.getCachedSales(cleanedCodes, trimmedTowar);
    if (cachedResult != null) {
      setState(() {
        _selectedTowar = trimmedTowar;
        _isFetchingSales = false;
        _fetchError = null;
        _loadedPz = cachedResult.pz;
        _loadedTowar = cachedResult.towar;
        _totalPzFromDb = cachedResult.totalPzQuantity;
        _rows = cachedResult.rows;
        _manualRwOverride = null;
        _tableFilter = _PzTableFilter.all;
      });
      return;
    }

    setState(() {
      _selectedTowar = trimmedTowar;
      _isFetchingSales = true;
      _fetchError = null;
      _rows = null;
      _loadedPz = null;
      _loadedTowar = null;
      _manualRwOverride = null;
    });

    try {
      final result = await _symfonia.fetchMultiPzSalesData(
        pzCodes: cleanedCodes,
        towar: trimmedTowar,
        config: _odbcConfig,
      );
      if (!mounted || seq != _requestSeq) return;
      _listRepo.cacheSales(cleanedCodes, trimmedTowar, result);
      setState(() {
        _loadedPz = result.pz;
        _loadedTowar = result.towar;
        _totalPzFromDb = result.totalPzQuantity;
        _rows = result.rows;
        _manualRwOverride = null;
        _tableFilter = _PzTableFilter.all;
      });
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _fetchError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted && seq == _requestSeq) {
        setState(() => _isFetchingSales = false);
      }
    }
  }

  void _toggleRowIncluded(int rowIndex, bool included) {
    final rows = _rows;
    if (rows == null) return;
    setState(() {
      _rows = [
        for (final r in rows)
          if (r.index == rowIndex) r.copyWith(included: included) else r,
      ];
    });
  }

  void _updateRow(PzSaleRow updated) {
    final rows = _rows;
    if (rows == null) return;
    setState(() {
      _rows = [
        for (final r in rows)
          if (r.index == updated.index) updated else r,
      ];
    });
  }

  void _resetAllEdits() {
    final rows = _rows;
    if (rows == null) return;
    setState(() {
      _rows = [for (final r in rows) r.resetEdits()];
      _manualRwOverride = null;
    });
  }

  Future<void> _openEditRowDialog(PzRowAnalysis analysis) async {
    final updated = await showAppDialog<PzSaleRow>(
      context: context,
      builder: (_) => EditPzRowDialog(analysis: analysis),
    );
    if (updated != null && mounted) {
      _updateRow(updated);
    }
  }

  Future<void> _openEditRwDialog(PzSettlementSummary summary) async {
    final controller = TextEditingController(
      text: formatPzQuantity(summary.effectiveRw),
    );
    final result = await showAppDialog<({bool resetToAuto, double? value})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const ExpressiveDialogHeader(
          icon: Icons.tune_rounded,
          title: 'Korekta RW',
          subtitle: 'Domyślnie RW = ilość z PZ minus suma aktywnych wierszy',
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 380,
          scrollable: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Wyliczone automatycznie RW: ${formatPzQuantity(summary.autoRw)} '
                '(ilość z PZ: ${formatPzQuantity(summary.totalPzFromDb)})',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Wartość RW',
                  helperText:
                      'Wpisz 0, aby policzyć średnią wyłącznie ze sprzedanej ilości',
                ),
                onSubmitted: (_) {
                  final parsed = double.tryParse(
                    controller.text.trim().replaceAll(',', '.'),
                  );
                  if (parsed != null) {
                    Navigator.of(ctx).pop((resetToAuto: false, value: parsed));
                  }
                },
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: const Text('Ustaw RW = 0'),
                    onPressed: () {
                      Navigator.of(ctx).pop((resetToAuto: false, value: 0.0));
                    },
                  ),
                  ActionChip(
                    label: Text('Auto (${formatPzQuantity(summary.autoRw)})'),
                    onPressed: () {
                      Navigator.of(ctx).pop((resetToAuto: true, value: null));
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () {
              final parsed =
                  double.tryParse(controller.text.trim().replaceAll(',', '.'));
              if (parsed == null) return;
              Navigator.of(ctx).pop((resetToAuto: false, value: parsed));
            },
            child: const Text('Zastosuj'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    setState(() {
      _manualRwOverride = result.resetToAuto ? null : result.value;
    });
  }

  Future<void> _openOdbcConfigDialog() async {
    final updated = await showAppDialog<SymfoniaOdbcConfig>(
      context: context,
      builder: (_) => SymfoniaConfigDialog(initial: _odbcConfig),
    );
    if (updated == null || !mounted) return;

    await _listRepo.updateConfigAndRefresh(updated);
  }

  Future<void> _openSaveToTruckDialog(PzSettlementSummary summary) async {
    final avg = summary.averagePrice;
    if (avg == null || avg <= 0) return;

    final trucks = _trucks.where((t) => !t.anulowane).toList(growable: false);
    if (trucks.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content:
                Text('Brak aut w bazie MySQL do przypisania ceny sprzedaży.'),
          ),
        );
      return;
    }

    final summaryPzCodes = parseStoredPzCodes(summary.pz);
    final pzDescriptions = _uniqueDescriptionsForPzs(summaryPzCodes);

    final selection = await showAppDialog<SavePzSelection>(
      context: context,
      builder: (_) => SavePzToTruckDialog(
        trucks: trucks,
        pz: summary.pz,
        pzDescriptions: pzDescriptions,
        symfoniaTowar: summary.towar,
        calculatedAverage: avg,
        calculatedQuantity: summary.sumQuantity,
      ),
    );

    if (selection == null || !mounted) return;

    try {
      final goodId = selection.good.id;
      if (goodId == null) {
        throw StateError('Wybrany towar nie ma identyfikatora w bazie danych.');
      }

      if (widget.onSavePzSellingPriceOverride != null) {
        await widget.onSavePzSellingPriceOverride!(
          truckId: selection.truck.id,
          goodId: goodId,
          cenaSprzedazy: selection.priceText,
          jednostka: selection.unit.storageKey,
          nrPz: selection.savePzLink ? summary.pz : null,
        );
        // Mirror update locally in widget test override mode.
        if (_localTrucksOverride != null) {
          setState(() {
            _localTrucksOverride = [
              for (final t in _localTrucksOverride!)
                if (t.id == selection.truck.id)
                  t.copyWith(
                    nrPz: selection.savePzLink ? summary.pz : t.nrPz,
                    goods: [
                      for (final g in t.goods)
                        if (g.id == goodId)
                          g.copyWith(
                            cenaSprzedazy: selection.priceText,
                            cenaSprzedazyJednostka: selection.unit.storageKey,
                          )
                        else
                          g,
                    ],
                  )
                else
                  t,
            ];
          });
        }
      } else {
        await TruckRepository.instance.savePzSellingPrice(
          truckId: selection.truck.id,
          goodId: goodId,
          cenaSprzedazy: selection.priceText,
          jednostka: selection.unit.storageKey,
          nrPz: selection.savePzLink ? summary.pz : null,
        );
      }

      if (!mounted) return;
      final pzNote = selection.savePzLink ? ' · PZ ${summary.pz}' : '';
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            duration: const Duration(seconds: 4),
            content: Text(
              'Zapisano ${selection.priceText.replaceAll('.', ',')} '
              '${selection.unit.shortLabel} dla ${selection.truck.id} '
              '(${selection.good.towar}$pzNote).',
            ),
            action: SnackBarAction(
              label: 'Pokaż w Zysku',
              onPressed: () {
                AppNavigationController.instance
                    .openProfitForTruck(selection.truck.id);
              },
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Nie udało się zapisać: ${AppFormatters.cleanErrorMessage(e)}',
            ),
          ),
        );
    }
  }

  bool _linkedGoodHasPrice(Truck linkedTruck, String symfoniaTowar) {
    final target = symfoniaTowar.trim().toLowerCase();
    for (final g in linkedTruck.goods) {
      if (g.cenaSprzedazy.trim().isEmpty) continue;
      final goodLower = g.towar.trim().toLowerCase();
      if (goodLower == target ||
          (target.isNotEmpty &&
              (goodLower.contains(target) || target.contains(goodLower)))) {
        return true;
      }
    }
    return false;
  }

  Truck? _findLinkedTruck(List<String> activePzCodes) {
    if (activePzCodes.isEmpty) return null;
    for (final t in _trucks) {
      if (t.anulowane) continue;
      if (truckMatchesExactPzSet(t, activePzCodes)) return t;
    }
    for (final t in _trucks) {
      if (t.anulowane) continue;
      if (truckMatchesAnyPz(t, activePzCodes)) return t;
    }
    return null;
  }

  Widget _wrapPageSurface(
    BuildContext context,
    Color surfaceColor, {
    required Widget child,
  }) {
    if (Scaffold.maybeOf(context) != null) {
      return Material(color: surfaceColor, child: child);
    }
    return Scaffold(backgroundColor: surfaceColor, body: child);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final activeCodes = _activePzCodes();

    final summary = _rows != null
        ? calculatePzSettlement(
            pz: _loadedPz ?? formatCombinedPzCodes(activeCodes),
            towar: _loadedTowar ?? _selectedTowar ?? '',
            totalPzFromDb: _totalPzFromDb,
            rows: _rows!,
            manualRwOverride: _manualRwOverride,
          )
        : null;

    final summaryPzCodes =
        summary != null ? parseStoredPzCodes(summary.pz) : const <String>[];
    final combinedSummarySupplier =
        _uniqueSuppliersForPzs(summaryPzCodes).join(', ');
    final combinedSummaryOpis =
        _uniqueDescriptionsForPzs(summaryPzCodes).join(' + ');

    return _wrapPageSurface(
      context,
      scheme.surface,
      child: CustomScrollView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(scheme, textTheme, activeCodes),
                Divider(height: 1, color: scheme.outlineVariant),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // Connection / autocomplete error banner (non-blocking)
                if (_listsError != null) ...[
                  _buildErrorBanner(
                    title: 'Brak połączenia z bazą Symfonia (${_odbcConfig.dsn})',
                    message: _listsError!,
                    onRetry: () => _refreshAutocompleteLists(),
                    onConfigure: _openOdbcConfigDialog,
                  ),
                  const SizedBox(height: 16),
                ],

                // Query card (scoped listener for TruckRepository updates)
                _buildQueryCard(
                  scheme,
                  textTheme,
                  activeCodes,
                ),
                const SizedBox(height: 16),

                if (_fetchError != null) ...[
                  _buildErrorBanner(
                    title: 'Nie udało się pobrać danych sprzedaży',
                    message: _fetchError!,
                    onRetry: () {
                      final codes = _activePzCodes();
                      final towar = _selectedTowar;
                      if (towar != null &&
                          towar.isNotEmpty &&
                          _goodsOnSelectedPz.contains(towar)) {
                        _fetchSalesData(
                          pzCodes: codes,
                          towar: towar,
                          bypassCache: true,
                        );
                      } else {
                        _loadActivePzs(bypassCache: true);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                ],

                // Results & interactive table
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  child: KeyedSubtree(
                    key: ValueKey(
                      '${summary != null}:$_isFetchingSales:$_isLoadingPzGoods',
                    ),
                    child: summary != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_isFetchingSales || _isLoadingPzGoods) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: const LinearProgressIndicator(
                                    minHeight: 3,
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              ArrivalHighlightWrapper(
                                highlightToken:
                                    AppNavigationController.instance.pzHighlightSeq,
                                active: AppNavigationController.instance.activeTabIndex ==
                                    AppTabIndex.pz,
                                borderRadius: BorderRadius.circular(22),
                                child:
                                    _buildSummaryStrip(scheme, textTheme, summary),
                              ),
                              const SizedBox(height: 14),
                              _buildTableCard(
                                scheme,
                                textTheme,
                                summary,
                                combinedSummarySupplier,
                                combinedSummaryOpis,
                              ),
                            ],
                          )
                        : ((_isFetchingSales || _isLoadingPzGoods)
                            ? _buildLoadingCard(scheme, textTheme)
                            : _buildEmptyPromptCard(scheme, textTheme)),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    ColorScheme scheme,
    TextTheme textTheme,
    List<String> activeCodes,
  ) {
    final sem = AppSemanticColors.of(context);
    final isBusyCurrent = _isFetchingSales || _isLoadingPzGoods;
    final connectionTarget = _odbcConfig.isDirectConfigured
        ? 'Tylko odczyt · ${_odbcConfig.server} / ${_odbcConfig.database}'
        : 'Tylko odczyt · ${_odbcConfig.dsn}';

    return ExpressivePageHeader(
      icon: Icons.receipt_long_rounded,
      title: 'Rozliczenie PZ',
      subtitle: 'Baza Symfonia · sezon ${_listRepo.activeSeason}',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: sem.profitContainer,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: sem.profitBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 15,
                  color: sem.onProfitContainer,
                ),
                const SizedBox(width: 6),
                Text(
                  connectionTarget,
                  style: textTheme.labelMedium?.copyWith(
                    color: sem.onProfitContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (activeCodes.isNotEmpty)
            OutlinedButton.icon(
              onPressed: isBusyCurrent
                  ? null
                  : () => _loadActivePzs(
                        preferredTowar: _selectedTowar,
                        bypassCache: true,
                      ),
              icon: isBusyCurrent
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded, size: 18),
              label: const Text('Odśwież bieżącą PZ'),
            ),
          OutlinedButton.icon(
            onPressed: _isLoadingLists ? null : () => _refreshAutocompleteLists(),
            icon: _isLoadingLists
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Odśwież listy'),
          ),
          OutlinedButton.icon(
            onPressed: _openOdbcConfigDialog,
            icon: const Icon(Icons.settings_ethernet_rounded, size: 18),
            label: const Text('Połączenie ODBC'),
          ),
        ],
      ),
    );
  }

  Widget _buildQueryCard(
    ColorScheme scheme,
    TextTheme textTheme,
    List<String> activeCodes,
  ) {
    final isBusy = _isFetchingSales || _isLoadingPzGoods;
    final isCombined = activeCodes.length > 1;

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _pzSlots.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _buildPzSlotRow(
                scheme: scheme,
                textTheme: textTheme,
                slotIndex: i,
                isBusy: isBusy,
              ),
            ],

            // Discovered product chips & linked truck info (scoped listener)
            Builder(
              builder: (context) {
                Widget buildLinkedSection() {
                  final effectiveCodes = activeCodes.isNotEmpty
                      ? activeCodes
                      : parseStoredPzCodes(_loadedPz ?? '');
                  final linkedTruck = _findLinkedTruck(effectiveCodes);
                  final showGoods = _isLoadingPzGoods ||
                      _goodsOnSelectedPz.isNotEmpty ||
                      (_hasLoadedGoodsForCurrentPz && _fetchError == null);

                  if (!showGoods && linkedTruck == null) {
                    return const SizedBox.shrink();
                  }

                  return AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showGoods) ...[
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                isCombined
                                    ? 'Towary na połączonych PZ (${activeCodes.length}):'
                                    : 'Towary na tej PZ:',
                                style: textTheme.labelMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (_isLoadingPzGoods) ...[
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                Text(
                                  'Wczytywanie towarów...',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ] else if (_goodsOnSelectedPz.isEmpty) ...[
                                Text(
                                  isCombined
                                      ? 'Nie znaleziono towarów na wybranych dokumentach PZ.'
                                      : 'Nie znaleziono towarów na tym dokumencie PZ.',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ] else ...[
                                for (final item in _goodsOnSelectedPz)
                                  ChoiceChip(
                                    avatar: linkedTruck != null &&
                                            _linkedGoodHasPrice(
                                              linkedTruck,
                                              item,
                                            )
                                        ? Icon(
                                            Icons.check_circle_outline_rounded,
                                            size: 16,
                                            color: _selectedTowar == item
                                                ? scheme.onSecondaryContainer
                                                : scheme.primary,
                                          )
                                        : null,
                                    label: Text(item),
                                    selected: _selectedTowar == item,
                                    onSelected: _isFetchingSales
                                        ? null
                                        : (_) => _fetchSalesData(
                                              pzCodes: _activePzCodes(),
                                              towar: item,
                                            ),
                                  ),
                              ],
                            ],
                          ),
                        ],
                        if (linkedTruck != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer
                                  .withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Icon(
                                  Icons.link_rounded,
                                  size: 18,
                                  color: scheme.onSecondaryContainer,
                                ),
                                Text(
                                  '${isCombined ? 'Te PZ są powiązane' : 'Ta PZ jest powiązana'} z autem ${linkedTruck.id}'
                                  '${linkedTruck.dostawca.isNotEmpty ? ' (${linkedTruck.dostawca})' : ''}',
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                                if (linkedTruck.goods.isNotEmpty)
                                  ...linkedTruck.goods.map((g) {
                                    final hasPrice =
                                        g.cenaSprzedazy.trim().isNotEmpty;
                                    final unit =
                                        SellingPriceUnit.fromStorageKey(
                                      g.cenaSprzedazyJednostka,
                                    );
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: scheme.surface
                                            .withValues(alpha: 0.8),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        hasPrice
                                            ? '${g.towar}: ${g.cenaSprzedazy.replaceAll('.', ',')} ${unit.shortLabel}'
                                            : '${g.towar}: brak ceny',
                                        style: textTheme.labelSmall?.copyWith(
                                          color: hasPrice
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    );
                                  }),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () => AppNavigationController
                                      .instance
                                      .openProfitForTruck(linkedTruck.id),
                                  icon: const Icon(
                                    Icons.trending_up_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Pokaż w Zysku'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () => showAppDialog(
                                    context: context,
                                    builder: (_) => ShowTruckDialog(
                                      truckId: linkedTruck.id,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Szczegóły'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }

                if (widget.trucksOverride != null) {
                  return buildLinkedSection();
                }
                return ListenableBuilder(
                  listenable: TruckRepository.instance,
                  builder: (context, _) => buildLinkedSection(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPzSlotRow({
    required ColorScheme scheme,
    required TextTheme textTheme,
    required int slotIndex,
    required bool isBusy,
  }) {
    final slotText = _pzSlots[slotIndex].controller.text.trim();
    final slotOpis = _opisForPz(slotText);
    final slotSupplier = _supplierForPz(slotText);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 780;

        final pzWithControls = Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: _buildPzAutocompleteField(
                slotIndex: slotIndex,
                isBusy: isBusy && slotIndex == 0,
              ),
            ),
            const SizedBox(width: 8),
            _buildPzStepper(scheme, slotIndex: slotIndex),
            const SizedBox(width: 8),
            _buildSlotActionButton(scheme, slotIndex: slotIndex),
          ],
        );

        final opisBadge = _buildMetaBadge(
          scheme: scheme,
          textTheme: textTheme,
          label: 'Opis PZ',
          value: slotOpis,
          icon: Icons.local_shipping_outlined,
          activeBg: scheme.primaryContainer.withValues(alpha: 0.45),
          activeFg: scheme.onPrimaryContainer,
          activeBorder: scheme.primary.withValues(alpha: 0.28),
        );

        final supplierBadge = _buildMetaBadge(
          scheme: scheme,
          textTheme: textTheme,
          label: 'Dostawca',
          value: slotSupplier,
          icon: Icons.storefront_outlined,
          activeBg: scheme.secondaryContainer.withValues(alpha: 0.55),
          activeFg: scheme.onSecondaryContainer,
          activeBorder: scheme.secondary.withValues(alpha: 0.3),
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 8, child: pzWithControls),
              const SizedBox(width: 12),
              Expanded(flex: 4, child: opisBadge),
              const SizedBox(width: 10),
              Expanded(flex: 3, child: supplierBadge),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pzWithControls,
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(flex: 4, child: opisBadge),
                const SizedBox(width: 10),
                Expanded(flex: 3, child: supplierBadge),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildSlotActionButton(ColorScheme scheme, {required int slotIndex}) {
    if (slotIndex == 0) {
      final canAdd = _pzSlots.length < maxCombinedPzCount;
      return Tooltip(
        message: canAdd
            ? 'Dodaj kolejną PZ do połączenia (${_pzSlots.length}/$maxCombinedPzCount)'
            : 'Osiągnięto limit $maxCombinedPzCount połączonych PZ',
        child: Material(
          color: canAdd
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest.withValues(alpha: 0.45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: canAdd
                  ? scheme.primary.withValues(alpha: 0.35)
                  : scheme.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 42,
              maxWidth: 42,
              minHeight: 48,
              maxHeight: 56,
            ),
            child: InkWell(
              onTap: canAdd ? _addPzSlot : null,
              child: SizedBox(
                height: 52,
                child: Center(
                  child: Icon(
                    Icons.add_rounded,
                    size: 22,
                    color: canAdd
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Usuń tę PZ',
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 42,
            maxWidth: 42,
            minHeight: 48,
            maxHeight: 56,
          ),
          child: InkWell(
            onTap: () => _removePzSlot(slotIndex),
            child: SizedBox(
              height: 52,
              child: Center(
                child: Icon(
                  Icons.remove_rounded,
                  size: 20,
                  color: scheme.error,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPzStepper(ColorScheme scheme, {required int slotIndex}) {
    final canUp = _canStepPzAt(slotIndex, 1);
    final canDown = _canStepPzAt(slotIndex, -1);

    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 40,
        height: 52,
        child: Column(
          children: [
            Expanded(
              child: Tooltip(
                message: 'Następna PZ (+1)',
                child: InkWell(
                  onTap: canUp ? () => _stepPzAt(slotIndex, 1) : null,
                  child: Center(
                    child: Icon(
                      Icons.keyboard_arrow_up_rounded,
                      size: 20,
                      color: canUp
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: scheme.outlineVariant,
            ),
            Expanded(
              child: Tooltip(
                message: 'Poprzednia PZ (-1)',
                child: InkWell(
                  onTap: canDown ? () => _stepPzAt(slotIndex, -1) : null,
                  child: Center(
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: canDown
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetaBadge({
    required ColorScheme scheme,
    required TextTheme textTheme,
    required String label,
    required String value,
    required IconData icon,
    required Color activeBg,
    required Color activeFg,
    required Color activeBorder,
  }) {
    final trimmed = value.trim();
    final hasValue = trimmed.isNotEmpty;
    final box = Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: hasValue
            ? activeBg
            : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasValue
              ? activeBorder
              : scheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: hasValue
                ? activeFg
                : scheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: textTheme.labelSmall?.copyWith(
                    color: hasValue
                        ? activeFg.withValues(alpha: 0.8)
                        : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  hasValue ? trimmed : '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    color: hasValue ? activeFg : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!hasValue) return box;
    return Tooltip(message: '$label: $trimmed', child: box);
  }

  Widget _buildPzAutocompleteField({
    required int slotIndex,
    required bool isBusy,
  }) {
    final slot = _pzSlots[slotIndex];
    final labelText = _pzSlots.length == 1
        ? 'Numer PZ'
        : 'Numer PZ ${slotIndex + 1}';
    final isWaitingForInitialList = _isLoadingLists && _pzItems.isEmpty;

    return LayoutBuilder(
      builder: (context, fieldConstraints) {
        final popupWidth = fieldConstraints.maxWidth.clamp(320.0, 620.0);
        return RawAutocomplete<SymfoniaPzItem>(
          key: ValueKey(slot),
          textEditingController: slot.controller,
          focusNode: slot.focusNode,
          displayStringForOption: (item) => item.kod,
          optionsBuilder: (value) {
        final pattern = value.text.trim().toLowerCase();
        if (_pzItems.isEmpty) {
          if (_isLoadingLists) {
            return const [_loadingAutocompleteSentinel];
          }
          return const Iterable<SymfoniaPzItem>.empty();
        }

        // Exclude PZs already chosen in other slots to prevent duplicate selections.
        final otherSelected = <String>{
          for (var i = 0; i < _pzSlots.length; i++)
            if (i != slotIndex && _pzSlots[i].controller.text.trim().isNotEmpty)
              _pzSlots[i].controller.text.trim().toLowerCase(),
        };

        final candidates = otherSelected.isEmpty
            ? _pzItems
            : _pzItems
                .where((item) => !otherSelected.contains(item.kod.toLowerCase()));

        if (pattern.isEmpty) {
          return candidates.take(40);
        }

        final codePrefix = <SymfoniaPzItem>[];
        final otherMatch = <SymfoniaPzItem>[];

        for (final item in candidates) {
          final kodLower = item.kod.toLowerCase();
          final opisLower = item.opis.toLowerCase();
          final supplierLower = item.dostawca.toLowerCase();
          if (kodLower.startsWith(pattern)) {
            codePrefix.add(item);
          } else if (kodLower.contains(pattern) ||
              opisLower.contains(pattern) ||
              supplierLower.contains(pattern)) {
            otherMatch.add(item);
          }
        }

        return [...codePrefix, ...otherMatch].take(40);
      },
      onSelected: (selected) {
        if (identical(selected, _loadingAutocompleteSentinel)) return;
        _setSlotAndLoadPz(
          slotIndex,
          selected.kod,
          knownSupplier: selected.dostawca,
          knownOpis: selected.opis,
        );
      },
      fieldViewBuilder: (context, textCtrl, node, onFieldSubmitted) {
        return TextField(
          controller: textCtrl,
          focusNode: node,
          decoration: InputDecoration(
            labelText: labelText,
            hintText: isWaitingForInitialList
                ? 'Ładowanie listy PZ z Symfonii...'
                : _pzItems.isEmpty
                    ? 'np. 292/12/26/PZ'
                    : 'Wybierz PZ lub wpisz nr / opis / dostawcę...',
            prefixIcon: const Icon(Icons.description_outlined, size: 20),
            suffixIcon: (isBusy || isWaitingForInitialList)
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : textCtrl.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Wyczyść',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          textCtrl.clear();
                          _loadActivePzs(preferredTowar: _selectedTowar);
                        },
                      )
                    : null,
          ),
          onTap: () {
            if (_pzItems.isNotEmpty || _isLoadingLists) {
              slot.controller.notifyOptionsChanged();
            }
          },
          onChanged: (_) => setState(() {}),
          onSubmitted: (val) {
            final seqBefore = _requestSeq;
            if (!isWaitingForInitialList) {
              onFieldSubmitted();
            }
            if (_requestSeq == seqBefore) {
              _setSlotAndLoadPz(slotIndex, val);
            }
          },
        );
      },
      optionsViewBuilder: (context, onSelectOption, matches) {
        final scheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final isDark = scheme.brightness == Brightness.dark;
        final opisPillBg =
            isDark ? const Color(0xFF4A3700) : const Color(0xFFFFECB3);
        final opisPillFg =
            isDark ? const Color(0xFFFFE082) : const Color(0xFF6D4C00);
        final supplierPillBg =
            isDark ? const Color(0xFF253452) : const Color(0xFFC8D6F0);
        final supplierPillFg =
            isDark ? const Color(0xFFD2E1FF) : const Color(0xFF1A2B4C);
        final isLoadingOnly = matches.length == 1 &&
            identical(matches.first, _loadingAutocompleteSentinel);

        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(16),
            color: scheme.surfaceContainerHigh,
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: 340,
                maxWidth: popupWidth,
              ),
              child: isLoadingOnly
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Ładowanie listy PZ z Symfonii...',
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      shrinkWrap: true,
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final option = matches.elementAt(index);
                        return InkWell(
                          onTap: () => onSelectOption(option),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Text(
                                  option.kod,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: option.opis.isNotEmpty
                                        ? Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: opisPillBg,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              option.opis,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: textTheme.labelSmall
                                                  ?.copyWith(
                                                color: opisPillFg,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ),
                                if (option.dostawca.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    constraints:
                                        const BoxConstraints(maxWidth: 160),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: supplierPillBg,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      option.dostawca,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.labelSmall?.copyWith(
                                        color: supplierPillFg,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        );
      },
        );
      },
    );
  }

  Widget _buildSummaryStrip(
    ColorScheme scheme,
    TextTheme textTheme,
    PzSettlementSummary summary,
  ) {
    final isDark = scheme.brightness == Brightness.dark;
    final greenBg = isDark ? const Color(0xFF143521) : const Color(0xFFE2F5E8);
    final greenFg = isDark ? const Color(0xFF9BE7B4) : const Color(0xFF0E4D24);
    final flooredAvg = summary.averagePrice != null
        ? floorPzPriceTo2Decimals(summary.averagePrice!)
        : null;
    final avgText = flooredAvg != null ? '${formatPzPln(flooredAvg)} zł' : '—';

    final rwHasDiff = summary.effectiveRw.abs() > 0.001;
    final avgWithoutRw = (rwHasDiff && summary.averageSoldOnlyPrice != null)
        ? 'Bez RW: ${formatPzPln(floorPzPriceTo2Decimals(summary.averageSoldOnlyPrice!))} zł'
        : 'Średnia ważona brutto';

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                // Primary average selling price tile (matches Excel blue ŚREDNIA)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'ŚREDNIA CENA SPRZEDAŻY',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            avgText,
                            style: textTheme.headlineSmall?.copyWith(
                              color: scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          if (summary.averagePrice != null) ...[
                            const SizedBox(width: 6),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Kopiuj średnią cenę',
                              icon: Icon(
                                Icons.copy_rounded,
                                size: 17,
                                color: scheme.onPrimaryContainer,
                              ),
                              onPressed: () {
                                final copyText = formatPzPln(
                                  floorPzPriceTo2Decimals(summary.averagePrice!),
                                );
                                Clipboard.setData(
                                  ClipboardData(text: copyText),
                                );
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      duration: const Duration(seconds: 2),
                                      content: Text(
                                        'Skopiowano średnią: $copyText zł',
                                      ),
                                    ),
                                  );
                              },
                            ),
                          ],
                        ],
                      ),
                      Text(
                        avgWithoutRw,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),

                // SUMA Wartość PZ (matches Excel green SUMA G)
                _KpiTile(
                  label: 'SUMA WARTOŚĆ PZ',
                  value: '${formatPzPln(summary.sumValue)} zł',
                  subtitle:
                      '${summary.includedCount} z ${summary.rows.length} wierszy',
                  background: greenBg,
                  foreground: greenFg,
                ),

                // SUMA Ilość PZ (matches Excel green SUMA E)
                _KpiTile(
                  label: 'SUMA ILOŚĆ PZ',
                  value: formatPzQuantity(summary.sumQuantity),
                  subtitle:
                      'Sprzedaż: ${formatPzQuantity(summary.sumActiveIloscPz)} + RW: ${formatPzQuantity(summary.effectiveRw)}',
                  background: greenBg,
                  foreground: greenFg,
                ),

                // RW tile (editable)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _openEditRwDialog(summary),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: summary.isRwOverridden
                          ? scheme.tertiaryContainer
                          : scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              summary.isRwOverridden ? 'RW (RĘCZNE)' : 'RW',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.edit_outlined,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatPzQuantity(summary.effectiveRw),
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: summary.effectiveRw < -0.001
                                ? scheme.error
                                : scheme.onSurface,
                          ),
                        ),
                        Text(
                          'PZ w bazie: ${formatPzQuantity(summary.totalPzFromDb)}',
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // Save button
            FilledButton.icon(
              onPressed: summary.averagePrice != null && summary.averagePrice! > 0
                  ? () => _openSaveToTruckDialog(summary)
                  : null,
              icon: const Icon(Icons.save_alt_rounded, size: 20),
              label: const Text('Zapisz cenę do auta'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTableCard(
    ColorScheme scheme,
    TextTheme textTheme,
    PzSettlementSummary summary,
    String supplier,
    String opis,
  ) {
    final isDark = scheme.brightness == Brightness.dark;
    final grayHighlightBg =
        isDark ? const Color(0xFF3E424B) : const Color(0xFFE0E2E7);
    final redHighlightBg =
        isDark ? const Color(0xFF5A1E22) : const Color(0xFFFFCDD2);
    final redHighlightFg =
        isDark ? const Color(0xFFFFB4AB) : const Color(0xFF8C1D18);

    final visibleRows = _tableFilter == _PzTableFilter.suspicious
        ? summary.rows.where((r) => r.isSuspicious).toList()
        : summary.rows;

    final titleParts = [
      summary.pz,
      if (opis.trim().isNotEmpty) opis.trim(),
      if (supplier.trim().isNotEmpty) supplier.trim(),
      summary.towar,
    ];

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Toolbar: document label + filter + legend + reset
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      titleParts.join(' · '),
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SegmentedButton<_PzTableFilter>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: _PzTableFilter.all,
                          label: Text('Wszystkie (${summary.rows.length})'),
                        ),
                        ButtonSegment(
                          value: _PzTableFilter.suspicious,
                          label: Text('Podejrzane (${summary.suspiciousCount})'),
                        ),
                      ],
                      selected: {_tableFilter},
                      onSelectionChanged: (s) {
                        setState(() => _tableFilter = s.first);
                      },
                    ),
                    if (summary.hasAnyEdits)
                      OutlinedButton.icon(
                        onPressed: _resetAllEdits,
                        icon: const Icon(Icons.restore_rounded, size: 17),
                        label: const Text('Przywróć oryginał'),
                      ),
                  ],
                ),

                // Color legend matching Excel highlights
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _LegendSwatch(
                      color: grayHighlightBg,
                      label: 'Różnica ilości FV / PZ',
                    ),
                    _LegendSwatch(
                      color: redHighlightBg,
                      textColor: redHighlightFg,
                      label: 'Zdublowany WZ',
                    ),
                  ],
                ),
              ],
            ),

            // Active suspicious warnings banner
            if (summary.activeDuplicateWzCount > 0 ||
                summary.activeMismatchCount > 0) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: scheme.error.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 19,
                      color: scheme.error,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _buildSuspiciousWarningText(summary),
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),

            if (visibleRows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'Brak podejrzanych wierszy dla tego zestawienia.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final tableWidth = math.max(constraints.maxWidth, 860.0);
                  final useBoundedList = visibleRows.length > 20;

                  Widget rowList = ListView.builder(
                    shrinkWrap: !useBoundedList,
                    physics: useBoundedList
                        ? null
                        : const NeverScrollableScrollPhysics(),
                    scrollCacheExtent: const ScrollCacheExtent.pixels(400),
                    itemCount: visibleRows.length,
                    itemBuilder: (context, index) => _buildVirtualizedSalesRow(
                      item: visibleRows[index],
                      scheme: scheme,
                      grayBg: grayHighlightBg,
                      redBg: redHighlightBg,
                      redFg: redHighlightFg,
                      isLast: index == visibleRows.length - 1,
                    ),
                  );
                  if (useBoundedList) {
                    rowList = SizedBox(height: 560, child: rowList);
                  }

                  return Scrollbar(
                    controller: _tableHorizontalController,
                    thumbVisibility: tableWidth > constraints.maxWidth + 4,
                    notificationPredicate: (n) =>
                        n.metrics.axis == Axis.horizontal,
                    child: SingleChildScrollView(
                      controller: _tableHorizontalController,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tableWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSalesHeaderRow(scheme, textTheme),
                            Divider(height: 1, color: scheme.outlineVariant),
                            rowList,
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Footer summary matching Excel RW / SUMA / ŚREDNIA rows
            const SizedBox(height: 14),
            _buildTableFooter(scheme, textTheme, summary),
          ],
        ),
      ),
    );
  }

  Widget _buildSalesHeaderRow(ColorScheme scheme, TextTheme textTheme) {
    final headerStyle = textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w800,
      color: scheme.onSurfaceVariant,
    );
    return Container(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text('Uwzgl.', style: headerStyle, textAlign: TextAlign.center),
          ),
          Expanded(
            flex: 15,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text('WZ', style: headerStyle),
            ),
          ),
          Expanded(
            flex: 22,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text('Towar', style: headerStyle),
            ),
          ),
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text('Data', style: headerStyle),
            ),
          ),
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                'Ilość FV',
                style: headerStyle,
                textAlign: TextAlign.right,
              ),
            ),
          ),
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                'Ilość PZ',
                style: headerStyle,
                textAlign: TextAlign.right,
              ),
            ),
          ),
          SizedBox(
            width: 104,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                'Cena',
                style: headerStyle,
                textAlign: TextAlign.right,
              ),
            ),
          ),
          SizedBox(
            width: 118,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                'Wartość PZ',
                style: headerStyle,
                textAlign: TextAlign.right,
              ),
            ),
          ),
          SizedBox(
            width: 82,
            child: Text(
              'Edycja',
              style: headerStyle,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  String _buildSuspiciousWarningText(PzSettlementSummary summary) {
    final parts = <String>[];
    if (summary.activeDuplicateWzCount > 0) {
      parts.add(
        '${summary.activeDuplicateWzCount} aktywnych wierszy ma zdublowany numer WZ (czerwone)',
      );
    }
    if (summary.activeMismatchCount > 0) {
      parts.add(
        '${summary.activeMismatchCount} wierszy ma różnicę między Ilością FV a Ilością PZ (szare)',
      );
    }
    return 'Sprawdź oznaczone pozycje: ${parts.join('; ')}. '
        'Możesz odznaczyć błędne/zdublowane wiersze lub poprawić je ikoną ołówka.';
  }

  Widget _buildVirtualizedSalesRow({
    required PzRowAnalysis item,
    required ColorScheme scheme,
    required Color grayBg,
    required Color redBg,
    required Color redFg,
    required bool isLast,
  }) {
    final row = item.row;
    final excluded = !row.included;
    final baseStyle = TextStyle(
      fontSize: 13.5,
      color: excluded
          ? scheme.onSurfaceVariant.withValues(alpha: 0.55)
          : scheme.onSurface,
      decoration: excluded ? TextDecoration.lineThrough : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget highlightedCell({
      required String text,
      required bool highlight,
      Color? bgColor,
      Color? fgColor,
      String? tooltip,
      bool bold = false,
      IconData? leadingIcon,
      Alignment alignment = Alignment.centerLeft,
    }) {
      Widget content = Align(
        alignment: alignment,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: highlight
              ? BoxDecoration(
                  color: excluded
                      ? (bgColor ?? grayBg).withValues(alpha: 0.4)
                      : (bgColor ?? grayBg),
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leadingIcon != null) ...[
                Icon(
                  leadingIcon,
                  size: 15,
                  color: excluded
                      ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
                      : (fgColor ?? scheme.onSurface),
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: baseStyle.copyWith(
                    color: (highlight && fgColor != null && !excluded)
                        ? fgColor
                        : baseStyle.color,
                    fontWeight: bold ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      if (tooltip != null && tooltip.isNotEmpty) {
        content = Tooltip(message: tooltip, child: content);
      }
      return content;
    }

    final tooltipSummary = item.reasons.join('\n');

    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: excluded
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.3)
            : null,
        border: isLast
            ? null
            : Border(
                bottom: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 58,
            child: Center(
              child: Checkbox(
                value: row.included,
                onChanged: (val) => _toggleRowIncluded(row.index, val ?? true),
              ),
            ),
          ),
          Expanded(
            flex: 15,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: highlightedCell(
                text: row.wz,
                highlight: item.duplicateWzActive ||
                    (item.duplicateWzInAll && excluded),
                bgColor: redBg,
                fgColor: redFg,
                bold: item.duplicateWzActive,
                leadingIcon:
                    item.duplicateWzActive ? Icons.warning_amber_rounded : null,
                tooltip: item.duplicateWzInAll ? tooltipSummary : null,
              ),
            ),
          ),
          Expanded(
            flex: 22,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                row.towar,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: baseStyle,
              ),
            ),
          ),
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                AppFormatters.formatCellValue('data_zaladunku', row.data),
                style: baseStyle,
              ),
            ),
          ),
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: highlightedCell(
                text: formatPzQuantity(row.iloscFv),
                highlight: item.fvGreaterThanPz,
                bgColor: grayBg,
                tooltip: item.fvGreaterThanPz ? tooltipSummary : null,
                alignment: Alignment.centerRight,
              ),
            ),
          ),
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: highlightedCell(
                text: formatPzQuantity(row.effectiveIloscPz),
                highlight: item.fvLessThanPz,
                bgColor: grayBg,
                bold: row.editedIloscPz != null,
                tooltip: row.editedIloscPz != null
                    ? 'Oryginał: ${formatPzQuantity(row.iloscPz)}'
                    : (item.fvLessThanPz ? tooltipSummary : null),
                alignment: Alignment.centerRight,
              ),
            ),
          ),
          SizedBox(
            width: 104,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Align(
                alignment: Alignment.centerRight,
                child: Tooltip(
                  message: row.editedCena != null
                      ? 'Oryginalna cena: ${formatPzPln(row.cena)} zł'
                      : '',
                  child: Text(
                    '${formatPzPln(row.effectiveCena)} zł',
                    style: baseStyle.copyWith(
                      fontWeight: row.editedCena != null ? FontWeight.w700 : null,
                      color: row.editedCena != null && !excluded
                          ? scheme.primary
                          : baseStyle.color,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 118,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: highlightedCell(
                text: '${formatPzPln(row.wartoscPz)} zł',
                highlight: item.fvLessThanPz,
                bgColor: grayBg,
                bold: true,
                tooltip: item.fvLessThanPz
                    ? 'Wartość policzona z Ilości FV (${formatPzQuantity(row.iloscFv)} × ${formatPzPln(row.effectiveCena)})'
                    : null,
                alignment: Alignment.centerRight,
              ),
            ),
          ),
          SizedBox(
            width: 82,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Edytuj wiersz (ilość PZ / cena)',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: row.isModified
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  onPressed: () => _openEditRowDialog(item),
                ),
                if (row.isModified)
                  IconButton(
                    tooltip: 'Przywróć oryginalny wiersz',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.undo_rounded, size: 17),
                    onPressed: () => _updateRow(row.resetEdits()),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableFooter(
    ColorScheme scheme,
    TextTheme textTheme,
    PzSettlementSummary summary,
  ) {
    final isDark = scheme.brightness == Brightness.dark;
    final greenBg = isDark ? const Color(0xFF143521) : const Color(0xFFE2F5E8);
    final greenFg = isDark ? const Color(0xFF9BE7B4) : const Color(0xFF0E4D24);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Wrap(
        spacing: 24,
        runSpacing: 10,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _FooterStat(
            label: 'RW:',
            value: formatPzQuantity(summary.effectiveRw),
          ),
          _FooterStat(
            label: 'SUMA ILOŚĆ:',
            value: formatPzQuantity(summary.sumQuantity),
            pillBg: greenBg,
            pillFg: greenFg,
          ),
          _FooterStat(
            label: 'SUMA WARTOŚĆ:',
            value: '${formatPzPln(summary.sumValue)} zł',
            pillBg: greenBg,
            pillFg: greenFg,
          ),
          _FooterStat(
            label: 'ŚREDNIA:',
            value: summary.averagePrice != null
                ? '${formatPzPln(summary.averagePrice!)} zł'
                : '—',
            pillBg: scheme.primaryContainer,
            pillFg: scheme.onPrimaryContainer,
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingCard(ColorScheme scheme, TextTheme textTheme) {
    final title = _isLoadingPzGoods
        ? 'Wczytywanie towarów z bazy Symfonia...'
        : 'Pobieranie danych sprzedaży (WZ/FV)...';
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Zapytanie wykonuje się w tle — interfejs pozostaje responsywny.',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyPromptCard(ColorScheme scheme, TextTheme textTheme) {
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.fact_check_outlined,
              size: 44,
              color: scheme.primary.withValues(alpha: 0.75),
            ),
            const SizedBox(height: 12),
            Text(
              'Wybierz dokument PZ lub użyj strzałek ↑ / ↓',
              style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Program automatycznie odczyta dostawcę i towary z wybranej PZ w trybie tylko do odczytu, '
              'wskaże podejrzane wpisy (szare / czerwone), wyliczy średnią cenę i pozwoli zapisać ją przy wybranym aucie.',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner({
    required String title,
    required String message,
    required VoidCallback onRetry,
    VoidCallback? onConfigure,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final actions = Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (onConfigure != null)
                TextButton(
                  onPressed: onConfigure,
                  child: const Text('Ustawienia ODBC'),
                ),
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('Ponów'),
              ),
            ],
          );

          final textBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.titleSmall?.copyWith(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                message,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ],
          );

          if (constraints.maxWidth >= 620) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, color: scheme.error),
                const SizedBox(width: 12),
                Expanded(child: textBlock),
                const SizedBox(width: 12),
                actions,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, color: scheme.error),
                  const SizedBox(width: 12),
                  Expanded(child: textBlock),
                ],
              ),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerRight, child: actions),
            ],
          );
        },
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.background,
    required this.foreground,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: foreground.withValues(alpha: 0.8),
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: textTheme.titleLarge?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            subtitle,
            style: textTheme.labelSmall?.copyWith(
              color: foreground.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({
    required this.color,
    required this.label,
    this.textColor,
  });

  final Color color;
  final String label;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: scheme.outlineVariant),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: textColor ?? scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
        ),
      ],
    );
  }
}

class _FooterStat extends StatelessWidget {
  const _FooterStat({
    required this.label,
    required this.value,
    this.pillBg,
    this.pillFg,
  });

  final String label;
  final String value;
  final Color? pillBg;
  final Color? pillFg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: pillBg ?? scheme.surface,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            value,
            style: textTheme.titleSmall?.copyWith(
              color: pillFg ?? scheme.onSurface,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
