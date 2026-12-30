import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../dialogs/show_truck.dart';
import '../dialogs/sync_dialogs.dart';
import '../models/truck.dart';
import '../services/database_service.dart';
import '../services/google_sheets_sync_service.dart';
import '../services/microsoft_excel_sync_service.dart';
import '../services/sync_config_store.dart';
import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../widgets/expressive.dart';
import '../widgets/state_views.dart';

enum SyncSource { googleSheets, microsoftExcel }

enum _PreviewFilter { changesOnly, create, update, onlyInTarget, unchanged }

/// Dedicated spreadsheet synchronization screen supporting two-way Google Sheets
/// sync and strictly read-only Microsoft Excel / OneDrive import.
class SyncPage extends StatefulWidget {
  const SyncPage({
    super.key,
    this.repository,
    this.configStore,
    this.syncService,
    this.microsoftService,
    this.databaseService,
    this.onOpenSettings,
  });

  final TruckRepository? repository;
  final SyncConfigStore? configStore;
  final GoogleSheetsSyncService? syncService;
  final MicrosoftExcelSyncService? microsoftService;
  final DatabaseService? databaseService;
  final VoidCallback? onOpenSettings;

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  TruckRepository get _repo => widget.repository ?? TruckRepository.instance;
  SyncConfigStore get _store => widget.configStore ?? SyncConfigStore.instance;
  GoogleSheetsSyncService get _sync =>
      widget.syncService ?? GoogleSheetsSyncService.instance;
  MicrosoftExcelSyncService get _microsoft =>
      widget.microsoftService ?? MicrosoftExcelSyncService.instance;
  DatabaseService get _db => widget.databaseService ?? DatabaseService.instance;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;

  SyncConfig _config = const SyncConfig();
  bool _configLoaded = false;
  bool _sourceInitialized = false;

  SyncSource _source = SyncSource.googleSheets;
  SheetPingResult? _pingResult;
  ExcelPingResult? _excelPingResult;

  SyncDirection _direction = SyncDirection.importFromSheet;
  bool _preserveLocalPrices = true;
  bool _deleteMissing = false;

  bool _isLoadingPreview = false;
  bool _isApplying = false;
  String? _syncError;
  String? _lastSuccessBanner;

  ParsedSheetResult? _lastFetchedSheet;
  SyncPlan? _plan;
  _PreviewFilter _filter = _PreviewFilter.changesOnly;
  String _searchQuery = '';
  bool _showWarnings = true;
  bool _showAllWarnings = false;
  final Set<String> _expandedTruckIds = {};

  static final DateFormat _dateTimeFmt = DateFormat('dd.MM.yyyy HH:mm:ss');

  String _activeSeason = AppSettingsController.instance.activeSeason;

  bool get _isExcel => _source == SyncSource.microsoftExcel;

