import 'package:material_ui/material_ui.dart';

import '../dialogs/google_sheets_setup_wizard_dialog.dart';
import '../dialogs/microsoft_excel_setup_wizard_dialog.dart';
import '../services/google_sheets_sync_service.dart';
import '../services/microsoft_excel_sync_service.dart';
import '../services/sync_config_store.dart';
import '../state/app_settings.dart';

/// Application settings screen: theme customization (light/dark + accent color),
/// Google Sheets connection, and read-only Microsoft Excel / OneDrive connection.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.settingsController,
    this.configStore,
    this.syncService,
    this.microsoftService,
  });

  final AppSettingsController? settingsController;
  final SyncConfigStore? configStore;
  final GoogleSheetsSyncService? syncService;
  final MicrosoftExcelSyncService? microsoftService;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  AppSettingsController get _settings =>
      widget.settingsController ?? AppSettingsController.instance;
  SyncConfigStore get _store => widget.configStore ?? SyncConfigStore.instance;
  GoogleSheetsSyncService get _sync =>
      widget.syncService ?? GoogleSheetsSyncService.instance;
  MicrosoftExcelSyncService get _microsoft =>
      widget.microsoftService ?? MicrosoftExcelSyncService.instance;

  // Google Sheets form state
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _tokenController = TextEditingController();
  final TextEditingController _gidController = TextEditingController();

  // Microsoft Excel / OneDrive form state
  final TextEditingController _excelPathController = TextEditingController();
  final TextEditingController _msClientIdController = TextEditingController();
  final TextEditingController _msTenantIdController = TextEditingController();
  final TextEditingController _msOneDriveUrlController =
      TextEditingController();
  final TextEditingController _excelSheetNameController =
      TextEditingController();

  SyncConfig _config = const SyncConfig();
  bool _configLoaded = false;

  bool _isEditingConnection = false;
  bool _obscureToken = true;
  bool _isTestingConnection = false;
  SheetPingResult? _pingResult;
  String? _connectionError;

  bool _isEditingMicrosoft = false;
  ExcelSourceMode _excelModeDraft = ExcelSourceMode.localFile;
  bool _isSigningInMicrosoft = false;
  bool _isTestingMicrosoft = false;
  ExcelPingResult? _excelPingResult;
  List<String> _detectedExcelSheets = const [];
  String? _microsoftError;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    _gidController.dispose();
    _excelPathController.dispose();
    _msClientIdController.dispose();
    _msTenantIdController.dispose();
    _msOneDriveUrlController.dispose();
    _excelSheetNameController.dispose();
    super.dispose();
  }

  void _syncMicrosoftControllersFromConfig(MicrosoftExcelConfig ms) {
    _excelModeDraft = ms.mode;
    _excelPathController.text = ms.localFilePath;
    _msClientIdController.text = ms.clientId;
    _msTenantIdController.text = ms.tenantId;
    _msOneDriveUrlController.text = ms.oneDriveFileUrl;
    _excelSheetNameController.text = ms.sheetName;
  }

  Future<void> _loadConfig() async {
    final loaded = await _store.loadConfig();
    if (!mounted) return;
    setState(() {
      _config = loaded;
      _urlController.text = loaded.webAppUrl;
      _tokenController.text = loaded.token;
      _gidController.text = loaded.sheetGid.toString();
      _syncMicrosoftControllersFromConfig(loaded.microsoftExcel);
      _configLoaded = true;
    });
  }

  void _startEditingConnection() {
    setState(() {
      _urlController.text = _config.webAppUrl;
      _tokenController.text = _config.token;
      _gidController.text = _config.sheetGid.toString();
      _connectionError = null;
      _isEditingConnection = true;
    });
  }

  void _cancelEditingConnection() {
    setState(() {
      _urlController.text = _config.webAppUrl;
      _tokenController.text = _config.token;
      _gidController.text = _config.sheetGid.toString();
      _connectionError = null;
      _isEditingConnection = false;
    });
  }

  void _startEditingMicrosoft() {
    setState(() {
      _syncMicrosoftControllersFromConfig(_config.microsoftExcel);
      _microsoftError = null;
      _isEditingMicrosoft = true;
    });
  }

  void _cancelEditingMicrosoft() {
    setState(() {
      _syncMicrosoftControllersFromConfig(_config.microsoftExcel);
      _microsoftError = null;
      _isEditingMicrosoft = false;
    });
  }

  SyncConfig _readConfigFromInputs() {
    final gid = int.tryParse(_gidController.text.trim()) ??
        SyncConfig.defaultSheetGid;
    return _config.copyWith(
      webAppUrl: _urlController.text.trim(),
      token: _tokenController.text.trim(),
      sheetGid: gid,
    );
  }

  MicrosoftExcelConfig _readMicrosoftFromInputs() {
    final tenant = _msTenantIdController.text.trim();
    return _config.microsoftExcel.copyWith(
      mode: _excelModeDraft,
      localFilePath: _excelPathController.text.trim(),
      clientId: _msClientIdController.text.trim(),
      tenantId: tenant.isEmpty ? 'common' : tenant,
      oneDriveFileUrl: _msOneDriveUrlController.text.trim(),
      sheetName: _excelSheetNameController.text.trim(),
    );
  }

  Future<void> _saveAndTestConnection() async {
    final updated = _readConfigFromInputs();
    setState(() {
      _isTestingConnection = true;
      _connectionError = null;
      _pingResult = null;
    });

    try {
      await _store.saveConfig(updated);
      _config = updated;

      if (!updated.isConfigured) {
        throw const FormatException(
          'Wklej link do Web App z Google Apps Script (zaczynający się od https://).',
        );
      }

      final ping = await _sync.testConnection(updated);
      if (!mounted) return;
      setState(() {
        _pingResult = ping;
        _isEditingConnection = false;
      });
      _showSnack(
        'Połączono z arkuszem „${ping.sheetName}” (${ping.rowCount} wierszy).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connectionError = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted) setState(() => _isTestingConnection = false);
    }
  }

  Future<void> _clearConnection() async {
    final cleared = _config.copyWith(webAppUrl: '', token: '');
    await _store.saveConfig(cleared);
    if (!mounted) return;
    setState(() {
      _config = cleared;
      _urlController.clear();
      _tokenController.clear();
      _pingResult = null;
      _connectionError = null;
      _isEditingConnection = false;
    });
    _showSnack('Wylogowano z Arkusza Google.');
  }

  Future<void> _pickLocalExcelFile() async {
    try {
      final path = await _microsoft.pickLocalExcelFile();
      if (path == null || !mounted) return;
      _excelPathController.text = path;
      setState(() => _microsoftError = null);

      try {
        final sheets = await _microsoft.listLocalSheets(path);
        if (!mounted) return;
        setState(() => _detectedExcelSheets = sheets);
      } catch (_) {
        // Non-fatal; testConnection will validate when user saves.
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _microsoftError = e.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  Future<void> _signInMicrosoft365() async {
    final draft = _readMicrosoftFromInputs();
    setState(() {
      _isSigningInMicrosoft = true;
      _microsoftError = null;
    });

    try {
      final signedIn = await _microsoft.signInMicrosoft365(draft);
      final updated = _config.copyWith(microsoftExcel: signedIn);
      await _store.saveConfig(updated);
      if (!mounted) return;
      setState(() {
        _config = updated;
        _syncMicrosoftControllersFromConfig(signedIn);
      });
      _showSnack(
        signedIn.accountEmail.isNotEmpty
            ? 'Zalogowano do Microsoft 365 jako ${signedIn.accountEmail}.'
            : 'Zalogowano do Microsoft 365.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _microsoftError = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted) setState(() => _isSigningInMicrosoft = false);
    }
  }

  Future<void> _saveAndTestMicrosoft() async {
    final draft = _readMicrosoftFromInputs();
    setState(() {
      _isTestingMicrosoft = true;
      _microsoftError = null;
      _excelPingResult = null;
    });

    try {
      final updated = _config.copyWith(microsoftExcel: draft);
      await _store.saveConfig(updated);
      _config = updated;

      if (draft.mode == ExcelSourceMode.localFile &&
          draft.localFilePath.trim().isEmpty) {
        throw const FormatException('Wybierz plik Excel (.xlsx).');
      }
      if (draft.mode == ExcelSourceMode.microsoft365) {
        if (draft.clientId.trim().isEmpty) {
          throw const FormatException('Podaj Client ID aplikacji Microsoft.');
        }
        if (!draft.isSignedInToMicrosoft) {
          throw const FormatException(
            'Najpierw kliknij „Zaloguj przez Microsoft”.',
          );
        }
        if (draft.oneDriveFileUrl.trim().isEmpty) {
          throw const FormatException(
            'Wklej link do pliku OneDrive / SharePoint lub ścieżkę w OneDrive.',
          );
        }
      }

      final result = await _microsoft.testConnection(draft);
      final persisted = _config.copyWith(microsoftExcel: result.updatedConfig);
      await _store.saveConfig(persisted);
      if (!mounted) return;
      setState(() {
        _config = persisted;
        _excelPingResult = result.ping;
        _detectedExcelSheets = result.ping.availableSheets;
        _isEditingMicrosoft = false;
      });
      _showSnack(
        'Połączono z Excel „${result.ping.sheetName}” (${result.ping.rowCount} wierszy, tylko odczyt).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _microsoftError = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted) setState(() => _isTestingMicrosoft = false);
    }
  }

  Future<void> _clearMicrosoftConnection() async {
    final cleared = _config.copyWith(
      microsoftExcel: const MicrosoftExcelConfig(),
    );
    await _store.saveConfig(cleared);
    if (!mounted) return;
    setState(() {
      _config = cleared;
      _syncMicrosoftControllersFromConfig(cleared.microsoftExcel);
      _excelPingResult = null;
      _detectedExcelSheets = const [];
      _microsoftError = null;
      _isEditingMicrosoft = false;
    });
    _showSnack('Wylogowano z Microsoft Excel / OneDrive.');
  }

  Future<void> _openSetupWizard() async {
    await showDialog<void>(
      context: context,
      builder: (context) => GoogleSheetsSetupWizardDialog(
        spreadsheetUrl: _config.spreadsheetUrl,
      ),
    );
  }

  Future<void> _openMicrosoftSetupWizard() async {
    await showDialog<void>(
      context: context,
      builder: (context) => const MicrosoftExcelSetupWizardDialog(),
    );
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Page header
                    Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.settings_rounded,
                            color: scheme.onPrimaryContainer,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ustawienia',
                                style: textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Wygląd aplikacji oraz połączenia z Google Sheets i Excel / OneDrive',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),

                    // Section 1: Theme & accent color
                    _buildThemeSection(scheme, textTheme),
                    const SizedBox(height: 18),

                    // Section 2: Google Sheets login / connection
                    _buildGoogleSheetsSection(scheme, textTheme),
                    const SizedBox(height: 18),

                    // Section 3: Microsoft Excel / OneDrive (read-only)
                    _buildMicrosoftExcelSection(scheme, textTheme),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildThemeSection(ColorScheme scheme, TextTheme textTheme) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.palette_outlined, color: scheme.primary, size: 22),
                const SizedBox(width: 10),
                Text('Motyw i wygląd', style: textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Wybierz tryb jasny lub ciemny oraz kolor przewodni interfejsu.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),

            // Light / Dark mode selector
            Text(
              'Tryb wyświetlania',
              style: textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  label: Text('Jasny'),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
                  label: Text('Ciemny'),
                ),
              ],
              selected: {_settings.themeMode},
              onSelectionChanged: (selection) {
                _settings.setThemeMode(selection.first);
              },
            ),
            const SizedBox(height: 22),

            // Color presets
            Text(
              'Kolor przewodni',
              style: textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final preset in AppSettingsController.colorPresets)
                  _ColorPresetTile(
                    preset: preset,
                    selected:
                        _settings.seedColor.toARGB32() == preset.color.toARGB32(),
                    onTap: () => _settings.setSeedColor(preset.color),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGoogleSheetsSection(ColorScheme scheme, TextTheme textTheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final isConnected = _pingResult != null;
    final isLoggedIn = _config.isConfigured;

    final statusGreenBg =
        isDark ? const Color(0xFF144722) : const Color(0xFF9DE2AC);
    final statusGreenFg =
        isDark ? const Color(0xFFB5F0C1) : const Color(0xFF063815);
    final statusWarnBg =
        isDark ? const Color(0xFF4D3B00) : const Color(0xFFFFF3C4);
    final statusWarnFg =
        isDark ? const Color(0xFFFFDF8E) : const Color(0xFF3E2D00);

    final badgeBg = isLoggedIn ? statusGreenBg : statusWarnBg;
    final badgeFg = isLoggedIn ? statusGreenFg : statusWarnFg;
    final badgeText = isConnected
        ? 'Połączono: ${_pingResult!.sheetName}'
        : (isLoggedIn ? 'Zalogowano' : 'Niezalogowano');

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: !_configLoaded
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Icon(
                              Icons.cloud_sync_outlined,
                              color: scheme.primary,
                              size: 22,
                            ),
                            Text(
                              'Połączenie z Arkuszem Google',
                              style: textTheme.titleMedium,
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                badgeText,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: badgeFg,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!isLoggedIn || _isEditingConnection)
                          OutlinedButton.icon(
                            onPressed: _openSetupWizard,
                            icon:
                                const Icon(Icons.menu_book_outlined, size: 18),
                            label: const Text('Instrukcja i skrypt'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Collapsed view: simple status + clear actions, no raw URL/token clutter
                  if (!_isEditingConnection)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: isLoggedIn
                                  ? statusGreenBg.withValues(alpha: 0.65)
                                  : statusWarnBg.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              isLoggedIn
                                  ? Icons.check_circle_outline
                                  : Icons.cloud_off_outlined,
                              color: isLoggedIn ? statusGreenFg : statusWarnFg,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isLoggedIn
                                      ? (isConnected
                                          ? 'Połączono z arkuszem „${_pingResult!.sheetName}”'
                                          : 'Jesteś zalogowany do Arkusza Google')
                                      : 'Nie jesteś zalogowany',
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isLoggedIn
                                      ? 'Możesz synchronizować dane na stronie „Arkusz”.'
                                      : 'Podłącz swój arkusz, aby importować i eksportować auta.',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (isLoggedIn) ...[
                                FilledButton.tonalIcon(
                                  onPressed: _startEditingConnection,
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Zmień arkusz'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _clearConnection,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: scheme.error,
                                    side: BorderSide(
                                      color: scheme.error.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.logout_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Wyloguj'),
                                ),
                              ] else
                                FilledButton.icon(
                                  onPressed: _startEditingConnection,
                                  icon: const Icon(Icons.link, size: 18),
                                  label: const Text('Połącz arkusz'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else ...[
                    // Expanded edit form: shown only after clicking Połącz arkusz / Zmień arkusz
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final urlField = TextField(
                          controller: _urlController,
                          decoration: const InputDecoration(
                            labelText: 'Link Web App (Google Apps Script)',
                            hintText: 'https://script.google.com/macros/s/.../exec',
                            prefixIcon: Icon(Icons.link),
                          ),
                        );
                        final gidField = TextField(
                          controller: _gidController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'ID zakładki (gid)',
                            hintText: '1200400097',
                            prefixIcon: Icon(Icons.tab_outlined),
                          ),
                        );
                        final tokenField = TextField(
                          controller: _tokenController,
                          obscureText: _obscureToken,
                          decoration: InputDecoration(
                            labelText: 'Token (opcjonalnie)',
                            hintText: 'Jeśli ustawiony w Code.gs',
                            prefixIcon: const Icon(Icons.key_outlined),
                            suffixIcon: IconButton(
                              tooltip: _obscureToken ? 'Pokaż' : 'Ukryj',
                              onPressed: () => setState(
                                () => _obscureToken = !_obscureToken,
                              ),
                              icon: Icon(
                                _obscureToken
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        );

                        if (constraints.maxWidth >= 720) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: urlField),
                              const SizedBox(width: 12),
                              Expanded(flex: 2, child: gidField),
                              const SizedBox(width: 12),
                              Expanded(flex: 2, child: tokenField),
                            ],
                          );
                        }

                        return Column(
                          children: [
                            urlField,
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: gidField),
                                const SizedBox(width: 12),
                                Expanded(child: tokenField),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    if (_connectionError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _connectionError!,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: _isTestingConnection
                              ? null
                              : _saveAndTestConnection,
                          icon: _isTestingConnection
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.check_circle_outline,
                                  size: 18,
                                ),
                          label: Text(
                            _isTestingConnection
                                ? 'Sprawdzanie...'
                                : 'Zapisz i sprawdź',
                          ),
                        ),
                        TextButton(
                          onPressed: _isTestingConnection
                              ? null
                              : _cancelEditingConnection,
                          child: const Text('Anuluj'),
                        ),
                        if (isLoggedIn)
                          TextButton.icon(
                            onPressed:
                                _isTestingConnection ? null : _clearConnection,
                            icon: Icon(
                              Icons.logout_rounded,
                              size: 18,
                              color: scheme.error,
                            ),
                            label: Text(
                              'Wyloguj',
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _buildMicrosoftExcelSection(ColorScheme scheme, TextTheme textTheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final ms = _config.microsoftExcel;
    final isConfigured = ms.isConfigured;
    final hasAnyAuth = isConfigured || ms.isSignedInToMicrosoft;

    final statusGreenBg =
        isDark ? const Color(0xFF144722) : const Color(0xFF9DE2AC);
    final statusGreenFg =
        isDark ? const Color(0xFFB5F0C1) : const Color(0xFF063815);
    final statusWarnBg = isDark
        ? const Color(0xFF4D3B00).withValues(alpha: 0.65)
        : const Color(0xFFFFF3C4);
    final statusWarnFg =
        isDark ? const Color(0xFFFFDF8E) : const Color(0xFF3E2D00);

    final badgeBg = isConfigured ? statusGreenBg : statusWarnBg;
    final badgeFg = isConfigured ? statusGreenFg : statusWarnFg;
    final badgeText = !isConfigured
        ? 'Niepołączono'
        : (_excelPingResult != null
            ? 'Połączono: ${_excelPingResult!.sheetName}'
            : 'Połączono');

    final busy = _isTestingMicrosoft || _isSigningInMicrosoft;

    final modeSummary = ms.mode == ExcelSourceMode.microsoft365
        ? (ms.accountEmail.isNotEmpty
            ? 'Microsoft 365 (${ms.accountEmail}) • tylko odczyt'
            : 'Microsoft 365 (chmura) • tylko odczyt')
        : '${ms.displayLabel} • tylko odczyt';

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: !_configLoaded
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Icon(
                              Icons.table_view_rounded,
                              color: scheme.primary,
                              size: 22,
                            ),
                            Text(
                              'Microsoft Excel / OneDrive',
                              style: textTheme.titleMedium,
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Tylko odczyt',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                badgeText,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: badgeFg,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!isConfigured || _isEditingMicrosoft)
                          OutlinedButton.icon(
                            onPressed: _openMicrosoftSetupWizard,
                            icon:
                                const Icon(Icons.menu_book_outlined, size: 18),
                            label: const Text('Instrukcja'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Collapsed summary view: hides paths, tokens and client IDs until user expands
                  if (!_isEditingMicrosoft)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: isConfigured
                                  ? statusGreenBg.withValues(alpha: 0.65)
                                  : statusWarnBg.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              isConfigured
                                  ? Icons.check_circle_outline
                                  : Icons.description_outlined,
                              color:
                                  isConfigured ? statusGreenFg : statusWarnFg,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isConfigured
                                      ? 'Połączono z arkuszem Excel'
                                      : 'Niepołączono z arkuszem Excel',
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isConfigured
                                      ? modeSummary
                                      : 'Podłącz plik .xlsx z folderu OneDrive lub zaloguj przez Microsoft 365 (bez zapisu do pliku).',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (isConfigured) ...[
                                OutlinedButton.icon(
                                  onPressed: _startEditingMicrosoft,
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 18),
                                  label: const Text('Zmień źródło'),
                                ),
                                TextButton.icon(
                                  onPressed: _clearMicrosoftConnection,
                                  icon: Icon(
                                    Icons.logout_rounded,
                                    size: 18,
                                    color: scheme.error,
                                  ),
                                  label: Text(
                                    'Wyloguj',
                                    style: TextStyle(color: scheme.error),
                                  ),
                                ),
                              ] else
                                FilledButton.icon(
                                  onPressed: _startEditingMicrosoft,
                                  icon: const Icon(Icons.login_rounded,
                                      size: 18),
                                  label: const Text('Połącz Excel / OneDrive'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else ...[
                    // Expanded edit form: choose local file (incl. OneDrive folder) or Microsoft 365 cloud
                    SegmentedButton<ExcelSourceMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ExcelSourceMode.localFile,
                          icon: Icon(Icons.folder_open_outlined),
                          label: Text('Plik na dysku / OneDrive'),
                        ),
                        ButtonSegment(
                          value: ExcelSourceMode.microsoft365,
                          icon: Icon(Icons.cloud_outlined),
                          label: Text('Microsoft 365 (chmura)'),
                        ),
                      ],
                      selected: {_excelModeDraft},
                      onSelectionChanged: busy
                          ? null
                          : (selected) {
                              setState(() {
                                _excelModeDraft = selected.first;
                                _microsoftError = null;
                              });
                            },
                    ),
                    const SizedBox(height: 14),

                    if (_excelModeDraft == ExcelSourceMode.localFile) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _excelPathController,
                              decoration: const InputDecoration(
                                labelText: 'Ścieżka do pliku Excel (.xlsx)',
                                hintText:
                                    r'C:\Users\...\OneDrive\Rozliczenia.xlsx',
                                prefixIcon: Icon(Icons.insert_drive_file_outlined),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: FilledButton.tonalIcon(
                              onPressed: busy ? null : _pickLocalExcelFile,
                              icon:
                                  const Icon(Icons.folder_open_rounded, size: 18),
                              label: const Text('Wybierz plik'),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final clientField = TextField(
                            controller: _msClientIdController,
                            decoration: const InputDecoration(
                              labelText: 'Application (Client) ID',
                              hintText: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx',
                              prefixIcon: Icon(Icons.badge_outlined),
                            ),
                          );
                          final tenantField = TextField(
                            controller: _msTenantIdController,
                            decoration: const InputDecoration(
                              labelText: 'Tenant ID',
                              hintText: 'common lub ID organizacji',
                              prefixIcon: Icon(Icons.domain_outlined),
                            ),
                          );

                          if (constraints.maxWidth >= 640) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: clientField),
                                const SizedBox(width: 12),
                                Expanded(flex: 2, child: tenantField),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              clientField,
                              const SizedBox(height: 12),
                              tenantField,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _msOneDriveUrlController,
                        decoration: const InputDecoration(
                          labelText:
                              'Link udostępniania OneDrive / SharePoint lub ścieżka',
                          hintText:
                              'https://...sharepoint.com/... albo Dokumenty/Rozliczenia.xlsx',
                          prefixIcon: Icon(Icons.link_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(alpha: 0.65),
                          ),
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    ms.isSignedInToMicrosoft
                                        ? Icons.verified_user_outlined
                                        : Icons.person_outline,
                                    size: 18,
                                    color: ms.isSignedInToMicrosoft
                                        ? statusGreenFg
                                        : scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    ms.isSignedInToMicrosoft
                                        ? (ms.accountEmail.isNotEmpty
                                            ? 'Zalogowano: ${ms.accountEmail}'
                                            : 'Zalogowano do Microsoft 365')
                                        : 'Niezalogowano do konta Microsoft (uprawnienia: Files.Read)',
                                    style: textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              FilledButton.tonalIcon(
                                onPressed: busy ? null : _signInMicrosoft365,
                                icon: _isSigningInMicrosoft
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.login_rounded, size: 18),
                                label: Text(
                                  _isSigningInMicrosoft
                                      ? 'Logowanie...'
                                      : (ms.isSignedInToMicrosoft
                                          ? 'Zaloguj ponownie'
                                          : 'Zaloguj przez Microsoft'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),
                    TextField(
                      controller: _excelSheetNameController,
                      decoration: const InputDecoration(
                        labelText: 'Nazwa zakładki (opcjonalnie)',
                        hintText: 'Zostaw puste — auto-wykrywanie zakładki z NR AUTA',
                        prefixIcon: Icon(Icons.tab_outlined),
                      ),
                    ),

                    if (_detectedExcelSheets.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final sheet in _detectedExcelSheets)
                            ActionChip(
                              label: Text(sheet),
                              onPressed: () {
                                setState(() {
                                  _excelSheetNameController.text = sheet;
                                });
                              },
                            ),
                        ],
                      ),
                    ],

                    if (_microsoftError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _microsoftError!,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: busy ? null : _saveAndTestMicrosoft,
                          icon: _isTestingMicrosoft
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.check_circle_outline,
                                  size: 18,
                                ),
                          label: Text(
                            _isTestingMicrosoft
                                ? 'Sprawdzanie...'
                                : 'Zapisz i sprawdź',
                          ),
                        ),
                        TextButton(
                          onPressed: busy ? null : _cancelEditingMicrosoft,
                          child: const Text('Anuluj'),
                        ),
                        if (hasAnyAuth)
                          TextButton.icon(
                            onPressed: busy ? null : _clearMicrosoftConnection,
                            icon: Icon(
                              Icons.logout_rounded,
                              size: 18,
                              color: scheme.error,
                            ),
                            label: Text(
                              'Wyloguj',
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _ColorPresetTile extends StatelessWidget {
  const _ColorPresetTile({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AppThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: preset.name,
      child: Material(
        color: selected
            ? scheme.primaryContainer.withValues(alpha: 0.75)
            : scheme.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? scheme.primary
                    : scheme.outlineVariant.withValues(alpha: 0.65),
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: preset.color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.4),
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: selected
                      ? const Icon(
                          Icons.check,
                          size: 15,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 8),
                Text(
                  preset.name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected
                        ? scheme.onPrimaryContainer
                        : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
