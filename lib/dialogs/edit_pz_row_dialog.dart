import 'package:material_ui/material_ui.dart';

import '../utils/pz_calculator.dart';
import '../widgets/expressive.dart';

/// Dialog for adjusting a single suspicious row (Ilość PZ, Cena, or FV/PZ basis).
class EditPzRowDialog extends StatefulWidget {
  const EditPzRowDialog({super.key, required this.analysis});

  final PzRowAnalysis analysis;

  @override
  State<EditPzRowDialog> createState() => _EditPzRowDialogState();
}

class _EditPzRowDialogState extends State<EditPzRowDialog> {
  late final TextEditingController _qtyPzController;
  late final TextEditingController _cenaController;
  late PzValueQtyBasis _basis;
  late bool _included;

  @override
  void initState() {
    super.initState();
    final row = widget.analysis.row;
    _qtyPzController =
        TextEditingController(text: formatPzQuantity(row.effectiveIloscPz));
    _cenaController =
        TextEditingController(text: formatPzPln(row.effectiveCena));
    _basis = row.effectiveBasis;
    _included = row.included;
  }

  @override
  void dispose() {
    _qtyPzController.dispose();
    _cenaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.analysis.row;
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.edit_note_rounded,
        title: 'Edycja wiersza ${row.wz}',
        subtitle:
            '${row.towar} · ${row.data} · Ilość FV: ${formatPzQuantity(row.iloscFv)}',
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.analysis.reasons.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  widget.analysis.reasons.join('\n'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 12),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Uwzględnij w wyliczeniu średniej'),
              value: _included,
              onChanged: (v) => setState(() => _included = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyPzController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Ilość PZ',
                      helperText: 'Oryginał: ${formatPzQuantity(row.iloscPz)}',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _cenaController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Cena (zł)',
                      helperText: 'Oryginał: ${formatPzPln(row.cena)} zł',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Podstawa mnożenia dla „Wartość PZ”:',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<PzValueQtyBasis>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: PzValueQtyBasis.auto, label: Text('Auto')),
                ButtonSegment(
                  value: PzValueQtyBasis.fv,
                  label: Text('Ilość FV'),
                ),
                ButtonSegment(
                  value: PzValueQtyBasis.pz,
                  label: Text('Ilość PZ'),
                ),
              ],
              selected: {_basis},
              onSelectionChanged: (s) => setState(() => _basis = s.first),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(row.resetEdits()),
          child: const Text('Przywróć'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () {
            final parsedQty = double.tryParse(
              _qtyPzController.text.trim().replaceAll(',', '.'),
            );
            final parsedCena = double.tryParse(
              _cenaController.text.trim().replaceAll(',', '.'),
            );
            if (parsedQty == null || parsedCena == null) return;

            final qtyChanged = (parsedQty - row.iloscPz).abs() > 0.0001;
            final cenaChanged = (parsedCena - row.cena).abs() > 0.0001;
            final basisChanged = _basis != PzValueQtyBasis.auto;

            Navigator.of(context).pop(
              row.copyWith(
                included: _included,
                editedIloscPz: qtyChanged ? parsedQty : null,
                clearEditedIloscPz: !qtyChanged,
                editedCena: cenaChanged ? parsedCena : null,
                clearEditedCena: !cenaChanged,
                qtyBasisOverride: basisChanged ? _basis : null,
                clearQtyBasisOverride: !basisChanged,
              ),
            );
          },
          child: const Text('Zastosuj'),
        ),
      ],
    );
  }
}
