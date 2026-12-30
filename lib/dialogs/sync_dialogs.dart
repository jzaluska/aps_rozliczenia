import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/season.dart';
import '../services/database_backup_service.dart';
import '../services/desktop_file_dialog_service.dart';
import '../services/google_sheets_sync_service.dart';
import '../services/sync_config_store.dart';
import '../state/app_settings.dart';
import '../utils/formatters.dart';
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

/// Result passed from [BackupsDialog] when the user confirms a multi-season
/// restore from either the local history or an external `.json` backup file.
class RestoreBackupRequest {
  const RestoreBackupRequest({
    required this.snapshot,
    required this.seasonsToRestore,
    this.legacyTargetSeason,
    this.restoreSupplierPresets = false,
  });

  final BackupSnapshot snapshot;
  final Set<String> seasonsToRestore;
  final String? legacyTargetSeason;
  final bool restoreSupplierPresets;
}

/// Dialog listing local backup snapshots (automatic daily JSON+CSV, manual,
/// pre-import, and pre-restore safety copies) with multi-season restore,
/// deletion, folder reveal, and external `.json` file loading.
class BackupsDialog extends StatefulWidget {
  const BackupsDialog({
    super.key,
    required this.store,
    this.backupService,
    this.activeSeason = SeasonHelper.defaultSeason,
    this.onRestore,
    this.onRestoreSnapshot,
    this.pickBackupFileOverride,
  });

  final SyncConfigStore store;
  final DatabaseBackupService? backupService;
  final String activeSeason;

  /// Legacy single-season callback (used when [onRestoreSnapshot] is not provided).
  final Future<void> Function(BackupSnapshotMeta meta)? onRestore;

  /// Multi-season restore callback with safety snapshot and preset selection.
  final Future<void> Function(RestoreBackupRequest request)? onRestoreSnapshot;

  /// Optional file picker override used in widget tests.
  final Future<String?> Function()? pickBackupFileOverride;

  @override
  State<BackupsDialog> createState() => _BackupsDialogState();
}

class _BackupsDialogState extends State<BackupsDialog> {
  static final DateFormat _fmt = DateFormat('dd.MM.yyyy HH:mm:ss');

  DatabaseBackupService get _backupService =>
      widget.backupService ?? DatabaseBackupService.instance;

