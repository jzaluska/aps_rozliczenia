import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/profit_calculator.dart';
import '../widgets/expressive.dart';

/// Dedicated dialog for setting, editing, or clearing a whole-truck manual
/// profit override (`trucks.zysk_reczny` in signed PLN + optional short reason
/// `trucks.zysk_reczny_notatka`).
///
/// Supports negative values (manual loss), `0` (break-even), and positive profit.
/// Clearing the amount reverts the truck back to the calculated profit from
/// average selling prices.
class TruckManualProfitDialog extends StatefulWidget {
  const TruckManualProfitDialog({
    super.key,
    required this.truck,
    this.calculatedProfitPln,
    this.onSaveOverride,
  });

  final Truck truck;

  /// Optional currently calculated profit (from average selling prices) shown
  /// for reference inside the dialog.
  final double? calculatedProfitPln;

  /// Optional persistence override used by widget tests.
  final Future<void> Function(
    String truckId,
    String zyskRecznyPln,
    String notatka,
  )? onSaveOverride;

  @override
  State<TruckManualProfitDialog> createState() =>
      _TruckManualProfitDialogState();
}

class _TruckManualProfitDialogState extends State<TruckManualProfitDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  bool _isSaving = false;
  String? _errorText;

  bool get _hasExistingManualProfit =>
      resolveTruckManualProfitPln(widget.truck) != null ||
      widget.truck.zyskRecznyNotatka.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final existing = resolveTruckManualProfitPln(widget.truck);
    _amountController = TextEditingController(
      text: existing != null ? existing.toStringAsFixed(2) : '',
    );
    _noteController = TextEditingController(
      text: widget.truck.zyskRecznyNotatka.trim(),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  double? _parseEnteredAmount() {
    final cleaned = _amountController.text
        .trim()
        .replaceAll(',', '.')
        .replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty || cleaned == '-' || cleaned == '.' || cleaned == '-.') {
      return null;
    }
    final parsed = double.tryParse(cleaned);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }

  Future<void> _save({bool clear = false}) async {
    if (_isSaving) return;

    String normalizedAmount = '';
    String normalizedNote = '';

    if (!clear) {
      final raw = _amountController.text.trim();
      if (raw.isNotEmpty) {
        final parsed = _parseEnteredAmount();
        if (parsed == null) {
          setState(
            () => _errorText =
                'Wpisz poprawną kwotę zysku (np. 8500,00 lub -3200,00).',
          );
          return;
        }
        // Avoid persisting "-0.00" when user typed "-0".
        final cleanZero = parsed == 0 ? 0.0 : parsed;
        normalizedAmount = cleanZero.toStringAsFixed(2);
        normalizedNote = _noteController.text.trim();
      } else {
        // Empty input clears manual profit and reverts to calculated profit.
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
        await TruckRepository.instance.updateTruckManualProfit(
          truckId: widget.truck.id,
          zyskReczny: normalizedAmount,
          notatka: normalizedNote,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop((
        zyskReczny: normalizedAmount,
        notatka: normalizedNote,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText =
            'Nie udało się zapisać zysku ręcznego: ${AppFormatters.cleanErrorMessage(e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = AppSemanticColors.of(context);
    final supplier = widget.truck.dostawca.trim().isNotEmpty
        ? widget.truck.dostawca.trim()
        : 'Brak dostawcy';

    final parsedAmount = _parseEnteredAmount();
    final isProfitable = (parsedAmount ?? 0) >= 0;
    final previewBg =
        isProfitable ? sem.infoContainer : sem.manualLossContainer;
    final previewFg =
        isProfitable ? sem.onInfoContainer : sem.onManualLossContainer;
    final previewBorder = isProfitable ? sem.infoBorder : sem.manualLossBorder;

    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.pan_tool_alt_outlined,
          title: 'Zysk ręczny auta ${widget.truck.id}',
          subtitle:
              '$supplier • Nadpisuje zysk wyliczony ze śr. ceny sprzedaży',
          badgeColor: previewBg,
          badgeIconColor: previewFg,
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _amountController,
                  autofocus: true,
                  enabled: !_isSaving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  inputFormatters: const [
                    NumberInputFormatter(
                      allowDecimal: true,
                      allowNegative: true,
                    ),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Zysk ręczny',
                    hintText: 'np. 8500,00 lub -3200,00',
                    suffixText: 'zł',
                    helperText:
                        'Możesz wpisać kwotę dodatnią, ujemną (stratę) lub 0. Puste pole przywraca zysk wyliczony.',
                    helperMaxLines: 2,
                  ),
                  onChanged: (_) => setState(() => _errorText = null),
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _noteController,
                  enabled: !_isSaving,
                  maxLength: 255,
                  maxLines: 2,
                  minLines: 1,
                  decoration: const InputDecoration(
                    labelText: 'Krótki opis / powód',
                    hintText:
                        'np. wspólne rozliczenie z innym autem, reklamacja...',
                    counterText: '',
                  ),
                  onSubmitted: (_) => _save(),
                ),

                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: parsedAmount != null
                      ? Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: previewBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: previewBorder),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isProfitable
                                      ? Icons.trending_up_rounded
                                      : Icons.trending_down_rounded,
                                  size: 20,
                                  color: previewFg,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Główny zysk auta: ${AppFormatters.formatSignedPln(parsedAmount)}',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: previewFg,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      if (widget.calculatedProfitPln != null)
                                        Text(
                                          'Wyliczony ze śr. ceny (${AppFormatters.formatSignedPln(widget.calculatedProfitPln!)}) zostanie wyszarzony',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: previewFg.withValues(
                                              alpha: 0.82,
                                            ),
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
                      : (widget.calculatedProfitPln != null
                          ? Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest
                                      .withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Obecnie wyliczony ze śr. ceny: ${AppFormatters.formatSignedPln(widget.calculatedProfitPln!)}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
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
          if (_hasExistingManualProfit)
            TextButton.icon(
              onPressed: _isSaving ? null : () => _save(clear: true),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('Usuń ręczny'),
            ),
          TextButton(
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
            child: const Text('Anuluj'),
          ),
          FilledButton.icon(
            onPressed: _isSaving ? null : () => _save(),
            icon: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded, size: 18),
            label: const Text('Zapisz'),
          ),
        ],
      ),
    );
  }
}
