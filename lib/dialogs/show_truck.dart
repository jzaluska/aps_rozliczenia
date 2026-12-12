import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../services/database_service.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import 'edit_goods.dart';

/// Detailed view and quick-edit dialog for a single truck shipment.
class ShowTruckDialog extends StatefulWidget {
  const ShowTruckDialog({super.key, required this.truckId});

  final String truckId;

  @override
  State<ShowTruckDialog> createState() => _ShowTruckDialogState();
}

class _ShowTruckDialogState extends State<ShowTruckDialog> {
  final _formKey = GlobalKey<FormState>();
  final _dostawcaController = TextEditingController();
  final _firmaController = TextEditingController();
  final _nrRejController = TextEditingController();
  final _uwagiController = TextEditingController();
  final _fvTransportController = TextEditingController();

  DateTime? _dataZaladunku;
  DateTime? _dataRozladunku;
  bool _dok = false;
  bool _sad = false;
  bool _zc299291 = false;
  bool _anulowane = false;
  Truck? _truck;
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadTruck();
  }

  @override
  void dispose() {
    _dostawcaController.dispose();
    _firmaController.dispose();
    _nrRejController.dispose();
    _uwagiController.dispose();
    _fvTransportController.dispose();
    super.dispose();
  }

  Future<void> _loadTruck() async {
    final repo = TruckRepository.instance;
    if (!repo.hasLoadedOnce) {
      await repo.loadTrucks();
    }
    final found = repo.findById(widget.truckId);
    if (!mounted) return;

    if (found != null) {
      _applyTruck(found);
    }
    setState(() => _isLoading = false);
  }

  void _applyTruck(Truck truck) {
    _truck = truck;
    _dostawcaController.text = truck.dostawca;
    _firmaController.text = truck.firmaTransportowa;
    _nrRejController.text = truck.nrRejAuta;
    _uwagiController.text = truck.uwagi;
    _fvTransportController.text = truck.fvZaTransport;
    _dataZaladunku = truck.dataZaladunku;
    _dataRozladunku = truck.dataRozladunku;
    _dok = truck.dok;
    _sad = truck.sad;
    _zc299291 = truck.zc299291;
    _anulowane = truck.anulowane;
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
    if (picked != null) {
      setState(() => onSelected(picked));
    }
  }

  Future<void> _openEditGoods() async {
    final truck = _truck;
    if (truck == null) return;

    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => EditGoodsDialog(truck: truck),
    );

    if (updated == true && mounted) {
      final refreshed = TruckRepository.instance.findById(widget.truckId);
      if (refreshed != null) {
        setState(() => _truck = refreshed);
      }
    }
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      await DatabaseService.instance.updateTruckDetails(
        truckId: widget.truckId,
        dostawca: _dostawcaController.text,
        firmaTransportowa: _firmaController.text,
        nrRejAuta: _nrRejController.text,
        uwagi: _uwagiController.text,
        fvZaTransport: _fvTransportController.text,
        dataZaladunku: _dataZaladunku,
        dataRozladunku: _dataRozladunku,
        dok: _dok,
        sad: _sad,
        zc299291: _zc299291,
        anulowane: _anulowane,
      );
      await TruckRepository.instance.refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Zapisano zmiany dla auta ${widget.truckId}')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Błąd zapisu zmian: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final truck = _truck;
    final previewStatus = truck
        ?.copyWith(
          dok: _dok,
          sad: _sad,
          zc299291: _zc299291,
          fvZaTransport: _fvTransportController.text,
          anulowane: _anulowane,
        )
        .status;

    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: previewStatus == TruckStatus.cancelled
            ? Icons.cancel_outlined
            : Icons.local_shipping_outlined,
        title: 'Auto ${widget.truckId}',
        subtitle: truck != null
            ? '${truck.goods.length} towarów • ${truck.totalPalettes} palet łącznie'
            : null,
        badgeColor: previewStatus?.containerColor(scheme),
        badgeIconColor: previewStatus?.onContainerColor(scheme),
        trailing: previewStatus != null
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: previewStatus.containerColor(scheme),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  previewStatus.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: previewStatus.onContainerColor(scheme),
                  ),
                ),
              )
            : null,
      ),
      content: SizedBox(
        width: 580,
        child: _isLoading
            ? const Padding(
                padding: EdgeInsets.all(36),
                child: Center(child: CircularProgressIndicator()),
              )
            : truck == null
                ? const Text('Nie znaleziono danych auta w bazie.')
                : Form(
                    key: _formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_anulowane) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: TruckStatus.cancelled
                                    .containerColor(scheme),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: scheme.outlineVariant,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.cancel_outlined,
                                    size: 20,
                                    color: TruckStatus.cancelled
                                        .onContainerColor(scheme),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Auto anulowane — wyszarzone na listach i ukryte w cenniku oraz zyskach.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: TruckStatus.cancelled
                                            .onContainerColor(scheme),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          const ExpressiveSectionTitle(
                            title: 'Transport i faktura',
                            icon: Icons.receipt_long_outlined,
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _dostawcaController,
                                  decoration: const InputDecoration(labelText: 'Dostawca'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _firmaController,
                                  decoration:
                                      const InputDecoration(labelText: 'Firma transportowa'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _nrRejController,
                                  decoration: const InputDecoration(
                                    labelText: 'Nr rejestracyjny auta',
                                    hintText: 'Opcjonalnie, np. WZ 12345 / WZ 67890',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _fvTransportController,
                                  decoration: const InputDecoration(
                                    labelText: 'Numer FV za transport',
                                    hintText: 'Opcjonalnie',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _uwagiController,
                            decoration: const InputDecoration(labelText: 'Uwagi'),
                            maxLines: 2,
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _DateTile(
                                  label: 'Data załadunku',
                                  date: _dataZaladunku,
                                  onTap: () => _pickDate(
                                    current: _dataZaladunku,
                                    onSelected: (d) => _dataZaladunku = d,
                                  ),
                                  onClear: _dataZaladunku != null
                                      ? () => setState(() => _dataZaladunku = null)
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _DateTile(
                                  label: 'Data rozładunku',
                                  date: _dataRozladunku,
                                  onTap: () => _pickDate(
                                    current: _dataRozladunku,
                                    onSelected: (d) => _dataRozladunku = d,
                                  ),
                                  onClear: _dataRozladunku != null
                                      ? () => setState(() => _dataRozladunku = null)
                                      : null,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          const ExpressiveSectionTitle(
                            title: 'Status dokumentów (kliknij, aby przełączyć)',
                            icon: Icons.fact_check_outlined,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              ExpressiveTogglePill(
                                label: 'Dokumenty (Dok)',
                                subtitle: _dok ? 'Wysłane' : 'Brak',
                                selected: _dok,
                                onSelected: (v) => setState(() => _dok = v),
                              ),
                              ExpressiveTogglePill(
                                label: 'Odprawa SAD',
                                subtitle: _sad ? 'Gotowe' : 'Oczekuje',
                                selected: _sad,
                                onSelected: (v) => setState(() => _sad = v),
                              ),
                              ExpressiveTogglePill(
                                label: 'ZC 299/291',
                                subtitle: _zc299291 ? 'Gotowe' : 'Oczekuje',
                                selected: _zc299291,
                                onSelected: (v) => setState(() => _zc299291 = v),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Material(
                            color: _anulowane
                                ? TruckStatus.cancelled.containerColor(scheme)
                                : scheme.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: _anulowane
                                    ? scheme.outline
                                    : scheme.outlineVariant,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: SwitchListTile(
                              dense: true,
                              secondary: Icon(
                                Icons.cancel_outlined,
                                color: _anulowane
                                    ? TruckStatus.cancelled
                                        .onContainerColor(scheme)
                                    : scheme.onSurfaceVariant,
                              ),
                              title: Text(
                                'Auto anulowane',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _anulowane
                                      ? TruckStatus.cancelled
                                          .onContainerColor(scheme)
                                      : scheme.onSurface,
                                ),
                              ),
                              subtitle: Text(
                                _anulowane
                                    ? 'Ukryte w cenniku i zyskach, szare na listach aut'
                                    : 'Zaznacz, aby anulować auto (bez usuwania z bazy)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              value: _anulowane,
                              onChanged: _isSaving
                                  ? null
                                  : (v) => setState(() => _anulowane = v),
                            ),
                          ),
                          const SizedBox(height: 20),
                          ExpressiveSectionTitle(
                            title: 'Towary (${truck.goods.length})',
                            icon: Icons.inventory_2_outlined,
                            trailing: FilledButton.tonalIcon(
                              icon: const Icon(Icons.edit_note, size: 18),
                              label: const Text('Edytuj towary'),
                              onPressed: _isSaving ? null : _openEditGoods,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (truck.goods.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                'Brak towarów przypisanych do tego auta.',
                                style: TextStyle(color: scheme.onSurfaceVariant),
                                textAlign: TextAlign.center,
                              ),
                            )
                          else
                            ...truck.goods.asMap().entries.map((entry) {
                              final i = entry.key;
                              final good = entry.value;
                              final radius = segmentedItemRadius(i, truck.goods.length);
                              final produceTypes = resolveProduceTypes(good.towar);
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Material(
                                  color: scheme.surfaceContainerLow,
                                  shape: RoundedRectangleBorder(borderRadius: radius),
                                  child: ListTile(
                                    dense: true,
                                    leading: produceTypes.isNotEmpty
                                        ? ProduceIcon(type: produceTypes.first, size: 24)
                                        : null,
                                    title: Text(
                                      good.towar,
                                      style: const TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: Text(
                                      '${good.iloscPalet.isEmpty ? '0' : good.iloscPalet} palet'
                                      '${good.cena.isNotEmpty ? ' • ${good.cena} €' : ''}'
                                      '${good.cenaPl.isNotEmpty ? ' • ${good.cenaPl} zł' : ''}',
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
          child: const Text('Zamknij'),
        ),
        FilledButton.icon(
          onPressed: (_isLoading || _isSaving || truck == null) ? null : _saveChanges,
          icon: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: const Text('Zapisz zmiany'),
        ),
      ],
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.label,
    required this.date,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final DateTime? date;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        dense: true,
        leading: Icon(Icons.event_outlined, size: 20, color: scheme.primary),
        title: Text(label, style: const TextStyle(fontSize: 12)),
        subtitle: Text(
          AppFormatters.formatDate(date, fallback: 'Kliknij, aby wybrać'),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: date == null ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
        ),
        trailing: onClear != null
            ? IconButton(
                icon: const Icon(Icons.close, size: 18),
                tooltip: 'Wyczyść datę',
                onPressed: onClear,
              )
            : null,
        onTap: onTap,
      ),
    );
  }
}
