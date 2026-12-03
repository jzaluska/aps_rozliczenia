import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../services/database_service.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import 'edit_goods_add_or_edit.dart';

/// Dialog for creating a new truck shipment together with initial cargo items.
class AddTruckDialog extends StatefulWidget {
  const AddTruckDialog({super.key});

  @override
  State<AddTruckDialog> createState() => _AddTruckDialogState();
}

class _AddTruckDialogState extends State<AddTruckDialog> {
  final _formKey = GlobalKey<FormState>();
  final _idController = TextEditingController();
  final _dostawcaController = TextEditingController();
  final _firmaController = TextEditingController();
  final _nrRejController = TextEditingController();
  final _uwagiController = TextEditingController();

  DateTime? _dataZaladunku;
  final List<GoodItem> _towary = [];
  bool _isSaving = false;

  @override
  void dispose() {
    _idController.dispose();
    _dostawcaController.dispose();
    _firmaController.dispose();
    _nrRejController.dispose();
    _uwagiController.dispose();
    super.dispose();
  }

  Future<void> _addGood() async {
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const AddOrEditGoodDialog(),
    );

    if (result != null && (result['towar']?.trim().isNotEmpty ?? false)) {
      setState(() {
        _towary.add(
          GoodItem(
            truckId: _idController.text.trim(),
            towar: result['towar']!.trim(),
            cena: result['cena']?.trim() ?? '',
            iloscPalet: result['ilosc_palet']?.trim() ?? '',
          ),
        );
      });
    }
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dataZaladunku ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked != null) {
      setState(() => _dataZaladunku = picked);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      await DatabaseService.instance.insertTruck(
        id: _idController.text,
        dataZaladunku: _dataZaladunku,
        dostawca: _dostawcaController.text,
        firmaTransportowa: _firmaController.text,
        nrRejAuta: _nrRejController.text,
        uwagi: _uwagiController.text,
        goods: _towary,
      );
      await TruckRepository.instance.refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Dodano auto ${_idController.text.trim()}')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Nie udało się dodać auta: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.local_shipping_outlined,
        title: 'Dodaj nowe auto',
        subtitle: 'Wpisz dane transportu i dodaj przewożone towary',
      ),
      content: SizedBox(
        width: 540,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ExpressiveSectionTitle(
                  title: 'Dane podstawowe',
                  icon: Icons.badge_outlined,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _idController,
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Numer / ID auta *',
                          hintText: 'np. A-125',
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Podaj numer auta';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _dostawcaController,
                        decoration: const InputDecoration(labelText: 'Dostawca'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _firmaController,
                        decoration: const InputDecoration(labelText: 'Firma transportowa'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _nrRejController,
                        decoration: const InputDecoration(
                          labelText: 'Nr rejestracyjny auta',
                          hintText: 'Opcjonalnie, np. WZ 12345 / WZ 67890',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _uwagiController,
                  decoration: const InputDecoration(
                    labelText: 'Uwagi',
                    hintText: 'Opcjonalne notatki',
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  color: scheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: scheme.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: Icon(Icons.calendar_today_outlined, color: scheme.primary),
                    title: const Text('Data załadunku'),
                    subtitle: Text(
                      _dataZaladunku == null
                          ? 'Kliknij, aby wybrać datę'
                          : AppFormatters.formatDate(_dataZaladunku),
                    ),
                    trailing: _dataZaladunku != null
                        ? IconButton(
                            tooltip: 'Wyczyść datę',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _dataZaladunku = null),
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: _selectDate,
                  ),
                ),
                const SizedBox(height: 20),
                ExpressiveSectionTitle(
                  title: 'Towary na aucie (${_towary.length})',
                  icon: Icons.inventory_2_outlined,
                  trailing: FilledButton.tonalIcon(
                    onPressed: _isSaving ? null : _addGood,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Dodaj towar'),
                  ),
                ),
                const SizedBox(height: 10),
                if (_towary.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Text(
                      'Brak dodanych towarów. Możesz dodać je teraz lub później.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._towary.asMap().entries.map((entry) {
                    final index = entry.key;
                    final good = entry.value;
                    final radius = segmentedItemRadius(index, _towary.length);
                    final produceTypes = resolveProduceTypes(good.towar);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Material(
                        color: scheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(borderRadius: radius),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          dense: true,
                          leading: produceTypes.isNotEmpty
                              ? ProduceIcon(type: produceTypes.first, size: 24)
                              : CircleAvatar(
                                  radius: 16,
                                  backgroundColor: scheme.secondaryContainer,
                                  foregroundColor: scheme.onSecondaryContainer,
                                  child: Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                          title: Text(
                            good.towar,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${good.iloscPalet.isEmpty ? '0' : good.iloscPalet} palet'
                            '${good.cena.isNotEmpty ? ' • Cena: ${good.cena} €' : ''}',
                          ),
                          trailing: IconButton(
                            tooltip: 'Usuń pozycję',
                            icon: Icon(Icons.delete_outline, color: scheme.error),
                            onPressed: () => setState(() => _towary.removeAt(index)),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Anuluj'),
        ),
        FilledButton.icon(
          onPressed: _isSaving ? null : _submit,
          icon: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: const Text('Dodaj auto'),
        ),
      ],
    );
  }
}
