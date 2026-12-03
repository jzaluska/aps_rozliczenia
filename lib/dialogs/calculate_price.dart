import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../services/database_service.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/price_calculator.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';

class _GoodFormControllers {
  _GoodFormControllers({
    required this.good,
    required String initialPalettes,
    required String initialKg,
    required String initialPackages,
    required String initialPriceEur,
  })  : palettes = TextEditingController(text: initialPalettes),
        kg = TextEditingController(text: initialKg),
        packages = TextEditingController(text: initialPackages),
        priceEur = TextEditingController(text: initialPriceEur);

  final GoodItem good;
  final TextEditingController palettes;
  final TextEditingController kg;
  final TextEditingController packages;
  final TextEditingController priceEur;

  void dispose() {
    palettes.dispose();
    kg.dispose();
    packages.dispose();
    priceEur.dispose();
  }
}

/// Whole-truck landed price settlement dialog.
/// Allocates transport (+23% VAT only when WNT) and gross customs agency costs
/// across all goods proportionally by palette count, then applies 5% produce VAT.
class CalculatePriceDialog extends StatefulWidget {
  const CalculatePriceDialog({
    required this.truck,
    this.highlightedGoodIndex,
    this.allTrucks,
    this.lastUsedEurRate,
    super.key,
  });

  final Truck truck;

  /// Optional index of the good the user clicked in the table (highlighted subtly).
  final int? highlightedGoodIndex;

  /// Optional override used by tests to resolve the default previous EUR rate.
  final List<Truck>? allTrucks;
  final String? lastUsedEurRate;

  @override
  State<CalculatePriceDialog> createState() => _CalculatePriceDialogState();
}

class _CalculatePriceDialogState extends State<CalculatePriceDialog> {
  late final TextEditingController _transportEurController;
  late final TextEditingController _agencyPlnController;
  static const String _defaultNonWntAgencyCost = '1000';
  static const String _defaultWntAgencyCost = '0';

  late final TextEditingController _kursEurController;
  late final List<_GoodFormControllers> _goodControllers;

  late bool _czyWnt;
  late bool _isSuggestedEurRate;
  bool _agencyEditedManually = false;
  late TruckSettlementResult _result;
  bool _showValidation = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _czyWnt = widget.truck.czyWnt;
    _transportEurController =
        TextEditingController(text: widget.truck.stawkaZaFrachtEuro);

    final savedAgency = widget.truck.kosztAgencji.trim();
    final initialAgency = savedAgency.isNotEmpty
        ? savedAgency
        : (_czyWnt ? _defaultWntAgencyCost : _defaultNonWntAgencyCost);
    _agencyPlnController = TextEditingController(text: initialAgency);

    final resolvedRate = resolveInitialEurRate(
      truck: widget.truck,
      allTrucks: widget.allTrucks ?? TruckRepository.instance.trucks,
      lastUsedEurRate:
          widget.lastUsedEurRate ?? TruckRepository.instance.lastUsedEurRate,
    );
    _kursEurController = TextEditingController(text: resolvedRate.rate);
    _isSuggestedEurRate = resolvedRate.isSuggested;

    _goodControllers = widget.truck.goods.map((good) {
      // Fall back to legacy kg-per-package * package count if total kg wasn't saved yet.
      var initialKg = good.iloscKg.trim();
      if (initialKg.isEmpty) {
        final legacyKgPerOp = parseDecimalInput(good.iloscKgWOp);
        final legacyOps = parseDecimalInput(good.iloscOpakowan);
        if (legacyKgPerOp > 0 && legacyOps > 0) {
          final derived = legacyKgPerOp * legacyOps;
          initialKg = derived == derived.roundToDouble()
              ? derived.round().toString()
              : derived.toStringAsFixed(2);
        }
      }

      return _GoodFormControllers(
        good: good,
        initialPalettes: good.iloscPalet,
        initialKg: initialKg,
        initialPackages: good.iloscOpakowan,
        initialPriceEur: good.cena,
      );
    }).toList();

