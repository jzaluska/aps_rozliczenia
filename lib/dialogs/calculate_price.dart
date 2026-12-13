import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../services/database_service.dart';
import '../services/supplier_settlement_store.dart';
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
    SettlementPriceCurrency initialCurrency = SettlementPriceCurrency.eur,
    SettlementPriceUnit initialUnit = SettlementPriceUnit.perKg,
  })  : palettes = TextEditingController(text: initialPalettes),
        kg = TextEditingController(text: initialKg),
        packages = TextEditingController(text: initialPackages),
        priceEur = TextEditingController(text: initialPriceEur),
        currency = initialCurrency,
        unit = initialUnit;

  final GoodItem good;
  final TextEditingController palettes;
  final TextEditingController kg;
  final TextEditingController packages;
  final TextEditingController priceEur;
  SettlementPriceCurrency currency;
  SettlementPriceUnit unit;

  String get priceSuffix =>
      '${currency == SettlementPriceCurrency.eur ? '€' : 'zł'}/'
      '${unit == SettlementPriceUnit.perKg ? 'kg' : 'op.'}';

  void dispose() {
    palettes.dispose();
    kg.dispose();
    packages.dispose();
    priceEur.dispose();
  }
}

/// Whole-truck landed price settlement dialog.
/// Allocates transport (+23% VAT only when WNT) and gross customs agency costs
/// across all goods proportionally by palette count, with configurable currency
/// (€/zł), unit (kg/op.), optional 5% produce VAT, and per-supplier presets.
class CalculatePriceDialog extends StatefulWidget {
  const CalculatePriceDialog({
    required this.truck,
    this.highlightedGoodIndex,
    this.allTrucks,
    this.lastUsedEurRate,
    this.supplierStore,
    this.onSaveToDatabase,
    super.key,
  });

  final Truck truck;

  /// Optional index of the good the user clicked in the table (highlighted subtly).
  final int? highlightedGoodIndex;

  /// Optional override used by tests to resolve the default previous EUR rate.
  final List<Truck>? allTrucks;
  final String? lastUsedEurRate;

  /// Optional override used by tests to isolate per-supplier settlement presets.
  final SupplierSettlementStore? supplierStore;

  /// Optional test hook overriding DB save + repository refresh.
  final Future<void> Function(List<GoodPriceUpdate> updates)? onSaveToDatabase;

  @override
  State<CalculatePriceDialog> createState() => _CalculatePriceDialogState();
}

class _CalculatePriceDialogState extends State<CalculatePriceDialog> {
  late final TextEditingController _transportEurController;
  late final TextEditingController _agencyPlnController;
  static const String _defaultNoVatTransportAgencyCost = '1000';
  static const String _defaultVatTransportAgencyCost = '0';

  late final TextEditingController _kursEurController;
  late final List<_GoodFormControllers> _goodControllers;

  late bool _vatTransport;
  late bool _includeProduceVat;
  late bool _appliedSupplierPreset;
  late bool _isSuggestedEurRate;
  bool _agencyEditedManually = false;
  late TruckSettlementResult _result;
  bool _showValidation = false;
  bool _isSaving = false;

  SupplierSettlementStore get _supplierStore =>
      widget.supplierStore ?? SupplierSettlementStore.instance;

  bool get _needsEurRate =>
      parseDecimalInput(_transportEurController.text) > 0 ||
      _goodControllers.any((c) => c.currency == SettlementPriceCurrency.eur);

