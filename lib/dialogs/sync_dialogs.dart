import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/google_sheets_sync_service.dart';
import '../services/sync_config_store.dart';
import '../widgets/expressive.dart';

/// Confirmation dialog displayed before applying a Google Sheets / Excel sync plan.
class ConfirmSyncDialog extends StatefulWidget {
  const ConfirmSyncDialog({super.key, required this.plan});

  final SyncPlan plan;

  @override
  State<ConfirmSyncDialog> createState() => _ConfirmSyncDialogState();
}

class _ConfirmSyncDialogState extends State<ConfirmSyncDialog> {
  bool _confirmedDeletion = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plan = widget.plan;
    final isImport = plan.direction == SyncDirection.importFromSheet;
    final hasDeletions = plan.toDelete.isNotEmpty;

    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: hasDeletions ? Icons.warning_amber_rounded : Icons.sync_rounded,
        title: isImport
            ? 'Potwierdź import do bazy danych'
            : 'Potwierdź eksport do Arkusza Google',
        subtitle: 'Arkusz: ${plan.sheetName}',
        badgeColor:
            hasDeletions ? scheme.errorContainer : scheme.primaryContainer,
        badgeIconColor:
            hasDeletions ? scheme.onErrorContainer : scheme.onPrimaryContainer,
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ConfirmRow(
              icon: Icons.add_circle_outline,
              text: isImport
                  ? 'Nowe auta do dodania do bazy: ${plan.toCreate.length}'
                  : 'Nowe auta do dopisania w arkuszu: ${plan.toCreate.length}',
            ),
            const SizedBox(height: 8),
            _ConfirmRow(
              icon: Icons.edit_note_outlined,
              text: 'Istniejące auta do nadpisania: ${plan.toUpdate.length}',
            ),
            const SizedBox(height: 8),
            _ConfirmRow(
              icon: hasDeletions
                  ? Icons.delete_forever_outlined
                  : Icons.shield_outlined,
              color: hasDeletions ? scheme.error : null,
              text: hasDeletions
                  ? 'Auta do TRWAŁEGO USUNIĘCIA: ${plan.toDelete.length} '
                      '(${plan.toDelete.take(5).map((e) => e.truckId).join(', ')}'
                      '${plan.toDelete.length > 5 ? '…' : ''})'
                  : 'Żadne istniejące auto nie zostanie usunięte.',
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                isImport
                    ? (plan.preserveLocalPrices
                        ? '• Obliczone polskie ceny (cena_pl) i kursy EUR w bazie zostaną ZACHOWANE.\n'
                            '• Przed nadpisaniem powstanie automatyczna kopia zapasowa — w razie czego możesz ją przywrócić jednym kliknięciem.'
                        : '• UWAGA: wyłączono ochronę polskich cen — pola kalkulacji dla aktualizowanych aut zostaną nadpisane.\n'
                            '• Przed zapisem powstanie automatyczna kopia zapasowa.')
                    : '• Kolumna A (notatki/INV/ZAM), ukryta kolumna J, kolory i scalone komórki zostaną zachowane.\n'
                        '• W Google Sheets zawsze możesz cofnąć zmiany przez Plik → Historia wersji.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (hasDeletions) ...[
              const SizedBox(height: 12),
              CheckboxListTile(
                value: _confirmedDeletion,
                onChanged: (v) =>
                    setState(() => _confirmedDeletion = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'Potwierdzam usunięcie ${plan.toDelete.length} aut nieobecnych po stronie źródłowej.',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Anuluj'),
        ),
        FilledButton.icon(
          style: hasDeletions
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: (hasDeletions && !_confirmedDeletion)
              ? null
              : () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.check, size: 18),
          label: Text(
            isImport ? 'Tak, zapisz w bazie' : 'Tak, wyślij do arkusza',
          ),
        ),
      ],
    );
  }
}

class _ConfirmRow extends StatelessWidget {
  const _ConfirmRow({
    required this.icon,
    required this.text,
    this.color,
  });

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 19,
          color: color ?? Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// Dialog listing automatic local MySQL backup snapshots with one-click restore.
class BackupsDialog extends StatefulWidget {
  const BackupsDialog({
    super.key,
    required this.store,
    required this.onRestore,
  });

  final SyncConfigStore store;
  final Future<void> Function(BackupSnapshotMeta meta) onRestore;

  @override
  State<BackupsDialog> createState() => _BackupsDialogState();
}

class _BackupsDialogState extends State<BackupsDialog> {
  static final DateFormat _fmt = DateFormat('dd.MM.yyyy HH:mm:ss');

  List<BackupSnapshotMeta>? _backups;
  bool _restoring = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await widget.store.listBackups();
    if (mounted) setState(() => _backups = list);
  }

  Future<void> _confirmRestore(BackupSnapshotMeta meta) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const ExpressiveDialogHeader(
          icon: Icons.restore_outlined,
          title: 'Przywrócić tę kopię zapasową?',
          subtitle:
              'Obecna zawartość bazy MySQL zostanie zastąpiona stanem z kopii.',
        ),
        content: Text(
          'Data kopii: ${_fmt.format(meta.createdAt)}\n'
          'Zawartość: ${meta.truckCount} aut, ${meta.goodCount} pozycji towarów\n'
          'Powód: ${meta.reason}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Przywróć bazę'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() {
      _restoring = true;
      _error = null;
    });
    try {
      await widget.onRestore(meta);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _restoring = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final backups = _backups;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.history_rounded,
        title: 'Automatyczne kopie zapasowe',
        subtitle: 'Tworzone lokalnie przed każdym importem z Google Sheets',
      ),
      content: SizedBox(
        width: 520,
        height: 360,
        child: backups == null
            ? const Center(child: CircularProgressIndicator())
            : backups.isEmpty
                ? Center(
                    child: Text(
                      'Brak zapisanych kopii zapasowych.\nPierwsza kopia utworzy się automatycznie przed importem.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  )
                : Column(
                    children: [
                      if (_error != null) ...[
                        Text(
                          _error!,
                          style: TextStyle(color: scheme.error, fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Expanded(
                        child: ListView.separated(
                          itemCount: backups.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final b = backups[index];
                            return Material(
                              color: scheme.surfaceContainerLow,
                              borderRadius: segmentedItemRadius(
                                index,
                                backups.length,
                              ),
                              child: ListTile(
                                leading: Icon(
                                  Icons.save_outlined,
                                  color: scheme.primary,
                                ),
                                title: Text(
                                  _fmt.format(b.createdAt),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  '${b.truckCount} aut • ${b.goodCount} towarów • ${b.reason}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: FilledButton.tonal(
                                  onPressed: _restoring
                                      ? null
                                      : () => _confirmRestore(b),
                                  child: const Text('Przywróć'),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
      ),
      actions: [
        TextButton(
          onPressed: _restoring ? null : () => Navigator.of(context).pop(),
          child: const Text('Zamknij'),
        ),
      ],
    );
  }
}
