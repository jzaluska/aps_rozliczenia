import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../models/sledzik.dart';
import '../services/database_config_store.dart';
import '../services/settings_bundle_service.dart';
import '../widgets/expressive.dart';

/// User choices collected from [SettingsExportDialog].
class SettingsExportOptions {
  const SettingsExportOptions({
    required this.encryptWithPassword,
    required this.password,
  });

  final bool encryptWithPassword;
  final String password;
}

/// Modal dialog asking how to protect an exported `.apsconfig` settings bundle.
class SettingsExportDialog extends StatefulWidget {
  const SettingsExportDialog({super.key, required this.bundle});

  final SettingsBundle bundle;

  @override
  State<SettingsExportDialog> createState() => _SettingsExportDialogState();
}

class _SettingsExportDialogState extends State<SettingsExportDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  bool _encrypt = true;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_encrypt) {
      final pass = _passCtrl.text;
      if (pass.length < 4) {
        setState(() => _error = 'Hasło musi mieć co najmniej 4 znaki.');
        return;
      }
      if (pass != _confirmCtrl.text) {
        setState(() => _error = 'Wpisane hasła nie są identyczne.');
        return;
      }
      Navigator.of(context).pop(
        SettingsExportOptions(encryptWithPassword: true, password: pass),
      );
      return;
    }

    Navigator.of(context).pop(
      const SettingsExportOptions(encryptWithPassword: false, password: ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final sym = widget.bundle.symfonia;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.upload_file_rounded,
        title: 'Eksportuj ustawienia do pliku',
        subtitle: 'Jeden plik .apsconfig gotowy do przekazania na inny komputer',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 470,
        scrollable: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
              Text(
                'Zawartość eksportu:',
                style: textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              _IncludedRow(
                included: widget.bundle.hasDatabase,
                label: 'Baza danych MySQL',
              ),
              _IncludedRow(
                included: widget.bundle.hasSymfonia,
                label: sym != null && sym.isDirectConfigured
                    ? 'Symfonia (ODBC — połączenie bezpośrednie: ${sym.server} / ${sym.database})'
                    : 'Symfonia (ODBC)',
              ),
              _IncludedRow(
                included: widget.bundle.hasGoogleSheets,
                label: 'Połączenie z Arkuszem Google',
              ),
              _IncludedRow(
                included: widget.bundle.hasMicrosoftExcel,
                label: widget.bundle.seasonSyncConfigs != null &&
                        widget.bundle.seasonSyncConfigs!.length > 1
                    ? 'Microsoft Excel / OneDrive (${widget.bundle.seasonSyncConfigs!.length} sezony)'
                    : 'Microsoft Excel / OneDrive',
              ),
              _IncludedRow(
                included: widget.bundle.hasSledzik,
                label: 'Śledzik (IMAP i reguły ETA)',
              ),
              _IncludedRow(
                included: widget.bundle.hasSeasons,
                label: widget.bundle.availableSeasons != null &&
                        widget.bundle.availableSeasons!.isNotEmpty
                    ? 'Sezony (${widget.bundle.availableSeasons!.join(", ")})'
                    : 'Sezony rozliczeniowe',
              ),
              _IncludedRow(
                included: widget.bundle.hasAppearance,
                label: 'Motyw i kolor aplikacji',
              ),
              const SizedBox(height: 14),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _encrypt,
                onChanged: (v) {
                  setState(() {
                    _encrypt = v ?? true;
                    _error = null;
                  });
                },
                title: const Text(
                  'Zabezpiecz plik hasłem (zalecane)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Hasła do baz i tokeny zostaną zaszyfrowane przed wysłaniem.',
                ),
              ),
              if (_encrypt) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: 'Hasło do pliku',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _confirmCtrl,
                  obscureText: _obscure,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'Powtórz hasło',
                    prefixIcon: Icon(Icons.lock_reset_rounded),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: scheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Plik bez hasła będzie zawierał jawne dane logowania. Przekaż go wyłącznie zaufaną drogą.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.save_alt_rounded, size: 18),
          label: const Text('Zapisz plik'),
        ),
      ],
    );
  }
}

/// Modal dialog that unlocks (if encrypted) and previews an imported
/// `.apsconfig` file before saving it into Windows DPAPI storage.
class SettingsImportDialog extends StatefulWidget {
  const SettingsImportDialog({
    super.key,
    required this.rawContent,
    required this.fileName,
  });

  final String rawContent;
  final String fileName;

