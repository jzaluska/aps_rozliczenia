import 'package:material_ui/material_ui.dart';

import '../dialogs/calculate_price.dart';
import '../dialogs/show_truck.dart';
import '../models/truck.dart';
import '../services/image_clipboard_service.dart';
import '../services/profit_store.dart';
import '../state/truck_repository.dart';
import '../utils/price_calculator.dart';
import '../utils/profit_calculator.dart';
import '../widgets/produce_icon.dart';
import 'active_prices_page.dart';

enum _ProfitBoardFilter { all, withProfit, readyOnly, activeOrToday }

/// Dedicated profit calculation page for trucks and individual products.
///
/// Users enter the average gross selling price (`zł/kg` or `zł/op.`) per product;
/// entries persist locally via [ProfitStore] (no MySQL schema changes) and
/// can be copied as clean mobile-friendly screenshots matching [ActivePricesPage].
class ProfitPage extends StatefulWidget {
  const ProfitPage({
    super.key,
    this.trucksOverride,
    this.todayOverride,
    this.profitStoreOverride,
    this.onCopyScreenshotOverride,
  });

  /// Optional truck list override used by widget tests.
  final List<Truck>? trucksOverride;

  /// Optional reference date override used by widget tests.
  final DateTime? todayOverride;

  /// Optional local profit store override used by widget tests.
  final ProfitStore? profitStoreOverride;

  /// Optional screenshot copy override used by widget tests.
  final Future<void> Function(BuildContext context, Widget screenshotWidget)?
      onCopyScreenshotOverride;

  @override
  State<ProfitPage> createState() => _ProfitPageState();
}

