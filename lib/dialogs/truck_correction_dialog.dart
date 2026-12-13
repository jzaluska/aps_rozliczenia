import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/price_calculator.dart';
import '../utils/profit_calculator.dart';
import '../widgets/expressive.dart';

enum _CorrectionCurrency { pln, eur }

/// Dedicated dialog for adding, editing, or removing a whole-truck profit
/// correction (`trucks.korekta` in PLN + optional `trucks.korekta_notatka`).
///
/// Users can enter the correction in PLN (`zł`) or EUR (`€`, converted using
/// the truck's EUR exchange rate). Corrections always add to the truck's profit.
class TruckCorrectionDialog extends StatefulWidget {
  const TruckCorrectionDialog({
    super.key,
    required this.truck,
    this.onSaveOverride,
  });

  final Truck truck;

  /// Optional persistence override used by widget tests.
  final Future<void> Function(String truckId, String korektaPln, String notatka)?
      onSaveOverride;

  @override
  State<TruckCorrectionDialog> createState() => _TruckCorrectionDialogState();
}

class _TruckCorrectionDialogState extends State<TruckCorrectionDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _eurRateController;
  late final TextEditingController _noteController;

  _CorrectionCurrency _currency = _CorrectionCurrency.pln;
  bool _isSaving = false;
  String? _errorText;

  bool get _hasExistingCorrection =>
      resolveTruckCorrectionPln(widget.truck) > 0 ||
      widget.truck.korektaNotatka.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final existingAmount = resolveTruckCorrectionPln(widget.truck);
    _amountController = TextEditingController(
      text: existingAmount > 0 ? existingAmount.toStringAsFixed(2) : '',
    );

    final initialRate = widget.truck.kursEur.trim().isNotEmpty
        ? widget.truck.kursEur.trim()
        : (TruckRepository.instance.lastUsedEurRate ?? '');
    _eurRateController = TextEditingController(text: initialRate);
    _noteController = TextEditingController(
      text: widget.truck.korektaNotatka.trim(),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _eurRateController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  double? _resolvedPlnAmount() {
    final raw = _amountController.text.trim();
    if (raw.isEmpty) return 0.0;

    final entered = parseDecimalInput(raw);
    if (entered <= 0) return null;

    if (_currency == _CorrectionCurrency.pln) {
      return entered;
    }

    final rate = parseDecimalInput(_eurRateController.text);
    if (rate <= 0) return null;
    return entered * rate;
  }

  Future<void> _save({bool clear = false}) async {
    if (_isSaving) return;

    String normalizedAmount = '';
    String normalizedNote = '';

    if (!clear) {
      final rawAmount = _amountController.text.trim();
      if (rawAmount.isNotEmpty) {
        final entered = parseDecimalInput(rawAmount);
        if (entered <= 0) {
          setState(() => _errorText = 'Wpisz poprawną dodatnią kwotę korekty.');
          return;
        }
        if (_currency == _CorrectionCurrency.eur) {
          final rate = parseDecimalInput(_eurRateController.text);
          if (rate <= 0) {
            setState(
              () => _errorText =
                  'Podaj kurs EUR/PLN, aby przeliczyć korektę na zł.',
            );
            return;
          }
          TruckRepository.instance.rememberEurRate(_eurRateController.text);
          normalizedAmount = (entered * rate).toStringAsFixed(2);
        } else {
          normalizedAmount = entered.toStringAsFixed(2);
        }
        normalizedNote = _noteController.text.trim();
      } else {
        // Clearing amount also clears the correction and note cleanly.
        normalizedAmount = '';
        normalizedNote = '';
      }
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    try {
      if (widget.onSaveOverride != null) {
        await widget.onSaveOverride!(
          widget.truck.id,
          normalizedAmount,
          normalizedNote,
        );
      } else {
        await TruckRepository.instance.updateTruckCorrection(
          truckId: widget.truck.id,
          korekta: normalizedAmount,
          notatka: normalizedNote,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop((
        korekta: normalizedAmount,
        notatka: normalizedNote,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = 'Nie udało się zapisać korekty: ${AppFormatters.cleanErrorMessage(e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = AppSemanticColors.of(context);
    final greenBg = sem.correctionContainer;
    final greenFg = sem.onCorrectionContainer;
    final greenBorder = sem.correctionBorder;

    final supplier = widget.truck.dostawca.trim().isNotEmpty
        ? widget.truck.dostawca.trim()
        : 'Brak dostawcy';

    final enteredAmount = parseDecimalInput(_amountController.text);
    final eurRate = parseDecimalInput(_eurRateController.text);
    final resolvedPln = _resolvedPlnAmount();
    final isEurMissingRate = _currency == _CorrectionCurrency.eur &&
        enteredAmount > 0 &&
        eurRate <= 0;

    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.price_change_outlined,
          title: 'Korekta auta ${widget.truck.id}',
          subtitle: '$supplier • Korekta zwiększa zysk całego auta',
          badgeColor: greenBg,
          badgeIconColor: greenFg,
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Currency selector + amount input
                LayoutBuilder(
                  builder: (context, constraints) {
                    final amountField = TextField(
                      controller: _amountController,
                      autofocus: true,
                      enabled: !_isSaving,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: const [
                        NumberInputFormatter(allowDecimal: true),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Kwota korekty',
                        hintText: _currency == _CorrectionCurrency.pln
                            ? 'np. 1500,00'
                            : 'np. 350,00',
                        suffixText:
                            _currency == _CorrectionCurrency.pln ? 'zł' : '€',
                      ),
                      onChanged: (_) => setState(() => _errorText = null),
                      onSubmitted: (_) => _save(),
                    );
                    final currencyToggle = SegmentedButton<_CorrectionCurrency>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(
                          value: _CorrectionCurrency.pln,
                          label: Text('zł'),
                        ),
                        ButtonSegment(
                          value: _CorrectionCurrency.eur,
                          label: Text('€'),
                        ),
                      ],
                      selected: {_currency},
                      onSelectionChanged: _isSaving
                          ? null
                          : (selected) {
                              setState(() {
                                _currency = selected.first;
                                _errorText = null;
                              });
                            },
                    );
                    if (constraints.maxWidth >= 340) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: amountField),
                          const SizedBox(width: 10),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: currencyToggle,
                          ),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        amountField,
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: currencyToggle,
                        ),
                      ],
                    );
                  },
                ),

                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _currency == _CorrectionCurrency.eur
                      ? Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: TextField(
                            controller: _eurRateController,
                            enabled: !_isSaving,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                            inputFormatters: const [
                              NumberInputFormatter(allowDecimal: true),
                            ],
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: 'Kurs EUR / PLN',
                              hintText: 'np. 4.25',
                              prefixIcon:
                                  const Icon(Icons.currency_exchange, size: 18),
                              suffixText: 'zł',
                              helperText: widget.truck.kursEur.trim().isNotEmpty
                                  ? 'Pobrano z rozliczenia auta (${AppFormatters.formatEurRate(widget.truck.kursEur)})'
                                  : 'Wpisz kurs EUR do przeliczenia korekty na zł',
                            ),
                            onChanged: (_) => setState(() => _errorText = null),
                            onSubmitted: (_) => _save(),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),

                const SizedBox(height: 12),
                TextField(
                  controller: _noteController,
                  enabled: !_isSaving,
                  maxLength: 255,
                  maxLines: 2,
                  minLines: 1,
                  decoration: const InputDecoration(
                    labelText: 'Notatka (opcjonalnie)',
                    hintText: 'np. reklamacja jakości, nota kredytowa...',
                    counterText: '',
                  ),
                  onSubmitted: (_) => _save(),
                ),

                // Live preview banner
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: (resolvedPln != null && resolvedPln > 0)
                      ? Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: greenBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: greenBorder),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.trending_up_rounded,
                                  size: 20,
                                  color: greenFg,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Zwiększy zysk auta o ${AppFormatters.formatSignedPln(resolvedPln)}',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: greenFg,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      if (_currency == _CorrectionCurrency.eur)
                                        Text(
                                          '${AppFormatters.formatDecimal(enteredAmount)} € × ${AppFormatters.formatEurRate(_eurRateController.text)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color:
                                                greenFg.withValues(alpha: 0.85),
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : (isEurMissingRate
                          ? Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.errorContainer
                                      .withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Podaj kurs EUR/PLN, aby przeliczyć korektę na złotówki.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox.shrink()),
                ),

                if (_errorText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _errorText!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (_hasExistingCorrection)
            TextButton.icon(
              onPressed: _isSaving ? null : () => _save(clear: true),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('Usuń korektę'),
            ),
          TextButton(
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
            child: const Text('Anuluj'),
          ),
          FilledButton.icon(
            onPressed: (_isSaving || isEurMissingRate) ? null : () => _save(),
            icon: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded, size: 18),
            label: const Text('Zapisz korektę'),
          ),
        ],
      ),
    );
  }
}
