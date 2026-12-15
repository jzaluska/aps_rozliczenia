import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../dialogs/calculate_price.dart';
import '../dialogs/show_truck.dart';
import '../models/truck.dart';
import '../services/image_clipboard_service.dart';
import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/price_calculator.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import '../widgets/state_views.dart';
import '../widgets/truck_context_menu.dart';
import '../widgets/unloading_schedule_banner.dart';

export '../widgets/unloading_schedule_banner.dart';

enum _PriceBoardFilter { todayOnly, inTransitOnly, all }

/// Large, high-readability showcase of goods prices on trucks (Dzisiaj, W drodze, Wszystkie).
class ActivePricesPage extends StatefulWidget {
  const ActivePricesPage({
    super.key,
    this.trucksOverride,
    this.todayOverride,
    this.onCopyScreenshotOverride,
    this.settingsController,
  });

  /// Optional truck list override used by widget tests.
  final List<Truck>? trucksOverride;

  /// Optional reference date override used by widget tests.
  final DateTime? todayOverride;

  /// Optional screenshot copy override used by widget tests.
  final Future<void> Function(BuildContext context, Widget screenshotWidget)?
      onCopyScreenshotOverride;

  /// Optional settings controller override used by widget tests.
  final AppSettingsController? settingsController;

  @override
  State<ActivePricesPage> createState() => _ActivePricesPageState();
}