class _ProfitPageState extends State<ProfitPage> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _ProfitBoardFilter _filter = _ProfitBoardFilter.all;
  String? _copyingTruckId;

  ProfitStore get _store => widget.profitStoreOverride ?? ProfitStore.instance;

  @override
  void initState() {
    super.initState();
    if (widget.trucksOverride == null) {
      TruckRepository.instance.loadTrucks();
    }
    if (!_store.isLoaded) {
      _store.load();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
        child: _TruckProfitScreenshotCard(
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
          content: Text('Skopiowano screen zysku auta ${result.truck.id} do schowka'),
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

    final filtered = allTrucks.where((truck) {
      final matchesScope = switch (_filter) {
        _ProfitBoardFilter.all => true,
        _ProfitBoardFilter.withProfit => _store.hasAnyPriceForTruck(truck),
        _ProfitBoardFilter.readyOnly => isTruckReadyForProfit(truck),
        _ProfitBoardFilter.activeOrToday =>
          isTruckActiveOrToday(truck, now: today),
      };
      if (!matchesScope) return false;
      if (q.isEmpty) return true;

      return truck.id.toLowerCase().contains(q) ||
          truck.nrRejAuta.toLowerCase().contains(q) ||
          truck.dostawca.toLowerCase().contains(q) ||
          truck.goodsSummary.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) => compareTruckIdsDesc(a.id, b.id));
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;
    final today = (widget.todayOverride ?? DateTime.now()).toLocal();

    return ListenableBuilder(
      listenable: Listenable.merge([repo, _store]),
      builder: (context, _) {
        final sourceTrucks = widget.trucksOverride ?? repo.trucks;
        final withProfitCount =
            sourceTrucks.where((t) => _store.hasAnyPriceForTruck(t)).length;
        final readyCount =
            sourceTrucks.where(isTruckReadyForProfit).length;
        final activeCount = sourceTrucks
            .where((t) => isTruckActiveOrToday(t, now: today))
            .length;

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
                        tooltip: 'Odśwież',
                        onPressed:
                            widget.trucksOverride != null || repo.isLoading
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
                        label: Text('Wszystkie (${sourceTrucks.length})'),
                        selected: _filter == _ProfitBoardFilter.all,
                        onSelected: (_) =>
                            setState(() => _filter = _ProfitBoardFilter.all),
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
      final emptyMsg = switch (_filter) {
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

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.trending_up_rounded,
                size: 56,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 12),
              Text(
                emptyMsg,
                textAlign: TextAlign.center,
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
        final inputs = _store.inputsForTruck(truck);
        final profitResult = calculateTruckProfit(truck: truck, inputs: inputs);

        return _TruckProfitCard(
          key: ValueKey('profit_truck_${truck.id}'),
          result: profitResult,
          today: today,
          store: _store,
          isCopying: _copyingTruckId == truck.id,
          onCopyScreenshot: () =>
              _copyTruckProfitScreenshot(profitResult, today),
          onClearPrices: () => _store.clearTruckEntries(truck),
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

class _TruckProfitCard extends StatelessWidget {
  const _TruckProfitCard({
    super.key,
    required this.result,
    required this.today,
    required this.store,
    required this.isCopying,
    required this.onCopyScreenshot,
    required this.onClearPrices,
    required this.onOpenDetails,
    required this.onOpenCalculator,
  });

  final TruckProfitResult result;
  final DateTime today;
  final ProfitStore store;
  final bool isCopying;
  final VoidCallback onCopyScreenshot;
  final VoidCallback onClearPrices;
  final VoidCallback onOpenDetails;
  final ValueChanged<int?> onOpenCalculator;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final truck = result.truck;
    final isTodayUnloading = isSameCalendarDay(truck.dataRozladunku, today);
    final supplier = truck.dostawca.trim().isNotEmpty
        ? truck.dostawca.trim()
        : 'Brak dostawcy';
    final plate = truck.nrRejAuta.trim();
    final transportLabel = _formatTransportEur(truck.stawkaZaFrachtEuro);
    final kursLabel = _formatEurRate(truck.kursEur);
    final hasEnteredAny = store.hasAnyPriceForTruck(truck);

    final idBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        truck.id,
        style: textTheme.titleMedium?.copyWith(
          color: scheme.onPrimary,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
          height: 1.05,
        ),
      ),
    );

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
                        child: _InlineMetaItem(
                          icon: Icons.directions_car_outlined,
                          value: plate,
                        ),
                      ),
                    ),
                  if (truck.dataRozladunku != null)
                    _InlineMetaItem(
                      icon: Icons.event_outlined,
                      label: 'Rozł.',
                      value:
                          '${_formatDotDate(truck.dataRozladunku!)} (${_polishWeekdayShort(truck.dataRozladunku!)})',
                    ),
                  if (transportLabel != null)
                    _InlineMetaItem(
                      icon: Icons.local_shipping_outlined,
                      label: 'Transport',
                      value: transportLabel,
                    ),
                  if (kursLabel != '—')
                    _InlineMetaItem(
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
        Tooltip(
          message: result.hasAnyCalculated
              ? 'Kopiuj podsumowanie zysku jako obrazek'
              : 'Wpisz średnią cenę sprzedaży, aby skopiować screen',
          child: FilledButton.tonalIcon(
            onPressed:
                (!result.hasAnyCalculated || isCopying) ? null : onCopyScreenshot,
            icon: isCopying
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.copy_rounded, size: 17),
            label: const Text('Kopiuj screen'),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => onOpenCalculator(null),
          icon: const Icon(Icons.calculate_outlined, size: 18),
          label: const Text('Rozlicz'),
        ),
        if (hasEnteredAny)
          IconButton(
            tooltip: 'Wyczyść wpisane ceny sprzedaży',
            onPressed: onClearPrices,
            icon: const Icon(Icons.backspace_outlined, size: 20),
          ),
        IconButton(
          tooltip: 'Szczegóły auta',
          onPressed: onOpenDetails,
          icon: const Icon(Icons.open_in_new_rounded),
        ),
      ],
    );

    return Card(
      margin: EdgeInsets.zero,
      elevation: 1,
      clipBehavior: Clip.antiAlias,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: result.hasAnyCalculated
              ? _profitAccentBorder(scheme, result.isProfitable)
              : (isTodayUnloading
                  ? scheme.primary.withValues(alpha: 0.45)
                  : scheme.outlineVariant.withValues(alpha: 0.65)),
          width: result.hasAnyCalculated || isTodayUnloading ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.45),
              border: Border(
                bottom: BorderSide(
                  color: scheme.primary.withValues(alpha: 0.20),
                  width: 1.5,
                ),
              ),
            ),
            child: LayoutBuilder(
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
            ),
          ),

          // Whole-truck profit summary banner when >=1 product is calculated
          if (result.hasAnyCalculated)
            _TruckProfitSummaryStrip(result: result),

          // Goods rows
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
                      indent: 20,
                      endIndent: 20,
                      color: scheme.outlineVariant.withValues(alpha: 0.65),
                    ),
                  _GoodProfitRow(
                    key: ValueKey(
                      profitGoodStorageKey(truck, truck.goods[i], i),
                    ),
                    storageKey: profitGoodStorageKey(truck, truck.goods[i], i),
                    entry: store.entryFor(
                      profitGoodStorageKey(truck, truck.goods[i], i),
                    ),
                    goodResult: result.goods[i],
                    onEntryChanged: (updated) {
                      store.setEntry(
                        profitGoodStorageKey(truck, truck.goods[i], i),
                        updated,
                      );
                    },
                    onOpenCalculator: () => onOpenCalculator(i),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _TruckProfitSummaryStrip extends StatelessWidget {
  const _TruckProfitSummaryStrip({required this.result});

  final TruckProfitResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = _profitSemanticColors(scheme, result.isProfitable);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: colors.container.withValues(alpha: 0.65),
        border: Border(
          bottom: BorderSide(
            color: colors.border,
            width: 1,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hero = Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.badgeBg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  result.isProfitable
                      ? Icons.trending_up_rounded
                      : Icons.trending_down_rounded,
                  color: colors.onContainer,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        result.isProfitable ? 'ZYSK NA AUCIE' : 'STRATA NA AUCIE',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.55,
                          color: colors.onContainer.withValues(alpha: 0.85),
                        ),
                      ),
                      if (!result.isComplete) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.badgeBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${result.calculatedCount}/${result.totalGoodsCount} tow.',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.onContainer,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    _formatSignedPln(result.totalProfitPln),
                    style: TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w900,
                      height: 1.1,
                      color: colors.onContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          );

          final metrics = Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SummaryStatChip(
                label: 'Przychód',
                value: _formatPln(result.totalRevenuePln),
                foreground: colors.onContainer,
                background: colors.chipBg,
              ),
              _SummaryStatChip(
                label: 'Koszt zakupu',
                value: _formatPln(result.totalCostPln),
                foreground: colors.onContainer,
                background: colors.chipBg,
              ),
              if (result.avgProfitPerKg != null)
                _SummaryStatChip(
                  label: 'Śr. zysk / kg',
                  value: _formatSignedPerUnit(result.avgProfitPerKg!, 'zł/kg'),
                  foreground: colors.onContainer,
                  background: colors.chipBg,
                ),
              if (result.marginPercent != null)
                _SummaryStatChip(
                  label: 'Marża',
                  value: _formatSignedPercent(result.marginPercent!),
                  foreground: colors.onContainer,
                  background: colors.chipBg,
                ),
            ],
          );

          if (constraints.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                hero,
                const SizedBox(width: 24),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: metrics,
                  ),
                ),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              hero,
              const SizedBox(height: 12),
              metrics,
            ],
          );
        },
      ),
    );
  }
}

