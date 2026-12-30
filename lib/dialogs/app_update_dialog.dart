import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../services/app_update_service.dart';
import '../utils/formatters.dart';
import '../widgets/expressive.dart';

/// Modal dialog prompting the user to install a newly published Windows
/// release from GitHub Releases, with download progress and SHA-256 checking.
class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.info,
    this.service,
  });

  final AppUpdateInfo info;
  final AppUpdateService? service;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  AppUpdateService get _service => widget.service ?? AppUpdateService.instance;

  bool _isUpdating = false;
  double? _progress;
  String? _stageLabel;
  String? _error;

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  Future<void> _startUpdate() async {
    if (_isUpdating) return;
    setState(() {
      _isUpdating = true;
      _progress = 0.0;
      _stageLabel = 'Pobieranie instalatora i weryfikacja SHA-256...';
      _error = null;
    });

    try {
      final installer = await _service.downloadAndVerifyInstaller(
        widget.info,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _progress = 1.0;
        _stageLabel = 'Uruchamianie instalatora i restart aplikacji...';
      });
      await _service.installAndRestart(installer);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUpdating = false;
        _stageLabel = null;
        _error = AppFormatters.cleanErrorMessage(e);
      });
    }
  }

  Future<void> _skipThisVersion() async {
    await _service.skipVersion(widget.info.version.toString());
    if (mounted) {
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final info = widget.info;
    final currentVer = _service.currentVersion.toString();
    final newVer = info.version.toString();
    final sizeLabel = info.installerSizeBytes != null
        ? ' • ${_formatBytes(info.installerSizeBytes!)}'
        : '';

    return PopScope(
      canPop: !_isUpdating,
      child: AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.system_update_alt_rounded,
          title: 'Dostępna aktualizacja',
          subtitle: 'v$currentVer  →  v$newVer$sizeLabel',
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 500,
          scrollable: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 17,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            info.checksumsUrl != null
                                ? 'Plik instalatora zostanie zweryfikowany sumą SHA-256.'
                                : 'Pobieranie z oficjalnego GitHub Releases.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (info.releaseNotes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Divider(
                        height: 1,
                        color: scheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Co nowego:',
                        style: textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: SingleChildScrollView(
                          child: SelectableText(
                            info.releaseNotes,
                            style: textTheme.bodySmall?.copyWith(
                              height: 1.4,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_isUpdating) ...[
                const SizedBox(height: 16),
                Text(
                  _stageLabel ?? 'Aktualizowanie...',
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: _progress),
                if (_progress != null) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${(_progress! * 100).round()}%',
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: scheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _isUpdating
                      ? null
                      : () => AppUpdateService.openReleaseUrl(info.htmlUrl),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Otwórz stronę wydania na GitHub'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (!_isUpdating) ...[
            TextButton(
              onPressed: _skipThisVersion,
              child: const Text('Pomiń tę wersję'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Później'),
            ),
            FilledButton.icon(
              onPressed: _service.isSupportedPlatform ||
                      Platform.environment['FLUTTER_TEST'] == 'true'
                  ? _startUpdate
                  : () => AppUpdateService.openReleaseUrl(info.htmlUrl),
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Aktualizuj teraz'),
            ),
          ],
        ],
      ),
    );
  }
}