  @override
  void initState() {
    super.initState();
    final preset = _supplierStore.getForSupplier(widget.truck.dostawca);
    _appliedSupplierPreset = preset != null;

    final savedAgency = widget.truck.kosztAgencji.trim();
    final hasBeenSettled = savedAgency.isNotEmpty ||
        widget.truck.goods.any((g) => parseDecimalInput(g.cenaPl) > 0);

    _vatTransport = (!hasBeenSettled && preset != null)
        ? preset.vatTransport
        : widget.truck.vatTransport;
    _includeProduceVat = preset?.includeProduceVat ?? false;

    _transportEurController =
        TextEditingController(text: widget.truck.stawkaZaFrachtEuro);

    final initialAgency = savedAgency.isNotEmpty
        ? savedAgency
        : (preset != null && preset.kosztAgencji.trim().isNotEmpty
            ? preset.kosztAgencji.trim()
            : (_vatTransport
                ? _defaultVatTransportAgencyCost
                : _defaultNoVatTransportAgencyCost));
    _agencyPlnController = TextEditingController(text: initialAgency);

    final resolvedRate = resolveInitialEurRate(
      truck: widget.truck,
      allTrucks: widget.allTrucks ?? TruckRepository.instance.trucks,
      lastUsedEurRate:
          widget.lastUsedEurRate ?? TruckRepository.instance.lastUsedEurRate,
    );
    _kursEurController = TextEditingController(text: resolvedRate.rate);
    _isSuggestedEurRate = resolvedRate.isSuggested;

    final initialCurrency = preset?.currency ?? SettlementPriceCurrency.eur;
    final initialUnit = preset?.unit ?? SettlementPriceUnit.perKg;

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
        initialCurrency: initialCurrency,
        initialUnit: initialUnit,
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
      vatTransport: _vatTransport,
      includeProduceVat: _includeProduceVat,
      goods: _goodControllers
          .map(
            (c) => GoodSettlementInput(
              towar: c.good.towar,
              iloscPalet: parseDecimalInput(c.palettes.text),
              iloscKg: parseDecimalInput(c.kg.text),
              iloscOpakowan: parseDecimalInput(c.packages.text),
              cenaEur: parseDecimalInput(c.priceEur.text),
              currency: c.currency,
              unit: c.unit,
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

  void _setVatTransport(bool nextVatTransport) {
    if (_vatTransport == nextVatTransport) return;
    final previousDefault = _vatTransport ? 0.0 : 1000.0;
    final currentText = _agencyPlnController.text.trim();
    final currentValue = parseDecimalInput(currentText);
    final isUsingDefaultAgency =
        currentText.isEmpty || (currentValue - previousDefault).abs() < 1e-9;

    _vatTransport = nextVatTransport;
    if (!_agencyEditedManually && isUsingDefaultAgency) {
      _agencyPlnController.text = nextVatTransport
          ? _defaultVatTransportAgencyCost
          : _defaultNoVatTransportAgencyCost;
    }
    _recalculate();
  }

  void _setIncludeProduceVat(bool nextIncludeVat) {
    if (_includeProduceVat == nextIncludeVat) return;
    _includeProduceVat = nextIncludeVat;
    _recalculate();
  }

  SettlementPriceCurrency _resolveDominantCurrency() {
    if (_goodControllers.isEmpty) return SettlementPriceCurrency.eur;
    var plnCount = 0;
    for (final c in _goodControllers) {
      if (c.currency == SettlementPriceCurrency.pln) plnCount++;
    }
    final eurCount = _goodControllers.length - plnCount;
    if (plnCount > eurCount) return SettlementPriceCurrency.pln;
    if (eurCount > plnCount) return SettlementPriceCurrency.eur;
    return _goodControllers.first.currency;
  }

  SettlementPriceUnit _resolveDominantUnit() {
    if (_goodControllers.isEmpty) return SettlementPriceUnit.perKg;
    var perOpCount = 0;
    for (final c in _goodControllers) {
      if (c.unit == SettlementPriceUnit.perOp) perOpCount++;
    }
    final perKgCount = _goodControllers.length - perOpCount;
    if (perOpCount > perKgCount) return SettlementPriceUnit.perOp;
    if (perKgCount > perOpCount) return SettlementPriceUnit.perKg;
    return _goodControllers.first.unit;
  }

  Future<void> _saveSupplierPreset() async {
    final supplier = widget.truck.dostawca.trim();
    if (supplier.isEmpty) return;
    await _supplierStore.saveForSupplier(
      supplier,
      SupplierSettlementPreset(
        vatTransport: _vatTransport,
        includeProduceVat: _includeProduceVat,
        currency: _resolveDominantCurrency(),
        unit: _resolveDominantUnit(),
        kosztAgencji: _agencyPlnController.text.trim(),
        updatedAt: DateTime.now(),
      ),
    );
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

      if (widget.onSaveToDatabase != null) {
        await widget.onSaveToDatabase!(updates);
      } else {
        await DatabaseService.instance.saveTruckPriceCalculation(
          truckId: widget.truck.id,
          stawkaZaFrachtEuro: _transportEurController.text,
          kosztAgencji: _agencyPlnController.text,
          kursEur: _kursEurController.text,
          vatTransport: _vatTransport,
          goods: updates,
        );
      }

      await _saveSupplierPreset();

      if (parseDecimalInput(_kursEurController.text) > 0) {
        TruckRepository.instance.rememberEurRate(_kursEurController.text);
      }
      if (widget.onSaveToDatabase == null) {
        await TruckRepository.instance.refresh();
      }

      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Zapisano rozliczenie cen dla auta ${widget.truck.id} '
                '(${updates.length} ${AppFormatters.pluralizePl(updates.length, one: 'towar', few: 'towary', many: 'towarów')}).',
              ),
            ),
          );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Błąd zapisu rozliczenia: ${AppFormatters.cleanErrorMessage(e)}',
              ),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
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

    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.calculate_outlined,
          title: 'Rozliczenie cen • Auto ${widget.truck.id}',
          subtitle: subtitleParts.isNotEmpty
              ? subtitleParts.join(' • ')
              : 'Podział kosztów wg palet + 5% VAT na owoce i warzywa',
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 780,
          maxHeightFraction: 0.85,
          scrollable: true,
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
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
        actions: [
          TextButton(
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton.icon(
            onPressed:
                (_isSaving || _goodControllers.isEmpty) ? null : _saveSettlement,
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
      ),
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
          Row(
            children: [
              const Expanded(
                child: ExpressiveSectionTitle(
                  title: 'Koszty wspólne auta i kurs waluty',
                  icon: Icons.local_shipping_outlined,
                ),
              ),
              if (_appliedSupplierPreset)
                Tooltip(
                  message:
                      'Wczytano zapamiętane ustawienia dla dostawcy ${widget.truck.dostawca.trim()}',
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.history_rounded,
                          size: 13,
                          color: scheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Ustawienia dostawcy',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final transportField = TextField(
                controller: _transportEurController,
                decoration: const InputDecoration(
                  labelText: 'Transport',
                  suffixText: '€',
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [NumberInputFormatter()],
                onChanged: (_) => _recalculate(),
              );
              final agencyField = TextField(
                controller: _agencyPlnController,
                decoration: const InputDecoration(
                  labelText: 'Agencja celna (brutto)',
                  suffixText: 'zł',
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [NumberInputFormatter()],
                onChanged: (_) {
                  _agencyEditedManually = true;
                  _recalculate();
                },
              );
              final eurField = TextField(
                controller: _kursEurController,
                decoration: InputDecoration(
                  labelText: 'Kurs EUR',
                  suffixText: 'zł',
                  isDense: true,
                  helperText: !_needsEurRate
                      ? 'Nie wymagany (wszystko w zł)'
                      : (_isSuggestedEurRate
                          ? 'Podpowiedziano poprzedni kurs'
                          : null),
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [NumberInputFormatter()],
                onChanged: (_) {
                  if (_isSuggestedEurRate) {
                    _isSuggestedEurRate = false;
                  }
                  _recalculate();
                },
              );

              if (constraints.maxWidth >= 520) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: transportField),
                    const SizedBox(width: 12),
                    Expanded(child: agencyField),
                    const SizedBox(width: 12),
                    Expanded(child: eurField),
                  ],
                );
              }
              return Column(
                children: [
                  transportField,
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: agencyField),
                      const SizedBox(width: 10),
                      Expanded(child: eurField),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final vatTransportCard = _SettlementToggleCard(
                value: _vatTransport,
                title: 'VAT na transport',
                subtitle: _vatTransport
                    ? '23% VAT do transportu (agencja brutto)'
                    : 'Bez 23% VAT do transportu',
                badgeText: _vatTransport ? '+23% VAT' : 'Bez VAT',
                onChanged: _setVatTransport,
              );
              final produceVatCard = _SettlementToggleCard(
                value: _includeProduceVat,
                title: 'VAT na produkt',
                subtitle: _includeProduceVat
                    ? 'Ceny zakupu netto (+5% VAT)'
                    : 'Ceny zakupu brutto (bez 5% VAT)',
                badgeText: _includeProduceVat ? '+5% VAT' : 'Brutto',
                onChanged: _setIncludeProduceVat,
              );

              if (constraints.maxWidth >= 520) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: vatTransportCard),
                      const SizedBox(width: 10),
                      Expanded(child: produceVatCard),
                    ],
                  ),
                );
              }
              return Column(
                children: [
                  vatTransportCard,
                  const SizedBox(height: 8),
                  produceVatCard,
                ],
              );
            },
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
          LayoutBuilder(
            builder: (context, constraints) {
              final palField = TextField(
                controller: ctrl.palettes,
                decoration: const InputDecoration(
                  labelText: 'Ilość palet',
                  suffixText: 'pal.',
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [NumberInputFormatter()],
                onChanged: (_) => _recalculate(),
              );
              final kgField = TextField(
                controller: ctrl.kg,
                decoration: const InputDecoration(
                  labelText: 'Ilość kg',
                  suffixText: 'kg',
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [NumberInputFormatter()],
                onChanged: (_) => _recalculate(),
              );
              final opField = TextField(
                controller: ctrl.packages,
                decoration: const InputDecoration(
                  labelText: 'Ilość opak.',
                  suffixText: 'op.',
                  isDense: true,
                ),
                keyboardType: TextInputType.number,
                inputFormatters: const [
                  NumberInputFormatter(allowDecimal: false),
                ],
                onChanged: (_) => _recalculate(),
              );
              final priceField = TextField(
                controller: ctrl.priceEur,
                decoration: InputDecoration(
                  labelText: 'Cena zakupu',
                  suffixText: ctrl.priceSuffix,
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [NumberInputFormatter()],
                onChanged: (_) => _recalculate(),
              );

              if (constraints.maxWidth >= 520) {
                return Row(
                  children: [
                    Expanded(flex: 10, child: palField),
                    const SizedBox(width: 10),
                    Expanded(flex: 10, child: kgField),
                    const SizedBox(width: 10),
                    Expanded(flex: 10, child: opField),
                    const SizedBox(width: 10),
                    Expanded(flex: 12, child: priceField),
                  ],
                );
              }

              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: palField),
                      const SizedBox(width: 10),
                      Expanded(child: kgField),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: opField),
                      const SizedBox(width: 10),
                      Expanded(child: priceField),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.tune_rounded,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Cena zakupu w:',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CompactChoiceToggle<SettlementPriceCurrency>(
                    value: ctrl.currency,
                    options: const [
                      (SettlementPriceCurrency.eur, '€'),
                      (SettlementPriceCurrency.pln, 'zł'),
                    ],
                    onChanged: (next) {
                      ctrl.currency = next;
                      _recalculate();
                    },
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '/',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _CompactChoiceToggle<SettlementPriceUnit>(
                    value: ctrl.unit,
                    options: const [
                      (SettlementPriceUnit.perKg, 'kg'),
                      (SettlementPriceUnit.perOp, 'op.'),
                    ],
                    onChanged: (next) {
                      ctrl.unit = next;
                      _recalculate();
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                final infoWidget = Row(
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
                );

                final pills = Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    if (res.cenaPlPerOp != null)
                      _ResultPill(
                        label: 'Cena / op.',
                        value: _fmtPln(res.cenaPlPerOp!),
                        background: scheme.secondaryContainer,
                        foreground: scheme.onSecondaryContainer,
                      ),
                    _ResultPill(
                      label: 'Cena PL / kg',
                      value: res.cenaPlPerKg != null
                          ? _fmtPln(res.cenaPlPerKg!)
                          : '—',
                      background: res.cenaPlPerKg != null
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      foreground: res.cenaPlPerKg != null
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                      emphasized: true,
                    ),
                  ],
                );

                if (constraints.maxWidth >= 460) {
                  return Row(
                    children: [
                      if (res.isValid)
                        const Spacer()
                      else
                        Expanded(child: infoWidget),
                      const SizedBox(width: 10),
                      pills,
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!res.isValid) ...[
                      infoWidget,
                      const SizedBox(height: 8),
                    ],
                    Align(alignment: Alignment.centerRight, child: pills),
                  ],
                );
              },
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
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactChoiceToggle<T> extends StatelessWidget {
  const _CompactChoiceToggle({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (optionValue, label) in options)
            _buildSegment(scheme, optionValue, label),
        ],
      ),
    );
  }

  Widget _buildSegment(ColorScheme scheme, T optionValue, String label) {
    final isSelected = optionValue == value;
    return Material(
      color: isSelected ? scheme.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isSelected ? null : () => onChanged(optionValue),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isSelected ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _SettlementToggleCard extends StatelessWidget {
  const _SettlementToggleCard({
    required this.value,
    required this.title,
    required this.subtitle,
    required this.badgeText,
    required this.onChanged,
  });

  final bool value;
  final String title;
  final String subtitle;
  final String badgeText;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: value
            ? scheme.primaryContainer.withValues(alpha: 0.55)
            : scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          width: value ? 1.2 : 1.0,
          color: value
              ? scheme.primary.withValues(alpha: 0.5)
              : scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 9, 12, 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  value: value,
                  onChanged: (v) => onChanged(v ?? false),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: value
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: value
                                  ? scheme.primary
                                  : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: value
                                    ? scheme.onPrimary
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: value
                              ? scheme.onPrimaryContainer
                                  .withValues(alpha: 0.82)
                              : scheme.onSurfaceVariant,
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
    );
  }
}