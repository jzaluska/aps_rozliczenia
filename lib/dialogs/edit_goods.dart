import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../services/database_service.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/price_calculator.dart';
import '../utils/profit_calculator.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import 'edit_goods_add_or_edit.dart';

/// Dialog for adding, editing, and removing cargo items on a truck.
/// Edits are staged locally until "Zapisz" is clicked.
class EditGoodsDialog extends StatefulWidget {
  const EditGoodsDialog({required this.truck, super.key});

  final Truck truck;

  @override
  State<EditGoodsDialog> createState() => _EditGoodsDialogState();
}

class _EditGoodsDialogState extends State<EditGoodsDialog> {
  late List<GoodItem> _items;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _items = List<GoodItem>.from(widget.truck.goods);
  }

  Future<void> _editItem(int index) async {
    final current = _items[index];
    final edited = await showAppDialog<Map<String, String>>(
      context: context,
      builder: (_) => AddOrEditGoodDialog(
        name: current.towar,
        price: current.cena,
        paletteCount: current.iloscPalet,
      ),
    );

    if (edited != null) {
      setState(() {
        _items[index] = current.copyWith(
          towar: edited['towar'],
          cena: edited['cena'],
          iloscPalet: edited['ilosc_palet'],
        );
      });
    }
  }

  Future<void> _addItem() async {
    final created = await showAppDialog<Map<String, String>>(
      context: context,
      builder: (_) => const AddOrEditGoodDialog(),
    );

    if (created != null && (created['towar']?.isNotEmpty ?? false)) {
      setState(() {
        _items.add(
          GoodItem(
            truckId: widget.truck.id,
            towar: created['towar']!,
            cena: created['cena'] ?? '',
            iloscPalet: created['ilosc_palet'] ?? '',
          ),
        );
      });
    }
  }

  Future<void> _deleteItem(int index) async {
    final item = _items[index];
    final scheme = Theme.of(context).colorScheme;
    final confirm = await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.delete_outline,
          title: 'Usunąć towar?',
          subtitle: 'Zmiana zapisze się po kliknięciu „Zapisz”',
          badgeColor: scheme.errorContainer,
          badgeIconColor: scheme.onErrorContainer,
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 380,
          scrollable: true,
          child: Text('Czy na pewno usunąć pozycję „${item.towar}”?'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _items.removeAt(index));
    }
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    try {
      await DatabaseService.instance.syncTruckGoods(
        truckId: widget.truck.id,
        originalGoods: widget.truck.goods,
        updatedGoods: _items,
      );
      await TruckRepository.instance.refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Zaktualizowano towary auta ${widget.truck.id}')),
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
                'Błąd zapisu towarów: ${AppFormatters.cleanErrorMessage(e)}',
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

    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.inventory_2_outlined,
          title: 'Towary — ${widget.truck.id}',
          subtitle: 'Dodaj, popraw lub usuń pozycje, a następnie zapisz',
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_items.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Text(
                      'Brak towarów na tym aucie. Kliknij „Dodaj towar”, aby dodać pierwszą pozycję.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._items.asMap().entries.map((entry) {
                    final i = entry.key;
                    final item = entry.value;
                    final radius = segmentedItemRadius(i, _items.length);
                    final produceTypes = resolveProduceTypes(item.towar);
                    final sellUnit = SellingPriceUnit.fromStorageKey(
                      item.cenaSprzedazyJednostka,
                    );
                    final details = [
                      '${item.iloscPalet.isEmpty ? '0' : item.iloscPalet} pal.',
                      if (item.cena.isNotEmpty) '${item.cena} €',
                      if (item.cenaPl.trim().isNotEmpty)
                        'Zakup: ${AppFormatters.formatDecimal(parseDecimalInput(item.cenaPl))} zł/kg',
                      if (item.cenaSprzedazy.trim().isNotEmpty)
                        'Sprzedaż: ${AppFormatters.formatDecimal(parseDecimalInput(item.cenaSprzedazy))} ${sellUnit.shortLabel}',
                    ];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Material(
                        color: scheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(borderRadius: radius),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          onTap: _isSaving ? null : () => _editItem(i),
                          leading: produceTypes.isNotEmpty
                              ? ProduceIcon(
                                  type: produceTypes.first,
                                  size: 26,
                                )
                              : CircleAvatar(
                                  radius: 16,
                                  backgroundColor: scheme.secondaryContainer,
                                  foregroundColor: scheme.onSecondaryContainer,
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                          title: Text(
                            item.towar,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(details.join(' • ')),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edytuj pozycję',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: _isSaving ? null : () => _editItem(i),
                              ),
                              IconButton(
                                tooltip: 'Usuń pozycję',
                                icon: Icon(
                                  Icons.delete_outline,
                                  color: scheme.error,
                                ),
                                onPressed:
                                    _isSaving ? null : () => _deleteItem(i),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.add),
                    label: const Text('Dodaj towar'),
                    onPressed: _isSaving ? null : _addItem,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSaving ? null : () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton.icon(
            onPressed: _isSaving ? null : _save,
            icon: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Zapisz'),
          ),
        ],
      ),
    );
  }
}
