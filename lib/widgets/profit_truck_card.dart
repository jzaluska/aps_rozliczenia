import 'package:material_ui/material_ui.dart';

import '../state/app_settings.dart';
import '../utils/formatters.dart';
import '../utils/profit_calculator.dart';
import 'expressive.dart';
import 'produce_icon.dart';
import 'truck_context_menu.dart';
import 'unloading_schedule_banner.dart';

class TruckProfitCard extends StatelessWidget {
  const TruckProfitCard({
    super.key,
    required this.result,
    required this.inputs,
    required this.savingKeys,
    this.recentlySavedKeys = const {},
    this.highlightToken = 0,
    this.isArrivalHighlighted = false,
    required this.today,
    required this.isCopying,
    required this.onGoodInputChanged,
    required this.onCopyScreenshot,
    required this.onOpenDetails,
    required this.onOpenCalculator,
    this.onEditCorrection,
    this.onEditManualProfit,
    this.onOpenPz,
  });

  final TruckProfitResult result;
  final List<GoodSellingInput> inputs;
  final Set<String> savingKeys;
  final Set<String> recentlySavedKeys;
  final int highlightToken;
  final bool isArrivalHighlighted;
  final DateTime today;
  final bool isCopying;
  final void Function(
    int goodIndex,
    GoodSellingInput updated, {
    bool immediate,
  }) onGoodInputChanged;
  final VoidCallback onCopyScreenshot;
  final VoidCallback onOpenDetails;
  final ValueChanged<int?> onOpenCalculator;
  final VoidCallback? onEditCorrection;
  final VoidCallback? onEditManualProfit;
  final VoidCallback? onOpenPz;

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
    final transportLabel = AppFormatters.formatTransportEur(truck.stawkaZaFrachtEuro);
    final kursLabel = AppFormatters.formatEurRate(truck.kursEur);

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
                  if (truck.nrPz.trim().isNotEmpty)
                    _InlineMetaItem(
                      icon: Icons.receipt_long_outlined,
                      label: 'PZ',
                      value: truck.nrPz.trim(),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final scheduleBanner = truck.dataRozladunku != null
        ? UnloadingScheduleBanner(
            date: truck.dataRozladunku!,
            isToday: isTodayUnloading,
            expanded: false,
          )
        : null;

    final correctionColors = _correctionSemanticColors(context, scheme);
    final correctionTooltip = result.hasCorrection
        ? (result.korektaNotatka.isNotEmpty
            ? 'Edytuj korektę (${AppFormatters.formatSignedPln(result.korektaPln)}): ${result.korektaNotatka}'
            : 'Edytuj korektę (${AppFormatters.formatSignedPln(result.korektaPln)})')
        : 'Dodaj korektę do auta';

    final manualProfitTooltip = result.hasManualProfit
        ? (result.manualProfitNotatka.isNotEmpty
            ? 'Edytuj zysk ręczny (${AppFormatters.formatSignedPln(result.manualProfitPln!)}): ${result.manualProfitNotatka}'
            : 'Edytuj zysk ręczny (${AppFormatters.formatSignedPln(result.manualProfitPln!)})')
        : 'Wpisz zysk ręczny dla auta';

    final actionControls = Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ?scheduleBanner,
        Tooltip(
          message: result.hasAnyCalculated
              ? 'Kopiuj podsumowanie zysku jako obrazek'
              : 'Wpisz średnią cenę sprzedaży lub zysk ręczny, aby skopiować screen',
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
        if (onEditManualProfit != null)
          Tooltip(
            message: manualProfitTooltip,
            child: result.hasManualProfit
                ? OutlinedButton.icon(
                    onPressed: onEditManualProfit,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: result.isProfitable
                          ? AppSemanticColors.of(context).infoContainer
                          : AppSemanticColors.of(context).manualLossContainer,
                      foregroundColor: result.isProfitable
                          ? AppSemanticColors.of(context).onInfoContainer
                          : AppSemanticColors.of(context).onManualLossContainer,
                      side: BorderSide(
                        color: result.isProfitable
                            ? AppSemanticColors.of(context).infoBorder
                            : AppSemanticColors.of(context).manualLossBorder,
                      ),
                    ),
                    icon: const Icon(Icons.pan_tool_alt_outlined, size: 17),
                    label: const Text('Zysk ręczny'),
                  )
                : OutlinedButton.icon(
                    onPressed: onEditManualProfit,
                    icon: const Icon(Icons.pan_tool_alt_outlined, size: 17),
                    label: const Text('Zysk ręczny'),
                  ),
          ),
        if (onEditCorrection != null)
          Tooltip(
            message: correctionTooltip,
            child: result.hasCorrection
                ? OutlinedButton.icon(
                    onPressed: onEditCorrection,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: correctionColors.badgeBg,
                      foregroundColor: correctionColors.foreground,
                      side: BorderSide(color: correctionColors.border),
                    ),
                    icon: const Icon(Icons.price_change_outlined, size: 17),
                    label: Text(
                      result.hasAnyCalculated
                          ? 'Korekta'
                          : 'Korekta ${AppFormatters.formatSignedPln(result.korektaPln)}',
                    ),
                  )
                : OutlinedButton.icon(
                    onPressed: onEditCorrection,
                    icon: const Icon(Icons.price_change_outlined, size: 17),
                    label: const Text('Korekta'),
                  ),
          ),
        OutlinedButton.icon(
          onPressed: () => onOpenCalculator(null),
          icon: const Icon(Icons.calculate_outlined, size: 18),
          label: const Text('Rozlicz'),
        ),
      ],
    );

    return TruckContextMenuRegion(
      truck: truck,
      onEdit: onOpenDetails,
      onOpenPz: onOpenPz,
      child: ArrivalHighlightWrapper(
      highlightToken: highlightToken,
      active: isArrivalHighlighted,
      borderRadius: BorderRadius.circular(24),
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 1,
        clipBehavior: Clip.antiAlias,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: result.hasAnyCalculated
                ? _profitAccentBorder(
                    context,
                    scheme,
                    result.isProfitable,
                    isManual: result.hasManualProfit,
                  )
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
                  if (constraints.maxWidth >= 1080) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(flex: 4, child: identityBlock),
                        const SizedBox(width: 16),
                        Flexible(
                          flex: 6,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: actionControls,
                          ),
                        ),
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
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: result.hasAnyCalculated
                  ? _TruckProfitSummaryStrip(
                      result: result,
                      onEditCorrection: onEditCorrection,
                      onEditManualProfit: onEditManualProfit,
                    )
                  : const SizedBox.shrink(),
            ),

            // Goods rows
            if (truck.goods.isEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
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
                    Builder(
                      builder: (context) {
                        final storageKey =
                            profitGoodStorageKey(truck, truck.goods[i], i);
                        return _GoodProfitRow(
                          key: ValueKey(storageKey),
                          input: inputs[i],
                          isSaving: savingKeys.contains(storageKey),
                          isRecentlySaved:
                              recentlySavedKeys.contains(storageKey),
                          goodResult: result.goods[i],
                          onInputChanged: (updated, {bool immediate = false}) {
                            onGoodInputChanged(i, updated, immediate: immediate);
                          },
                          onOpenCalculator: () => onOpenCalculator(i),
                        );
                      },
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
      ),
    );
  }
}