  bool get _isActiveSourceConfigured =>
      _isExcel ? _config.isMicrosoftConfigured : _config.isGoogleConfigured;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onConfigChanged);
    AppSettingsController.instance.addListener(_onSeasonSettingsChanged);
    _loadInitialConfig();
    AppNavigationController.instance.registerTabActions(
      AppTabIndex.sync,
      onFocusSearch: () {
        if (!mounted || _plan == null) return;
        _searchFocusNode.requestFocus();
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      },
      onRefresh: () {
        if (!mounted) return;
        if (_isActiveSourceConfigured && !_isLoadingPreview && !_isApplying) {
          _runDryRunPreview();
        }
      },
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    AppNavigationController.instance.unregisterTabActions(AppTabIndex.sync);
    AppSettingsController.instance.removeListener(_onSeasonSettingsChanged);
    _store.removeListener(_onConfigChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onSeasonSettingsChanged() {
    final nextSeason = AppSettingsController.instance.activeSeason;
    if (nextSeason == _activeSeason) return;
    _activeSeason = nextSeason;
    setState(() {
      _plan = null;
      _lastFetchedSheet = null;
      _pingResult = null;
      _excelPingResult = null;
      _syncError = null;
      _lastSuccessBanner = null;
      _expandedTruckIds.clear();
    });
    _loadInitialConfig();
  }

  void _onSearchInputChanged(String value, int totalItemsCount) {
    _searchDebounce?.cancel();
    final nextQuery = value.trim().toLowerCase();
    if (nextQuery.isEmpty || totalItemsCount <= 60) {
      if (_searchQuery != nextQuery) {
        setState(() => _searchQuery = nextQuery);
      }
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      if (_searchQuery != nextQuery) {
        setState(() => _searchQuery = nextQuery);
      }
    });
  }

  void _onConfigChanged() {
    _loadInitialConfig();
  }

  Future<void> _loadInitialConfig() async {
    final season = AppSettingsController.instance.activeSeason;
    final loaded = await _store.loadConfig(season: season);
    if (!mounted) return;
    setState(() {
      _activeSeason = season;
      final googleChanged = loaded.webAppUrl != _config.webAppUrl ||
          loaded.sheetGid != _config.sheetGid;
      final msChanged =
          loaded.microsoftExcel.mode != _config.microsoftExcel.mode ||
              loaded.microsoftExcel.localFilePath !=
                  _config.microsoftExcel.localFilePath ||
              loaded.microsoftExcel.oneDriveFileUrl !=
                  _config.microsoftExcel.oneDriveFileUrl ||
              loaded.microsoftExcel.sheetName !=
                  _config.microsoftExcel.sheetName;

      _config = loaded;
      if (googleChanged) {
        _pingResult = null;
        if (!_isExcel) _syncError = null;
      }
      if (msChanged) {
        _excelPingResult = null;
        if (_isExcel) _syncError = null;
      }

      // On first load, auto-select Microsoft Excel if only Excel is configured.
      if (!_sourceInitialized) {
        _sourceInitialized = true;
        if (!loaded.isGoogleConfigured && loaded.isMicrosoftConfigured) {
          _source = SyncSource.microsoftExcel;
          _direction = SyncDirection.importFromSheet;
        }
      }
      _configLoaded = true;
    });
  }

  void _selectSource(SyncSource next) {
    if (next == _source) return;
    setState(() {
      _source = next;
      if (next == SyncSource.microsoftExcel) {
        // Strictly read-only: Excel never supports exporting back to the workbook.
        _direction = SyncDirection.importFromSheet;
      }
      _deleteMissing = false;
      _plan = null;
      _lastFetchedSheet = null;
      _syncError = null;
      _lastSuccessBanner = null;
      _expandedTruckIds.clear();
    });
  }

  Future<void> _runDryRunPreview() async {
    if (!_isActiveSourceConfigured) {
      setState(() {
        _syncError = _isExcel
            ? 'Brak połączenia z plikiem Excel / OneDrive. Skonfiguruj je w Ustawieniach.'
            : 'Brak połączenia z Arkuszem Google. Skonfiguruj je w Ustawieniach.';
      });
      return;
    }

    setState(() {
      _isLoadingPreview = true;
      _syncError = null;
      _lastSuccessBanner = null;
      _expandedTruckIds.clear();
    });

    try {
      // Refresh local DB first so diffs always compare against live MySQL state.
      await _repo.refresh();
      if (_repo.error != null) {
        throw StateError('Nie udało się odczytać bazy MySQL: ${_repo.error}');
      }

      if (_isExcel) {
        final result = await _microsoft.fetchExcel(_config.microsoftExcel);
        if (!mounted) return;

        // Persist refreshed Microsoft access/refresh tokens silently if updated.
        if (result.updatedConfig.accessToken !=
                _config.microsoftExcel.accessToken ||
            result.updatedConfig.refreshToken !=
                _config.microsoftExcel.refreshToken) {
          final updated = _config.copyWith(microsoftExcel: result.updatedConfig);
          await _store.saveConfig(updated, season: _activeSeason);
          if (!mounted) return;
          _config = updated;
        }

        _direction = SyncDirection.importFromSheet;
        _lastFetchedSheet = result.parsed;
        _excelPingResult = ExcelPingResult(
          sheetName: result.parsed.sheetName,
          availableSheets: [result.parsed.sheetName],
          rowCount: result.parsed.trucks.fold<int>(
            0,
            (sum, t) => sum + (t.goods.isEmpty ? 1 : t.goods.length),
          ),
        );
      } else {
        final fetched = await _sync.fetchSheet(_config);
        if (!mounted) return;

        _lastFetchedSheet = fetched;
        _pingResult = SheetPingResult(
          sheetName: fetched.sheetName,
          gid: fetched.gid,
          rowCount: fetched.trucks.fold<int>(
            0,
            (sum, t) => sum + (t.goods.isEmpty ? 1 : t.goods.length),
          ),
        );
      }

      _rebuildPlanFromCache();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncError = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isLoadingPreview = false);
    }
  }

  /// Recomputes the preview diff immediately when the user toggles direction
  /// or safety options without needing another network call.
  void _rebuildPlanFromCache() {
    final fetched = _lastFetchedSheet;
    if (fetched == null) return;

    final effectiveDirection =
        _isExcel ? SyncDirection.importFromSheet : _direction;

    final plan = effectiveDirection == SyncDirection.importFromSheet
        ? GoogleSheetsSyncService.buildImportPlan(
            localTrucks: _repo.trucks,
            sheetTrucks: fetched.trucks,
            sheetName: fetched.sheetName,
            fetchedAt: fetched.fetchedAt,
            preserveLocalPrices: _preserveLocalPrices,
            deleteLocalMissing: _deleteMissing,
            parseWarnings: fetched.warnings,
          )
        : GoogleSheetsSyncService.buildExportPlan(
            localTrucks: _repo.trucks,
            sheetTrucks: fetched.trucks,
            sheetName: fetched.sheetName,
            fetchedAt: fetched.fetchedAt,
            deleteSheetMissing: _deleteMissing,
            parseWarnings: fetched.warnings,
          );

    setState(() {
      _plan = plan;
      _showAllWarnings = false;
      _filter = plan.hasChanges
          ? _PreviewFilter.changesOnly
          : _PreviewFilter.unchanged;
    });
  }

  Future<void> _confirmAndApplyPlan() async {
    final plan = _plan;
    if (plan == null || !plan.hasChanges) return;

    // Extra safety guard: Excel / Microsoft is strictly read-only.
    if (_isExcel && plan.direction != SyncDirection.importFromSheet) return;

    final confirmed = await showAppDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ConfirmSyncDialog(plan: plan),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isApplying = true;
      _syncError = null;
      _lastSuccessBanner = null;
    });

    try {
      if (plan.direction == SyncDirection.importFromSheet) {
        final backup = await _store.saveBackup(
          _repo.trucks,
          reason:
              'Automatyczna kopia przed importem z „${plan.sheetName}” (sezon $_activeSeason)',
          season: _activeSeason,
        );

        final toInsert =
            plan.toCreate.map((i) => i.resolvedTruck).whereType<Truck>().toList();
        final toUpdate =
            plan.toUpdate.map((i) => i.resolvedTruck).whereType<Truck>().toList();
        final toDelete = plan.toDelete.map((i) => i.truckId).toList();

        await _db.applyTruckSyncImport(
          trucksToInsert: toInsert,
          trucksToUpdate: toUpdate,
          truckIdsToDelete: toDelete,
          season: _activeSeason,
        );
        await _repo.refresh();

        if (!mounted) return;
        _rebuildPlanFromCache();
        setState(() {
          _lastSuccessBanner =
              'Import zakończony! Dodano: ${toInsert.length}, zaktualizowano: ${toUpdate.length}, '
              'usunięto: ${toDelete.length}. Zapisano kopię zapasową '
              '(${_dateTimeFmt.format(backup.createdAt)}).';
        });
        _showSnack(
          _isExcel
              ? 'Dane w programie zostały zaktualizowane z pliku Excel.'
              : 'Dane w programie zostały zaktualizowane z Arkusza Google.',
        );
      } else {
        final result = await _sync.exportPlan(
          config: _config,
          plan: plan,
          allLocalTruckIds: _repo.trucks.map((t) => t.id.trim()).toList(),
        );
        final refreshed = await _sync.fetchSheet(_config);
        if (!mounted) return;

        _lastFetchedSheet = refreshed;
        _rebuildPlanFromCache();
        setState(() {
          _lastSuccessBanner =
              'Eksport do arkusza „${result.sheetName}” zakończony! '
              'Zaktualizowano: ${result.updated}, dopisano: ${result.appended}, '
              'usunięto: ${result.deleted}.';
        });
        _showSnack('Zmiany zostały wysłane do Arkusza Google.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncError =
            'Operacja nie powiodła się (dane nie zostały uszkodzone): '
            '${AppFormatters.cleanErrorMessage(e)}';
      });
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  Future<void> _openBackupsDialog() async {
    await showAppDialog<void>(
      context: context,
      builder: (context) => BackupsDialog(
        store: _store,
        activeSeason: _activeSeason,
        onRestore: (meta) async {
          final targetSeason =
              meta.seasons.isNotEmpty ? meta.seasons.first : _activeSeason;
          final snapshot = await _store.loadBackup(meta.filePath);
          await _db.restoreSnapshot(snapshot, season: targetSeason);
          await _repo.refresh();
          if (!mounted) return;
          _rebuildPlanFromCache();
          setState(() {
            _lastSuccessBanner =
                'Przywrócono kopię zapasową z ${_dateTimeFmt.format(meta.createdAt)} '
                '(${meta.truckCount} aut, sezon $targetSeason).';
          });
          _showSnack('Przywrócono kopię zapasową bazy danych.');
        },
      ),
    );
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<TruckSyncItem> _filteredItems(SyncPlan plan) {
    Iterable<TruckSyncItem> list = switch (_filter) {
      _PreviewFilter.changesOnly => plan.items.where(
          (i) =>
              i.kind == SyncItemKind.create ||
              i.kind == SyncItemKind.update ||
              i.kind == SyncItemKind.onlyInTarget,
        ),
      _PreviewFilter.create => plan.toCreate,
      _PreviewFilter.update => plan.toUpdate,
      _PreviewFilter.onlyInTarget => plan.onlyInTarget,
      _PreviewFilter.unchanged => plan.unchanged,
    };

    if (_searchQuery.isNotEmpty) {
      list = list.where((item) {
        final t = item.resolvedTruck ?? item.targetTruck ?? item.sourceTruck;
        final haystack = [
          item.truckId,
          t?.dostawca ?? '',
          t?.firmaTransportowa ?? '',
          t?.goodsSummary ?? '',
          t?.uwagi ?? '',
        ].join(' ').toLowerCase();
        return haystack.contains(_searchQuery);
      });
    }

    return list.toList();
  }

  Widget _wrapPageSurface(
    BuildContext context,
    Color surfaceColor, {
    required Widget child,
  }) {
    if (Scaffold.maybeOf(context) != null) {
      return Material(color: surfaceColor, child: child);
    }
    return Scaffold(backgroundColor: surfaceColor, body: child);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final sem = AppSemanticColors.of(context);

    if (!_configLoaded) {
      return const Center(child: CircularProgressIndicator());
    }

    final plan = _plan;
    final items = plan == null ? const <TruckSyncItem>[] : _filteredItems(plan);
    final localTruckIds = _repo.trucks
        .map((t) => t.id.trim().toLowerCase())
        .where((id) => id.isNotEmpty)
        .toSet();

    String? connectedBadgeText;
    if (!_isExcel && _config.isGoogleConfigured && _pingResult != null) {
      connectedBadgeText = 'Połączono: ${_pingResult!.sheetName}';
    } else if (_isExcel && _config.isMicrosoftConfigured) {
      connectedBadgeText = _excelPingResult != null
          ? 'Excel (tylko odczyt): ${_excelPingResult!.sheetName}'
          : 'Excel: ${_config.microsoftExcel.displayLabel}';
    }

    return _wrapPageSurface(
      context,
      scheme.surface,
      child: Column(
        children: [
          ExpressivePageHeader(
            icon: Icons.sync_alt_rounded,
            title: 'Synchronizacja arkuszy',
            subtitle:
                'Sezon $_activeSeason • Google Sheets (import/eksport) lub Excel / OneDrive (tylko odczyt).',
            trailing: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppSettingsController.instance.isArchivedSeason
                        ? sem.warningContainer
                        : scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    AppSettingsController.instance.isArchivedSeason
                        ? 'Sezon $_activeSeason (archiwum)'
                        : 'Sezon $_activeSeason',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppSettingsController.instance.isArchivedSeason
                          ? sem.onWarningContainer
                          : scheme.onSecondaryContainer,
                    ),
                  ),
                ),
                if (connectedBadgeText != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: sem.profitContainer,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: sem.profitBorder),
                    ),
                    child: Text(
                      connectedBadgeText,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: sem.onProfitContainer,
                      ),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _openBackupsDialog,
                  icon: const Icon(Icons.history_outlined, size: 18),
                  label: const Text('Kopie zapasowe'),
                ),
                if (_isActiveSourceConfigured)
                  FilledButton.tonalIcon(
                    onPressed: widget.onOpenSettings,
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: const Text('Ustawienia'),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    18,
                    24,
                    plan != null && items.isNotEmpty ? 12 : 24,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      if (!_isActiveSourceConfigured) ...[
                        _buildNotConfiguredBanner(scheme, textTheme),
                        const SizedBox(height: 16),
                      ],
                      _buildDirectionCard(scheme, textTheme),
                      if (_syncError != null) ...[
                        const SizedBox(height: 16),
                        _MessageBanner(
                          icon: Icons.error_outline,
                          title: 'Błąd synchronizacji',
                          message: _syncError!,
                          containerColor: scheme.errorContainer,
                          onContainerColor: scheme.onErrorContainer,
                        ),
                      ],
                      if (_lastSuccessBanner != null) ...[
                        const SizedBox(height: 16),
                        _MessageBanner(
                          icon: Icons.check_circle_outline,
                          title: 'Zakończono pomyślnie',
                          message: _lastSuccessBanner!,
                          containerColor: scheme.primaryContainer,
                          onContainerColor: scheme.onPrimaryContainer,
                        ),
                      ],
                      if (plan != null) ...[
                        const SizedBox(height: 20),
                        _buildPreviewControlsSection(
                          plan,
                          items,
                          scheme,
                          textTheme,
                        ),
                      ],
                    ]),
                  ),
                ),
                if (plan != null && items.isEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    sliver: SliverToBoxAdapter(
                      child: Card(
                        elevation: 0,
                        color: scheme.surfaceContainerLow,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          child: EmptyStateView(
                            icon: Icons.verified_outlined,
                            title: plan.hasChanges
                                ? 'Brak aut pasujących do wybranego filtra.'
                                : (_isExcel
                                    ? 'Dane w programie i pliku Excel są w pełni zgodne!'
                                    : 'Dane w programie i Arkuszu Google są w pełni zgodne!'),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (plan != null && items.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    sliver: SliverList.builder(
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final canOpenTruck = localTruckIds.contains(
                          item.truckId.trim().toLowerCase(),
                        );
                        return Padding(
                          padding: EdgeInsets.only(
                            bottom: i < items.length - 1 ? 3 : 0,
                          ),
                          child: _TruckDiffCard(
                            key: ValueKey('sync_diff_${item.truckId}'),
                            item: item,
                            direction: plan.direction,
                            borderRadius: segmentedItemRadius(i, items.length),
                            expanded: _expandedTruckIds.contains(item.truckId),
                            onOpenTruck: canOpenTruck
                                ? () => showAppDialog(
                                      context: context,
                                      builder: (_) =>
                                          ShowTruckDialog(truckId: item.truckId),
                                    )
                                : null,
                            onToggle: () {
                              setState(() {
                                final id = item.truckId;
                                if (_expandedTruckIds.contains(id)) {
                                  _expandedTruckIds.remove(id);
                                } else {
                                  _expandedTruckIds.add(id);
                                }
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // Sticky bottom confirmation bar when a preview is active
          if (plan != null) _buildBottomActionBar(plan, scheme, textTheme),
        ],
      ),
    );
  }

  Widget _buildNotConfiguredBanner(ColorScheme scheme, TextTheme textTheme) {
    final sem = AppSemanticColors.of(context);
    final warnBg = sem.warningContainer;
    final warnFg = sem.onWarningContainer;
    final warnBorder = warnFg.withValues(alpha: 0.25);
    final warnIconBg = warnFg.withValues(alpha: 0.12);

    final title = _isExcel
        ? 'Brak połączenia z plikiem Excel / OneDrive'
        : 'Brak połączenia z Arkuszem Google';
    final subtitle = _isExcel
        ? 'Wybierz plik .xlsx lub zaloguj się przez Microsoft 365 w Ustawieniach (tylko odczyt).'
        : 'Skonfiguruj połączenie w Ustawieniach, aby synchronizować dane.';

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: warnBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: warnBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final iconBox = Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: warnIconBg,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                _isExcel ? Icons.description_outlined : Icons.cloud_off_outlined,
                color: warnFg,
              ),
            );
            final textCol = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.titleMedium?.copyWith(
                    color: warnFg,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: textTheme.bodySmall?.copyWith(
                    color: warnFg.withValues(alpha: 0.88),
                  ),
                ),
              ],
            );
            final settingsBtn = FilledButton.icon(
              onPressed: widget.onOpenSettings,
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('Przejdź do ustawień'),
            );

            if (constraints.maxWidth >= 640) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  iconBox,
                  const SizedBox(width: 14),
                  Expanded(child: textCol),
                  const SizedBox(width: 14),
                  settingsBtn,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    iconBox,
                    const SizedBox(width: 14),
                    Expanded(child: textCol),
                  ],
                ),
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerRight, child: settingsBtn),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSourceDot(bool connected, ColorScheme scheme) {
    final color = connected
        ? (scheme.brightness == Brightness.dark
            ? const Color(0xFF7BE495)
            : const Color(0xFF1B8A3C))
        : scheme.outline.withValues(alpha: 0.6);
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
    );
  }

  Widget _buildDirectionCard(ColorScheme scheme, TextTheme textTheme) {
    final isImport = _isExcel || _direction == SyncDirection.importFromSheet;

    final sourceSwitcher = SegmentedButton<SyncSource>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: SyncSource.googleSheets,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSourceDot(_config.isGoogleConfigured, scheme),
              const SizedBox(width: 8),
              const Text('Google Sheets'),
            ],
          ),
        ),
        ButtonSegment(
          value: SyncSource.microsoftExcel,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSourceDot(_config.isMicrosoftConfigured, scheme),
              const SizedBox(width: 8),
              const Text('Excel / Microsoft'),
            ],
          ),
        ),
      ],
      selected: {_source},
      onSelectionChanged: (_isLoadingPreview || _isApplying)
          ? null
          : (selected) => _selectSource(selected.first),
    );

    final Widget modeControl = _isExcel
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 17,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Text(
                  'Import: Excel → Program (tylko odczyt)',
                  style: textTheme.labelLarge?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          )
        : SegmentedButton<SyncDirection>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: SyncDirection.importFromSheet,
                icon: Icon(Icons.cloud_download_outlined),
                label: Text('Import: Arkusz → Program'),
              ),
              ButtonSegment(
                value: SyncDirection.exportToSheet,
                icon: Icon(Icons.cloud_upload_outlined),
                label: Text('Eksport: Program → Arkusz'),
              ),
            ],
            selected: {_direction},
            onSelectionChanged: (_isLoadingPreview || _isApplying)
                ? null
                : (selected) {
                    setState(() {
                      _direction = selected.first;
                      _deleteMissing = false;
                      _lastSuccessBanner = null;
                    });
                    _rebuildPlanFromCache();
                  },
          );

    final primaryActionButton = FilledButton.icon(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        textStyle: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      onPressed:
          (!_isActiveSourceConfigured || _isLoadingPreview || _isApplying)
              ? null
              : _runDryRunPreview,
      icon: _isLoadingPreview
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.compare_arrows_rounded, size: 20),
      label: Text(
        _isLoadingPreview ? 'Sprawdzanie...' : 'Sprawdź różnice',
      ),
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row 1: Source switcher (Google Sheets vs Excel / Microsoft)
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Źródło:',
                  style: textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                sourceSwitcher,
              ],
            ),
            const SizedBox(height: 14),

            // Row 2: Direction / read-only mode grouped directly with primary CTA
            // (left-aligned with consistent spacing — avoids huge wide-screen gap)
            Wrap(
              spacing: 14,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                modeControl,
                primaryActionButton,
              ],
            ),
            const SizedBox(height: 16),

            // Safety options
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                if (isImport)
                  ExpressiveTogglePill(
                    label: 'Zachowaj polskie ceny',
                    subtitle: 'cena_pl, kurs EUR i wagi zostają w bazie',
                    icon: Icons.monetization_on_outlined,
                    selected: _preserveLocalPrices,
                    onSelected: (v) {
                      setState(() => _preserveLocalPrices = v);
                      _rebuildPlanFromCache();
                    },
                  ),
                ExpressiveTogglePill(
                  label: isImport
                      ? 'Usuń brakujące z bazy'
                      : 'Usuń brakujące z arkusza',
                  subtitle: _deleteMissing
                      ? 'Uwaga: brakujące auta zostaną usunięte'
                      : 'Domyślnie wyłączone — nic nie usuwa',
                  icon: Icons.delete_outline,
                  selected: _deleteMissing,
                  selectedColor: scheme.errorContainer,
                  onSelectedColor: scheme.onErrorContainer,
                  onSelected: (v) {
                    setState(() => _deleteMissing = v);
                    _rebuildPlanFromCache();
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.55),
            ),
            const SizedBox(height: 10),

            // Concise single-line hint & last fetch timestamp
            Row(
              children: [
                Icon(
                  _isExcel ? Icons.shield_outlined : Icons.info_outline,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _isExcel
                        ? 'Tryb tylko do odczytu — plik Excel / OneDrive nigdy nie jest zapisywany. Przed importem powstanie kopia zapasowa.'
                        : (isImport
                            ? 'Przed zapisem zobaczysz podgląd zmian i powstanie kopia zapasowa.'
                            : 'Aktualizuje tylko zmiany — zachowuje kolory i układ arkusza.'),
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_lastFetchedSheet != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    'Ostatni odczyt: ${_dateTimeFmt.format(_lastFetchedSheet!.fetchedAt.toLocal())}',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewControlsSection(
    SyncPlan plan,
    List<TruckSyncItem> items,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final isImport = plan.direction == SyncDirection.importFromSheet;
    final sem = AppSemanticColors.of(context);
    final expandableIds = [
      for (final item in items)
        if (item.fieldDiffs.isNotEmpty ||
            item.kind == SyncItemKind.create ||
            item.kind == SyncItemKind.onlyInTarget)
          item.truckId,
    ];
    final allExpanded = expandableIds.isNotEmpty &&
        expandableIds.every(_expandedTruckIds.contains);

    final createTile = _MetricTile(
      label: isImport ? 'Nowe w bazie' : 'Do dopisania w arkuszu',
      count: plan.toCreate.length,
      icon: Icons.add_circle_outline,
      containerColor: sem.profitContainer,
      onContainerColor: sem.onProfitContainer,
      selected: _filter == _PreviewFilter.create,
      onTap: () => setState(() => _filter = _PreviewFilter.create),
    );
    final updateTile = _MetricTile(
      label: 'Do aktualizacji',
      count: plan.toUpdate.length,
      icon: Icons.edit_note_outlined,
      containerColor: sem.warningContainer,
      onContainerColor: sem.onWarningContainer,
      selected: _filter == _PreviewFilter.update,
      onTap: () => setState(() => _filter = _PreviewFilter.update),
    );
    final targetTile = _MetricTile(
      label: isImport
          ? (plan.deleteMissing
              ? 'Do usunięcia z bazy'
              : 'Tylko w bazie (zachowane)')
          : (plan.deleteMissing
              ? 'Do usunięcia z arkusza'
              : 'Tylko w arkuszu (zachowane)'),
      count: plan.onlyInTarget.length,
      icon: plan.deleteMissing
          ? Icons.delete_forever_outlined
          : Icons.inventory_2_outlined,
      containerColor:
          plan.deleteMissing ? sem.lossContainer : scheme.surfaceContainerHighest,
      onContainerColor:
          plan.deleteMissing ? sem.onLossContainer : scheme.onSurfaceVariant,
      selected: _filter == _PreviewFilter.onlyInTarget,
      onTap: () => setState(() => _filter = _PreviewFilter.onlyInTarget),
    );
    final unchangedTile = _MetricTile(
      label: 'Bez zmian (zgodne)',
      count: plan.unchanged.length,
      icon: Icons.check_circle_outline,
      containerColor: scheme.surfaceContainerHigh,
      onContainerColor: scheme.onSurface,
      selected: _filter == _PreviewFilter.unchanged,
      onTap: () => setState(() => _filter = _PreviewFilter.unchanged),
    );

    final warningsToShow = _showAllWarnings
        ? plan.parseWarnings
        : plan.parseWarnings.take(12);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExpressiveSectionTitle(
          title: 'PODGLĄD ZMIAN (${plan.sheetName})',
          icon: Icons.compare_arrows_rounded,
          trailing: Text(
            'Sprawdzono: ${plan.items.length} aut',
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 12),

        // 4 KPI summary cards (4-across on wide desktop, 2x2 on compact)
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 920) {
              return Row(
                children: [
                  Expanded(child: createTile),
                  const SizedBox(width: 12),
                  Expanded(child: updateTile),
                  const SizedBox(width: 12),
                  Expanded(child: targetTile),
                  const SizedBox(width: 12),
                  Expanded(child: unchangedTile),
                ],
              );
            }
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(child: createTile),
                    const SizedBox(width: 12),
                    Expanded(child: updateTile),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: targetTile),
                    const SizedBox(width: 12),
                    Expanded(child: unchangedTile),
                  ],
                ),
              ],
            );
          },
        ),

        // Parser warnings (animated + expandable when > 12)
        if (plan.parseWarnings.isNotEmpty) ...[
          const SizedBox(height: 14),
          Card(
            elevation: 0,
            color: sem.warningContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: sem.onWarningContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Uwagi dotyczące formatu danych w arkuszu (${plan.parseWarnings.length})',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: sem.onWarningContainer,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _showWarnings = !_showWarnings),
                        child: Text(_showWarnings ? 'Ukryj' : 'Pokaż'),
                      ),
                    ],
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: _showWarnings
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 6),
                              for (final w in warningsToShow)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '• $w',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: sem.onWarningContainer,
                                    ),
                                  ),
                                ),
                              if (plan.parseWarnings.length > 12)
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () => setState(
                                    () => _showAllWarnings = !_showAllWarnings,
                                  ),
                                  icon: Icon(
                                    _showAllWarnings
                                        ? Icons.unfold_less_rounded
                                        : Icons.unfold_more_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    _showAllWarnings
                                        ? 'Pokaż mniej'
                                        : 'Pokaż wszystkie (${plan.parseWarnings.length})',
                                  ),
                                ),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ],

        // Filter bar, expand/collapse toggle, & search
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final filterChips = Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: Text(
                    'Wszystkie różnice (${plan.toCreate.length + plan.toUpdate.length + plan.onlyInTarget.length})',
                  ),
                  selected: _filter == _PreviewFilter.changesOnly,
                  onSelected: (_) =>
                      setState(() => _filter = _PreviewFilter.changesOnly),
                ),
                FilterChip(
                  label: Text('Nowe (${plan.toCreate.length})'),
                  selected: _filter == _PreviewFilter.create,
                  onSelected: (_) =>
                      setState(() => _filter = _PreviewFilter.create),
                ),
                FilterChip(
                  label: Text('Zmienione (${plan.toUpdate.length})'),
                  selected: _filter == _PreviewFilter.update,
                  onSelected: (_) =>
                      setState(() => _filter = _PreviewFilter.update),
                ),
                FilterChip(
                  label: Text(
                    '${isImport ? 'Tylko w bazie' : 'Tylko w arkuszu'} (${plan.onlyInTarget.length})',
                  ),
                  selected: _filter == _PreviewFilter.onlyInTarget,
                  onSelected: (_) =>
                      setState(() => _filter = _PreviewFilter.onlyInTarget),
                ),
                FilterChip(
                  label: Text('Bez zmian (${plan.unchanged.length})'),
                  selected: _filter == _PreviewFilter.unchanged,
                  onSelected: (_) =>
                      setState(() => _filter = _PreviewFilter.unchanged),
                ),
              ],
            );

            final trailingControls = Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (expandableIds.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        if (allExpanded) {
                          _expandedTruckIds.removeAll(expandableIds);
                        } else {
                          _expandedTruckIds.addAll(expandableIds);
                        }
                      });
                    },
                    icon: Icon(
                      allExpanded
                          ? Icons.unfold_less_rounded
                          : Icons.unfold_more_rounded,
                      size: 17,
                    ),
                    label: Text(
                      allExpanded ? 'Zwiń wszystkie' : 'Rozwiń wszystkie',
                    ),
                  ),
                SizedBox(
                  width: 240,
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _searchController,
                    builder: (context, searchVal, _) => TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Szukaj auta lub dostawcy...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        suffixIcon: searchVal.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Wyczyść',
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () {
                                  _searchController.clear();
                                  _onSearchInputChanged('', plan.items.length);
                                },
                              ),
                      ),
                      onChanged: (v) =>
                          _onSearchInputChanged(v, plan.items.length),
                    ),
                  ),
                ),
              ],
            );

            if (constraints.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: filterChips),
                  const SizedBox(width: 12),
                  trailingControls,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                filterChips,
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: trailingControls),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildBottomActionBar(
    SyncPlan plan,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final isImport = plan.direction == SyncDirection.importFromSheet;
    final summary = plan.hasChanges
        ? 'Do zastosowania: +${plan.toCreate.length} nowych, '
            '${plan.toUpdate.length} do aktualizacji'
            '${plan.toDelete.isNotEmpty ? ', ${plan.toDelete.length} DO USUNIĘCIA' : ''}'
        : 'Brak zmian do zapisania — wszystkie porównane rekordy są zgodne.';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final statusText = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                summary,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: plan.toDelete.isNotEmpty ? scheme.error : null,
                ),
              ),
              if (plan.hasChanges)
                Text(
                  isImport
                      ? 'Przed zapisem powstanie automatyczna kopia zapasowa obecnej bazy.'
                      : 'Zostaną wysłane tylko nowe i zmienione auta; kolumny A i J pozostaną nietknięte.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          );

          final applyButton = FilledButton.icon(
            style: plan.toDelete.isNotEmpty
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: (!plan.hasChanges || _isApplying || _isLoadingPreview)
                ? null
                : _confirmAndApplyPlan,
            icon: _isApplying
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    isImport
                        ? Icons.download_done_rounded
                        : Icons.cloud_upload_rounded,
                  ),
            label: Text(
              _isApplying
                  ? 'Zapisywanie...'
                  : (isImport
                      ? 'Zastosuj import (zapisz w bazie)'
                      : 'Wyślij zmiany do Arkusza Google'),
            ),
          );

          if (constraints.maxWidth >= 680) {
            return Row(
              children: [
                Icon(
                  plan.hasChanges
                      ? Icons.pending_actions_outlined
                      : Icons.check_circle,
                  color:
                      plan.toDelete.isNotEmpty ? scheme.error : scheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(child: statusText),
                const SizedBox(width: 16),
                applyButton,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    plan.hasChanges
                        ? Icons.pending_actions_outlined
                        : Icons.check_circle,
                    color: plan.toDelete.isNotEmpty
                        ? scheme.error
                        : scheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: statusText),
                ],
              ),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerRight, child: applyButton),
            ],
          );
        },
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.count,
    required this.icon,
    required this.containerColor,
    required this.onContainerColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final IconData icon;
  final Color containerColor;
  final Color onContainerColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: containerColor,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? scheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: onContainerColor, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: onContainerColor,
                            height: 1.0,
                          ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: onContainerColor.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TruckDiffCard extends StatelessWidget {
  const _TruckDiffCard({
    super.key,
    required this.item,
    required this.direction,
    required this.borderRadius,
    required this.expanded,
    required this.onToggle,
    this.onOpenTruck,
  });

  final TruckSyncItem item;
  final SyncDirection direction;
  final BorderRadius borderRadius;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback? onOpenTruck;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = AppSemanticColors.of(context);
    final truck = item.resolvedTruck ?? item.targetTruck ?? item.sourceTruck;

    final (badgeLabel, badgeBg, badgeFg) = switch (item.kind) {
      SyncItemKind.create => (
          direction == SyncDirection.importFromSheet ? 'NOWE' : 'DO DOPISANIA',
          sem.profitContainer,
          sem.onProfitContainer,
        ),
      SyncItemKind.update => (
          'ZMIENIONE (${item.fieldDiffs.length})',
          sem.warningContainer,
          sem.onWarningContainer,
        ),
      SyncItemKind.onlyInTarget => item.willDelete
          ? (
              'DO USUNIĘCIA',
              sem.lossContainer,
              sem.onLossContainer,
            )
          : (
              'ZACHOWANE',
              scheme.surfaceContainerHighest,
              scheme.onSurfaceVariant,
            ),
      SyncItemKind.unchanged => (
          'BEZ ZMIAN',
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
        ),
    };

    final hasExpandableBody = item.fieldDiffs.isNotEmpty ||
        item.kind == SyncItemKind.create ||
        item.kind == SyncItemKind.onlyInTarget;

    final idBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.truckId,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: scheme.onPrimaryContainer,
            ),
          ),
          if (onOpenTruck != null) ...[
            const SizedBox(width: 4),
            Icon(
              Icons.open_in_new_rounded,
              size: 13,
              color: scheme.onPrimaryContainer,
            ),
          ],
        ],
      ),
    );

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: hasExpandableBody ? onToggle : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (onOpenTruck != null)
                    Tooltip(
                      message: 'Otwórz szczegóły auta w bazie',
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: onOpenTruck,
                          child: idBadge,
                        ),
                      ),
                    )
                  else
                    idBadge,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            if (truck != null && truck.dostawca.isNotEmpty)
                              truck.dostawca,
                            if (truck != null && truck.goodsSummary.isNotEmpty)
                              truck.goodsSummary,
                          ].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (truck?.dataZaladunku != null)
                          Text(
                            'Załadunek: ${AppFormatters.formatDate(truck!.dataZaladunku)}'
                            '${truck.firmaTransportowa.isNotEmpty ? ' • ${truck.firmaTransportowa}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badgeLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: badgeFg,
                      ),
                    ),
                  ),
                  if (hasExpandableBody) ...[
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        Icons.expand_more,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: (expanded && hasExpandableBody)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 12),
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          if (item.kind == SyncItemKind.update)
                            for (final diff in item.fieldDiffs)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 170,
                                      child: Text(
                                        diff.label,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text.rich(
                                        TextSpan(
                                          style:
                                              const TextStyle(fontSize: 12.5),
                                          children: [
                                            TextSpan(
                                              text: diff.before,
                                              style: TextStyle(
                                                color: scheme.error,
                                                decoration:
                                                    TextDecoration.lineThrough,
                                              ),
                                            ),
                                            TextSpan(
                                              text: '  →  ',
                                              style: TextStyle(
                                                color: scheme.onSurfaceVariant,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            TextSpan(
                                              text: diff.after,
                                              style: TextStyle(
                                                color: scheme.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                          else if (item.kind == SyncItemKind.create &&
                              truck != null)
                            Text(
                              'Towary (${truck.goods.length}): '
                              '${truck.goods.isEmpty ? 'brak' : truck.goods.map((g) => '${g.towar} (${g.iloscPalet} pal., ${g.cena} €)').join('; ')}\n'
                              'Nr rej.: ${truck.nrRejAuta.isEmpty ? '—' : truck.nrRejAuta} • '
                              'Fracht: ${truck.stawkaZaFrachtEuro.isEmpty ? '—' : '${truck.stawkaZaFrachtEuro} €'} • '
                              'Uwagi: ${truck.uwagi.isEmpty ? '—' : truck.uwagi}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            )
                          else if (item.kind == SyncItemKind.onlyInTarget)
                            Text(
                              item.willDelete
                                  ? 'To auto istnieje tylko po stronie docelowej i zostanie USUNIĘTE po zatwierdzeniu.'
                                  : 'To auto nie występuje po stronie źródłowej, ale w bezpiecznym trybie zostanie ZACHOWANE bez zmian.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: item.willDelete
                                    ? scheme.error
                                    : scheme.onSurfaceVariant,
                                fontWeight: item.willDelete
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.icon,
    required this.title,
    required this.message,
    required this.containerColor,
    required this.onContainerColor,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color containerColor;
  final Color onContainerColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: onContainerColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: onContainerColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    color: onContainerColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
