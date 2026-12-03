import 'package:material_ui/material_ui.dart';

import '../dialogs/calculate_price.dart';
import '../dialogs/show_truck.dart';
import '../models/truck.dart';
import '../services/image_clipboard_service.dart';
import '../state/truck_repository.dart';
import '../utils/price_calculator.dart';
import '../widgets/produce_icon.dart';

/// Returns true when [date] falls on the same local calendar day as [reference].
bool isSameCalendarDay(DateTime? date, DateTime reference) {
  if (date == null) return false;
  final local = date.toLocal();
  return local.year == reference.year &&
      local.month == reference.month &&
      local.day == reference.day;
}

/// Returns true when [date] falls strictly after the local calendar day of [reference].
bool isFutureCalendarDay(DateTime? date, DateTime reference) {
  if (date == null) return false;
  final local = date.toLocal();
  final refDay = DateTime(reference.year, reference.month, reference.day);
  final dateDay = DateTime(local.year, local.month, local.day);
  return dateDay.isAfter(refDay);
}

/// Returns true when a truck has an unloading date on [reference].
bool isTruckFromToday(Truck truck, {DateTime? now}) {
  final today = (now ?? DateTime.now()).toLocal();
  return isSameCalendarDay(truck.dataRozladunku, today);
}

/// Returns true when a truck is still en route for price-board display:
/// either its unloading date is still in the future (even if dok, SAD, and ZC
/// are already completed) or its customs clearance is still pending.
bool isTruckInTransitForPrices(Truck truck, {DateTime? now}) {
  final today = (now ?? DateTime.now()).toLocal();
  return isFutureCalendarDay(truck.dataRozladunku, today) || truck.isInTransit;
}

/// Returns true for trucks that are currently in transit (future unloading date
/// or pending customs clearance) or unloading today.
bool isTruckActiveOrToday(Truck truck, {DateTime? now}) {
  return isTruckInTransitForPrices(truck, now: now) ||
      isTruckFromToday(truck, now: now);
}

enum _PriceBoardFilter { all, todayOnly, inTransitOnly }

/// Large, high-readability showcase of goods prices on trucks that are in transit
/// or unloading today.
class ActivePricesPage extends StatefulWidget {
  const ActivePricesPage({
    super.key,
    this.trucksOverride,
    this.todayOverride,
    this.onCopyScreenshotOverride,
  });

  /// Optional truck list override used by widget tests.
  final List<Truck>? trucksOverride;

  /// Optional reference date override used by widget tests.
  final DateTime? todayOverride;

  /// Optional screenshot copy override used by widget tests.
  final Future<void> Function(BuildContext context, Widget screenshotWidget)?
      onCopyScreenshotOverride;

  @override
  State<ActivePricesPage> createState() => _ActivePricesPageState();
}