class _TruckProfitSummaryStrip extends StatelessWidget {
  const _TruckProfitSummaryStrip({
    required this.result,
    this.onEditCorrection,
    this.onEditManualProfit,
  });

  final TruckProfitResult result;
  final VoidCallback? onEditCorrection;
  final VoidCallback? onEditManualProfit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isManual = result.hasManualProfit;
    final colors = _profitSemanticColors(
      context,
      scheme,
      result.isProfitable,
      isManual: isManual,
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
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
          final heroContent = Row(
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
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isManual
                              ? (result.isProfitable
                                  ? 'ZYSK RĘCZNY'
                                  : 'STRATA RĘCZNA')
                              : (result.isProfitable
                                  ? 'ZYSK NA AUCIE'
                                  : 'STRATA NA AUCIE'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.55,
                            color: colors.onContainer.withValues(alpha: 0.85),
                          ),
                        ),
                        if (isManual)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.badgeBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.pan_tool_alt_outlined,
                                  size: 12,
                                  color: colors.onContainer,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Ręczny',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onContainer,
                                  ),
                                ),
                                if (onEditManualProfit != null) ...[
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 11,
                                    color: colors.onContainer
                                        .withValues(alpha: 0.8),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        if (!isManual && !result.isComplete)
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
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        AppFormatters.formatSignedPln(result.totalProfitPln),
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                          color: colors.onContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (isManual && result.manualProfitNotatka.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1.5),
                            child: Icon(
                              Icons.notes_rounded,
                              size: 14,
                              color: colors.onContainer.withValues(alpha: 0.78),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              result.manualProfitNotatka,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color:
                                    colors.onContainer.withValues(alpha: 0.88),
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
          );

          final hero = (isManual && onEditManualProfit != null)
              ? Tooltip(
                  message: 'Kliknij, aby edytować zysk ręczny',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: onEditManualProfit,
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: heroContent,
                      ),
                    ),
                  ),
                )
              : heroContent;

          final mutedCalculatedChip = (isManual && result.hasCalculatedGoods)
              ? _MutedCalculatedProfitChip(
                  calculatedProfitPln: result.calculatedProfitPln,
                )
              : null;

          final marginAndCorrection = Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (result.marginPercent != null)
                _SummaryStatChip(
                  label: 'Marża',
                  value: AppFormatters.formatSignedPercent(result.marginPercent!),
                  foreground: colors.onContainer,
                  background: colors.chipBg,
                ),
              if (result.hasCorrection) ...[
                if (result.marginPercent != null) const SizedBox(height: 6),
                _SummaryCorrectionBadge(
                  amountPln: result.korektaPln,
                  note: result.korektaNotatka,
                  onTap: onEditCorrection,
                ),
              ],
            ],
          );

          final metrics = Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [
              ?mutedCalculatedChip,
              if (result.hasCalculatedGoods) ...[
                _SummaryStatChip(
                  label: 'Przychód',
                  value: AppFormatters.formatPln(result.totalRevenuePln),
                  foreground: colors.onContainer,
                  background: colors.chipBg,
                ),
                _SummaryStatChip(
                  label: 'Koszt zakupu',
                  value: AppFormatters.formatPln(result.totalCostPln),
                  foreground: colors.onContainer,
                  background: colors.chipBg,
                ),
              ],
              if (result.marginPercent != null || result.hasCorrection)
                marginAndCorrection,
            ],
          );

          if (constraints.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(flex: 4, child: hero),
                const SizedBox(width: 24),
                Expanded(
                  flex: 6,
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
              if (result.hasCalculatedGoods ||
                  result.marginPercent != null ||
                  result.hasCorrection) ...[
                const SizedBox(height: 12),
                metrics,
              ],
            ],
          );
        },
      ),
    );
  }
}