class _ActivePricesPageState extends State<ActivePricesPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  String _searchQuery = '';

  /// Explicit user tab choice. While `null`, defaults to "Dzisiaj" when at least
  /// one truck unloads today, otherwise falls back to "W drodze".
  _PriceBoardFilter? _userSelectedFilter;
  String? _copyingTruckId;

  List<Truck>? _cachedCountsTrucks;
  int? _cachedCountsDayKey;
  ({int total, int todayCount, int inTransitCount})? _cachedCounts;

  List<Truck>? _cachedListTrucks;
  int? _cachedListDayKey;
  _PriceBoardFilter? _cachedListFilter;
  String? _cachedListQuery;
  List<Truck> _cachedVisibleTrucks = const [];

  @override
  void initState() {
    super.initState();
    if (widget.trucksOverride == null) {
      TruckRepository.instance.loadTrucks();
    }
    AppNavigationController.instance.registerTabActions(
      AppTabIndex.activePrices,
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
          TruckRepository.instance.refresh();
        }
      },
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    AppNavigationController.instance
        .unregisterTabActions(AppTabIndex.activePrices);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchInputChanged(String value, int sourceCount) {
    _searchDebounce?.cancel();
    if (value.trim().isEmpty || sourceCount <= 60) {
      if (_searchQuery != value) {
        setState(() => _searchQuery = value);
      }
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      if (_searchQuery != value) {
        setState(() => _searchQuery = value);
      }
    });
  }

  Future<void> _copyTruckScreenshot(
    Truck truck,
    DateTime today, {
    bool showScheduleBanner = true,
  }) async {
    if (_copyingTruckId != null) return;
    setState(() => _copyingTruckId = truck.id);

    try {
      final scheme = Theme.of(context).colorScheme;
      final screenshotWidget = Container(
        color: scheme.brightness == Brightness.dark
            ? scheme.surface
            : const Color(0xFFF3F5FA),
        padding: const EdgeInsets.all(16),
        child: _TruckPriceShowcaseCard(
          truck: truck,
          today: today,
          showScheduleBanner: showScheduleBanner,
          forScreenshot: true,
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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Skopiowano screen auta ${truck.id} do schowka'),
            duration: const Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Nie udało się skopiować screena: ${AppFormatters.cleanErrorMessage(e)}',
            ),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _copyingTruckId = null);
      }
    }
  }

  int _dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  ({int total, int todayCount, int inTransitCount}) _computeCounts(
    List<Truck> sourceTrucks,
    DateTime today,
  ) {
    final dayKey = _dayKey(today);
    if (_cachedCounts != null &&
        identical(_cachedCountsTrucks, sourceTrucks) &&
        _cachedCountsDayKey == dayKey) {
      return _cachedCounts!;
    }

    var totalCount = 0;
    var todayCount = 0;
    var inTransitCount = 0;
    for (final t in sourceTrucks) {
      if (t.anulowane) continue;
      totalCount++;
      if (isTruckFromToday(t, now: today)) todayCount++;
      if (isTruckInTransitForPrices(t, now: today)) inTransitCount++;
    }

    _cachedCountsTrucks = sourceTrucks;
    _cachedCountsDayKey = dayKey;
    _cachedCounts = (
      total: totalCount,
      todayCount: todayCount,
      inTransitCount: inTransitCount,
    );
    return _cachedCounts!;
  }

  List<Truck> _selectAndSortTrucks(
    List<Truck> allTrucks,
    DateTime today,
    _PriceBoardFilter filter,
  ) {
    final dayKey = _dayKey(today);
    if (identical(_cachedListTrucks, allTrucks) &&
        _cachedListDayKey == dayKey &&
        _cachedListFilter == filter &&
        _cachedListQuery == _searchQuery) {
      return _cachedVisibleTrucks;
    }

    final q = _searchQuery.trim().toLowerCase();

    final eligible = allTrucks.where((truck) {
      if (truck.anulowane) return false;
      final matchesScope = switch (filter) {
        _PriceBoardFilter.todayOnly => isTruckFromToday(truck, now: today),
        _PriceBoardFilter.inTransitOnly =>
          isTruckInTransitForPrices(truck, now: today),
        _PriceBoardFilter.all => true,
      };
      if (!matchesScope) return false;
      if (q.isEmpty) return true;

      return truck.id.toLowerCase().contains(q) ||
          truck.nrRejAuta.toLowerCase().contains(q) ||
          truck.dostawca.toLowerCase().contains(q) ||
          truck.goodsSummary.toLowerCase().contains(q);
    }).toList();

    int priorityBucket(Truck t) {
      if (isSameCalendarDay(t.dataRozladunku, today)) return 0;
      if (isTruckInTransitForPrices(t, now: today)) return 1;
      return 2;
    }

    eligible.sort((a, b) {
      final bucketA = priorityBucket(a);
      final bucketB = priorityBucket(b);
      final bucketCmp = bucketA.compareTo(bucketB);
      if (bucketCmp != 0) return bucketCmp;

      final dateA = a.dataRozladunku;
      final dateB = b.dataRozladunku;
      if (dateA != null && dateB != null) {
        final dateCmp = bucketA == 2
            ? dateB.compareTo(dateA)
            : dateA.compareTo(dateB);
        if (dateCmp != 0) return dateCmp;
      } else if (dateA != null) {
        return -1;
      } else if (dateB != null) {
        return 1;
      }
      return compareTruckIdsDesc(a.id, b.id);
    });

    _cachedListTrucks = allTrucks;
    _cachedListDayKey = dayKey;
    _cachedListFilter = filter;
    _cachedListQuery = _searchQuery;
    _cachedVisibleTrucks = eligible;
    return eligible;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;
    final today = (widget.todayOverride ?? DateTime.now()).toLocal();
    final settings = widget.settingsController ?? AppSettingsController.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([repo, settings]),
      builder: (context, _) {
        final isArchivedSeason = widget.trucksOverride != null
            ? (widget.settingsController?.isArchivedSeason ?? false)
            : settings.isArchivedSeason;
        final sourceTrucks = widget.trucksOverride ?? repo.trucks;
        final counts = _computeCounts(sourceTrucks, today);
        final totalCount = counts.total;
        final todayCount = counts.todayCount;
        final inTransitCount = counts.inTransitCount;
        final activeFilter = isArchivedSeason
            ? _PriceBoardFilter.all
            : (_userSelectedFilter ??
                (todayCount > 0
                    ? _PriceBoardFilter.todayOnly
                    : _PriceBoardFilter.inTransitOnly));
        final visibleTrucks =
            _selectAndSortTrucks(sourceTrucks, today, activeFilter);

        final subtitle = switch (activeFilter) {
          _PriceBoardFilter.todayOnly =>
            'Auta z rozładunkiem w dniu ${AppFormatters.formatDotDate(today)}',
          _PriceBoardFilter.inTransitOnly =>
            'Auta w drodze oraz z przyszłą datą rozładunku',
          _PriceBoardFilter.all => isArchivedSeason
              ? 'Archiwum sezonu ${settings.activeSeason}'
              : 'Wszystkie auta z bazy danych',
        };

        return Column(
          children: [
            ExpressivePageHeader(
              icon: Icons.sell_rounded,
              title: 'Cennik bieżący',
              subtitle: subtitle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 290,
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _searchController,
                      builder: (context, searchVal, _) => TextField(
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Szukaj auta, nr rej., dostawcy, towaru...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: searchVal.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Wyczyść',
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    _onSearchInputChanged(
                                      '',
                                      sourceTrucks.length,
                                    );
                                  },
                                )
                              : null,
                        ),
                        onChanged: (v) =>
                            _onSearchInputChanged(v, sourceTrucks.length),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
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
              bottom: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!isArchivedSeason) ...[
                    ChoiceChip(
                      label: Text('Dzisiaj ($todayCount)'),
                      selected: activeFilter == _PriceBoardFilter.todayOnly,
                      onSelected: (_) => setState(
                        () => _userSelectedFilter = _PriceBoardFilter.todayOnly,
                      ),
                    ),
                    ChoiceChip(
                      label: Text('W drodze ($inTransitCount)'),
                      selected:
                          activeFilter == _PriceBoardFilter.inTransitOnly,
                      onSelected: (_) => setState(
                        () => _userSelectedFilter =
                            _PriceBoardFilter.inTransitOnly,
                      ),
                    ),
                  ],
                  ChoiceChip(
                    label: Text('Wszystkie ($totalCount)'),
                    selected: activeFilter == _PriceBoardFilter.all,
                    onSelected: (_) => setState(
                      () => _userSelectedFilter = _PriceBoardFilter.all,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeOutCubic,
                child: KeyedSubtree(
                  key: ValueKey(
                    '${activeFilter.name}:${visibleTrucks.isEmpty}:${widget.trucksOverride == null && repo.isLoading && !repo.hasLoadedOnce}:${repo.error != null && repo.trucks.isEmpty}',
                  ),
                  child: _buildBody(
                    context,
                    scheme,
                    repo,
                    visibleTrucks,
                    today,
                    activeFilter,
                    isArchivedSeason: isArchivedSeason,
                  ),
                ),
              ),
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
    _PriceBoardFilter activeFilter, {
    bool isArchivedSeason = false,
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

    if (visibleTrucks.isEmpty) {
      final emptyTitle = _searchQuery.isNotEmpty
          ? 'Brak aut pasujących do wyszukiwania'
          : switch (activeFilter) {
              _PriceBoardFilter.todayOnly => 'Brak aut z rozładunkiem dzisiaj',
              _PriceBoardFilter.inTransitOnly => 'Brak aut w drodze',
              _PriceBoardFilter.all => 'Brak aut w bazie danych',
            };
      return EmptyStateView(
        icon: Icons.local_shipping_outlined,
        title: emptyTitle,
      );
    }

    return ListView.separated(
      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
      itemCount: visibleTrucks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 18),
      itemBuilder: (context, index) {
        final truck = visibleTrucks[index];
        return _TruckPriceShowcaseCard(
          truck: truck,
          today: today,
          showScheduleBanner: !isArchivedSeason,
          isCopying: _copyingTruckId == truck.id,
          onCopyScreenshot: () => _copyTruckScreenshot(
            truck,
            today,
            showScheduleBanner: !isArchivedSeason,
          ),
          onOpenDetails: () => showAppDialog(
            context: context,
            builder: (_) => ShowTruckDialog(truckId: truck.id),
          ),
          onOpenCalculator: (goodIndex) => showAppDialog(
            context: context,
            builder: (_) => CalculatePriceDialog(
              truck: truck,
              highlightedGoodIndex: goodIndex,
            ),
          ),
        );
      },
    );
  }
}

class _TruckPriceShowcaseCard extends StatelessWidget {
  const _TruckPriceShowcaseCard({
    required this.truck,
    required this.today,
    this.showScheduleBanner = true,
    this.forScreenshot = false,
    this.isCopying = false,
    this.onCopyScreenshot,
    this.onOpenDetails,
    this.onOpenCalculator,
  });

  final Truck truck;
  final DateTime today;
  final bool showScheduleBanner;
  final bool forScreenshot;
  final bool isCopying;
  final VoidCallback? onCopyScreenshot;
  final VoidCallback? onOpenDetails;
  final ValueChanged<int?>? onOpenCalculator;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isTodayUnloading = isSameCalendarDay(truck.dataRozladunku, today);
    final kursLabel = AppFormatters.formatEurRate(truck.kursEur);
    final transportLabel =
        AppFormatters.formatTransportEur(truck.stawkaZaFrachtEuro);
    final plate = truck.nrRejAuta.trim();
    final supplier =
        truck.dostawca.trim().isNotEmpty ? truck.dostawca.trim() : 'Brak dostawcy';

    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = forScreenshot
        ? (isDark ? scheme.surfaceContainerLow : Colors.white)
        : scheme.surfaceContainerLow;

    final screenshotHeaderBg = isDark
        ? scheme.surfaceContainerHighest
        : Color.alphaBlend(
            Colors.black.withValues(alpha: 0.16),
            scheme.primary,
          );
    final screenshotOnHeader = isDark ? scheme.onSurface : Colors.white;

    final idBadge = Container(
      padding: forScreenshot
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 8)
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: forScreenshot
            ? (isDark ? scheme.primary : Colors.white)
            : scheme.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        truck.id,
        style: (forScreenshot ? textTheme.headlineSmall : textTheme.titleMedium)
            ?.copyWith(
          fontSize: forScreenshot ? 23 : null,
          color: forScreenshot
              ? (isDark ? scheme.onPrimary : screenshotHeaderBg)
              : scheme.onPrimary,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
          height: 1.05,
        ),
      ),
    );

    return TruckContextMenuRegion(
      truck: truck,
      enabled: !forScreenshot,
      onEdit: onOpenDetails,
      child: Card(
      margin: EdgeInsets.zero,
      elevation: forScreenshot ? 3 : 1,
      clipBehavior: Clip.antiAlias,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: isTodayUnloading
              ? scheme.primary.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.65),
          width: isTodayUnloading ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Prominent master header bar visually separated from goods below
          Container(
            padding: forScreenshot
                ? const EdgeInsets.fromLTRB(16, 16, 16, 15)
                : const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: forScreenshot
                  ? screenshotHeaderBg
                  : scheme.primaryContainer.withValues(alpha: 0.45),
              border: Border(
                bottom: BorderSide(
                  color: forScreenshot
                      ? (isDark
                          ? scheme.outlineVariant.withValues(alpha: 0.65)
                          : Colors.transparent)
                      : scheme.primary.withValues(alpha: 0.20),
                  width: forScreenshot ? (isDark ? 1 : 0) : 1.5,
                ),
              ),
            ),
            child: forScreenshot
                ? _buildScreenshotHeader(
                    textTheme: textTheme,
                    onHeader: screenshotOnHeader,
                    idBadge: idBadge,
                    supplier: supplier,
                    plate: plate,
                    kursLabel: kursLabel,
                    transportLabel: transportLabel,
                    isTodayUnloading: isTodayUnloading,
                  )
                : _buildDesktopHeader(
                    scheme: scheme,
                    textTheme: textTheme,
                    idBadge: idBadge,
                    supplier: supplier,
                    plate: plate,
                    kursLabel: kursLabel,
                    transportLabel: transportLabel,
                    isTodayUnloading: isTodayUnloading,
                  ),
          ),

          // Goods showcase list
          if (truck.goods.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              child: Text(
                'Brak przypisanych towarów na tym aucie.',
                style: textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < truck.goods.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: forScreenshot ? 16 : 20,
                      endIndent: forScreenshot ? 16 : 20,
                      color: scheme.outlineVariant.withValues(alpha: 0.65),
                    ),
                  _GoodPriceShowcaseRow(
                    good: truck.goods[i],
                    forScreenshot: forScreenshot,
                    onTapCalculate: forScreenshot || onOpenCalculator == null
                        ? null
                        : () => onOpenCalculator!(i),
                  ),
                ],
              ],
            ),
        ],
      ),
      ),
    );
  }

  Widget _buildScreenshotHeader({
    required TextTheme textTheme,
    required Color onHeader,
    required Widget idBadge,
    required String supplier,
    required String plate,
    required String kursLabel,
    required String? transportLabel,
    required bool isTodayUnloading,
  }) {
    final transportCard = transportLabel != null
        ? _HeaderMetricCard(
            icon: Icons.local_shipping_outlined,
            label: 'Transport',
            value: transportLabel,
            onHeader: onHeader,
          )
        : null;

    final kursCard = _HeaderMetricCard(
      icon: Icons.currency_exchange,
      label: 'EUR/PLN',
      value: kursLabel,
      onHeader: onHeader,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Identity block: truck ID + supplier + registration plate underneath
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            idBadge,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    supplier,
                    style: textTheme.headlineMedium?.copyWith(
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      color: onHeader,
                      height: 1.1,
                    ),
                  ),
                  if (plate.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.directions_car_outlined,
                          size: 15,
                          color: onHeader.withValues(alpha: 0.8),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            plate,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: onHeader.withValues(alpha: 0.84),
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (showScheduleBanner && truck.dataRozladunku != null) ...[
          const SizedBox(height: 12),
          UnloadingScheduleBanner(
            date: truck.dataRozladunku!,
            isToday: isTodayUnloading,
            expanded: true,
            onDarkHeaderColor: onHeader,
          ),
        ],
        const SizedBox(height: 10),
        if (transportCard != null)
          Row(
            children: [
              Expanded(child: transportCard),
              const SizedBox(width: 10),
              Expanded(child: kursCard),
            ],
          )
        else
          kursCard,
      ],
    );
  }

  Widget _buildDesktopHeader({
    required ColorScheme scheme,
    required TextTheme textTheme,
    required Widget idBadge,
    required String supplier,
    required String plate,
    required String kursLabel,
    required String? transportLabel,
    required bool isTodayUnloading,
  }) {
    final scheduleBanner = showScheduleBanner && truck.dataRozladunku != null
        ? UnloadingScheduleBanner(
            date: truck.dataRozladunku!,
            isToday: isTodayUnloading,
            expanded: false,
          )
        : null;

    final identityBlock = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        idBadge,
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                supplier,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (plate.isNotEmpty)
                    Tooltip(
                      message: plate,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: _InlineHeaderMetaItem(
                          icon: Icons.directions_car_outlined,
                          value: plate,
                        ),
                      ),
                    ),
                  if (transportLabel != null)
                    _InlineHeaderMetaItem(
                      icon: Icons.local_shipping_outlined,
                      label: 'Transport',
                      value: transportLabel,
                    ),
                  _InlineHeaderMetaItem(
                    icon: Icons.currency_exchange,
                    label: 'EUR/PLN',
                    value: kursLabel,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final actionControls = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ?scheduleBanner,
        FilledButton.tonalIcon(
          onPressed: isCopying ? null : onCopyScreenshot,
          icon: isCopying
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.copy_rounded, size: 17),
          label: const Text('Kopiuj screen'),
        ),
        OutlinedButton.icon(
          onPressed:
              onOpenCalculator == null ? null : () => onOpenCalculator!(null),
          icon: const Icon(Icons.calculate_outlined, size: 18),
          label: const Text('Rozlicz'),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: identityBlock),
              const SizedBox(width: 16),
              actionControls,
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            identityBlock,
            const SizedBox(height: 12),
            actionControls,
          ],
        );
      },
    );
  }
}