class _ActivePricesPageState extends State<ActivePricesPage> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _PriceBoardFilter _filter = _PriceBoardFilter.all;
  String? _copyingTruckId;

  @override
  void initState() {
    super.initState();
    if (widget.trucksOverride == null) {
      TruckRepository.instance.loadTrucks();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _copyTruckScreenshot(Truck truck, DateTime today) async {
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Skopiowano screen auta ${truck.id} do schowka'),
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

  List<Truck> _selectAndSortTrucks(List<Truck> allTrucks, DateTime today) {
    final q = _searchQuery.trim().toLowerCase();

    final eligible = allTrucks.where((truck) {
      final isToday = isTruckFromToday(truck, now: today);
      final isEnRoute = isTruckInTransitForPrices(truck, now: today);
      if (!isEnRoute && !isToday) return false;

      final matchesScope = switch (_filter) {
        _PriceBoardFilter.all => true,
        _PriceBoardFilter.todayOnly => isToday,
        _PriceBoardFilter.inTransitOnly => isEnRoute,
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
      final bucketCmp = priorityBucket(a).compareTo(priorityBucket(b));
      if (bucketCmp != 0) return bucketCmp;

      final dateA = a.dataRozladunku;
      final dateB = b.dataRozladunku;
      if (dateA != null && dateB != null) {
        final dateCmp = dateA.compareTo(dateB);
        if (dateCmp != 0) return dateCmp;
      } else if (dateA != null) {
        return -1;
      } else if (dateB != null) {
        return 1;
      }
      return a.id.compareTo(b.id);
    });

    return eligible;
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
        final activeOrToday = sourceTrucks
            .where((t) => isTruckActiveOrToday(t, now: today))
            .toList();
        final todayCount = activeOrToday
            .where((t) => isTruckFromToday(t, now: today))
            .length;
        final inTransitCount = activeOrToday
            .where((t) => isTruckInTransitForPrices(t, now: today))
            .length;
        final visibleTrucks = _selectAndSortTrucks(sourceTrucks, today);

        return Column(
          children: [
            // Page header with title, quick filters, search, and refresh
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
                          Icons.sell_rounded,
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
                              'Cennik bieżący',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Auta w drodze oraz z rozładunkiem w dniu ${_formatDotDate(today)}',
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
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Szukaj auta, nr rej., dostawcy, towaru...',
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
                        tooltip: 'Odśwież',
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
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ChoiceChip(
                        label: Text('Wszystkie (${activeOrToday.length})'),
                        selected: _filter == _PriceBoardFilter.all,
                        onSelected: (_) =>
                            setState(() => _filter = _PriceBoardFilter.all),
                      ),
                      ChoiceChip(
                        label: Text('W drodze ($inTransitCount)'),
                        selected: _filter == _PriceBoardFilter.inTransitOnly,
                        onSelected: (_) => setState(
                          () => _filter = _PriceBoardFilter.inTransitOnly,
                        ),
                      ),
                      ChoiceChip(
                        label: Text('Dzisiaj ($todayCount)'),
                        selected: _filter == _PriceBoardFilter.todayOnly,
                        onSelected: (_) =>
                            setState(() => _filter = _PriceBoardFilter.todayOnly),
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
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off, size: 48, color: scheme.error),
              const SizedBox(height: 12),
              Text(
                repo.error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.error),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => repo.refresh(),
                icon: const Icon(Icons.refresh),
                label: const Text('Spróbuj ponownie'),
              ),
            ],
          ),
        ),
      );
    }

    if (visibleTrucks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.local_shipping_outlined,
                size: 56,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 12),
              Text(
                _searchQuery.isNotEmpty
                    ? 'Brak aut pasujących do wyszukiwania'
                    : 'Brak aut w drodze ani z dzisiejszego dnia',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
      itemCount: visibleTrucks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 18),
      itemBuilder: (context, index) {
        final truck = visibleTrucks[index];
        return _TruckPriceShowcaseCard(
          truck: truck,
          today: today,
          isCopying: _copyingTruckId == truck.id,
          onCopyScreenshot: () => _copyTruckScreenshot(truck, today),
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
        );
      },
    );
  }
}

class _TruckPriceShowcaseCard extends StatelessWidget {
  const _TruckPriceShowcaseCard({
    required this.truck,
    required this.today,
    this.forScreenshot = false,
    this.isCopying = false,
    this.onCopyScreenshot,
    this.onOpenDetails,
    this.onOpenCalculator,
  });

  final Truck truck;
  final DateTime today;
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
    final kursLabel = _formatEurRate(truck.kursEur);
    final transportLabel = _formatTransportEur(truck.stawkaZaFrachtEuro);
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

