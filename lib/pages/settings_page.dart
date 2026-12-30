import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../dialogs/app_update_dialog.dart';
import '../dialogs/google_sheets_setup_wizard_dialog.dart';
import '../dialogs/microsoft_excel_setup_wizard_dialog.dart';
import '../dialogs/settings_transfer_dialogs.dart';
import '../dialogs/sledzik_settings_dialog.dart';
import '../dialogs/sync_dialogs.dart';
import '../models/season.dart';
import '../models/sledzik.dart';
import '../services/app_update_service.dart';
import '../services/database_backup_service.dart';
import '../services/database_config_store.dart';
import '../services/database_service.dart';
import '../services/desktop_file_dialog_service.dart';
import '../services/google_sheets_sync_service.dart';
import '../services/imap_client.dart';
import '../services/microsoft_excel_sync_service.dart';
import '../services/settings_bundle_service.dart';
import '../services/sledzik_store.dart';
import '../services/symfonia_pz_service.dart';
import '../services/sync_config_store.dart';
import '../services/windows_odbc_helper.dart';
import '../state/app_settings.dart';
import '../state/pz_list_repository.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../widgets/expressive.dart';

/// Application settings screen: theme customization (light/dark + accent color),
/// Google Sheets / Excel connections, MySQL database credentials, Symfonia ODBC,
/// and single-file configuration export/import.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.settingsController,
    this.configStore,
    this.syncService,
    this.microsoftService,
    this.databaseConfigStore,
    this.symfoniaService,
    this.sledzikStore,
    this.sledzikImapClient,
    this.backupService,
    this.updateService,
    this.dbConnectionTester,
    this.symfoniaConnectionTester,
    this.onDatabaseSaved,
    this.onSymfoniaSaved,
    this.pickExportFilePath,
    this.pickImportFilePath,
    this.pickBackupExportFilePath,
    this.onSeasonChanged,
  });

  final AppSettingsController? settingsController;
  final SyncConfigStore? configStore;
  final GoogleSheetsSyncService? syncService;
  final MicrosoftExcelSyncService? microsoftService;
  final DatabaseConfigStore? databaseConfigStore;
  final SymfoniaPzService? symfoniaService;
  final SledzikStore? sledzikStore;
  final SledzikImapClient? sledzikImapClient;
  final DatabaseBackupService? backupService;
  final AppUpdateService? updateService;
  final Future<void> Function(DatabaseConfig config)? dbConnectionTester;
  final Future<void> Function(SymfoniaOdbcConfig config)?
      symfoniaConnectionTester;
  final Future<void> Function()? onDatabaseSaved;
  final Future<void> Function(SymfoniaOdbcConfig config)? onSymfoniaSaved;
  final Future<String?> Function()? pickExportFilePath;
  final Future<String?> Function()? pickImportFilePath;
  final Future<String?> Function(String extension)? pickBackupExportFilePath;
  final Future<void> Function(String season)? onSeasonChanged;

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
  DatabaseConfigStore get _dbStore =>
      widget.databaseConfigStore ?? DatabaseConfigStore.instance;
  SymfoniaPzService get _symfonia =>
      widget.symfoniaService ?? SymfoniaPzService.instance;
  SledzikStore get _sledzikStore =>
      widget.sledzikStore ?? SledzikStore.instance;
  SledzikImapClient get _sledzikImapClient =>
      widget.sledzikImapClient ?? const DartImapClient();
  DatabaseBackupService get _backupService =>
      widget.backupService ?? DatabaseBackupService.instance;
  AppUpdateService get _updateService =>
      widget.updateService ?? AppUpdateService.instance;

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

  // MySQL database form state
  final TextEditingController _dbHostController = TextEditingController();
  final TextEditingController _dbPortController = TextEditingController();
  final TextEditingController _dbNameController = TextEditingController();
  final TextEditingController _dbUserController = TextEditingController();
  final TextEditingController _dbPasswordController = TextEditingController();

  // Symfonia ODBC form state
  final TextEditingController _symServerController = TextEditingController();
  final TextEditingController _symDatabaseController = TextEditingController();
  final TextEditingController _symDsnController = TextEditingController();
  final TextEditingController _symUserController = TextEditingController();
  final TextEditingController _symPasswordController = TextEditingController();
  final TextEditingController _symDriverController = TextEditingController();

  bool _isTransferringSettings = false;
  bool _isBusyBackup = false;
  BackupSnapshotMeta? _latestBackup;
  int _autoBackupCount = 0;
  bool _isSwitchingSeason = false;
  late String _lastKnownSeason;

  SyncConfig _config = const SyncConfig();
  bool _configLoaded = false;

  DatabaseConfig _dbConfig = const DatabaseConfig();
  bool _dbLoaded = false;
  bool _isEditingDatabase = false;
  bool _obscureDbPassword = true;
  bool _isTestingDatabase = false;
  bool _dbTestPassed = false;
  String? _databaseError;

  SymfoniaOdbcConfig _symfoniaConfig = const SymfoniaOdbcConfig();
  bool _symfoniaLoaded = false;
  bool _isEditingSymfonia = false;
  bool _obscureSymPassword = true;
  bool _isTestingSymfonia = false;
  bool _symfoniaTestPassed = false;
  String? _symfoniaError;

  SledzikConfig _sledzikConfig = SledzikConfig.defaults();
  bool _sledzikLoaded = false;
  bool _isTestingSledzik = false;
  bool _sledzikTestPassed = false;
  String? _sledzikError;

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
    _lastKnownSeason = _settings.activeSeason;
    _settings.addListener(_onExternalSettingsChanged);
    _store.addListener(_onExternalSyncConfigChanged);
    _dbStore.addListener(_onExternalDbConfigChanged);
    _sledzikStore.addListener(_onExternalSledzikChanged);
    _backupService.addListener(_refreshBackupMeta);
    _updateService.addListener(_onExternalUpdateStateChanged);
    if (widget.symfoniaService == null) {
      PzListRepository.instance.addListener(_onExternalSymfoniaChanged);
    }
    _loadConfig();
    _refreshBackupMeta();
    _updateService.loadPreferences();
  }

  void _onExternalUpdateStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _settings.removeListener(_onExternalSettingsChanged);
    _store.removeListener(_onExternalSyncConfigChanged);
    _dbStore.removeListener(_onExternalDbConfigChanged);
    _sledzikStore.removeListener(_onExternalSledzikChanged);
    _backupService.removeListener(_refreshBackupMeta);
    _updateService.removeListener(_onExternalUpdateStateChanged);
    if (widget.symfoniaService == null) {
      PzListRepository.instance.removeListener(_onExternalSymfoniaChanged);
    }
    _urlController.dispose();
    _tokenController.dispose();
    _gidController.dispose();
    _excelPathController.dispose();
    _msClientIdController.dispose();
    _msTenantIdController.dispose();
    _msOneDriveUrlController.dispose();
    _excelSheetNameController.dispose();
    _dbHostController.dispose();
    _dbPortController.dispose();
    _dbNameController.dispose();
    _dbUserController.dispose();
    _dbPasswordController.dispose();
    _symServerController.dispose();
    _symDatabaseController.dispose();
    _symDsnController.dispose();
    _symUserController.dispose();
    _symPasswordController.dispose();
    _symDriverController.dispose();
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

  void _syncDbControllersFromConfig(DatabaseConfig db) {
    _dbHostController.text = db.host;
    _dbPortController.text = db.port.toString();
    _dbNameController.text = db.database;
    _dbUserController.text = db.user;
    _dbPasswordController.text = db.password;
  }

  void _syncSymfoniaControllersFromConfig(SymfoniaOdbcConfig sym) {
    _symServerController.text = sym.server;
    _symDatabaseController.text = sym.database;
    _symDsnController.text = sym.dsn;
    _symUserController.text = sym.username;
    _symPasswordController.text = sym.password;
    _symDriverController.text = sym.pathToDriver;
  }

  Future<void> _loadConfig() async {
    final activeSeason = _settings.activeSeason;
    final results = await Future.wait<Object>([
      _store.loadConfig(season: activeSeason),
      _dbStore.load(),
      _symfonia.loadConfig(),
      _sledzikStore.load(),
    ]);
    if (!mounted) return;
    final loaded = results[0] as SyncConfig;
    final dbLoaded = results[1] as DatabaseConfig;
    final symLoaded = results[2] as SymfoniaOdbcConfig;
    final sledzikLoaded = results[3] as SledzikConfig;
    setState(() {
      _lastKnownSeason = activeSeason;
      _config = loaded;
      _urlController.text = loaded.webAppUrl;
      _tokenController.text = loaded.token;
      _gidController.text = loaded.sheetGid.toString();
      _syncMicrosoftControllersFromConfig(loaded.microsoftExcel);
      _configLoaded = true;

      _dbConfig = dbLoaded;
      _syncDbControllersFromConfig(dbLoaded);
      _dbLoaded = true;

      _symfoniaConfig = symLoaded;
      _syncSymfoniaControllersFromConfig(symLoaded);
      _symfoniaLoaded = true;

      _sledzikConfig = sledzikLoaded;
      _sledzikLoaded = true;
    });
  }

  Future<void> _onExternalSettingsChanged() async {
    if (!mounted) return;
    final nextSeason = _settings.activeSeason;
    if (nextSeason == _lastKnownSeason) return;
    _lastKnownSeason = nextSeason;
    final loaded = await _store.loadConfig(season: nextSeason);
    if (!mounted) return;
    setState(() {
      _config = loaded;
      _configLoaded = true;
      _isEditingConnection = false;
      _isEditingMicrosoft = false;
      _pingResult = null;
      _excelPingResult = null;
      _detectedExcelSheets = const [];
      _connectionError = null;
      _microsoftError = null;
      _urlController.text = loaded.webAppUrl;
      _tokenController.text = loaded.token;
      _gidController.text = loaded.sheetGid.toString();
      _syncMicrosoftControllersFromConfig(loaded.microsoftExcel);
    });
  }

  Future<void> _onExternalSyncConfigChanged() async {
    final loaded = await _store.loadConfig(season: _settings.activeSeason);
    if (!mounted) return;
    setState(() {
      _config = loaded;
      _configLoaded = true;
      if (!_isEditingConnection) {
        _urlController.text = loaded.webAppUrl;
        _tokenController.text = loaded.token;
        _gidController.text = loaded.sheetGid.toString();
      }
      if (!_isEditingMicrosoft) {
        _syncMicrosoftControllersFromConfig(loaded.microsoftExcel);
      }
    });
  }

  void _onExternalSledzikChanged() {
    if (!mounted) return;
    final updated = _sledzikStore.config;
    if (updated == _sledzikConfig) return;
    setState(() {
      _sledzikConfig = updated;
      _sledzikLoaded = true;
      _sledzikTestPassed = false;
      _sledzikError = null;
    });
  }

  Future<void> _testSavedSledzik() async {
    if (_isTestingSledzik || !_sledzikConfig.imap.isConfigured) return;
    setState(() {
      _isTestingSledzik = true;
      _sledzikError = null;
    });

    try {
      await _sledzikImapClient.testConnection(_sledzikConfig.imap);
      if (!mounted) return;
      setState(() => _sledzikTestPassed = true);
      _showSnack('Połączenie z pocztą IMAP działa poprawnie.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sledzikTestPassed = false;
        _sledzikError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTestingSledzik = false);
    }
  }

  Future<void> _openSledzikSettings() async {
    final saved = await showAppDialog<bool>(
      context: context,
      builder: (context) => SledzikSettingsDialog(
        storeOverride: _sledzikStore,
        imapClientOverride: _sledzikImapClient,
      ),
    );
    if (!mounted) return;
    setState(() {
      _sledzikConfig = _sledzikStore.config;
      _sledzikLoaded = true;
      if (saved == true) {
        _sledzikTestPassed = false;
        _sledzikError = null;
      }
    });
    if (saved == true) {
      _showSnack('Zapisano ustawienia Śledzika.');
    }
  }

  Future<void> _clearSledzikCredentials() async {
    final confirmed = await _confirmClearCredentials(
      title: 'Usunąć dane połączenia IMAP Śledzika?',
      message:
          'Zapisane dane logowania do konta IMAP zostaną usunięte z tego komputera. Reguły nadawców i lokalizacji pozostaną zachowane.',
      confirmLabel: 'Usuń',
    );
    if (!confirmed) return;
    try {
      await _sledzikStore.clearImapCredentials();
      if (!mounted) return;
      setState(() {
        _sledzikConfig = _sledzikStore.config;
        _sledzikLoaded = true;
        _sledzikTestPassed = false;
        _sledzikError = null;
      });
      _showSnack('Usunięto dane połączenia IMAP Śledzika.');
    } catch (e) {
      if (!mounted) return;
      _showSnack(
        'Nie udało się usunąć danych IMAP: ${AppFormatters.cleanErrorMessage(e)}',
      );
    }
  }

  void _onExternalDbConfigChanged() {
    if (!mounted) return;
    final current = _dbStore.current;
    setState(() {
      _dbConfig = current;
      _dbLoaded = true;
      if (!_isEditingDatabase) {
        _syncDbControllersFromConfig(current);
      }
    });
  }

  void _onExternalSymfoniaChanged() {
    if (!mounted) return;
    final updated = PzListRepository.instance.config;
    if (updated == _symfoniaConfig) return;
    setState(() {
      _symfoniaConfig = updated;
      _symfoniaLoaded = true;
      if (!_isEditingSymfonia) {
        _syncSymfoniaControllersFromConfig(updated);
      }
    });
  }

  Future<bool> _confirmClearCredentials({
    required String title,
    required String message,
    String confirmLabel = 'Usuń',
  }) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ExpressiveDialogHeader(
          icon: Icons.warning_amber_rounded,
          title: title,
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 420,
          scrollable: true,
          child: Text(message),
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
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed == true;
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
      if (!updated.isConfigured) {
        throw const FormatException(
          'Wklej link do Web App z Google Apps Script (zaczynający się od https://).',
        );
      }

      final ping = await _sync.testConnection(updated);
      await _store.saveConfig(updated, season: _settings.activeSeason);
      if (!mounted) return;
      setState(() {
        _config = updated;
        _pingResult = ping;
        _isEditingConnection = false;
      });
      _showSnack(
        'Połączono z arkuszem „${ping.sheetName}” (${ping.rowCount} wierszy).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connectionError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTestingConnection = false);
    }
  }

  Future<void> _testSavedGoogleConnection() async {
    if (_isTestingConnection || !_config.isConfigured) return;
    setState(() {
      _isTestingConnection = true;
      _connectionError = null;
    });

    try {
      final ping = await _sync.testConnection(_config);
      if (!mounted) return;
      setState(() => _pingResult = ping);
      _showSnack(
        'Połączono z arkuszem „${ping.sheetName}” (${ping.rowCount} wierszy).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connectionError = AppFormatters.cleanErrorMessage(e);
        _pingResult = null;
      });
    } finally {
      if (mounted) setState(() => _isTestingConnection = false);
    }
  }

  Future<void> _clearConnection() async {
    final confirmed = await _confirmClearCredentials(
      title: 'Wylogować z Arkusza Google?',
      message:
          'Zapisany link Web App oraz token dostępu zostaną usunięte z tego komputera.',
      confirmLabel: 'Wyloguj',
    );
    if (!confirmed || !mounted) return;

    final cleared = _config.copyWith(webAppUrl: '', token: '');
    await _store.saveConfig(cleared, season: _settings.activeSeason);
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
      await _store.saveConfig(updated, season: _settings.activeSeason);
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
      await _store.saveConfig(persisted, season: _settings.activeSeason);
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
        _microsoftError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTestingMicrosoft = false);
    }
  }

  Future<void> _testSavedMicrosoftConnection() async {
    final ms = _config.microsoftExcel;
    if (_isTestingMicrosoft || !ms.isConfigured) return;
    setState(() {
      _isTestingMicrosoft = true;
      _microsoftError = null;
    });

    try {
      final result = await _microsoft.testConnection(ms);
      final persisted = _config.copyWith(microsoftExcel: result.updatedConfig);
      await _store.saveConfig(persisted, season: _settings.activeSeason);
      if (!mounted) return;
      setState(() {
        _config = persisted;
        _excelPingResult = result.ping;
        _detectedExcelSheets = result.ping.availableSheets;
      });
      _showSnack(
        'Połączono z Excel „${result.ping.sheetName}” (${result.ping.rowCount} wierszy, tylko odczyt).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _microsoftError = AppFormatters.cleanErrorMessage(e);
        _excelPingResult = null;
      });
    } finally {
      if (mounted) setState(() => _isTestingMicrosoft = false);
    }
  }

  Future<void> _clearMicrosoftConnection() async {
    final confirmed = await _confirmClearCredentials(
      title: 'Wylogować z Microsoft Excel / OneDrive?',
      message:
          'Zapisana ścieżka pliku oraz dane logowania Microsoft 365 zostaną usunięte z tego komputera.',
      confirmLabel: 'Wyloguj',
    );
    if (!confirmed || !mounted) return;

    final cleared = _config.copyWith(
      microsoftExcel: const MicrosoftExcelConfig(),
    );
    await _store.saveConfig(cleared, season: _settings.activeSeason);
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

  void _startEditingDatabase() {
    setState(() {
      _syncDbControllersFromConfig(_dbConfig);
      _databaseError = null;
      _isEditingDatabase = true;
    });
  }

  void _cancelEditingDatabase() {
    setState(() {
      _syncDbControllersFromConfig(_dbConfig);
      _databaseError = null;
      _isEditingDatabase = false;
    });
  }

  DatabaseConfig _readDatabaseFromInputs() {
    final parsedPort = int.tryParse(_dbPortController.text.trim()) ??
        DatabaseConfig.defaultPort;
    return DatabaseConfig(
      host: _dbHostController.text.trim(),
      port: parsedPort,
      database: _dbNameController.text.trim(),
      user: _dbUserController.text.trim(),
      password: _dbPasswordController.text,
    );
  }

  Future<void> _testDatabaseConnection(DatabaseConfig config) async {
    final tester = widget.dbConnectionTester ?? DatabaseService.instance.testConnection;
    await tester(config);
  }

  Future<void> _saveAndTestDatabase() async {
    final draft = _readDatabaseFromInputs();
    setState(() {
      _isTestingDatabase = true;
      _databaseError = null;
      _dbTestPassed = false;
    });

    try {
      if (draft.host.isEmpty) {
        throw const FormatException('Podaj adres serwera MySQL (Host).');
      }
      if (draft.port <= 0 || draft.port > 65535) {
        throw const FormatException('Podaj poprawny numer portu (1–65535).');
      }
      if (draft.database.isEmpty) {
        throw const FormatException('Podaj nazwę bazy danych.');
      }
      if (draft.user.isEmpty) {
        throw const FormatException('Podaj nazwę użytkownika bazy danych.');
      }

      await _testDatabaseConnection(draft);
      await _dbStore.save(draft);
      DatabaseService.instance.resetSchemaCheck();

      if (widget.onDatabaseSaved != null) {
        await widget.onDatabaseSaved!();
      } else if (widget.databaseConfigStore == null) {
        // Trigger background refresh so data tabs connect immediately.
        TruckRepository.instance.loadTrucks(force: true);
      }

      if (!mounted) return;
      setState(() {
        _dbConfig = draft;
        _dbTestPassed = true;
        _isEditingDatabase = false;
      });
      _showSnack('Połączono z bazą MySQL i zapisano ustawienia.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _databaseError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTestingDatabase = false);
    }
  }

  Future<void> _testSavedDatabase() async {
    if (_isTestingDatabase || !_dbConfig.isConfigured) return;
    setState(() {
      _isTestingDatabase = true;
      _databaseError = null;
    });

    try {
      await _testDatabaseConnection(_dbConfig);
      if (!mounted) return;
      setState(() => _dbTestPassed = true);
      _showSnack('Połączenie z bazą MySQL działa poprawnie.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _dbTestPassed = false;
        _databaseError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTestingDatabase = false);
    }
  }

  Future<void> _clearDatabaseConfig() async {
    final confirmed = await _confirmClearCredentials(
      title: 'Usunąć dane połączenia MySQL?',
      message:
          'Zapisane dane logowania do głównej bazy danych MySQL zostaną usunięte z tego komputera.',
      confirmLabel: 'Usuń',
    );
    if (!confirmed || !mounted) return;

    await _dbStore.clear();
    DatabaseService.instance.resetSchemaCheck();
    if (!mounted) return;
    setState(() {
      _dbConfig = const DatabaseConfig();
      _syncDbControllersFromConfig(_dbConfig);
      _dbTestPassed = false;
      _databaseError = null;
      _isEditingDatabase = false;
    });
    _showSnack('Usunięto zapisane dane połączenia z bazą MySQL.');
  }

  void _startEditingSymfonia() {
    setState(() {
      _syncSymfoniaControllersFromConfig(_symfoniaConfig);
      _symfoniaError = null;
      _isEditingSymfonia = true;
    });
  }

  void _cancelEditingSymfonia() {
    setState(() {
      _syncSymfoniaControllersFromConfig(_symfoniaConfig);
      _symfoniaError = null;
      _isEditingSymfonia = false;
    });
  }

  SymfoniaOdbcConfig _readSymfoniaFromInputs() {
    return _symfoniaConfig.copyWith(
      server: _symServerController.text.trim(),
      database: _symDatabaseController.text.trim(),
      dsn: _symDsnController.text.trim(),
      username: _symUserController.text.trim(),
      password: _symPasswordController.text,
      pathToDriver: _symDriverController.text.trim(),
    );
  }

  void _fillSymfoniaFromWindowsDsn() {
    final dsnName = _symDsnController.text.trim().isNotEmpty
        ? _symDsnController.text.trim()
        : SymfoniaOdbcConfig.defaultDsn;
    final details = WindowsOdbcHelper.readDsnDetails(dsnName);
    if (details == null || !details.hasServerAndDatabase) {
      setState(() {
        _symfoniaError =
            'Nie znaleziono parametrów serwera dla DSN „$dsnName” w rejestrze Windows.';
      });
      return;
    }

    setState(() {
      _symDsnController.text = details.dsnName;
      _symServerController.text = details.server;
      _symDatabaseController.text = details.database;
      if (_symUserController.text.trim().isEmpty &&
          details.lastUser.isNotEmpty) {
        _symUserController.text = details.lastUser;
      }
      _symfoniaConfig = _symfoniaConfig.copyWith(
        odbcDriver: details.driverName,
        trustServerCertificate: details.trustServerCertificate,
      );
      _symfoniaError = null;
    });
    _showSnack(
      'Wczytano serwer i bazę danych z lokalnego DSN „${details.dsnName}”.',
    );
  }

  Future<void> _testSymfoniaConnection(SymfoniaOdbcConfig config) async {
    final tester = widget.symfoniaConnectionTester ?? _symfonia.testConnection;
    await tester(config);
  }

  Future<void> _saveAndTestSymfonia() async {
    final draft = _readSymfoniaFromInputs();
    setState(() {
      _isTestingSymfonia = true;
      _symfoniaError = null;
      _symfoniaTestPassed = false;
    });

    try {
      if (!draft.isValid) {
        throw const FormatException(
          'Podaj serwer i bazę danych lub nazwę źródła ODBC (DSN).',
        );
      }

      await _testSymfoniaConnection(draft);
      await _symfonia.saveConfig(draft);

      if (widget.onSymfoniaSaved != null) {
        await widget.onSymfoniaSaved!(draft);
      } else if (widget.symfoniaService == null) {
        PzListRepository.instance.updateConfigAndRefresh(draft);
      }

      if (!mounted) return;
      setState(() {
        _symfoniaConfig = draft;
        _symfoniaTestPassed = true;
        _isEditingSymfonia = false;
      });
      _showSnack(
        'Połączono z Symfonią (ODBC) i zapisano ustawienia z szyfrowaniem DPAPI.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _symfoniaError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTestingSymfonia = false);
    }
  }

  Future<void> _testSavedSymfonia() async {
    if (_isTestingSymfonia || !_symfoniaConfig.isValid) return;
    setState(() {
      _isTestingSymfonia = true;
      _symfoniaError = null;
    });

    try {
      await _testSymfoniaConnection(_symfoniaConfig);
      if (!mounted) return;
      setState(() => _symfoniaTestPassed = true);
      _showSnack('Połączenie z Symfonią (ODBC) działa poprawnie.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _symfoniaTestPassed = false;
        _symfoniaError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTestingSymfonia = false);
    }
  }

  Future<void> _clearSymfoniaConfig() async {
    final confirmed = await _confirmClearCredentials(
      title: 'Usunąć konfigurację Symfonia (ODBC)?',
      message:
          'Zapisane dane logowania ODBC oraz pamięć podręczna list PZ zostaną wyczyszczone.',
      confirmLabel: 'Usuń',
    );
    if (!confirmed || !mounted) return;

    await _symfonia.clearConfig();
    if (widget.onSymfoniaSaved == null && widget.symfoniaService == null) {
      PzListRepository.instance.clearConfigAndCache();
    }
    if (!mounted) return;
    const cleared = SymfoniaOdbcConfig(
      dsn: '',
      server: '',
      database: '',
      odbcDriver: '',
      username: '',
      password: '',
    );
    setState(() {
      _symfoniaConfig = cleared;
      _syncSymfoniaControllersFromConfig(cleared);
      _symfoniaTestPassed = false;
      _symfoniaError = null;
      _isEditingSymfonia = false;
    });
    _showSnack('Usunięto zapisane dane połączenia Symfonia (ODBC).');
  }

  Future<void> _exportSettingsToFile() async {
    if (_isTransferringSettings) return;
    setState(() => _isTransferringSettings = true);

    try {
      final bundle = await SettingsBundleService.collectCurrentBundle(
        databaseStore: _dbStore,
        symfoniaService: _symfonia,
        syncStore: _store,
        settingsController: _settings,
        sledzikStore: _sledzikStore,
      );

      if (!mounted) return;
      final options = await showAppDialog<SettingsExportOptions>(
        context: context,
        builder: (context) => SettingsExportDialog(bundle: bundle),
      );
      if (options == null || !mounted) return;

      final picker =
          widget.pickExportFilePath ?? SettingsBundleService.pickExportFilePath;
      final targetPath = await picker();
      if (targetPath == null || targetPath.trim().isEmpty || !mounted) return;

      final encoded = await SettingsBundleService.encodeBundleAsync(
        bundle,
        password: options.encryptWithPassword ? options.password : null,
      );
      final file = File(targetPath.trim());
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      file.writeAsStringSync(encoded);

      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : file.path;
      _showSnack('Wyeksportowano ustawienia do pliku „$fileName”.');
    } catch (e) {
      _showSnack('Nie udało się wyeksportować ustawień: ${AppFormatters.cleanErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => _isTransferringSettings = false);
    }
  }

  Future<void> _importSettingsFromFile() async {
    if (_isTransferringSettings) return;
    setState(() => _isTransferringSettings = true);

    try {
      final picker =
          widget.pickImportFilePath ?? SettingsBundleService.pickImportFilePath;
      final sourcePath = await picker();
      if (sourcePath == null || sourcePath.trim().isEmpty || !mounted) return;

      final file = File(sourcePath.trim());
      if (!file.existsSync()) {
        throw StateError('Wybrany plik nie istnieje.');
      }

      final rawContent = file.readAsStringSync();
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : file.path;

      if (!mounted) return;
      final bundle = await showAppDialog<SettingsBundle>(
        context: context,
        builder: (context) => SettingsImportDialog(
          rawContent: rawContent,
          fileName: fileName,
        ),
      );
      if (bundle == null || !mounted) return;

      final summary = await SettingsBundleService.applyBundle(
        bundle,
        databaseStore: _dbStore,
        symfoniaService: _symfonia,
        syncStore: _store,
        settingsController: _settings,
        sledzikStore: _sledzikStore,
      );

      if (summary.importedDatabase) {
        DatabaseService.instance.resetSchemaCheck();
        if (widget.onDatabaseSaved != null) {
          await widget.onDatabaseSaved!();
        } else if (widget.databaseConfigStore == null) {
          TruckRepository.instance.loadTrucks(force: true);
        }
      }

      if (summary.importedSymfonia && bundle.symfonia != null) {
        if (widget.onSymfoniaSaved != null) {
          await widget.onSymfoniaSaved!(bundle.symfonia!);
        } else if (widget.symfoniaService == null) {
          PzListRepository.instance.updateConfigAndRefresh(bundle.symfonia!);
        }
      }

      await _loadConfig();
      if (!mounted) return;

      _showSnack(
        Platform.isWindows
            ? 'Zaimportowano ustawienia i zabezpieczono je przez Windows DPAPI.'
            : 'Zaimportowano i zapisano ustawienia aplikacji.',
      );
    } catch (e) {
      _showSnack('Błąd importu ustawień: ${AppFormatters.cleanErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => _isTransferringSettings = false);
    }
  }

  Future<void> _showDatabaseQrDialog() async {
    if (_isTransferringSettings) return;
    final db = await _dbStore.load();
    final sledzik = await _sledzikStore.load();
    if (!mounted) return;
    if (!db.isConfigured) {
      _showSnack(
        'Najpierw skonfiguruj połączenie z główną bazą danych MySQL.',
      );
      return;
    }
    await showAppDialog<void>(
      context: context,
      builder: (context) => DatabaseQrExportDialog(
        config: db,
        imapConfig: sledzik.imap.isConfigured ? sledzik.imap : null,
        activeSeason: _settings.activeSeason,
        availableSeasons: _settings.availableSeasons,
      ),
    );
  }

  Future<void> _switchSeason(String season) async {
    if (_isSwitchingSeason) return;
    final normalized = SeasonHelper.normalizeOrDefault(season);
    if (normalized == _settings.activeSeason) return;

    setState(() => _isSwitchingSeason = true);
    try {
      if (widget.onSeasonChanged != null) {
        await _settings.setActiveSeason(normalized);
        await widget.onSeasonChanged!(normalized);
      } else if (widget.databaseConfigStore == null &&
          widget.configStore == null) {
        await TruckRepository.instance.switchSeason(normalized);
      } else {
        await _settings.setActiveSeason(normalized);
      }
      await _onExternalSettingsChanged();
      if (!mounted) return;
      _showSnack('Przełączono na sezon $normalized.');
    } finally {
      if (mounted) setState(() => _isSwitchingSeason = false);
    }
  }

  Future<void> _createAndSelectSeason(String season) async {
    if (_isSwitchingSeason) return;
    if (!SeasonHelper.isValidSeasonId(season)) return;
    final normalized = SeasonHelper.normalizeOrDefault(season);

    setState(() => _isSwitchingSeason = true);
    try {
      if (widget.databaseConfigStore == null && widget.configStore == null) {
        await TruckRepository.instance.createSeason(
          normalized,
          switchToNew: true,
        );
      } else {
        await _settings.addSeason(normalized, select: true);
        if (widget.onSeasonChanged != null) {
          await widget.onSeasonChanged!(normalized);
        }
      }
      await _onExternalSettingsChanged();
      if (!mounted) return;
      _showSnack('Dodano i wybrano sezon $normalized.');
    } catch (e) {
      if (!mounted) return;
      _showSnack(
        'Nie udało się utworzyć sezonu: ${AppFormatters.cleanErrorMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _isSwitchingSeason = false);
    }
  }

  Future<void> _showAddCustomSeasonDialog() async {
    final defaultStartYear =
        (SeasonHelper.parseStartYear(_settings.availableSeasons.last) ?? 2026) -
            1;
    final createdYear = await showAppDialog<int>(
      context: context,
      builder: (ctx) => _CustomSeasonDialog(initialStartYear: defaultStartYear),
    );
    if (createdYear == null || !mounted) return;
    await _createAndSelectSeason(SeasonHelper.formatSeason(createdYear));
  }

  Future<void> _openSetupWizard() async {
    await showAppDialog<void>(
      context: context,
      builder: (context) => GoogleSheetsSetupWizardDialog(
        spreadsheetUrl: _config.spreadsheetUrl,
      ),
    );
  }

  Future<void> _openMicrosoftSetupWizard() async {
    await showAppDialog<void>(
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

    return Material(
      color: scheme.surface,
      child: ListenableBuilder(
        listenable: _settings,
        builder: (context, _) {
          return Column(
            children: [
              const ExpressivePageHeader(
                icon: Icons.settings_rounded,
                title: 'Ustawienia',
                subtitle:
                    'Wygląd aplikacji, połączenia z arkuszami oraz bazami danych',
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Section 0: Single-file export / import for transferring setup
                            _buildTransferSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 0.25: Database backups (daily JSON+CSV & manual XLSX/JSON)
                            _buildBackupSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 0.35: Built-in GitHub Releases auto-updater (Windows)
                            _buildUpdatesSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 0.5: Active season selector & creation (Sep–Aug)
                            _buildSeasonSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 1: Theme & accent color
                            _buildThemeSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 2: Google Sheets login / connection
                            _buildGoogleSheetsSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 3: Microsoft Excel / OneDrive (read-only)
                            _buildMicrosoftExcelSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 4: Primary MySQL database (per-user DPAPI encrypted)
                            _buildDatabaseSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 5: Symfonia ODBC (read-only PZ documents)
                            _buildSymfoniaSection(scheme, textTheme),
                            const SizedBox(height: 18),

                            // Section 6: Śledzik IMAP (Turkish trucks location tracker)
                            _buildSledzikSection(scheme, textTheme),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTransferSection(ColorScheme scheme, TextTheme textTheme) {
    final busy = _isTransferringSettings;

    final leadingBlock = Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.swap_horiz_rounded,
            color: scheme.onPrimaryContainer,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Przenoszenie ustawień',
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                'Eksportuj lub zaimportuj wszystkie połączenia (w tym Symfonię bez ręcznego ODBC w Windows) do jednego pliku .apsconfig.',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final actionButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: busy ? null : _importSettingsFromFile,
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('Importuj'),
        ),
        FilledButton.tonalIcon(
          onPressed: busy ? null : _exportSettingsToFile,
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: const Text('Eksportuj'),
        ),
        IconButton.filledTonal(
          onPressed: busy ? null : _showDatabaseQrDialog,
          tooltip: 'Kod QR — MySQL i IMAP (Android)',
          icon: const Icon(Icons.qr_code_2_rounded, size: 20),
        ),
      ],
    );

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
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 680) {
              return Row(
                children: [
                  Expanded(child: leadingBlock),
                  const SizedBox(width: 12),
                  actionButtons,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leadingBlock,
                const SizedBox(height: 14),
                Align(alignment: Alignment.centerRight, child: actionButtons),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _refreshBackupMeta() async {
    try {
      final list = await _backupService.listBackups();
      if (!mounted) return;
      setState(() {
        _latestBackup = list.isNotEmpty ? list.first : null;
        _autoBackupCount =
            list.where((b) => b.kind == BackupKind.autoDaily).length;
      });
    } catch (_) {}
  }

  Future<void> _exportBackupAs(String ext) async {
    if (_isBusyBackup) return;
    final now = DateTime.now();
    final stamp = '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}';
    final isXlsx = ext == 'xlsx';
    final isCsv = ext == 'csv';
    final formatLabel = isXlsx ? 'XLSX' : (isCsv ? 'CSV' : 'JSON');
    final defaultName = 'aps_kopia_$stamp.$ext';

    final path = widget.pickBackupExportFilePath != null
        ? await widget.pickBackupExportFilePath!(ext)
        : await DesktopFileDialogService.pickSaveFile(
            title: isXlsx
                ? 'Utwórz kopię zapasową jako Excel (.xlsx)'
                : (isCsv
                    ? 'Utwórz kopię zapasową jako CSV (.csv)'
                    : 'Utwórz kopię zapasową jako JSON (.json)'),
            defaultFileName: defaultName,
            defaultExtension: ext,
            filters: [
              FileDialogFilter(
                label: isXlsx
                    ? 'Skoroszyt Excel (.xlsx)'
                    : (isCsv
                        ? 'Plik CSV (Excel, UTF-8)'
                        : 'Plik JSON (nieskompresowany)'),
                extensions: [ext],
              ),
            ],
          );
    if (path == null || path.trim().isEmpty || !mounted) return;

    setState(() => _isBusyBackup = true);
    try {
      final snap = await _backupService.exportBackupToFile(filePath: path);
      if (!mounted) return;
      _showSnack(
        'Zapisano kopię $formatLabel: '
        '${snap.totalTruckCount} aut, ${snap.seasonKeys.length} sez.',
      );
    } catch (e) {
      if (!mounted) return;
      _showSnack(
        'Nie udało się zapisać kopii: ${AppFormatters.cleanErrorMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _isBusyBackup = false);
    }
  }

  Future<void> _openBackupsDialogFromSettings() async {
    await showAppDialog<void>(
      context: context,
      builder: (context) => BackupsDialog(
        store: _store,
        backupService: _backupService,
        activeSeason: _settings.activeSeason,
        onRestoreSnapshot: (request) async {
          await _backupService.restoreBackup(
            snapshot: request.snapshot,
            seasonsToRestore: request.seasonsToRestore,
            legacyTargetSeason: request.legacyTargetSeason,
            restoreSupplierPresets: request.restoreSupplierPresets,
          );
          final refreshedSeasons = await DatabaseService.instance.fetchSeasons();
          await _settings.mergeDatabaseSeasons(refreshedSeasons);
          await TruckRepository.instance.refresh();
          await _refreshBackupMeta();
          if (!mounted) return;
          _showSnack(
            'Przywrócono kopię zapasową (poprzedni stan zapisano jako kopię bezpieczeństwa).',
          );
        },
      ),
    );
  }

  Future<void> _openBackupsFolder() async {
    try {
      final dir = _backupService.backupsDirectory;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [dir.path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [dir.path]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dir.path]);
      }
    } catch (_) {
      _showSnack('Nie udało się otworzyć folderu kopii zapasowych.');
    }
  }

  Widget _buildBackupSection(ColorScheme scheme, TextTheme textTheme) {
    final busy = _isBusyBackup;
    final latest = _latestBackup;
    final latestLabel = latest == null
        ? 'Brak zapisanych kopii lokalnych.'
        : 'Ostatnia kopia: '
            '${AppFormatters.formatDotDate(latest.createdAt)} '
            '${latest.createdAt.hour.toString().padLeft(2, '0')}:'
            '${latest.createdAt.minute.toString().padLeft(2, '0')} '
            '• ${latest.truckCount} aut'
            '${latest.seasons.isNotEmpty ? ' • ${latest.seasons.length} sez.' : ''}';

    final leadingBlock = Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: scheme.secondaryContainer.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.backup_outlined,
            color: scheme.onSecondaryContainer,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kopia zapasowa',
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                '$latestLabel\nAutomatycznie raz dziennie (JSON + CSV, ostatnie $_autoBackupCount/${DatabaseBackupService.maxAutoDailyBackups} kopii).',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final actionButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: busy ? null : _openBackupsDialogFromSettings,
          icon: const Icon(Icons.history_rounded, size: 18),
          label: const Text('Przywróć'),
        ),
        PopupMenuButton<String>(
          enabled: !busy,
          tooltip: 'Zapisz kopię wszystkich sezonów do pliku XLSX, CSV lub JSON',
          onSelected: _exportBackupAs,
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'xlsx',
              child: Row(
                children: [
                  Icon(Icons.table_chart_outlined, size: 18),
                  SizedBox(width: 10),
                  Text('Excel (.xlsx)'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'csv',
              child: Row(
                children: [
                  Icon(Icons.table_rows_outlined, size: 18),
                  SizedBox(width: 10),
                  Text('CSV (.csv)'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'json',
              child: Row(
                children: [
                  Icon(Icons.data_object_rounded, size: 18),
                  SizedBox(width: 10),
                  Text('JSON (.json)'),
                ],
              ),
            ),
          ],
          child: IgnorePointer(
            child: FilledButton.tonalIcon(
              onPressed: busy ? null : () {},
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.backup_rounded, size: 18),
              label: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Utwórz kopię'),
                  SizedBox(width: 2),
                  Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
        ),
        IconButton.filledTonal(
          onPressed: busy ? null : _openBackupsFolder,
          tooltip: 'Otwórz folder lokalnych kopii (JSON / CSV)',
          icon: const Icon(Icons.folder_open_rounded, size: 19),
        ),
      ],
    );

    return Card(
      key: const ValueKey('settings_backup_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 780) {
              return Row(
                children: [
                  Expanded(child: leadingBlock),
                  const SizedBox(width: 12),
                  actionButtons,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leadingBlock,
                const SizedBox(height: 14),
                Align(alignment: Alignment.centerRight, child: actionButtons),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _checkForUpdatesManually() async {
    final result = await _updateService.checkForUpdates(manual: true);
    if (!mounted) return;
    if (result.hasUpdate && result.update != null) {
      await showAppDialog<bool>(
        context: context,
        builder: (_) => AppUpdateDialog(
          info: result.update!,
          service: _updateService,
        ),
      );
      return;
    }
    if (result.status == AppUpdateCheckStatus.error) {
      _showSnack(
        result.errorMessage ?? 'Nie udało się sprawdzić aktualizacji.',
      );
      return;
    }
    _showSnack(
      'Masz najnowszą wersję aplikacji (v${_updateService.currentVersion}).',
    );
  }

  Future<void> _openAvailableUpdateDialog() async {
    final update = _updateService.availableUpdate;
    if (update == null) return;
    await showAppDialog<bool>(
      context: context,
      builder: (_) => AppUpdateDialog(
        info: update,
        service: _updateService,
      ),
    );
  }

  Widget _buildUpdatesSection(ColorScheme scheme, TextTheme textTheme) {
    final sem = AppSemanticColors.of(context);
    final updater = _updateService;
    final update = updater.availableUpdate;
    final isBusy = updater.isChecking || updater.isDownloading;

    final String statusText;
    if (updater.isChecking) {
      statusText = 'Sprawdzanie dostępnych aktualizacji w GitHub Releases...';
    } else if (update != null) {
      statusText =
          'Dostępna nowa wersja: v${update.version} (aktualnie v${updater.currentVersion}).';
    } else if (updater.lastError != null) {
      statusText = updater.lastError!;
    } else if (updater.lastCheckWasUpToDate && updater.lastCheckedAt != null) {
      final t = updater.lastCheckedAt!;
      statusText =
          'Aplikacja jest aktualna (sprawdzono ${AppFormatters.formatDotDate(t)} '
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}).';
    } else {
      statusText =
          'Automatyczne pobieranie aktualizacji z GitHub Releases z weryfikacją sumy SHA-256.';
    }

    final leadingBlock = Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: update != null
                ? sem.infoContainer
                : scheme.surfaceContainerHighest.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            update != null
                ? Icons.system_update_alt_rounded
                : Icons.update_rounded,
            color: update != null
                ? sem.onInfoContainer
                : scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Aktualizacje aplikacji', style: textTheme.titleMedium),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: update != null
                          ? sem.infoContainer
                          : scheme.secondaryContainer.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      update != null
                          ? 'v${updater.currentVersion} → v${update.version}'
                          : 'v${updater.currentVersion}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: update != null
                            ? sem.onInfoContainer
                            : scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                statusText,
                style: textTheme.bodySmall?.copyWith(
                  color: updater.lastError != null
                      ? scheme.error
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final actionButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: isBusy ? null : _checkForUpdatesManually,
          icon: updater.isChecking
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded, size: 18),
          label: Text(
            updater.isChecking ? 'Sprawdzanie...' : 'Sprawdź aktualizacje',
          ),
        ),
        if (update != null)
          FilledButton.icon(
            onPressed: isBusy ? null : _openAvailableUpdateDialog,
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text('Zainstaluj v${update.version}'),
          ),
      ],
    );

    return Card(
      key: const ValueKey('settings_updates_card'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: update != null
              ? sem.infoBorder
              : scheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 760) {
                  return Row(
                    children: [
                      Expanded(child: leadingBlock),
                      const SizedBox(width: 12),
                      actionButtons,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    leadingBlock,
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerRight,
                      child: actionButtons,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.55),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Sprawdzaj aktualizacje automatycznie przy starcie',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              value: updater.autoCheckEnabled,
              onChanged: (value) => updater.setAutoCheckEnabled(value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeasonSection(ColorScheme scheme, TextTheme textTheme) {
    final sem = AppSemanticColors.of(context);
    final seasons = _settings.availableSeasons;
    final activeSeason = _settings.activeSeason;
    final isArchived = _settings.isArchivedSeason;
    final activeRange = SeasonHelper.dateRangeForSeason(activeSeason);

    final badgeBg = isArchived ? sem.warningContainer : sem.profitContainer;
    final badgeFg = isArchived ? sem.onWarningContainer : sem.onProfitContainer;
    final badgeText =
        isArchived ? 'Sezon archiwalny (zakończony)' : 'Aktualny sezon';

    return Card(
      key: const ValueKey('settings_season_section'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: isArchived
              ? badgeFg.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  Icons.date_range_rounded,
                  color: scheme.primary,
                  size: 22,
                ),
                Text('Sezon rozliczeniowy', style: textTheme.titleMedium),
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
            const SizedBox(height: 6),
            Text(
              'Wybrany sezon: $activeSeason '
              '(${AppFormatters.formatDotDate(activeRange.start)} – '
              '${AppFormatters.formatDotDate(activeRange.end)}). '
              'Auta w bazie MySQL oraz źródła Excel / Google Sheets są przypisane osobno do każdego sezonu.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (isArchived) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: sem.warningContainer.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      size: 18,
                      color: sem.onWarningContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Istnieje nowszy sezon (${_settings.latestSeason}). '
                        'Funkcje bieżące (np. Śledzik) są ukryte; rozliczenia, PZ i zyski pozostają dostępne.',
                        style: textTheme.bodySmall?.copyWith(
                          color: sem.onWarningContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final season in seasons)
                        ChoiceChip(
                          avatar: SeasonHelper.isSeasonArchived(season, seasons)
                              ? const Icon(Icons.inventory_2_outlined, size: 16)
                              : const Icon(Icons.bolt_rounded, size: 16),
                          label: Text(season),
                          selected: season == activeSeason,
                          showCheckmark: false,
                          onSelected: _isSwitchingSeason
                              ? null
                              : (_) => _switchSeason(season),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed:
                      _isSwitchingSeason ? null : _showAddCustomSeasonDialog,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Dodaj sezon'),
                ),
              ],
            ),
          ],
        ),
      ),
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
    final sem = AppSemanticColors.of(context);
    final isConnected = _pingResult != null;
    final isLoggedIn = _config.isConfigured;

    final statusGreenBg = sem.profitContainer;
    final statusGreenFg = sem.onProfitContainer;
    final statusWarnBg = sem.warningContainer;
    final statusWarnFg = sem.onWarningContainer;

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
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Sezon ${_settings.activeSeason}',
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

                  // Collapsed view & animated edit drawer
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: !_isEditingConnection
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final leading = Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: isLoggedIn
                                                ? statusGreenBg
                                                    .withValues(alpha: 0.65)
                                                : statusWarnBg
                                                    .withValues(alpha: 0.75),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Icon(
                                            isLoggedIn
                                                ? Icons.check_circle_outline
                                                : Icons.cloud_off_outlined,
                                            color: isLoggedIn
                                                ? statusGreenFg
                                                : statusWarnFg,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isLoggedIn
                                                    ? (isConnected
                                                        ? 'Połączono z arkuszem „${_pingResult!.sheetName}”'
                                                        : 'Jesteś zalogowany do Arkusza Google')
                                                    : 'Nie jesteś zalogowany',
                                                style: textTheme.titleSmall
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                isLoggedIn
                                                    ? 'Możesz synchronizować dane sezonu ${_settings.activeSeason} na stronie „Arkusz”.'
                                                    : 'Podłącz arkusz dla sezonu ${_settings.activeSeason}, aby importować i eksportować auta.',
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                    final actions =
                                        _buildCollapsedConnectionActions(
                                      scheme: scheme,
                                      isConfigured: isLoggedIn,
                                      busy: _isTestingConnection,
                                      isTesting: _isTestingConnection,
                                      onTest: _testSavedGoogleConnection,
                                      onEdit: _startEditingConnection,
                                      onClear: _clearConnection,
                                      clearLabel: 'Wyloguj',
                                      clearIcon: Icons.logout_rounded,
                                      connectLabel: 'Połącz arkusz',
                                      connectIcon: Icons.link,
                                    );

                                    if (constraints.maxWidth >= 660) {
                                      return Row(
                                        children: [
                                          Expanded(child: leading),
                                          const SizedBox(width: 12),
                                          actions,
                                        ],
                                      );
                                    }
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        leading,
                                        const SizedBox(height: 12),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: actions,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              if (_connectionError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _connectionError!,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                    // Expanded edit form: shown only after clicking Połącz arkusz / Zmień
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
                        ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildMicrosoftExcelSection(ColorScheme scheme, TextTheme textTheme) {
    final sem = AppSemanticColors.of(context);
    final ms = _config.microsoftExcel;
    final isConfigured = ms.isConfigured;
    final hasAnyAuth = isConfigured || ms.isSignedInToMicrosoft;

    final statusGreenBg = sem.profitContainer;
    final statusGreenFg = sem.onProfitContainer;
    final statusWarnBg = sem.warningContainer;
    final statusWarnFg = sem.onWarningContainer;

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
                                color: scheme.primaryContainer
                                    .withValues(alpha: 0.75),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Sezon ${_settings.activeSeason}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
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

                  // Collapsed summary view & animated edit drawer
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: !_isEditingMicrosoft
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final leading = Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: isConfigured
                                                ? statusGreenBg
                                                    .withValues(alpha: 0.65)
                                                : statusWarnBg
                                                    .withValues(alpha: 0.75),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Icon(
                                            isConfigured
                                                ? Icons.check_circle_outline
                                                : Icons.description_outlined,
                                            color: isConfigured
                                                ? statusGreenFg
                                                : statusWarnFg,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isConfigured
                                                    ? 'Połączono z arkuszem Excel'
                                                    : 'Niepołączono z arkuszem Excel',
                                                style: textTheme.titleSmall
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                isConfigured
                                                    ? '$modeSummary • sezon ${_settings.activeSeason}'
                                                    : 'Podłącz plik .xlsx dla sezonu ${_settings.activeSeason} (z dysku lub Microsoft 365, tylko odczyt).',
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                    final actions =
                                        _buildCollapsedConnectionActions(
                                      scheme: scheme,
                                      isConfigured: isConfigured,
                                      busy: busy,
                                      isTesting: _isTestingMicrosoft,
                                      onTest: _testSavedMicrosoftConnection,
                                      onEdit: _startEditingMicrosoft,
                                      onClear: _clearMicrosoftConnection,
                                      clearLabel: 'Wyloguj',
                                      clearIcon: Icons.logout_rounded,
                                      connectLabel: 'Połącz Excel / OneDrive',
                                      connectIcon: Icons.login_rounded,
                                    );

                                    if (constraints.maxWidth >= 660) {
                                      return Row(
                                        children: [
                                          Expanded(child: leading),
                                          const SizedBox(width: 12),
                                          actions,
                                        ],
                                      );
                                    }
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        leading,
                                        const SizedBox(height: 12),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: actions,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              if (_microsoftError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _microsoftError!,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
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
                        ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildDatabaseSection(ColorScheme scheme, TextTheme textTheme) {
    final sem = AppSemanticColors.of(context);
    final configured = _dbConfig.isConfigured;

    final statusGreenBg = sem.profitContainer;
    final statusGreenFg = sem.onProfitContainer;
    final statusWarnBg = sem.warningContainer;
    final statusWarnFg = sem.onWarningContainer;

    final badgeBg = configured ? statusGreenBg : statusWarnBg;
    final badgeFg = configured ? statusGreenFg : statusWarnFg;
    final badgeText = !configured
        ? 'Niepołączono'
        : (_dbTestPassed ? 'Połączono' : 'Skonfigurowano');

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
        child: !_dbLoaded
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.storage_rounded,
                        color: scheme.primary,
                        size: 22,
                      ),
                      Text(
                        'Baza danych MySQL',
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
                  const SizedBox(height: 16),

                  // Collapsed summary: hides server, database, user and encryption details until editing
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: !_isEditingDatabase
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final leading = Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: configured
                                                ? statusGreenBg
                                                    .withValues(alpha: 0.65)
                                                : statusWarnBg
                                                    .withValues(alpha: 0.75),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Icon(
                                            configured
                                                ? Icons.check_circle_outline
                                                : Icons.dns_outlined,
                                            color: configured
                                                ? statusGreenFg
                                                : statusWarnFg,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                configured
                                                    ? (_dbTestPassed
                                                        ? 'Połączono z bazą MySQL'
                                                        : 'Baza MySQL jest skonfigurowana')
                                                    : 'Brak połączenia z bazą MySQL',
                                                style: textTheme.titleSmall
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                configured
                                                    ? 'Kliknij „Zmień”, aby podejrzeć lub edytować dane połączenia.'
                                                    : 'Skonfiguruj serwer MySQL, aby wczytywać auta i rozliczenia.',
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                    final actions =
                                        _buildCollapsedConnectionActions(
                                      scheme: scheme,
                                      isConfigured: configured,
                                      busy: _isTestingDatabase,
                                      isTesting: _isTestingDatabase,
                                      onTest: _testSavedDatabase,
                                      onEdit: _startEditingDatabase,
                                      onClear: _clearDatabaseConfig,
                                      clearLabel: 'Wyczyść',
                                      clearIcon: Icons.delete_outline_rounded,
                                      connectLabel: 'Konfiguruj bazę',
                                      connectIcon: Icons.link,
                                    );

                                    if (constraints.maxWidth >= 660) {
                                      return Row(
                                        children: [
                                          Expanded(child: leading),
                                          const SizedBox(width: 12),
                                          actions,
                                        ],
                                      );
                                    }
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        leading,
                                        const SizedBox(height: 12),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: actions,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              if (_databaseError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _databaseError!,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final hostField = TextField(
                                    controller: _dbHostController,
                                    decoration: const InputDecoration(
                                      labelText: 'Serwer MySQL (Host)',
                                      hintText: 'np. 192.168.1.10 lub localhost',
                                      prefixIcon: Icon(Icons.dns_outlined),
                                    ),
                                  );
                                  final portField = TextField(
                                    controller: _dbPortController,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Port',
                                      hintText: '3306',
                                    ),
                                  );
                                  if (constraints.maxWidth >= 560) {
                                    return Row(
                                      children: [
                                        Expanded(flex: 3, child: hostField),
                                        const SizedBox(width: 12),
                                        Expanded(flex: 1, child: portField),
                                      ],
                                    );
                                  }
                                  return Column(
                                    children: [
                                      hostField,
                                      const SizedBox(height: 12),
                                      portField,
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _dbNameController,
                                decoration: const InputDecoration(
                                  labelText: 'Nazwa bazy danych',
                                  hintText: 'np. aps_rozliczenia',
                                  prefixIcon: Icon(Icons.table_chart_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final userField = TextField(
                                    controller: _dbUserController,
                                    decoration: const InputDecoration(
                                      labelText: 'Użytkownik',
                                      prefixIcon:
                                          Icon(Icons.person_outline_rounded),
                                    ),
                                  );
                                  final passField = TextField(
                                    controller: _dbPasswordController,
                                    obscureText: _obscureDbPassword,
                                    decoration: InputDecoration(
                                      labelText: 'Hasło',
                                      prefixIcon:
                                          const Icon(Icons.key_outlined),
                                      suffixIcon: IconButton(
                                        tooltip: _obscureDbPassword
                                            ? 'Pokaż hasło'
                                            : 'Ukryj hasło',
                                        icon: Icon(
                                          _obscureDbPassword
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                        ),
                                        onPressed: () => setState(
                                          () => _obscureDbPassword =
                                              !_obscureDbPassword,
                                        ),
                                      ),
                                    ),
                                  );
                                  if (constraints.maxWidth >= 560) {
                                    return Row(
                                      children: [
                                        Expanded(child: userField),
                                        const SizedBox(width: 12),
                                        Expanded(child: passField),
                                      ],
                                    );
                                  }
                                  return Column(
                                    children: [
                                      userField,
                                      const SizedBox(height: 12),
                                      passField,
                                    ],
                                  );
                                },
                              ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Zapis per użytkownik Windows (%APPDATA%\\aps_rozliczenia) z szyfrowaniem hasła Windows DPAPI.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_databaseError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _databaseError!,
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
                          onPressed: _isTestingDatabase
                              ? null
                              : _saveAndTestDatabase,
                          icon: _isTestingDatabase
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check_circle_outline,
                                  size: 18),
                          label: Text(
                            _isTestingDatabase
                                ? 'Łączenie...'
                                : 'Zapisz i połącz',
                          ),
                        ),
                        TextButton(
                          onPressed: _isTestingDatabase
                              ? null
                              : _cancelEditingDatabase,
                          child: const Text('Anuluj'),
                        ),
                        if (configured)
                          TextButton.icon(
                            onPressed: _isTestingDatabase
                                ? null
                                : _clearDatabaseConfig,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: scheme.error,
                            ),
                            label: Text(
                              'Wyczyść',
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                      ],
                    ),
                          ],
                        ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildSymfoniaSection(ColorScheme scheme, TextTheme textTheme) {
    final sem = AppSemanticColors.of(context);
    final configured = _symfoniaConfig.isValid;

    final statusGreenBg = sem.profitContainer;
    final statusGreenFg = sem.onProfitContainer;
    final statusWarnBg = sem.warningContainer;
    final statusWarnFg = sem.onWarningContainer;

    final badgeBg = configured ? statusGreenBg : statusWarnBg;
    final badgeFg = configured ? statusGreenFg : statusWarnFg;
    final badgeText = !configured
        ? 'Niepołączono'
        : (_symfoniaTestPassed ? 'Połączono' : 'Skonfigurowano');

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
        child: !_symfoniaLoaded
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.settings_ethernet_rounded,
                        color: scheme.primary,
                        size: 22,
                      ),
                      Text(
                        'Symfonia (ODBC)',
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
                  const SizedBox(height: 16),

                  // Collapsed summary: hides DSN, user and encryption details until editing
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: !_isEditingSymfonia
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final leading = Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: configured
                                                ? statusGreenBg
                                                    .withValues(alpha: 0.65)
                                                : statusWarnBg
                                                    .withValues(alpha: 0.75),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Icon(
                                            configured
                                                ? Icons.check_circle_outline
                                                : Icons.cable_rounded,
                                            color: configured
                                                ? statusGreenFg
                                                : statusWarnFg,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                configured
                                                    ? (_symfoniaTestPassed
                                                        ? 'Połączono z Symfonią (ODBC)'
                                                        : 'Symfonia (ODBC) jest skonfigurowana')
                                                    : 'Brak konfiguracji Symfonia (ODBC)',
                                                style: textTheme.titleSmall
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                configured
                                                    ? 'Kliknij „Zmień”, aby podejrzeć lub edytować ustawienia ODBC.'
                                                    : 'Skonfiguruj źródło ODBC, aby pobierać dokumenty PZ.',
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                    final actions =
                                        _buildCollapsedConnectionActions(
                                      scheme: scheme,
                                      isConfigured: configured,
                                      busy: _isTestingSymfonia,
                                      isTesting: _isTestingSymfonia,
                                      onTest: _testSavedSymfonia,
                                      onEdit: _startEditingSymfonia,
                                      onClear: _clearSymfoniaConfig,
                                      clearLabel: 'Wyczyść',
                                      clearIcon: Icons.delete_outline_rounded,
                                      connectLabel: 'Konfiguruj ODBC',
                                      connectIcon: Icons.link,
                                    );

                                    if (constraints.maxWidth >= 660) {
                                      return Row(
                                        children: [
                                          Expanded(child: leading),
                                          const SizedBox(width: 12),
                                          actions,
                                        ],
                                      );
                                    }
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        leading,
                                        const SizedBox(height: 12),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: actions,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              if (_symfoniaError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _symfoniaError!,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final srvField = TextField(
                                    controller: _symServerController,
                                    decoration: const InputDecoration(
                                      labelText: 'Serwer SQL (zalecane)',
                                      hintText: r'np. SERWER\SQLEXPRESS',
                                      prefixIcon: Icon(Icons.dns_outlined),
                                    ),
                                  );
                                  final dbField = TextField(
                                    controller: _symDatabaseController,
                                    decoration: const InputDecoration(
                                      labelText: 'Baza danych',
                                      hintText: 'Symfonia4',
                                      prefixIcon:
                                          Icon(Icons.table_chart_outlined),
                                    ),
                                  );
                                  if (constraints.maxWidth >= 560) {
                                    return Row(
                                      children: [
                                        Expanded(flex: 3, child: srvField),
                                        const SizedBox(width: 12),
                                        Expanded(flex: 2, child: dbField),
                                      ],
                                    );
                                  }
                                  return Column(
                                    children: [
                                      srvField,
                                      const SizedBox(height: 12),
                                      dbField,
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 12),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final dsnField = TextField(
                                    controller: _symDsnController,
                                    decoration: const InputDecoration(
                                      labelText: 'Nazwa DSN (ODBC)',
                                      hintText:
                                          'Symfonia2 (opcjonalnie, jeśli podano serwer i bazę)',
                                      prefixIcon: Icon(
                                          Icons.settings_ethernet_rounded),
                                    ),
                                  );
                                  final readDsnBtn = OutlinedButton.icon(
                                    onPressed: _isTestingSymfonia
                                        ? null
                                        : _fillSymfoniaFromWindowsDsn,
                                    icon: const Icon(
                                      Icons.manage_search_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Z DSN Windows'),
                                  );
                                  if (constraints.maxWidth >= 560) {
                                    return Row(
                                      children: [
                                        Expanded(child: dsnField),
                                        const SizedBox(width: 12),
                                        readDsnBtn,
                                      ],
                                    );
                                  }
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      dsnField,
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: readDsnBtn,
                                      ),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 12),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final userField = TextField(
                                    controller: _symUserController,
                                    decoration: const InputDecoration(
                                      labelText: 'Użytkownik',
                                      hintText: 'np. login_odbc',
                                      prefixIcon:
                                          Icon(Icons.person_outline_rounded),
                                    ),
                                  );
                                  final passField = TextField(
                                    controller: _symPasswordController,
                                    obscureText: _obscureSymPassword,
                                    decoration: InputDecoration(
                                      labelText: 'Hasło',
                                      prefixIcon:
                                          const Icon(Icons.key_outlined),
                                      suffixIcon: IconButton(
                                        tooltip: _obscureSymPassword
                                            ? 'Pokaż hasło'
                                            : 'Ukryj hasło',
                                        icon: Icon(
                                          _obscureSymPassword
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                        ),
                                        onPressed: () => setState(
                                          () => _obscureSymPassword =
                                              !_obscureSymPassword,
                                        ),
                                      ),
                                    ),
                                  );
                                  if (constraints.maxWidth >= 560) {
                                    return Row(
                                      children: [
                                        Expanded(child: userField),
                                        const SizedBox(width: 12),
                                        Expanded(child: passField),
                                      ],
                                    );
                                  }
                                  return Column(
                                    children: [
                                      userField,
                                      const SizedBox(height: 12),
                                      passField,
                                    ],
                                  );
                                },
                              ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _symDriverController,
                      decoration: const InputDecoration(
                        labelText: 'Ścieżka do sterownika ODBC (opcjonalnie)',
                        hintText:
                            'Zostaw puste dla automatycznego wykrywania Windows',
                        prefixIcon: Icon(Icons.folder_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Po podaniu serwera i bazy aplikacja łączy się bezpośrednio (bez konfiguracji DSN w Windows). Wyłącznie odczyt (SELECT), hasło szyfrowane DPAPI.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_symfoniaError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _symfoniaError!,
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
                          onPressed: _isTestingSymfonia
                              ? null
                              : _saveAndTestSymfonia,
                          icon: _isTestingSymfonia
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check_circle_outline,
                                  size: 18),
                          label: Text(
                            _isTestingSymfonia
                                ? 'Sprawdzanie...'
                                : 'Zapisz i sprawdź',
                          ),
                        ),
                        TextButton(
                          onPressed: _isTestingSymfonia
                              ? null
                              : _cancelEditingSymfonia,
                          child: const Text('Anuluj'),
                        ),
                        if (configured)
                          TextButton.icon(
                            onPressed: _isTestingSymfonia
                                ? null
                                : _clearSymfoniaConfig,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: scheme.error,
                            ),
                            label: Text(
                              'Wyczyść',
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                      ],
                    ),
                          ],
                        ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildSledzikSection(ColorScheme scheme, TextTheme textTheme) {
    final sem = AppSemanticColors.of(context);
    final configured = _sledzikConfig.imap.isConfigured;

    final statusGreenBg = sem.profitContainer;
    final statusGreenFg = sem.onProfitContainer;
    final statusWarnBg = sem.warningContainer;
    final statusWarnFg = sem.onWarningContainer;

    final badgeBg = configured ? statusGreenBg : statusWarnBg;
    final badgeFg = configured ? statusGreenFg : statusWarnFg;
    final badgeText = !configured
        ? 'Niepołączono'
        : (_sledzikTestPassed ? 'Połączono' : 'Skonfigurowano');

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
        child: !_sledzikLoaded
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.travel_explore_rounded,
                        color: scheme.primary,
                        size: 22,
                      ),
                      Text(
                        'Śledzik (IMAP)',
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
                  const SizedBox(height: 16),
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
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final leading = Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: configured
                                    ? statusGreenBg.withValues(alpha: 0.65)
                                    : statusWarnBg.withValues(alpha: 0.75),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                configured
                                    ? Icons.check_circle_outline
                                    : Icons.mail_outline_rounded,
                                color:
                                    configured ? statusGreenFg : statusWarnFg,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    configured
                                        ? (_sledzikTestPassed
                                            ? 'Połączono z pocztą IMAP'
                                            : 'Śledzik (IMAP) jest skonfigurowany')
                                        : 'Brak połączenia z pocztą IMAP',
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    configured
                                        ? 'Kliknij „Zmień”, aby podejrzeć lub edytować ustawienia IMAP.'
                                        : 'Skonfiguruj pocztę IMAP, aby sprawdzać lokalizacje aut.',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                        final actions = _buildCollapsedConnectionActions(
                          scheme: scheme,
                          isConfigured: configured,
                          busy: _isTestingSledzik,
                          isTesting: _isTestingSledzik,
                          onTest: _testSavedSledzik,
                          onEdit: _openSledzikSettings,
                          onClear: _clearSledzikCredentials,
                          clearLabel: 'Wyczyść',
                          clearIcon: Icons.delete_outline_rounded,
                          connectLabel: 'Konfiguruj IMAP',
                          connectIcon: Icons.link,
                        );

                        if (constraints.maxWidth >= 660) {
                          return Row(
                            children: [
                              Expanded(child: leading),
                              const SizedBox(width: 12),
                              actions,
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            leading,
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: actions,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (_sledzikError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _sledzikError!,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _buildCollapsedConnectionActions({
    required ColorScheme scheme,
    required bool isConfigured,
    bool busy = false,
    bool isTesting = false,
    VoidCallback? onTest,
    required VoidCallback onEdit,
    required VoidCallback onClear,
    required String clearLabel,
    required IconData clearIcon,
    required String connectLabel,
    required IconData connectIcon,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (isConfigured) ...[
          if (onTest != null)
            OutlinedButton.icon(
              onPressed: busy ? null : onTest,
              icon: isTesting
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.network_check_rounded, size: 18),
              label: const Text('Testuj'),
            ),
          FilledButton.tonalIcon(
            onPressed: busy ? null : onEdit,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Zmień'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : onClear,
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.error,
              side: BorderSide(color: scheme.error.withValues(alpha: 0.45)),
            ),
            icon: Icon(clearIcon, size: 18),
            label: Text(clearLabel),
          ),
        ] else
          FilledButton.icon(
            onPressed: busy ? null : onEdit,
            icon: Icon(connectIcon, size: 18),
            label: Text(connectLabel),
          ),
      ],
    );
  }
}

class _CustomSeasonDialog extends StatefulWidget {
  const _CustomSeasonDialog({required this.initialStartYear});

  final int initialStartYear;

  @override
  State<_CustomSeasonDialog> createState() => _CustomSeasonDialogState();
}

class _CustomSeasonDialogState extends State<_CustomSeasonDialog> {
  late final TextEditingController _yearCtrl = TextEditingController(
    text: '${widget.initialStartYear}',
  );
  String? _errorText;

  @override
  void dispose() {
    _yearCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final p = int.tryParse(_yearCtrl.text.trim());
    if (p == null ||
        p < SeasonHelper.minStartYear ||
        p > SeasonHelper.maxStartYear) {
      setState(
        () => _errorText =
            'Podaj rok początkowy między ${SeasonHelper.minStartYear} a ${SeasonHelper.maxStartYear}.',
      );
      return;
    }
    Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final parsed = int.tryParse(_yearCtrl.text.trim());
    final valid = parsed != null &&
        parsed >= SeasonHelper.minStartYear &&
        parsed <= SeasonHelper.maxStartYear;
    final preview = valid ? SeasonHelper.formatSeason(parsed) : null;

    return AlertDialog(
      title: const ExpressiveDialogHeader(
        icon: Icons.date_range_rounded,
        title: 'Nowy sezon rozliczeniowy',
        subtitle:
            'Sezon trwa od 1 września wybranego roku do 31 sierpnia kolejnego',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 420,
        scrollable: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _yearCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => _submit(),
              onChanged: (_) => setState(() => _errorText = null),
              decoration: const InputDecoration(
                labelText: 'Rok rozpoczęcia sezonu (wrzesień)',
                hintText: 'np. 2024',
                prefixIcon: Icon(Icons.calendar_today_outlined),
              ),
            ),
            const SizedBox(height: 10),
            if (preview != null && parsed != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Utworzy sezon $preview (01.09.$parsed – 31.08.${parsed + 1})',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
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
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Dodaj sezon'),
        ),
      ],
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