class _GoodPriceShowcaseRow extends StatelessWidget {
  const _GoodPriceShowcaseRow({
    required this.good,
    this.forScreenshot = false,
    this.onTapCalculate,
  });

  final GoodItem good;
  final bool forScreenshot;
  final VoidCallback? onTapCalculate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final produceTypes = resolveProduceTypes(good.towar);
    final title = (good.towar.trim().isNotEmpty ? good.towar.trim() : 'Towar')
        .capitalizeFirst();
    final eurPrice = AppFormatters.formatEurPrice(good.cena);
    final palettes = AppFormatters.formatPalettes(good.iloscPalet);
    final kg = AppFormatters.formatGoodKg(good);
    final pricePerKg = _formatPlnPrice(good.cenaPl);
    final pricePerOp = _formatPlnPrice(good.cenaOpakowanie);

    final iconBox = _LargeProduceIconBox(
      produceTypes: produceTypes,
      tooltip: title,
      large: forScreenshot,
    );

    final kgPriceTile = _BigPriceTile(
      label: 'CENA ZA KG',
      value: pricePerKg,
      containerColor: scheme.primaryContainer,
      onContainerColor: scheme.onPrimaryContainer,
      borderColor: scheme.primary.withValues(alpha: 0.28),
      horizontalBanner: forScreenshot,
      onTap: onTapCalculate,
    );