    return Card(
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
        if (truck.dataRozladunku != null) ...[
          const SizedBox(height: 12),
          _UnloadingScheduleBanner(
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
    final scheduleBanner = truck.dataRozladunku != null
        ? _UnloadingScheduleBanner(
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
        IconButton(
          tooltip: 'Szczegóły auta',
          onPressed: onOpenDetails,
          icon: const Icon(Icons.open_in_new_rounded),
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
    final title = _capitalizeFirst(
      good.towar.trim().isNotEmpty ? good.towar.trim() : 'Towar',
    );
    final eurPrice = _formatEurPrice(good.cena);
    final palettes = _formatPalettes(good.iloscPalet);
    final kg = _formatGoodKg(good);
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

/// Unified unloading date + Polish weekday strip using harmonized shades of the
/// same color family so both pieces visually belong together.
class _UnloadingScheduleBanner extends StatelessWidget {
  const _UnloadingScheduleBanner({
    required this.date,
    required this.isToday,
    required this.expanded,
    this.onDarkHeaderColor,
  });

  final DateTime date;
  final bool isToday;
  final bool expanded;
  final Color? onDarkHeaderColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onDark = onDarkHeaderColor != null;

    final Color outerBg;
    final Color outerBorder;
    final Color weekdayBg;
    final Color fg;

    if (onDark) {
      fg = onDarkHeaderColor!;
      outerBg = fg.withValues(alpha: 0.13);
      outerBorder = fg.withValues(alpha: isToday ? 0.34 : 0.22);
      weekdayBg = fg.withValues(alpha: isToday ? 0.26 : 0.18);
    } else {
      fg = scheme.onPrimaryContainer;
      outerBg = scheme.surface.withValues(alpha: isToday ? 0.82 : 0.65);
      outerBorder = scheme.primary.withValues(alpha: isToday ? 0.36 : 0.18);
      weekdayBg = scheme.primaryContainer.withValues(alpha: isToday ? 1.0 : 0.8);
    }

    final dateText = _formatDotDate(date);
    final fontSize = expanded ? 16.0 : 13.5;

    final datePart = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.event_outlined,
          size: expanded ? 18 : 15,
          color: fg.withValues(alpha: 0.85),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Rozł. ',
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w500,
                    color: fg.withValues(alpha: 0.78),
                  ),
                ),
                TextSpan(
                  text: dateText,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    color: fg,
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

    final weekdayTag = Container(
      padding: expanded
          ? const EdgeInsets.symmetric(horizontal: 11, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: weekdayBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _polishWeekday(date),
        style: TextStyle(
          fontSize: expanded ? 15 : 13,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );

    return Container(
      padding: expanded
          ? const EdgeInsets.fromLTRB(12, 7, 7, 7)
          : const EdgeInsets.fromLTRB(11, 5, 5, 5),
      decoration: BoxDecoration(
        color: outerBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: outerBorder),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: expanded
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.start,
        children: [
          if (expanded) Expanded(child: datePart) else Flexible(child: datePart),
          SizedBox(width: expanded ? 12 : 8),
          weekdayTag,
        ],
      ),
    );
  }
}

String _polishWeekday(DateTime date) {
  return switch (date.toLocal().weekday) {
    DateTime.monday => 'Poniedziałek',
    DateTime.tuesday => 'Wtorek',
    DateTime.wednesday => 'Środa',
    DateTime.thursday => 'Czwartek',
    DateTime.friday => 'Piątek',
    DateTime.saturday => 'Sobota',
    DateTime.sunday => 'Niedziela',
    _ => '',
  };
}

String? _formatPlnPrice(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return null;
  final value = parseDecimalInput(cleaned);
  if (value <= 0) return null;
  return '${_formatGroupedDecimal(value, decimals: 2)} zł';
}

String _formatEurPrice(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return '—';
  final normalized = cleaned.replaceAll(',', '.');
  final parsed = double.tryParse(normalized);
  if (parsed == null) {
    return '$cleaned €';
  }
  if (parsed <= 0) return '—';
  return '${_formatGroupedDecimal(parsed, decimals: 2)} €';
}

String? _formatTransportEur(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return null;
  final value = parseDecimalInput(cleaned);
  if (value <= 0) return null;
  if (value == value.roundToDouble()) {
    return '${_formatGroupedInt(value.round())} €';
  }
  return '${_formatGroupedDecimal(value, decimals: 2)} €';
}

String _formatEurRate(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return '—';
  final parsed = parseDecimalInput(cleaned);
  if (parsed <= 0) return '—';
  final fixed4 = parsed.toStringAsFixed(4);
  var trimmed = fixed4.replaceFirst(RegExp(r'0+$'), '');
  if (trimmed.endsWith('.')) {
    trimmed = '${trimmed}00';
  } else {
    final fracLen = trimmed.split('.').last.length;
    if (fracLen < 2) {
      trimmed = parsed.toStringAsFixed(2);
    }
  }
  return '${trimmed.replaceAll('.', ',')} zł';
}

String _formatPalettes(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return '—';
  final parsed = parseDecimalInput(cleaned);
  if (parsed <= 0) return cleaned;
  if (parsed == parsed.roundToDouble()) {
    return '${parsed.round()} pal.';
  }
  return '${parsed.toStringAsFixed(1).replaceAll('.', ',')} pal.';
}

String _formatGoodKg(GoodItem good) {
  var value = parseDecimalInput(good.iloscKg);
  // Fall back to legacy kg-per-package * package count if total kg wasn't saved yet.
  if (value <= 0) {
    final legacyKgPerOp = parseDecimalInput(good.iloscKgWOp);
    final legacyOps = parseDecimalInput(good.iloscOpakowan);
    if (legacyKgPerOp > 0 && legacyOps > 0) {
      value = legacyKgPerOp * legacyOps;
    }
  }
  if (value <= 0) return '—';
  if (value == value.roundToDouble()) {
    return '${_formatGroupedInt(value.round())} kg';
  }
  return '${_formatGroupedDecimal(value, decimals: 1)} kg';
}

String _formatGroupedInt(int number) {
  final digits = number.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write(' ');
    }
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String _formatGroupedDecimal(double value, {required int decimals}) {
  final parts = value.toStringAsFixed(decimals).split('.');
  final whole = int.parse(parts[0]);
  return '${_formatGroupedInt(whole)},${parts[1]}';
}

String _formatDotDate(DateTime date) {
  final local = date.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  return '$d.$m.${local.year}';
}

String _capitalizeFirst(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return '';
  return trimmed[0].toUpperCase() + trimmed.substring(1);
}
