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
  DateTime? _dataRozladunku;
  final List<GoodItem> _towary = [];
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _idController.addListener(() {
      if (mounted) setState(() {});
    });
  }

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
    final result = await showAppDialog<Map<String, String>>(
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

  Future<void> _editGood(int index) async {
    final current = _towary[index];
    final result = await showAppDialog<Map<String, String>>(
      context: context,
      builder: (_) => AddOrEditGoodDialog(
        name: current.towar,
        price: current.cena,
        paletteCount: current.iloscPalet,
      ),
    );
    if (result != null &&
        (result['towar']?.trim().isNotEmpty ?? false) &&
        mounted) {
      setState(() {
        _towary[index] = current.copyWith(
          towar: result['towar']!.trim(),
          cena: result['cena']?.trim() ?? '',
          iloscPalet: result['ilosc_palet']?.trim() ?? '',
        );
      });
    }
  }

  Future<void> _pickDate({
    required DateTime? current,
    required ValueChanged<DateTime?> onSelected,
  }) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked != null && mounted) {
      setState(() => onSelected(picked));
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      await DatabaseService.instance.insertTruck(
        id: _idController.text,
        dataZaladunku: _dataZaladunku,
        dataRozladunku: _dataRozladunku,
        dostawca: _dostawcaController.text,
        firmaTransportowa: _firmaController.text,
        nrRejAuta: _nrRejController.text,
        uwagi: _uwagiController.text,
        goods: _towary,
      );
      await TruckRepository.instance.refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Dodano auto ${_idController.text.trim()}')),
          );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Nie udało się dodać auta: ${AppFormatters.cleanErrorMessage(e)}',
              ),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final trucks = TruckRepository.instance.trucks;
    final suggestedId = suggestNextTruckId(trucks);
    final normalizedId = _idController.text.trim().toLowerCase();
    final isDuplicateId = normalizedId.isNotEmpty &&
        trucks.any((t) => t.id.trim().toLowerCase() == normalizedId);

    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: const ExpressiveDialogHeader(
          icon: Icons.local_shipping_outlined,
          title: 'Dodaj nowe auto',
          subtitle: 'Wpisz dane transportu i dodaj przewożone towary',
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 560,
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
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final idField = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFormField(
                            controller: _idController,
                            autofocus: true,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'Numer / ID auta *',
                              hintText: 'np. $suggestedId',
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Podaj numer auta';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (_idController.text.trim() != suggestedId)
                                ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 15,
                                  ),
                                  label: Text('Podpowiedź: $suggestedId'),
                                  onPressed: _isSaving
                                      ? null
                                      : () {
                                          _idController.value =
                                              TextEditingValue(
                                            text: suggestedId,
                                            selection: TextSelection.collapsed(
                                              offset: suggestedId.length,
                                            ),
                                          );
                                        },
                                ),
                              if (isDuplicateId)
                                Text(
                                  'Auto o ID „${_idController.text.trim()}” już istnieje',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.error,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                      final supplierField = TextFormField(
                        controller: _dostawcaController,
                        textInputAction: TextInputAction.next,
                        decoration:
                            const InputDecoration(labelText: 'Dostawca'),
                      );

                      if (constraints.maxWidth >= 440) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: idField),
                            const SizedBox(width: 12),
                            Expanded(child: supplierField),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          idField,
                          const SizedBox(height: 12),
                          supplierField,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final firmaField = TextFormField(
                        controller: _firmaController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Firma transportowa',
                        ),
                      );
                      final regField = TextFormField(
                        controller: _nrRejController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Nr rejestracyjny auta',
                          hintText: 'Opcjonalnie, np. WZ 12345 / WZ 67890',
                        ),
                      );
                      if (constraints.maxWidth >= 440) {
                        return Row(
                          children: [
                            Expanded(child: firmaField),
                            const SizedBox(width: 12),
                            Expanded(child: regField),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          firmaField,
                          const SizedBox(height: 12),
                          regField,
                        ],
                      );
                    },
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
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final loadingTile = _buildDateCard(
                        scheme: scheme,
                        label: 'Data załadunku',
                        date: _dataZaladunku,
                        onTap: () => _pickDate(
                          current: _dataZaladunku,
                          onSelected: (d) => _dataZaladunku = d,
                        ),
                        onClear: _dataZaladunku != null
                            ? () => setState(() => _dataZaladunku = null)
                            : null,
                      );
                      final unloadingTile = _buildDateCard(
                        scheme: scheme,
                        label: 'Data rozładunku',
                        date: _dataRozladunku,
                        onTap: () => _pickDate(
                          current: _dataRozladunku,
                          onSelected: (d) => _dataRozladunku = d,
                        ),
                        onClear: _dataRozladunku != null
                            ? () => setState(() => _dataRozladunku = null)
                            : null,
                      );
                      if (constraints.maxWidth >= 440) {
                        return Row(
                          children: [
                            Expanded(child: loadingTile),
                            const SizedBox(width: 12),
                            Expanded(child: unloadingTile),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          loadingTile,
                          const SizedBox(height: 10),
                          unloadingTile,
                        ],
                      );
                    },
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
                      final palCount =
                          int.tryParse(good.iloscPalet.trim()) ?? 0;
                      final palLabel = good.iloscPalet.isEmpty
                          ? '0 palet'
                          : '${good.iloscPalet} ${AppFormatters.pluralizePl(palCount, one: 'paleta', few: 'palety', many: 'palet')}';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Material(
                          color: scheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(borderRadius: radius),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            dense: true,
                            onTap: _isSaving ? null : () => _editGood(index),
                            leading: produceTypes.isNotEmpty
                                ? ProduceIcon(
                                    type: produceTypes.first,
                                    size: 24,
                                  )
                                : CircleAvatar(
                                    radius: 16,
                                    backgroundColor: scheme.secondaryContainer,
                                    foregroundColor:
                                        scheme.onSecondaryContainer,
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
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              '$palLabel'
                              '${good.cena.isNotEmpty ? ' • Cena: ${good.cena} €' : ''}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Usuń pozycję',
                              icon: Icon(
                                Icons.delete_outline,
                                color: scheme.error,
                              ),
                              onPressed: _isSaving
                                  ? null
                                  : () =>
                                      setState(() => _towary.removeAt(index)),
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
      ),
    );
  }

  Widget _buildDateCard({
    required ColorScheme scheme,
    required String label,
    required DateTime? date,
    required VoidCallback onTap,
    required VoidCallback? onClear,
  }) {
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        dense: true,
        leading: Icon(Icons.calendar_today_outlined, color: scheme.primary),
        title: Text(label, style: const TextStyle(fontSize: 12)),
        subtitle: Text(
          date == null
              ? 'Kliknij, aby wybrać datę'
              : AppFormatters.formatDate(date),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: date == null ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
        ),
        trailing: onClear != null
            ? IconButton(
                tooltip: 'Wyczyść datę',
                icon: const Icon(Icons.close, size: 18),
                onPressed: onClear,
              )
            : const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