  @override
  State<SettingsImportDialog> createState() => _SettingsImportDialogState();
}

class _SettingsImportDialogState extends State<SettingsImportDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _isEncrypted = false;
  bool _isUnlocking = false;
  SettingsBundle? _decodedBundle;
  String? _error;

  @override
  void initState() {
    super.initState();
    try {
      _isEncrypted = SettingsBundleService.isEncryptedBundleContent(
        widget.rawContent,
      );
      if (!_isEncrypted) {
        _decodedBundle = SettingsBundleService.decodeBundle(widget.rawContent);
      }
    } catch (e) {
      _error = e.toString().replaceFirst('FormatException: ', '');
    }
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_isUnlocking) return;
    final pass = _passCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = 'Podaj hasło do pliku ustawień.');
      return;
    }
    setState(() {
      _isUnlocking = true;
      _error = null;
    });
    try {
      final decoded = await SettingsBundleService.decodeBundleAsync(
        widget.rawContent,
        password: pass,
      );
      if (!mounted) return;
      setState(() {
        _decodedBundle = decoded;
        _error = null;
        _isUnlocking = false;
      });
    } on SettingsBundleWrongPasswordException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isUnlocking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('FormatException: ', '');
        _isUnlocking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bundle = _decodedBundle;

    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.download_rounded,
        title: 'Importuj ustawienia z pliku',
        subtitle: widget.fileName,
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 470,
        child: bundle == null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_isEncrypted) ...[
                    Text(
                      'Plik jest zabezpieczony hasłem. Wpisz hasło otrzymane od osoby eksportującej:',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passCtrl,
                      obscureText: _obscure,
                      autofocus: true,
                      onSubmitted: (_) => _unlock(),
                      decoration: InputDecoration(
                        labelText: 'Hasło do pliku',
                        prefixIcon: const Icon(Icons.lock_open_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                        ),
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Znalezione ustawienia do zaimportowania:',
                      style: textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _IncludedRow(
                      included: bundle.hasDatabase,
                      label: bundle.hasDatabase
                          ? 'Baza danych MySQL (${bundle.database!.host}/${bundle.database!.database})'
                          : 'Baza danych MySQL',
                    ),
                    _IncludedRow(
                      included: bundle.hasSymfonia,
                      label: bundle.hasSymfonia
                          ? (bundle.symfonia!.isDirectConfigured
                              ? 'Symfonia (ODBC — połączenie bezpośrednie: ${bundle.symfonia!.server}/${bundle.symfonia!.database})'
                              : 'Symfonia (ODBC — DSN: ${bundle.symfonia!.dsn})')
                          : 'Symfonia (ODBC)',
                    ),
                    _IncludedRow(
                      included: bundle.hasGoogleSheets,
                      label: 'Połączenie z Arkuszem Google',
                    ),
                    _IncludedRow(
                      included: bundle.hasMicrosoftExcel,
                      label: bundle.seasonSyncConfigs != null &&
                              bundle.seasonSyncConfigs!.length > 1
                          ? 'Microsoft Excel / OneDrive (${bundle.seasonSyncConfigs!.length} sezony)'
                          : 'Microsoft Excel / OneDrive',
                    ),
                    _IncludedRow(
                      included: bundle.hasSledzik,
                      label: 'Śledzik (IMAP i reguły ETA)',
                    ),
                    _IncludedRow(
                      included: bundle.hasSeasons,
                      label: bundle.availableSeasons != null &&
                              bundle.availableSeasons!.isNotEmpty
                          ? 'Sezony (${bundle.availableSeasons!.join(", ")})'
                          : 'Sezony rozliczeniowe',
                    ),
                    _IncludedRow(
                      included: bundle.hasAppearance,
                      label: 'Motyw i kolor aplikacji',
                    ),
                    if (bundle.hasSymfonia &&
                        bundle.symfonia!.isDirectConfigured) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.auto_fix_high_rounded,
                              size: 18,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Symfonia połączy się bezpośrednio po imporcie — nie musisz ręcznie dodawać źródła ODBC w Windows.',
                                style: textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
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
        if (bundle == null && _isEncrypted)
          FilledButton.icon(
            onPressed: _isUnlocking ? null : _unlock,
            icon: _isUnlocking
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lock_open_rounded, size: 18),
            label: Text(_isUnlocking ? 'Odblokowywanie...' : 'Odblokuj'),
          )
        else if (bundle != null)
          FilledButton.icon(
            onPressed: bundle.isEmpty
                ? null
                : () => Navigator.of(context).pop(bundle),
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: const Text('Importuj ustawienia'),
          ),
      ],
    );
  }
}