    final opPriceTile = _BigPriceTile(
      label: 'CENA ZA OPAKOWANIE',
      value: pricePerOp,
      containerColor: scheme.secondaryContainer,
      onContainerColor: scheme.onSecondaryContainer,
      borderColor: scheme.secondary.withValues(alpha: 0.28),
      horizontalBanner: forScreenshot,
      onTap: onTapCalculate,
    );

    // Compact portrait layout for screenshots: icon + title & inline metrics on top,
    // stacked price bars underneath so even 3-product cards fit comfortably on a phone.
    if (forScreenshot) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                iconBox,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          fontSize: 22,
                          color: scheme.onSurface,
                          height: 1.12,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _CompactGoodSpecsRow(
                        entries: [
                          _SpecEntry(
                            icon: Icons.euro_rounded,
                            label: 'Cena',
                            value: eurPrice,
                          ),
                          _SpecEntry(
                            icon: Icons.grid_view_rounded,
                            label: 'Palety',
                            value: palettes,
                          ),
                          _SpecEntry(
                            icon: Icons.scale_outlined,
                            label: 'Waga',
                            value: kg,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            kgPriceTile,
            const SizedBox(height: 8),
            opPriceTile,
          ],
        ),
      );
    }

    final metricChips = [
      _MetricChip(
        icon: Icons.euro_rounded,
        label: 'Cena',
        value: eurPrice,
      ),
      _MetricChip(
        icon: Icons.grid_view_rounded,
        label: 'Palety',
        value: palettes,
      ),
      _MetricChip(
        icon: Icons.scale_outlined,
        label: 'Waga',
        value: kg,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 860;

          final infoSection = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontSize: 21,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: metricChips,
              ),
            ],
          );

          final priceBoxes = Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [kgPriceTile, opPriceTile],
          );

          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                iconBox,
                const SizedBox(width: 18),
                Expanded(child: infoSection),
                const SizedBox(width: 18),
                priceBoxes,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  iconBox,
                  const SizedBox(width: 16),
                  Expanded(child: infoSection),
                ],
              ),
              const SizedBox(height: 14),
              priceBoxes,
            ],
          );
        },
      ),
    );
  }
}