    _result = _computeSettlement();
  }

  @override
  void dispose() {
    _transportEurController.dispose();
    _agencyPlnController.dispose();
    _kursEurController.dispose();
    for (final c in _goodControllers) {
      c.dispose();
    }
    super.dispose();
  }

  TruckSettlementResult _computeSettlement() {
    return calculateTruckSettlement(
      transportEur: parseDecimalInput(_transportEurController.text),
      kosztAgencjiPln: parseDecimalInput(_agencyPlnController.text),
      kursEur: parseDecimalInput(_kursEurController.text),
      czyWnt: _czyWnt,
      goods: _goodControllers
          .map(
            (c) => GoodSettlementInput(
              towar: c.good.towar,
              iloscPalet: parseDecimalInput(c.palettes.text),
              iloscKg: parseDecimalInput(c.kg.text),
              iloscOpakowan: parseDecimalInput(c.packages.text),
              cenaEur: parseDecimalInput(c.priceEur.text),
            ),
          )
          .toList(),
    );
  }

  void _recalculate({bool showErrors = false}) {
    final next = _computeSettlement();
    setState(() {
      _result = next;
      if (showErrors) {
        _showValidation = true;
      } else if (next.isValid) {
        _showValidation = false;
      }
    });
  }

  void _setWnt(bool nextWnt) {
    if (_czyWnt == nextWnt) return;
    final previousDefault = _czyWnt ? 0.0 : 1000.0;
    final currentText = _agencyPlnController.text.trim();
    final currentValue = parseDecimalInput(currentText);
    final isUsingDefaultAgency =
        currentText.isEmpty || (currentValue - previousDefault).abs() < 1e-9;

    _czyWnt = nextWnt;
    if (!_agencyEditedManually && isUsingDefaultAgency) {
      _agencyPlnController.text =
          nextWnt ? _defaultWntAgencyCost : _defaultNonWntAgencyCost;
    }
    _recalculate();
  }

  Future<void> _saveSettlement() async {
    final computed = _computeSettlement();
    if (!computed.isValid) {
      setState(() {
        _result = computed;
        _showValidation = true;
      });
      return;
    }

    setState(() {
      _result = computed;
      _showValidation = false;
      _isSaving = true;
    });

    try {
      final updates = <GoodPriceUpdate>[];
      for (var i = 0; i < _goodControllers.length; i++) {
        final ctrl = _goodControllers[i];
        final goodId = ctrl.good.id;
        if (goodId == null) {
          throw StateError('Brak ID towaru „${ctrl.good.towar}” w bazie danych.');
        }
        final res = computed.goods[i];
        updates.add(
          GoodPriceUpdate(
            goodId: goodId,
            iloscPalet: ctrl.palettes.text,
            iloscOpakowan: ctrl.packages.text,
            iloscKg: ctrl.kg.text,
            cena: ctrl.priceEur.text,
            cenaPl: res.cenaPlPerKg!.toStringAsFixed(2),
            cenaOpakowanie:
                res.cenaPlPerOp != null ? res.cenaPlPerOp!.toStringAsFixed(2) : '',
          ),
        );
      }

      await DatabaseService.instance.saveTruckPriceCalculation(
        truckId: widget.truck.id,
        stawkaZaFrachtEuro: _transportEurController.text,
        kosztAgencji: _agencyPlnController.text,
        kursEur: _kursEurController.text,
        czyWnt: _czyWnt,
        goods: updates,
      );

      TruckRepository.instance.rememberEurRate(_kursEurController.text);
      await TruckRepository.instance.refresh();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Zapisano rozliczenie cen dla auta ${widget.truck.id} '
              '(${updates.length} ${_polishGoodsCount(updates.length)}).',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Błąd zapisu rozliczenia: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  static String _polishGoodsCount(int count) {
    if (count == 1) return 'towar';
    if (count >= 2 && count <= 4) return 'towary';
    return 'towarów';
  }

  static String _fmtPln(double value) {
    final fixed = value.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      final remaining = intPart.length - i;
      if (i > 0 && remaining % 3 == 0) buf.write(' ');
      buf.write(intPart[i]);
    }
    return '${buf.toString()},${parts[1]} zł';
  }

  static String _fmtDecimal(double value, {int decimals = 2}) {
    return value.toStringAsFixed(decimals).replaceAll('.', ',');
  }

  static String _fmtPalettes(double value) {
    if (value == value.roundToDouble()) return value.round().toString();
    return _fmtDecimal(value, decimals: 1);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtitleParts = <String>[
      if (widget.truck.dostawca.trim().isNotEmpty) widget.truck.dostawca.trim(),
      if (widget.truck.nrRejAuta.trim().isNotEmpty) widget.truck.nrRejAuta.trim(),
    ];

    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.calculate_outlined,
        title: 'Rozliczenie cen • Auto ${widget.truck.id}',
        subtitle: subtitleParts.isNotEmpty
            ? subtitleParts.join(' • ')
            : 'Podział kosztów wg palet + 5% VAT na owoce i warzywa',
      ),
      content: SizedBox(
        width: 780,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 620),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSharedCostsCard(context, scheme),
                if (_showValidation && _result.globalWarning != null) ...[
                  const SizedBox(height: 12),
                  _buildErrorBanner(scheme, _result.globalWarning!),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Expanded(
                      child: ExpressiveSectionTitle(
                        title: 'Towary',
                        icon: Icons.inventory_2_outlined,
                      ),
                    ),
                    if (_result.totalPalettes > 0)
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Razem: ${_fmtPalettes(_result.totalPalettes)} pal.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_goodControllers.isEmpty)
                  _buildEmptyGoodsCard(scheme)
                else
                  for (var i = 0; i < _goodControllers.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _buildGoodCard(context, scheme, i),
                  ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Anuluj'),
        ),
        FilledButton.icon(
          onPressed: (_isSaving || _goodControllers.isEmpty) ? null : _saveSettlement,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: const Text('Zapisz rozliczenie'),
        ),
      ],
    );
  }

  Widget _buildSharedCostsCard(BuildContext context, ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ExpressiveSectionTitle(
            title: 'Koszty wspólne auta i kurs waluty',
            icon: Icons.local_shipping_outlined,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _transportEurController,
                  decoration: const InputDecoration(
                    labelText: 'Transport',
                    suffixText: '€',
                    isDense: true,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [NumberInputFormatter()],
                  onChanged: (_) => _recalculate(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _agencyPlnController,
                  decoration: const InputDecoration(
                    labelText: 'Agencja celna (brutto)',
                    suffixText: 'zł',
                    isDense: true,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [NumberInputFormatter()],
                  onChanged: (_) {
                    _agencyEditedManually = true;
                    _recalculate();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _kursEurController,
                  decoration: InputDecoration(
                    labelText: 'Kurs EUR',
                    suffixText: 'zł',
                    isDense: true,
                    helperText:
                        _isSuggestedEurRate ? 'Podpowiedziano poprzedni kurs' : null,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [NumberInputFormatter()],
                  onChanged: (_) {
                    if (_isSuggestedEurRate) {
                      _isSuggestedEurRate = false;
                    }
                    _recalculate();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Material(
            color: _czyWnt
                ? scheme.primaryContainer.withValues(alpha: 0.55)
                : scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _setWnt(!_czyWnt),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _czyWnt
                        ? scheme.primary.withValues(alpha: 0.5)
                        : scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: _czyWnt,
                      onChanged: (v) => _setWnt(v ?? false),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Operacja WNT (dolicz 23% VAT do transportu)',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: _czyWnt
                                      ? scheme.onPrimaryContainer
                                      : scheme.onSurface,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _czyWnt
                                ? 'VAT 23% jest doliczany tylko do transportu • Agencja celna zawsze w brutto'
                                : 'Bez VAT do transportu i agencji celnej (agencja wpisywana w brutto)',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: _czyWnt
                                      ? scheme.onPrimaryContainer.withValues(alpha: 0.8)
                                      : scheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    if (_czyWnt)
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '+23% transport',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoodCard(BuildContext context, ColorScheme scheme, int index) {
    final ctrl = _goodControllers[index];
    final res = index < _result.goods.length
        ? _result.goods[index]
        : const GoodSettlementResult();
    final isHighlighted = widget.highlightedGoodIndex == index;
    final produceTypes = resolveProduceTypes(ctrl.good.towar);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          width: isHighlighted ? 1.8 : 1.0,
          color: isHighlighted
              ? scheme.primary
              : scheme.outlineVariant.withValues(alpha: 0.8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (produceTypes.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < produceTypes.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      ProduceIcon(
                        type: produceTypes[i],
                        size: 26,
                        tooltip: produceTypes[i].polishName,
                      ),
                    ],
                  ],
                )
              else
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.inventory_2_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ctrl.good.towar.trim().isEmpty
                      ? 'Towar #${index + 1}'
                      : ctrl.good.towar.trim(),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (res.kgPerOp != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_fmtDecimal(res.kgPerOp!)} kg/op.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              if (res.opPerPal != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_fmtDecimal(res.opPerPal!, decimals: 1)} op./pal.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: ctrl.palettes,
                  decoration: const InputDecoration(
                    labelText: 'Ilość palet',
                    suffixText: 'pal.',
                    isDense: true,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [NumberInputFormatter()],
                  onChanged: (_) => _recalculate(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: ctrl.kg,
                  decoration: const InputDecoration(
                    labelText: 'Ilość kg',
                    suffixText: 'kg',
                    isDense: true,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [NumberInputFormatter()],
                  onChanged: (_) => _recalculate(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: ctrl.packages,
                  decoration: const InputDecoration(
                    labelText: 'Ilość opak.',
                    suffixText: 'op.',
                    isDense: true,
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: const [NumberInputFormatter(allowDecimal: false)],
                  onChanged: (_) => _recalculate(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: ctrl.priceEur,
                  decoration: const InputDecoration(
                    labelText: 'Cena zakupu',
                    suffixText: '€',
                    isDense: true,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [NumberInputFormatter()],
                  onChanged: (_) => _recalculate(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: res.isValid
                  ? scheme.primaryContainer.withValues(alpha: 0.45)
                  : (_showValidation && res.warning != null
                      ? scheme.errorContainer.withValues(alpha: 0.65)
                      : scheme.surfaceContainerLow),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                if (res.isValid)
                  const Spacer()
                else
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 16,
                          color: _showValidation && res.warning != null
                              ? scheme.onErrorContainer
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            res.warning ??
                                _result.globalWarning ??
                                'Uzupełnij dane towaru, aby obliczyć cenę.',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: _showValidation && res.warning != null
                                      ? scheme.onErrorContainer
                                      : scheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(width: 10),
                if (res.cenaPlPerOp != null) ...[
                  _ResultPill(
                    label: 'Cena / op.',
                    value: _fmtPln(res.cenaPlPerOp!),
                    background: scheme.secondaryContainer,
                    foreground: scheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 8),
                ],
                _ResultPill(
                  label: 'Cena PL / kg',
                  value: res.cenaPlPerKg != null ? _fmtPln(res.cenaPlPerKg!) : '—',
                  background: res.cenaPlPerKg != null
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  foreground: res.cenaPlPerKg != null
                      ? scheme.onPrimary
                      : scheme.onSurfaceVariant,
                  emphasized: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyGoodsCard(ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.inbox_outlined, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'To auto nie ma jeszcze dodanych towarów. Dodaj najpierw towary w zakładce Auta.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(ColorScheme scheme, String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: scheme.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultPill extends StatelessWidget {
  const _ResultPill({
    required this.label,
    required this.value,
    required this.background,
    required this.foreground,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final Color background;
  final Color foreground;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: foreground.withValues(alpha: 0.85),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: emphasized ? 15.5 : 13.5,
              fontWeight: FontWeight.w800,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}