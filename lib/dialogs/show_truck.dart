import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';
import '../services/database_service.dart';
import '../state/app_navigation.dart';
import '../state/pz_list_repository.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/price_calculator.dart';
import '../utils/pz_calculator.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import 'edit_goods.dart';

/// Detailed view and quick-edit dialog for a single truck shipment.
class ShowTruckDialog extends StatefulWidget {
  const ShowTruckDialog({
    super.key,
    required this.truckId,
    this.truckOverride,
  });

  final String truckId;

  /// Optional in-memory truck override for tests without MySQL.
  final Truck? truckOverride;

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
  bool _dojechalo = false;
  bool _anulowane = false;
  Truck? _truck;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _goodsChanged = false;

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
    if (widget.truckOverride != null) {
      _applyTruck(widget.truckOverride!);
      if (mounted) {
        setState(() => _isLoading = false);
      }
      return;
    }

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
    _dojechalo = truck.dojechalo;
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

    final updated = await showAppDialog<bool>(
      context: context,
      builder: (_) => EditGoodsDialog(truck: truck),
    );

    if (updated == true && mounted) {
      _goodsChanged = true;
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
        dojechalo: _dojechalo,
        anulowane: _anulowane,
      );
      await TruckRepository.instance.refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Zapisano zmiany dla auta ${widget.truckId}')),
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
                'Błąd zapisu zmian: ${AppFormatters.cleanErrorMessage(e)}',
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
    final truck = _truck;
    final previewTruck = truck?.copyWith(
      dok: _dok,
      sad: _sad,
      zc299291: _zc299291,
      dojechalo: _dojechalo,
      fvZaTransport: _fvTransportController.text,
      anulowane: _anulowane,
    );
    final previewStatus = previewTruck?.status;
    final pzCodes = truck == null
        ? const <String>[]
        : (parseStoredPzCodes(truck.nrPz).isNotEmpty
            ? parseStoredPzCodes(truck.nrPz)
            : PzListRepository.instance.findPzCodesForTruckId(truck.id));

    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: ExpressiveDialogHeader(
          icon: previewStatus == TruckStatus.cancelled
              ? Icons.cancel_outlined
              : (previewTruck?.isArrivedAwaitingAgencyDocs == true
                  ? Icons.hourglass_top_rounded
                  : Icons.local_shipping_outlined),
          title: 'Auto ${widget.truckId}',
          subtitle: truck != null
              ? '${truck.goods.length} ${AppFormatters.pluralizePl(truck.goods.length, one: 'towar', few: 'towary', many: 'towarów')} • ${truck.totalPalettes} palet łącznie'
              : null,
          badgeColor: previewTruck?.visualStatusContainerColor(scheme),
          badgeIconColor: previewTruck?.visualStatusOnContainerColor(scheme),
          trailing: previewTruck != null
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: previewTruck.visualStatusContainerColor(scheme),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    previewTruck.visualStatusLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: previewTruck.visualStatusOnContainerColor(scheme),
                    ),
                  ),
                )
              : null,
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 600,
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
                                  onChanged: (_) => setState(() {}),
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
                            title: 'Status dokumentów i dostawy (kliknij, aby przełączyć)',
                            icon: Icons.fact_check_outlined,
                          ),
                          const SizedBox(height: 10),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final pills = [
                                ExpressiveTogglePill(
                                  label: 'Dokumenty',
                                  subtitle: _dok ? 'Wysłane' : 'Brak',
                                  selected: _dok,
                                  compact: true,
                                  onSelected: (v) => setState(() => _dok = v),
                                ),
                                ExpressiveTogglePill(
                                  label: 'Odprawa SAD',
                                  subtitle: _sad ? 'Gotowe' : 'Oczekuje',
                                  selected: _sad,
                                  compact: true,
                                  onSelected: (v) => setState(() => _sad = v),
                                ),
                                ExpressiveTogglePill(
                                  label: 'ZC',
                                  subtitle: _zc299291 ? 'Gotowe' : 'Oczekuje',
                                  selected: _zc299291,
                                  compact: true,
                                  onSelected: (v) => setState(() => _zc299291 = v),
                                ),
                                ExpressiveTogglePill(
                                  label: 'Dojechało',
                                  subtitle: _dojechalo ? 'Tak' : 'W drodze',
                                  selected: _dojechalo,
                                  compact: true,
                                  onSelected: (v) => setState(() => _dojechalo = v),
                                ),
                              ];
                              if (constraints.maxWidth >= 480) {
                                return Row(
                                  children: [
                                    for (var i = 0; i < pills.length; i++) ...[
                                      if (i > 0) const SizedBox(width: 8),
                                      Expanded(child: pills[i]),
                                    ],
                                  ],
                                );
                              }
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: pills,
                              );
                            },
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
                                      '${good.cenaPl.isNotEmpty ? ' • ${AppFormatters.formatDecimal(parseDecimalInput(good.cenaPl))} zł' : ''}',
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
          if (truck != null && !truck.anulowane) ...[
            OutlinedButton.icon(
              onPressed: _isSaving
                  ? null
                  : () {
                      Navigator.pop(context, _goodsChanged);
                      AppNavigationController.instance
                          .openProfitForTruck(truck.id);
                    },
              icon: const Icon(Icons.trending_up_rounded, size: 17),
              label: const Text('Pokaż w Zysku'),
            ),
            if (pzCodes.isNotEmpty)
              OutlinedButton.icon(
                onPressed: _isSaving
                    ? null
                    : () {
                        Navigator.pop(context, _goodsChanged);
                        AppNavigationController.instance
                            .openPzForCodes(pzCodes);
                      },
                icon: const Icon(Icons.receipt_long_outlined, size: 17),
                label: const Text('Otwórz w PZ'),
              ),
          ],
          TextButton(
            onPressed: _isSaving
                ? null
                : () => Navigator.pop(context, _goodsChanged),
            child: const Text('Zamknij'),
          ),
          FilledButton.icon(
            onPressed:
                (_isLoading || _isSaving || truck == null) ? null : _saveChanges,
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
      ),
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