  List<BackupSnapshotMeta>? _backups;
  bool _restoring = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = widget.backupService != null
        ? await widget.backupService!.listBackups()
        : await widget.store.listBackups();
    if (mounted) setState(() => _backups = list);
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1).replaceAll('.', ',')} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2).replaceAll('.', ',')} MB';
  }

  Future<void> _openInExplorer(String path) async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', ['/select,', path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', ['-R', path]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [File(path).parent.path]);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Nie udało się otworzyć folderu z kopią.');
      }
    }
  }

  Future<void> _deleteBackup(BackupSnapshotMeta meta) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const ExpressiveDialogHeader(
          icon: Icons.delete_outline_rounded,
          title: 'Usunąć tę kopię zapasową?',
          subtitle: 'Usunie plik JSON oraz powiązany plik CSV (jeśli istnieje).',
        ),
        content: Text(
          'Data: ${_fmt.format(meta.createdAt)}\n'
          'Zawartość: ${meta.truckCount} aut, ${meta.goodCount} towarów',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await _backupService.deleteBackup(meta.filePath);
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _error = AppFormatters.cleanErrorMessage(e));
      }
    }
  }

  Future<void> _pickAndRestoreExternalFile() async {
    if (_restoring) return;
    setState(() => _error = null);
    try {
      final path = widget.pickBackupFileOverride != null
          ? await widget.pickBackupFileOverride!()
          : await DesktopFileDialogService.pickOpenFile(
              title: 'Wybierz plik kopii zapasowej (JSON, CSV lub XLSX)',
              filters: const [
                FileDialogFilter(
                  label: 'Kopia zapasowa APS (JSON, CSV, XLSX)',
                  extensions: ['json', 'csv', 'xlsx'],
                ),
                FileDialogFilter(
                  label: 'Plik JSON',
                  extensions: ['json'],
                ),
                FileDialogFilter(
                  label: 'Plik CSV (Excel)',
                  extensions: ['csv'],
                ),
                FileDialogFilter(
                  label: 'Skoroszyt Excel (XLSX)',
                  extensions: ['xlsx'],
                ),
              ],
            );
      if (path == null || path.trim().isEmpty || !mounted) return;
      final snapshot = await _backupService.loadBackupFile(
        path,
        fallbackSeason: widget.activeSeason,
      );
      if (!mounted) return;
      await _confirmAndExecuteRestore(snapshot);
    } catch (e) {
      if (mounted) {
        setState(() => _error = AppFormatters.cleanErrorMessage(e));
      }
    }
  }

  Future<void> _confirmRestoreMeta(BackupSnapshotMeta meta) async {
    if (widget.onRestoreSnapshot != null) {
      try {
        final snapshot = await _backupService.loadBackupFile(
          meta.filePath,
          fallbackSeason: widget.activeSeason,
        );
        if (!mounted) return;
        await _confirmAndExecuteRestore(snapshot);
      } catch (e) {
        if (mounted) {
          setState(() => _error = AppFormatters.cleanErrorMessage(e));
        }
      }
      return;
    }

    // Legacy single-season callback fallback.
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
      await widget.onRestore?.call(meta);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _restoring = false;
          _error = AppFormatters.cleanErrorMessage(e);
        });
      }
    }
  }

  Future<void> _confirmAndExecuteRestore(BackupSnapshot snapshot) async {
    final request = await showDialog<RestoreBackupRequest>(
      context: context,
      builder: (ctx) => _ConfirmRestoreSnapshotDialog(
        snapshot: snapshot,
        defaultSeason: widget.activeSeason,
      ),
    );
    if (request == null || !mounted) return;

    setState(() {
      _restoring = true;
      _error = null;
    });
    try {
      await widget.onRestoreSnapshot!(request);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _restoring = false;
          _error = AppFormatters.cleanErrorMessage(e);
        });
      }
    }
  }

  Widget _buildKindBadge(BuildContext context, BackupKind kind) {
    final scheme = Theme.of(context).colorScheme;
    final sem = AppSemanticColors.of(context);
    final (bg, fg) = switch (kind) {
      BackupKind.autoDaily => (sem.infoContainer, sem.onInfoContainer),
      BackupKind.manual => (sem.profitContainer, sem.onProfitContainer),
      BackupKind.preImport =>
        (scheme.secondaryContainer, scheme.onSecondaryContainer),
      BackupKind.preRestore => (sem.warningContainer, sem.onWarningContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        kind.label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final backups = _backups;
    final canLoadExternal = widget.onRestoreSnapshot != null;
    final canDelete = widget.backupService != null;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.history_rounded,
        title: 'Kopie zapasowe',
        subtitle:
            'Codzienne kopie (JSON + CSV, ostatnie 7), kopie ręczne oraz przed importem',
      ),
      content: SizedBox(
        width: 620,
        height: 400,
        child: backups == null
            ? const Center(child: CircularProgressIndicator())
            : backups.isEmpty
                ? Center(
                    child: Text(
                      'Brak zapisanych kopii zapasowych.\nMożesz utworzyć kopię w Ustawieniach albo wczytać plik z dysku.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  )
                : Column(
                    children: [
                      if (_error != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: scheme.onErrorContainer,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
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
                            final seasonText = b.seasons.isNotEmpty
                                ? b.seasons.join(', ')
                                : null;
                            final sizeText = _formatBytes(b.sizeBytes);
                            final metaParts = [
                              '${b.truckCount} aut',
                              '${b.goodCount} tow.',
                              ?seasonText,
                              if (sizeText.isNotEmpty) sizeText,
                            ];

                            return Material(
                              color: scheme.surfaceContainerLow,
                              borderRadius: segmentedItemRadius(
                                index,
                                backups.length,
                              ),
                              child: ListTile(
                                leading: Icon(
                                  b.csvFilePath != null
                                      ? Icons.table_view_outlined
                                      : Icons.save_outlined,
                                  color: scheme.primary,
                                ),
                                title: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      _fmt.format(b.createdAt),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    _buildKindBadge(context, b.kind),
                                  ],
                                ),
                                subtitle: Text(
                                  '${metaParts.join(' • ')}\n${b.reason}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                isThreeLine: true,
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (b.csvFilePath != null)
                                      IconButton(
                                        tooltip:
                                            'Pokaż plik CSV (Excel) w Eksploratorze',
                                        onPressed: _restoring
                                            ? null
                                            : () =>
                                                _openInExplorer(b.csvFilePath!),
                                        icon: const Icon(
                                          Icons.folder_open_rounded,
                                          size: 19,
                                        ),
                                      ),
                                    if (canDelete)
                                      IconButton(
                                        tooltip: 'Usuń kopię',
                                        onPressed: _restoring
                                            ? null
                                            : () => _deleteBackup(b),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    const SizedBox(width: 4),
                                    FilledButton.tonal(
                                      onPressed: _restoring
                                          ? null
                                          : () => _confirmRestoreMeta(b),
                                      child: const Text('Przywróć'),
                                    ),
                                  ],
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
        if (canLoadExternal)
          OutlinedButton.icon(
            onPressed: _restoring ? null : _pickAndRestoreExternalFile,
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: const Text('Wczytaj z pliku...'),
          ),
        TextButton(
          onPressed: _restoring ? null : () => Navigator.of(context).pop(),
          child: const Text('Zamknij'),
        ),
      ],
    );
  }
}

class _ConfirmRestoreSnapshotDialog extends StatefulWidget {
  const _ConfirmRestoreSnapshotDialog({
    required this.snapshot,
    required this.defaultSeason,
  });

  final BackupSnapshot snapshot;
  final String defaultSeason;

  @override
  State<_ConfirmRestoreSnapshotDialog> createState() =>
      _ConfirmRestoreSnapshotDialogState();
}

class _ConfirmRestoreSnapshotDialogState
    extends State<_ConfirmRestoreSnapshotDialog> {
  static final DateFormat _fmt = DateFormat('dd.MM.yyyy HH:mm:ss');

  late final Set<String> _selectedSeasons;
  late String _legacyTargetSeason;
  bool _restorePresets = true;

  @override
  void initState() {
    super.initState();
    _selectedSeasons = widget.snapshot.seasonKeys.toSet();
    _legacyTargetSeason = SeasonHelper.normalizeOrDefault(widget.defaultSeason);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = AppSemanticColors.of(context);
    final s = widget.snapshot;
    final canConfirm =
        s.isLegacyV1 || _selectedSeasons.isNotEmpty;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.restore_outlined,
        title: 'Przywrócić kopię zapasową?',
        subtitle: 'Wybrane sezony w bazie MySQL zostaną zastąpione stanem z kopii.',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Data kopii: ${_fmt.format(s.createdAt)}\n'
                'Powód: ${s.reason}\n'
                'Łącznie w pliku: ${s.totalTruckCount} aut, ${s.totalGoodCount} pozycji towarów',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: sem.warningContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 20,
                      color: sem.onWarningContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Przed nadpisaniem automatycznie zapiszemy kopię bezpieczeństwa obecnego stanu bazy.',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: sem.onWarningContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (s.isLegacyV1) ...[
                Text(
                  'Starsza kopia (bez informacji o sezonie). Wybierz sezon docelowy:',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _legacyTargetSeason,
                  decoration: const InputDecoration(
                    labelText: 'Sezon docelowy',
                    isDense: true,
                  ),
                  items: [
                    for (final season in SeasonHelper.sortSeasonsDesc([
                      ...AppSettingsController.instance.availableSeasons,
                      _legacyTargetSeason,
                    ]))
                      DropdownMenuItem(value: season, child: Text(season)),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _legacyTargetSeason = v);
                  },
                ),
              ] else ...[
                Text(
                  'Sezony do przywrócenia:',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                for (final season in s.seasonKeys)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _selectedSeasons.contains(season),
                    title: Text('Sezon $season'),
                    subtitle: Text(
                      '${s.seasons[season]?.length ?? 0} aut',
                    ),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedSeasons.add(season);
                        } else {
                          _selectedSeasons.remove(season);
                        }
                      });
                    },
                  ),
              ],
              if (s.hasSupplierPresets) ...[
                const Divider(height: 16),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _restorePresets,
                  title: const Text('Przywróć zapamiętane ustawienia dostawców'),
                  subtitle: Text(
                    '${s.supplierPresets!.length} dostawców',
                  ),
                  onChanged: (checked) =>
                      setState(() => _restorePresets = checked == true),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: canConfirm
              ? () => Navigator.of(context).pop(
                    RestoreBackupRequest(
                      snapshot: s,
                      seasonsToRestore: _selectedSeasons,
                      legacyTargetSeason:
                          s.isLegacyV1 ? _legacyTargetSeason : null,
                      restoreSupplierPresets: _restorePresets,
                    ),
                  )
              : null,
          child: const Text('Przywróć bazę'),
        ),
      ],
    );
  }
}