class _LargeProduceIconBox extends StatelessWidget {
  const _LargeProduceIconBox({
    required this.produceTypes,
    required this.tooltip,
    this.large = false,
  });

  final List<ProduceType> produceTypes;
  final String tooltip;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasMultiple = produceTypes.length > 1;
    final boxHeight = large ? 78.0 : 74.0;
    final boxWidth = large
        ? (hasMultiple ? 94.0 : 78.0)
        : (hasMultiple ? 96.0 : 74.0);
    final iconSize = large
        ? (hasMultiple ? 38.0 : 58.0)
        : (hasMultiple ? 36.0 : 54.0);

    return Tooltip(
      message: tooltip,
      child: Container(
        width: boxWidth,
        height: boxHeight,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: large ? scheme.surfaceContainerLow : scheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
        alignment: Alignment.center,
        child: produceTypes.isEmpty
            ? Icon(
                Icons.eco_outlined,
                size: large ? 42 : 38,
                color: scheme.primary,
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < produceTypes.length && i < 2; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    ProduceIcon(
                      type: produceTypes[i],
                      size: iconSize,
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _BigPriceTile extends StatelessWidget {
  const _BigPriceTile({
    required this.label,
    required this.value,
    required this.containerColor,
    required this.onContainerColor,
    required this.borderColor,
    this.horizontalBanner = false,
    this.onTap,
  });

  final String label;
  final String? value;
  final Color containerColor;
  final Color onContainerColor;
  final Color borderColor;
  final bool horizontalBanner;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasValue = value != null;
    final bg = hasValue
        ? containerColor
        : scheme.surfaceContainerHighest.withValues(alpha: 0.65);
    final fg = hasValue ? onContainerColor : scheme.onSurfaceVariant;

    final Widget content = horizontalBanner
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.45,
                  color: fg.withValues(alpha: 0.85),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      value ?? '—',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        height: 1.05,
                        color: fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: fg.withValues(alpha: 0.82),
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value ?? '—',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    height: 1.08,
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          );

    final tile = Material(
      color: bg,
      borderRadius: BorderRadius.circular(horizontalBanner ? 14 : 16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: horizontalBanner
              ? null
              : const BoxConstraints(minWidth: 174),
          padding: horizontalBanner
              ? const EdgeInsets.symmetric(horizontal: 16, vertical: 10)
              : const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(horizontalBanner ? 14 : 16),
            border: Border.all(
              color: hasValue
                  ? borderColor
                  : scheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: content,
        ),
      ),
    );

    if (onTap == null) return tile;
    return Tooltip(
      message: hasValue
          ? 'Kliknij, aby otworzyć kalkulator ceny'
          : 'Cena nieobliczona — kliknij, aby rozliczyć auto',
      child: tile,
    );
  }
}

class _SpecEntry {
  const _SpecEntry({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;
}

/// Distinct frosted card used inside the deep screenshot header for Transport and EUR/PLN.
class _HeaderMetricCard extends StatelessWidget {
  const _HeaderMetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.onHeader,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color onHeader;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: onHeader.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: onHeader.withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: onHeader.withValues(alpha: 0.82)),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: onHeader.withValues(alpha: 0.78),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 18.5,
                fontWeight: FontWeight.w800,
                color: onHeader,
                height: 1.1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact 3-column metrics strip placed next to the produce icon on screenshots.
class _CompactGoodSpecsRow extends StatelessWidget {
  const _CompactGoodSpecsRow({required this.entries});

  final List<_SpecEntry> entries;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0)
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  indent: 4,
                  endIndent: 4,
                  color: scheme.outlineVariant.withValues(alpha: 0.55),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entries[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          entries[i].value,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                            height: 1.1,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Calm inline metadata item for the desktop truck header (plate, Transport, EUR/PLN).
class _InlineHeaderMetaItem extends StatelessWidget {
  const _InlineHeaderMetaItem({
    required this.icon,
    this.label,
    required this.value,
  });

  final IconData icon;
  final String? label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                if (label != null)
                  TextSpan(
                    text: '$label ',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: scheme.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

String? _formatPlnPrice(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return null;
  final value = parseDecimalInput(cleaned);
  if (value <= 0) return null;
  return AppFormatters.formatPln(value);
}