class _MutedCalculatedProfitChip extends StatelessWidget {
  const _MutedCalculatedProfitChip({
    required this.calculatedProfitPln,
  });

  final double calculatedProfitPln;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mutedFg = scheme.onSurfaceVariant.withValues(alpha: 0.72);
    return Container(
      key: const ValueKey('muted_calculated_profit_chip'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Wyliczony ze śr. ceny',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: mutedFg,
            ),
          ),
          Text(
            AppFormatters.formatSignedPln(calculatedProfitPln),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: mutedFg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _GoodProfitRow extends StatefulWidget {
  const _GoodProfitRow({
    super.key,
    required this.input,
    required this.isSaving,
    this.isRecentlySaved = false,
    required this.goodResult,
    required this.onInputChanged,
    required this.onOpenCalculator,
  });

  final GoodSellingInput input;
  final bool isSaving;
  final bool isRecentlySaved;
  final GoodProfitResult goodResult;
  final void Function(GoodSellingInput updated, {bool immediate}) onInputChanged;
  final VoidCallback onOpenCalculator;

  @override
  State<_GoodProfitRow> createState() => _GoodProfitRowState();
}

class _GoodProfitRowState extends State<_GoodProfitRow> {
  late final TextEditingController _priceController;
  late final FocusNode _focusNode;
  bool _isDirty = false;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(text: widget.input.rawPrice);
    _focusNode = FocusNode()..addListener(_handleFocusChanged);
  }

  void _handleFocusChanged() {
    if (!_focusNode.hasFocus && _isDirty) {
      _isDirty = false;
      widget.onInputChanged(
        GoodSellingInput(
          rawPrice: _priceController.text,
          unit: widget.input.unit,
        ),
        immediate: true,
      );
    }
  }

  @override
  void didUpdateWidget(covariant _GoodProfitRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && widget.input.rawPrice != _priceController.text) {
      _priceController.value = TextEditingValue(
        text: widget.input.rawPrice,
        selection: TextSelection.collapsed(offset: widget.input.rawPrice.length),
      );
      _isDirty = false;
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChanged);
    _focusNode.dispose();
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
    final title = (good.towar.trim().isNotEmpty ? good.towar.trim() : 'Towar')
        .capitalizeFirst();
    final unit = widget.input.unit;

    final iconBox = _ProduceIconBox(
      produceTypes: produceTypes,
      tooltip: title,
    );

    final costPerKgLabel = res.costPerKg != null
        ? '${AppFormatters.formatDecimal(res.costPerKg!)} zł/kg'
        : 'Brak';
    final costPerOpLabel = res.costPerOp != null
        ? '${AppFormatters.formatDecimal(res.costPerOp!)} zł/op.'
        : 'Brak';
    final showCostPerOpChip =
        res.costPerOp != null || unit == SellingPriceUnit.perOp;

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
              value: res.kg > 0 ? AppFormatters.formatKg(res.kg) : '—',
            ),
            if (res.packages > 0)
              _SpecChip(
                icon: Icons.inventory_2_outlined,
                label: 'Opak.',
                value: AppFormatters.formatQuantity(res.packages),
              ),
            if (good.iloscPalet.trim().isNotEmpty)
              _SpecChip(
                icon: Icons.grid_view_rounded,
                label: 'Palety',
                value: AppFormatters.formatPalettes(good.iloscPalet),
              ),
            _SpecChip(
              icon: Icons.shopping_cart_outlined,
              label: 'Zakup / kg',
              value: costPerKgLabel,
              emphasized: unit == SellingPriceUnit.perKg,
            ),
            if (showCostPerOpChip)
              _SpecChip(
                icon: Icons.shopping_bag_outlined,
                label: 'Zakup / op.',
                value: costPerOpLabel,
                emphasized: unit == SellingPriceUnit.perOp,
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
          width: 196,
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _priceController,
            builder: (context, priceVal, _) => TextField(
              controller: _priceController,
              focusNode: _focusNode,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: const [NumberInputFormatter()],
              decoration: InputDecoration(
                isDense: true,
                labelText: 'Śr. cena brutto',
                hintText:
                    unit == SellingPriceUnit.perKg ? 'np. 5,90' : 'np. 85,00',
                suffixText: unit.shortLabel,
                suffixIcon: widget.isSaving
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : (widget.isRecentlySaved
                        ? Icon(
                            Icons.check_circle_rounded,
                            size: 18,
                            color: scheme.primary,
                          )
                        : (priceVal.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Wyczyść cenę',
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () {
                                  _priceController.clear();
                                  _isDirty = false;
                                  widget.onInputChanged(
                                    GoodSellingInput(rawPrice: '', unit: unit),
                                    immediate: true,
                                  );
                                },
                              )
                            : null)),
              ),
              onChanged: (value) {
                _isDirty = true;
                widget.onInputChanged(
                  GoodSellingInput(rawPrice: value, unit: unit),
                );
              },
              onSubmitted: (value) {
                _isDirty = false;
                widget.onInputChanged(
                  GoodSellingInput(rawPrice: value, unit: unit),
                  immediate: true,
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        SegmentedButton<SellingPriceUnit>(
          showSelectedIcon: false,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            padding: WidgetStateProperty.all(
              const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return scheme.primary;
              }
              return scheme.surface;
            }),
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return scheme.onPrimary;
              }
              return scheme.onSurfaceVariant;
            }),
            textStyle: WidgetStateProperty.resolveWith((states) {
              return TextStyle(
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w800
                    : FontWeight.w600,
              );
            }),
            side: WidgetStateProperty.all(
              BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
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
            _isDirty = false;
            widget.onInputChanged(
              GoodSellingInput(
                rawPrice: _priceController.text,
                unit: selected.first,
              ),
              immediate: true,
            );
          },
        ),
      ],
    );

    final resultTile = _ProductProfitResultTile(result: res);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 1080) {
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
      return AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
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

    final colors = _profitSemanticColors(context, scheme, result.isProfitable);
    final perKgText = result.profitPerKg != null
        ? AppFormatters.formatSignedPerUnit(result.profitPerKg!, 'zł/kg')
        : null;
    final perOpText = result.profitPerOp != null
        ? AppFormatters.formatSignedPerUnit(result.profitPerOp!, 'zł/op.')
        : null;
    final marginText = result.marginPercent != null
        ? 'Marża ${AppFormatters.formatSignedPercent(result.marginPercent!)}'
        : null;

    final subParts = [
      ?perKgText,
      ?perOpText,
      ?marginText,
    ];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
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
            AppFormatters.formatSignedPln(result.profitPln!),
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
            'Przychód ${AppFormatters.formatPln(result.revenuePln!)} • Koszt ${AppFormatters.formatPln(result.costPln!)}',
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
class TruckProfitScreenshotCard extends StatelessWidget {
  const TruckProfitScreenshotCard({
    super.key,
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

    final profitColors = _profitSemanticColors(
      context,
      scheme,
      result.isProfitable,
      isManual: result.hasManualProfit,
    );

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
                  const SizedBox(height: 12),
                  UnloadingScheduleBanner(
                    date: truck.dataRozladunku!,
                    isToday: isTodayUnloading,
                    expanded: true,
                    onDarkHeaderColor: onHeader,
                  ),
                ],
                const SizedBox(height: 12),

                // Hero Truck Profit Card inside header
                Builder(
                  builder: (context) {
                    final correctionColors =
                        _correctionSemanticColors(context, scheme);
                    return Container(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      decoration: BoxDecoration(
                        color: profitColors.container,
                        borderRadius: BorderRadius.circular(16),
                        border:
                            Border.all(color: profitColors.border, width: 1.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          result.hasManualProfit
                                              ? Icons.pan_tool_alt_outlined
                                              : (result.isProfitable
                                                  ? Icons.trending_up_rounded
                                                  : Icons.trending_down_rounded),
                                          size: 20,
                                          color: profitColors.onContainer,
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              result.hasManualProfit
                                                  ? (result.isProfitable
                                                      ? 'ZYSK RĘCZNY'
                                                      : 'STRATA RĘCZNA')
                                                  : (result.isProfitable
                                                      ? 'ZYSK NA AUCIE'
                                                      : 'STRATA NA AUCIE'),
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.5,
                                                color: profitColors.onContainer
                                                    .withValues(alpha: 0.85),
                                              ),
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
                                        AppFormatters.formatSignedPln(
                                          result.totalProfitPln,
                                        ),
                                        style: TextStyle(
                                          fontSize: 34,
                                          fontWeight: FontWeight.w900,
                                          height: 1.05,
                                          color: profitColors.onContainer,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (result.marginPercent != null ||
                                  result.hasCorrection) ...[
                                const SizedBox(width: 10),
                                Flexible(
                                  flex: 4,
                                  child: Align(
                                    alignment: Alignment.topRight,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (result.marginPercent != null)
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerRight,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: profitColors.badgeBg,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                'Marża ${AppFormatters.formatSignedPercent(result.marginPercent!)}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color:
                                                      profitColors.onContainer,
                                                  fontFeatures: const [
                                                    FontFeature
                                                        .tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (result.hasCorrection) ...[
                                          if (result.marginPercent != null)
                                            const SizedBox(height: 5),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerRight,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: correctionColors.badgeBg,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                border: Border.all(
                                                  color:
                                                      correctionColors.border,
                                                ),
                                              ),
                                              child: Text(
                                                'Korekta ${AppFormatters.formatSignedPln(result.korektaPln)}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: correctionColors
                                                      .foreground,
                                                  fontFeatures: const [
                                                    FontFeature
                                                        .tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (result.hasManualProfit &&
                              result.manualProfitNotatka.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              result.manualProfitNotatka,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: profitColors.onContainer
                                    .withValues(alpha: 0.88),
                              ),
                            ),
                          ],
                          if (result.hasManualProfit &&
                              result.hasCalculatedGoods) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Wyliczony ze śr. ceny: ${AppFormatters.formatSignedPln(result.calculatedProfitPln)}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant
                                    .withValues(alpha: 0.72),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                          if (result.hasCalculatedGoods) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: _ScreenshotMiniMetric(
                                    label: 'Przychód',
                                    value: AppFormatters.formatPln(
                                      result.totalRevenuePln,
                                    ),
                                    fg: profitColors.onContainer,
                                    bg: profitColors.chipBg,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ScreenshotMiniMetric(
                                    label: 'Koszt zakupu',
                                    value: AppFormatters.formatPln(
                                      result.totalCostPln,
                                    ),
                                    fg: profitColors.onContainer,
                                    bg: profitColors.chipBg,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (result.hasCorrection &&
                              result.korektaNotatka.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Korekta: ${result.korektaNotatka}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: profitColors.onContainer
                                    .withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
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
    final title = (good.towar.trim().isNotEmpty ? good.towar.trim() : 'Towar')
        .capitalizeFirst();

    final specParts = [
      if (goodResult.kg > 0) AppFormatters.formatKg(goodResult.kg),
      if (goodResult.packages > 0) '${AppFormatters.formatQuantity(goodResult.packages)} op.',
      if (good.iloscPalet.trim().isNotEmpty) AppFormatters.formatPalettes(good.iloscPalet),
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

    final colors = _profitSemanticColors(context, scheme, goodResult.isProfitable);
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
                  value: '${AppFormatters.formatDecimal(buyRate)} $unitSuffix',
                  subvalue: AppFormatters.formatPln(goodResult.costPln!),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ScreenshotComparisonBox(
                  label: 'ŚR. SPRZEDAŻ BRUTTO',
                  value: '${AppFormatters.formatDecimal(sellRate)} $unitSuffix',
                  subvalue: AppFormatters.formatPln(goodResult.revenuePln!),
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
                Flexible(
                  child: Column(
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
                        '${AppFormatters.formatSignedPerUnit(unitProfit, unitSuffix)}'
                        '${goodResult.marginPercent != null ? ' • ${AppFormatters.formatSignedPercent(goodResult.marginPercent!)}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: colors.onContainer.withValues(alpha: 0.9),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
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
                        AppFormatters.formatSignedPln(goodResult.profitPln!),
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
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                if (label != null)
                  TextSpan(
                    text: '$label: ',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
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
        color: emphasized ? scheme.primaryContainer : scheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: emphasized
              ? scheme.primary.withValues(alpha: 0.65)
              : scheme.outlineVariant.withValues(alpha: 0.6),
          width: 1.2,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: emphasized
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: emphasized
                  ? scheme.onPrimaryContainer.withValues(alpha: 0.9)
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
                    ? scheme.onPrimaryContainer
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

class _SummaryCorrectionBadge extends StatelessWidget {
  const _SummaryCorrectionBadge({
    required this.amountPln,
    required this.note,
    this.onTap,
  });

  final double amountPln;
  final String note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = _correctionSemanticColors(context, scheme);
    final tooltipMessage = note.isNotEmpty
        ? 'Korekta: $note (kliknij, aby edytować)'
        : 'Kliknij, aby edytować korektę';

    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.badgeBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Korekta ${AppFormatters.formatSignedPln(amountPln)}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: colors.foreground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 5),
                Icon(
                  Icons.edit_outlined,
                  size: 13,
                  color: colors.foreground.withValues(alpha: 0.8),
                ),
              ],
            ],
          ),
          if (note.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.foreground.withValues(alpha: 0.82),
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) {
      return note.isNotEmpty
          ? Tooltip(message: note, child: content)
          : content;
    }

    return Tooltip(
      message: tooltipMessage,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: content,
        ),
      ),
    );
  }
}

({
  Color badgeBg,
  Color foreground,
  Color border,
}) _correctionSemanticColors(BuildContext context, ColorScheme scheme) {
  final sem = AppSemanticColors.of(context);
  return (
    badgeBg: sem.correctionContainer,
    foreground: sem.onCorrectionContainer,
    border: sem.correctionBorder,
  );
}

({
  Color container,
  Color onContainer,
  Color border,
  Color badgeBg,
  Color chipBg,
}) _profitSemanticColors(
  BuildContext context,
  ColorScheme scheme,
  bool isProfitable, {
  bool isManual = false,
}) {
  final isDark = scheme.brightness == Brightness.dark;
  final sem = AppSemanticColors.of(context);
  final container = isManual
      ? (isProfitable ? sem.infoContainer : sem.manualLossContainer)
      : (isProfitable ? sem.profitContainer : sem.lossContainer);
  final onContainer = isManual
      ? (isProfitable ? sem.onInfoContainer : sem.onManualLossContainer)
      : (isProfitable ? sem.onProfitContainer : sem.onLossContainer);
  return (
    container: container,
    onContainer: onContainer,
    border: isManual
        ? (isProfitable ? sem.infoBorder : sem.manualLossBorder)
        : onContainer.withValues(alpha: isDark ? 0.30 : 0.25),
    badgeBg: onContainer.withValues(alpha: isDark ? 0.16 : 0.11),
    chipBg: isDark
        ? Colors.black.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.65),
  );
}

Color _profitAccentBorder(
  BuildContext context,
  ColorScheme scheme,
  bool isProfitable, {
  bool isManual = false,
}) {
  final sem = AppSemanticColors.of(context);
  if (isManual) return isProfitable ? sem.infoBorder : sem.manualLossBorder;
  return isProfitable ? sem.profitBorder : sem.lossBorder;
}