class _IncludedRow extends StatelessWidget {
  const _IncludedRow({
    required this.included,
    required this.label,
  });

  final bool included;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            included
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 18,
            color: included ? scheme.primary : scheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: included ? scheme.onSurface : scheme.onSurfaceVariant,
                fontWeight: included ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Modal dialog that immediately encrypts the primary MySQL [DatabaseConfig],
/// optional Śledzik [SledzikImapConfig], and active season metadata
/// with the built-in shared app key and displays them as a scannable QR code
/// (`APSDB1:...`) for the Android companion app.
class DatabaseQrExportDialog extends StatefulWidget {
  const DatabaseQrExportDialog({
    super.key,
    required this.config,
    this.imapConfig,
    this.activeSeason,
    this.availableSeasons,
  });

  final DatabaseConfig config;
  final SledzikImapConfig? imapConfig;
  final String? activeSeason;
  final List<String>? availableSeasons;

  @override
  State<DatabaseQrExportDialog> createState() => _DatabaseQrExportDialogState();
}

class _DatabaseQrExportDialogState extends State<DatabaseQrExportDialog> {
  late final String _qrPayload;
  bool _copied = false;

  bool get _hasImap =>
      widget.imapConfig != null && widget.imapConfig!.isConfigured;

  @override
  void initState() {
    super.initState();
    _qrPayload = SettingsBundleService.encodeDatabaseForQr(
      widget.config,
      imapConfig: _hasImap ? widget.imapConfig : null,
      activeSeason: widget.activeSeason,
      availableSeasons: widget.availableSeasons,
    );
  }

  Future<void> _copyPayload() async {
    await Clipboard.setData(ClipboardData(text: _qrPayload));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final cfg = widget.config;
    final imap = _hasImap ? widget.imapConfig! : null;

    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.qr_code_2_rounded,
        title: _hasImap ? 'Kod QR — MySQL i IMAP' : 'Kod QR — baza MySQL',
        subtitle: _hasImap
            ? 'Zaszyfrowane dane bazy MySQL i serwera IMAP (bez Symfonii)'
            : 'Zaszyfrowane dane połączenia do głównej bazy danych (bez Symfonii)',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 380,
        scrollable: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
              child: _QrMatrixWidget(
                data: _qrPayload,
                size: 256,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Zeskanuj kod w aplikacji Android, aby automatycznie skonfigurować połączenie.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'MySQL: ${cfg.host}:${cfg.port} • ${cfg.database}',
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (imap != null) ...[
              const SizedBox(height: 2),
              Text(
                'IMAP: ${imap.host}:${imap.port} • ${imap.username}',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (widget.activeSeason != null) ...[
              const SizedBox(height: 2),
              Text(
                'Sezon: ${widget.activeSeason}',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: _copyPayload,
          icon: Icon(
            _copied ? Icons.check_rounded : Icons.copy_rounded,
            size: 18,
          ),
          label: Text(_copied ? 'Skopiowano' : 'Kopiuj tekst'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zamknij'),
        ),
      ],
    );
  }
}

/// Pure-Dart QR code widget painted cleanly with a 4-module quiet zone.
class _QrMatrixWidget extends StatelessWidget {
  const _QrMatrixWidget({
    required this.data,
    required this.size,
  });

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode(
      payload: QrPayload.fromString(data),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    );
    final qrImage = QrImage(qrCode);

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _QrMatrixPainter(qrImage),
      ),
    );
  }
}

class _QrMatrixPainter extends CustomPainter {
  const _QrMatrixPainter(this.qrImage);

  final QrImage qrImage;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final modules = qrImage.moduleCount;
    // Standard QR quiet zone = 4 modules on each side (total +8).
    const quietZone = 4;
    final totalModules = modules + quietZone * 2;
    final moduleSize = size.shortestSide / totalModules;
    final offsetX = (size.width - moduleSize * totalModules) / 2;
    final offsetY = (size.height - moduleSize * totalModules) / 2;

    final darkPaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;

    for (var row = 0; row < modules; row++) {
      for (var col = 0; col < modules; col++) {
        if (qrImage.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(
              offsetX + (col + quietZone) * moduleSize,
              offsetY + (row + quietZone) * moduleSize,
              moduleSize + 0.2,
              moduleSize + 0.2,
            ),
            darkPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrMatrixPainter oldDelegate) =>
      oldDelegate.qrImage != qrImage;
}