class _GoodProfitRow extends StatefulWidget {
  const _GoodProfitRow({
    super.key,
    required this.storageKey,
    required this.entry,
    required this.goodResult,
    required this.onEntryChanged,
    required this.onOpenCalculator,
  });

  final String storageKey;
  final ProfitEntry entry;
  final GoodProfitResult goodResult;
  final ValueChanged<ProfitEntry> onEntryChanged;
  final VoidCallback onOpenCalculator;

  @override
  State<_GoodProfitRow> createState() => _GoodProfitRowState();
}

class _GoodProfitRowState extends State<_GoodProfitRow> {
  late final TextEditingController _priceController;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(text: widget.entry.price);
  }

  @override
  void didUpdateWidget(covariant _GoodProfitRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entry.price != _priceController.text) {
      _priceController.value = TextEditingValue(
        text: widget.entry.price,
        selection: TextSelection.collapsed(offset: widget.entry.price.length),
      );
    }
  }

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final res = widget.goodResult;
    final good = res.good;
    final produceTypes = resolveProduceTypes(good.towar);
    final title = _capitalizeFirst(
      good.towar.trim().isNotEmpty ? good.towar.trim() : 'Towar',
    );
    final unit = widget.entry.unit;

    final iconBox = _ProduceIconBox(
      produceTypes: produceTypes,
      tooltip: title,
    );

    final purchaseCostLabel = unit == SellingPriceUnit.perKg
        ? (res.costPerKg != null
            ? '${_formatDecimal(res.costPerKg!)} zł/kg'
            : 'Brak')
        : (res.costPerOp != null
            ? '${_formatDecimal(res.costPerOp!)} zł/op.'
            : 'Brak');

    final secondaryCostLabel = unit == SellingPriceUnit.perKg
        ? (res.costPerOp != null
            ? '${_formatDecimal(res.costPerOp!)} zł/op.'
            : null)
        : (res.costPerKg != null
            ? '${_formatDecimal(res.costPerKg!)} zł/kg'
            : null);

    final infoSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _SpecChip(
              icon: Icons.scale_outlined,
              label: 'Waga',
              value: res.kg > 0 ? _formatKg(res.kg) : '—',
            ),
            if (res.packages > 0)
              _SpecChip(
                icon: Icons.inventory_2_outlined,
                label: 'Opak.',
                value: _formatQuantity(res.packages),
              ),
            if (good.iloscPalet.trim().isNotEmpty)
              _SpecChip(
                icon: Icons.grid_view_rounded,
                label: 'Palety',
                value: _formatPalettes(good.iloscPalet),
              ),
            _SpecChip(
              icon: Icons.shopping_cart_outlined,
              label: 'Zakup',
              value: purchaseCostLabel,
              emphasized: true,
            ),
            if (secondaryCostLabel != null)
              _SpecChip(
                icon: Icons.shopping_bag_outlined,
                label: unit == SellingPriceUnit.perKg ? 'Za op.' : 'Za kg',
                value: secondaryCostLabel,
              ),
          ],
        ),
        if (res.missingDataReason != null) ...[
          const SizedBox(height: 8),
          InkWell(
            onTap: widget.onOpenCalculator,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.errorContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      res.missingDataReason!,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    final inputSection = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 170,
          child: TextField(
            controller: _priceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Śr. cena brutto',
              hintText: unit == SellingPriceUnit.perKg ? 'np. 5,90' : 'np. 85,00',
              suffixText: unit.shortLabel,
            ),
            onChanged: (value) {
              widget.onEntryChanged(widget.entry.copyWith(price: value));
            },
          ),
        ),
        const SizedBox(width: 8),
        SegmentedButton<SellingPriceUnit>(
          showSelectedIcon: false,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            padding: WidgetStateProperty.all(
              const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
          ),
          segments: const [
            ButtonSegment(
              value: SellingPriceUnit.perKg,
              label: Text('zł/kg'),
            ),
            ButtonSegment(
              value: SellingPriceUnit.perOp,
              label: Text('zł/op.'),
            ),
          ],
          selected: {unit},
          onSelectionChanged: (selected) {
            widget.onEntryChanged(widget.entry.copyWith(unit: selected.first));
          },
        ),
      ],
    );

    final resultTile = _ProductProfitResultTile(result: res);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 1200) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                iconBox,
                const SizedBox(width: 16),
                Expanded(child: infoSection),
                const SizedBox(width: 16),
                inputSection,
                const SizedBox(width: 16),
                resultTile,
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
                  const SizedBox(width: 14),
                  Expanded(child: infoSection),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  inputSection,
                  resultTile,
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProductProfitResultTile extends StatelessWidget {
  const _ProductProfitResultTile({required this.result});

  final GoodProfitResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (!result.isCalculated) {
      return Container(
        constraints: const BoxConstraints(minWidth: 230),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'ZYSK NA PRODUKCIE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Wpisz śr. cenę',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      );
    }

    final colors = _profitSemanticColors(scheme, result.isProfitable);
    final perKgText = result.profitPerKg != null
        ? _formatSignedPerUnit(result.profitPerKg!, 'zł/kg')
        : null;
    final perOpText = result.profitPerOp != null
        ? _formatSignedPerUnit(result.profitPerOp!, 'zł/op.')
        : null;
    final marginText = result.marginPercent != null
        ? 'Marża ${_formatSignedPercent(result.marginPercent!)}'
        : null;

    final subParts = [
      ?perKgText,
      ?perOpText,
      ?marginText,
    ];

    return Container(
      constraints: const BoxConstraints(minWidth: 240),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: colors.container,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                result.isProfitable ? 'ZYSK NA PRODUKCIE' : 'STRATA NA PRODUKCIE',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.45,
                  color: colors.onContainer.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            _formatSignedPln(result.profitPln!),
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              height: 1.08,
              color: colors.onContainer,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (subParts.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subParts.join(' • '),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.onContainer.withValues(alpha: 0.88),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(height: 2),
          Text(
            'Przychód ${_formatPln(result.revenuePln!)} • Koszt ${_formatPln(result.costPln!)}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.onContainer.withValues(alpha: 0.78),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Mobile-friendly portrait screenshot card (500px logical width) styled to
/// match [ActivePricesPage] screenshots while spotlighting truck & product profit.
class _TruckProfitScreenshotCard extends StatelessWidget {
  const _TruckProfitScreenshotCard({
    required this.result,
    required this.today,
  });

  final TruckProfitResult result;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final truck = result.truck;
    final isDark = scheme.brightness == Brightness.dark;
    final supplier = truck.dostawca.trim().isNotEmpty
        ? truck.dostawca.trim()
        : 'Brak dostawcy';
    final plate = truck.nrRejAuta.trim();
    final isTodayUnloading = isSameCalendarDay(truck.dataRozladunku, today);

    final headerBg = isDark
        ? scheme.surfaceContainerHighest
        : Color.alphaBlend(
            Colors.black.withValues(alpha: 0.16),
            scheme.primary,
          );
    final onHeader = isDark ? scheme.onSurface : Colors.white;
    final cardColor = isDark ? scheme.surfaceContainerLow : Colors.white;

    final profitColors = _profitSemanticColors(scheme, result.isProfitable);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 3,
      clipBehavior: Clip.antiAlias,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Prominent dark-tinted truck master header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            color: headerBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? scheme.primary : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        truck.id,
                        style: textTheme.headlineSmall?.copyWith(
                          fontSize: 23,
                          color: isDark ? scheme.onPrimary : headerBg,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                          height: 1.05,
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
                            supplier,
                            style: textTheme.headlineMedium?.copyWith(
                              fontSize: 24,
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
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: onHeader.withValues(alpha: 0.84),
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
                  const SizedBox(height: 11),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: onHeader.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: onHeader.withValues(alpha: 0.22),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_outlined,
                          size: 17,
                          color: onHeader,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Rozł.: ${_formatDotDate(truck.dataRozladunku!)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: onHeader,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: onHeader.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isTodayUnloading
                                ? 'DZISIAJ'
                                : _polishWeekdayFull(truck.dataRozladunku!)
                                    .toUpperCase(),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: onHeader,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // Hero Truck Profit Card inside header
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: profitColors.container,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: profitColors.border, width: 1.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            result.isProfitable
                                ? Icons.trending_up_rounded
                                : Icons.trending_down_rounded,
                            size: 20,
                            color: profitColors.onContainer,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            result.isProfitable
                                ? 'ZYSK NA AUCIE'
                                : 'STRATA NA AUCIE',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: profitColors.onContainer
                                  .withValues(alpha: 0.85),
                            ),
                          ),
                          const Spacer(),
                          if (result.marginPercent != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: profitColors.badgeBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Marża ${_formatSignedPercent(result.marginPercent!)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: profitColors.onContainer,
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
                          _formatSignedPln(result.totalProfitPln),
                          style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            height: 1.05,
                            color: profitColors.onContainer,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _ScreenshotMiniMetric(
                              label: 'Przychód',
                              value: _formatPln(result.totalRevenuePln),
                              fg: profitColors.onContainer,
                              bg: profitColors.chipBg,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ScreenshotMiniMetric(
                              label: 'Koszt zakupu',
                              value: _formatPln(result.totalCostPln),
                              fg: profitColors.onContainer,
                              bg: profitColors.chipBg,
                            ),
                          ),
                          if (result.avgProfitPerKg != null) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ScreenshotMiniMetric(
                                label: 'Śr. zysk/kg',
                                value: _formatSignedPerUnit(
                                  result.avgProfitPerKg!,
                                  'zł',
                                ),
                                fg: profitColors.onContainer,
                                bg: profitColors.chipBg,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Product profit rows
          for (var i = 0; i < result.goods.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: scheme.outlineVariant.withValues(alpha: 0.65),
              ),
            _ScreenshotProductProfitRow(goodResult: result.goods[i]),
          ],
        ],
      ),
    );
  }
}

class _ScreenshotProductProfitRow extends StatelessWidget {
  const _ScreenshotProductProfitRow({required this.goodResult});

  final GoodProfitResult goodResult;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final good = goodResult.good;
    final produceTypes = resolveProduceTypes(good.towar);
    final title = _capitalizeFirst(
      good.towar.trim().isNotEmpty ? good.towar.trim() : 'Towar',
    );

    final specParts = [
      if (goodResult.kg > 0) _formatKg(goodResult.kg),
      if (goodResult.packages > 0) '${_formatQuantity(goodResult.packages)} op.',
      if (good.iloscPalet.trim().isNotEmpty) _formatPalettes(good.iloscPalet),
    ];

    if (!goodResult.isCalculated) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            _ProduceIconBox(produceTypes: produceTypes, tooltip: title, compact: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (specParts.isNotEmpty)
                    Text(
                      specParts.join(' • '),
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              'Brak ceny sprzedaży',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    final colors = _profitSemanticColors(scheme, goodResult.isProfitable);
    final unitSuffix = goodResult.unit.shortLabel;
    final buyRate = goodResult.unit == SellingPriceUnit.perKg
        ? goodResult.costPerKg!
        : goodResult.costPerOp!;
    final sellRate = goodResult.sellingPriceEntered!;
    final unitProfit = goodResult.unit == SellingPriceUnit.perKg
        ? goodResult.profitPerKg!
        : goodResult.profitPerOp!;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _ProduceIconBox(
                produceTypes: produceTypes,
                tooltip: title,
                compact: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                        height: 1.1,
                      ),
                    ),
                    if (specParts.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        specParts.join(' • '),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Buy vs average gross selling price comparison
          Row(
            children: [
              Expanded(
                child: _ScreenshotComparisonBox(
                  label: 'ZAKUP (CENA PL)',
                  value: '${_formatDecimal(buyRate)} $unitSuffix',
                  subvalue: _formatPln(goodResult.costPln!),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ScreenshotComparisonBox(
                  label: 'ŚR. SPRZEDAŻ BRUTTO',
                  value: '${_formatDecimal(sellRate)} $unitSuffix',
                  subvalue: _formatPln(goodResult.revenuePln!),
                  highlighted: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Prominent per-product profit banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.container,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      goodResult.isProfitable ? 'ZYSK' : 'STRATA',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.45,
                        color: colors.onContainer.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_formatSignedPerUnit(unitProfit, unitSuffix)}'
                      '${goodResult.marginPercent != null ? ' • ${_formatSignedPercent(goodResult.marginPercent!)}' : ''}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.onContainer.withValues(alpha: 0.9),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        _formatSignedPln(goodResult.profitPln!),
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          height: 1.05,
                          color: colors.onContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScreenshotMiniMetric extends StatelessWidget {
  const _ScreenshotMiniMetric({
    required this.label,
    required this.value,
    required this.fg,
    required this.bg,
  });

  final String label;
  final String value;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: fg.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScreenshotComparisonBox extends StatelessWidget {
  const _ScreenshotComparisonBox({
    required this.label,
    required this.value,
    required this.subvalue,
    this.highlighted = false,
  });

  final String label;
  final String value;
  final String subvalue;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: highlighted
            ? scheme.primaryContainer.withValues(alpha: 0.45)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlighted
              ? scheme.primary.withValues(alpha: 0.28)
              : scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.35,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            subvalue,
            style: TextStyle(
              fontSize: 11.5,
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

class _ProduceIconBox extends StatelessWidget {
  const _ProduceIconBox({
    required this.produceTypes,
    required this.tooltip,
    this.compact = false,
  });

  final List<ProduceType> produceTypes;
  final String tooltip;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasMultiple = produceTypes.length > 1;
    final boxHeight = compact ? 58.0 : 68.0;
    final boxWidth = compact
        ? (hasMultiple ? 74.0 : 58.0)
        : (hasMultiple ? 86.0 : 68.0);
    final iconSize = compact
        ? (hasMultiple ? 28.0 : 42.0)
        : (hasMultiple ? 32.0 : 48.0);

    return Tooltip(
      message: tooltip,
      child: Container(
        width: boxWidth,
        height: boxHeight,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: compact ? scheme.surfaceContainerLow : scheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
        alignment: Alignment.center,
        child: produceTypes.isEmpty
            ? Icon(
                Icons.eco_outlined,
                size: compact ? 30 : 34,
                color: scheme.primary,
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < produceTypes.length && i < 2; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    ProduceIcon(type: produceTypes[i], size: iconSize),
                  ],
                ],
              ),
      ),
    );
  }
}

class _InlineMetaItem extends StatelessWidget {
  const _InlineMetaItem({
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
        Icon(icon, size: 15, color: scheme.onSurfaceVariant),
        const SizedBox(width: 5),
        if (label != null) ...[
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

class _SpecChip extends StatelessWidget {
  const _SpecChip({
    required this.icon,
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: emphasized
            ? scheme.secondaryContainer.withValues(alpha: 0.65)
            : scheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: emphasized
              ? scheme.secondary.withValues(alpha: 0.3)
              : scheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: emphasized
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: emphasized
                  ? scheme.onSecondaryContainer.withValues(alpha: 0.85)
                  : scheme.onSurfaceVariant,
            ),
          ),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: emphasized
                    ? scheme.onSecondaryContainer
                    : scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryStatChip extends StatelessWidget {
  const _SummaryStatChip({
    required this.label,
    required this.value,
    required this.foreground,
    required this.background,
  });

  final String label;
  final String value;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: foreground.withValues(alpha: 0.78),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: foreground,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

({
  Color container,
  Color onContainer,
  Color border,
  Color badgeBg,
  Color chipBg,
}) _profitSemanticColors(ColorScheme scheme, bool isProfitable) {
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
      chipBg: isDark
          ? Colors.black.withValues(alpha: 0.22)
          : Colors.white.withValues(alpha: 0.65),
    );
  }

  return (
    container: scheme.errorContainer,
    onContainer: scheme.onErrorContainer,
    border: scheme.error.withValues(alpha: 0.35),
    badgeBg: scheme.onErrorContainer.withValues(alpha: 0.12),
    chipBg: isDark
        ? Colors.black.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.6),
  );
}

Color _profitAccentBorder(ColorScheme scheme, bool isProfitable) {
  final isDark = scheme.brightness == Brightness.dark;
  if (isProfitable) {
    return isDark
        ? const Color(0xFF53C876).withValues(alpha: 0.45)
        : const Color(0xFF1B8A3C).withValues(alpha: 0.42);
  }
  return scheme.error.withValues(alpha: 0.5);
}

String _formatGroupedInt(int number) {
  final sign = number < 0 ? '-' : '';
  final digits = number.abs().toString();
  final buffer = StringBuffer(sign);
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write(' ');
    }
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String _formatDecimal(double value, {int decimals = 2}) {
  final absParts = value.abs().toStringAsFixed(decimals).split('.');
  final whole = int.parse(absParts[0]);
  final sign = value < 0 ? '-' : '';
  return '$sign${_formatGroupedInt(whole)},${absParts[1]}';
}

String _formatPln(double value) => '${_formatDecimal(value)} zł';

String _formatSignedPln(double value) {
  final prefix = value > 0 ? '+' : '';
  return '$prefix${_formatDecimal(value)} zł';
}

String _formatSignedPerUnit(double value, String unit) {
  final prefix = value > 0 ? '+' : '';
  return '$prefix${_formatDecimal(value)} $unit';
}

String _formatSignedPercent(double value) {
  final prefix = value > 0 ? '+' : '';
  return '$prefix${_formatDecimal(value, decimals: 1)}%';
}

String _formatKg(double kg) {
  if (kg == kg.roundToDouble()) {
    return '${_formatGroupedInt(kg.round())} kg';
  }
  return '${_formatDecimal(kg, decimals: 1)} kg';
}

String _formatQuantity(double value) {
  if (value == value.roundToDouble()) {
    return _formatGroupedInt(value.round());
  }
  return _formatDecimal(value, decimals: 1);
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

String? _formatTransportEur(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return null;
  final value = parseDecimalInput(cleaned);
  if (value <= 0) return null;
  if (value == value.roundToDouble()) {
    return '${_formatGroupedInt(value.round())} €';
  }
  return '${_formatDecimal(value)} €';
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
  } else if (trimmed.split('.').last.length < 2) {
    trimmed = parsed.toStringAsFixed(2);
  }
  return '${trimmed.replaceAll('.', ',')} zł';
}

String _formatDotDate(DateTime date) {
  final local = date.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  return '$d.$m.${local.year}';
}

String _polishWeekdayShort(DateTime date) {
  return switch (date.toLocal().weekday) {
    DateTime.monday => 'pon.',
    DateTime.tuesday => 'wt.',
    DateTime.wednesday => 'śr.',
    DateTime.thursday => 'czw.',
    DateTime.friday => 'pt.',
    DateTime.saturday => 'sob.',
    DateTime.sunday => 'niedz.',
    _ => '',
  };
}

String _polishWeekdayFull(DateTime date) {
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

String _capitalizeFirst(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return '';
  return trimmed[0].toUpperCase() + trimmed.substring(1);
}
