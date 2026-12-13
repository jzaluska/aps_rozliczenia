import 'package:material_ui/material_ui.dart';

import '../dialogs/show_truck.dart';
import '../dialogs/sledzik_settings_dialog.dart';
import '../models/sledzik.dart';
import '../models/truck.dart';
import '../services/imap_client.dart';
import '../services/sledzik_store.dart';
import '../state/app_navigation.dart';
import '../state/app_settings.dart';
import '../state/truck_repository.dart';
import '../utils/formatters.dart';
import '../utils/sledzik_parser.dart';
import '../widgets/expressive.dart';
import '../widgets/produce_icon.dart';
import '../widgets/state_views.dart';

/// Turkish truck email tracker (`Śledzik` tab): fetches recent location emails
/// read-only via IMAP, matches plates against `TruckRepository`, highlights
/// Chyżne / SK Sahy imminent arrivals, and saves selected planned unloading
/// dates into existing `trucks.data_rozladunku`.
class SledzikPage extends StatefulWidget {
  const SledzikPage({
    super.key,
    this.storeOverride,
    this.imapClientOverride,
    this.trucksOverride,
    this.onSavePlannedDatesOverride,
    this.nowOverride,
  });

  final SledzikStore? storeOverride;
  final SledzikImapClient? imapClientOverride;
  final List<Truck>? trucksOverride;
  final Future<void> Function(Map<String, DateTime> plannedUnloadingDates)?
      onSavePlannedDatesOverride;
  final DateTime? nowOverride;

  @override
  State<SledzikPage> createState() => _SledzikPageState();
}

class _SledzikPageState extends State<SledzikPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  String _searchQuery = '';
  bool _isCheckingMail = false;
  bool _isSavingDb = false;
  final Set<String> _savingTruckIds = <String>{};
  String? _errorMessage;

  SledzikStore get _store => widget.storeOverride ?? SledzikStore.instance;
  SledzikImapClient get _imapClient =>
      widget.imapClientOverride ?? const DartImapClient();

  @override
  void initState() {
    super.initState();
    if (!_store.isLoaded) {
      _store.load();
    }
    if (widget.trucksOverride == null) {
      TruckRepository.instance.loadTrucks();
    }
    AppNavigationController.instance.registerTabActions(
      AppTabIndex.sledzik,
      onFocusSearch: () {
        if (!mounted) return;
        _searchFocusNode.requestFocus();
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      },
      onRefresh: () {
        if (mounted && !_isCheckingMail) {
          _checkEmails();
        }
      },
    );
  }

  @override
  void dispose() {
    AppNavigationController.instance.unregisterTabActions(AppTabIndex.sledzik);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openSettings({int initialTab = 0}) async {
    final saved = await showAppDialog<bool>(
      context: context,
      builder: (_) => SledzikSettingsDialog(
        storeOverride: _store,
        imapClientOverride: _imapClient,
        initialTab: initialTab,
      ),
    );
    if (saved == true && mounted) {
      setState(() => _errorMessage = null);
    }
  }

  Future<void> _checkEmails() async {
    if (_isCheckingMail) return;
    if (!_store.isLoaded) {
      await _store.load();
    }
    if (!mounted) return;

    if (!_store.isImapConfigured) {
      final saved = await showAppDialog<bool>(
        context: context,
        builder: (_) => SledzikSettingsDialog(
          storeOverride: _store,
          imapClientOverride: _imapClient,
        ),
      );
      if (saved != true || !_store.isImapConfigured || !mounted) return;
    }

    setState(() {
      _isCheckingMail = true;
      _errorMessage = null;
    });

    try {
      if (widget.trucksOverride == null &&
          !TruckRepository.instance.hasLoadedOnce) {
        await TruckRepository.instance.loadTrucks();
      }
      final trucks = widget.trucksOverride ?? TruckRepository.instance.trucks;
      final config = _store.config;

      final fetchResult = await _imapClient.fetchLatestMatchingEmails(
        config: config.imap,
        rules: config.senderRules,
        hasTrackableLines: (msg) =>
            SledzikParser.parseEmailBody(msg.bodyText).isNotEmpty,
        now: widget.nowOverride,
      );

      final snapshot = SledzikParser.buildSnapshot(
        emails: fetchResult.messages,
        trucks: trucks,
        config: config,
        usedDaysBack: fetchResult.usedDaysBack,
        now: widget.nowOverride,
        existingLastDbSyncAt: _store.snapshot?.lastDbSyncAt,
      );

      await _store.saveSnapshot(snapshot);
      if (!mounted) return;

      final msgText = fetchResult.usedDaysBack < 0 ||
              (snapshot.matchedEntries.isEmpty &&
                  snapshot.unmatchedEntries.isEmpty)
          ? 'Brak maili z lokalizacjami aut z ostatnich ${config.imap.maxLookbackDays} dni.'
          : 'Sprawdzono maile (${_daysBackLabel(fetchResult.usedDaysBack)}): dopasowano ${snapshot.matchedEntries.length} ${AppFormatters.pluralizePl(snapshot.matchedEntries.length, one: 'auto', few: 'auta', many: 'aut')}.';

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msgText)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = AppFormatters.cleanErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isCheckingMail = false);
    }
  }

  Future<void> _persistPlannedUnloadingDates(
    Map<String, DateTime> updates, {
    required String successMessage,
  }) async {
    if (widget.onSavePlannedDatesOverride != null) {
      await widget.onSavePlannedDatesOverride!(updates);
    } else {
      await TruckRepository.instance.updateTrucksPlannedUnloadingDates(
        updates,
      );
    }
    await _store.markPlannedDatesSaved(
      updates,
      widget.nowOverride ?? DateTime.now(),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(successMessage)));
  }

  DateTime? _currentDbDateFor(SledzikTrackingEntry entry, Truck? truck) {
    return _resolveCurrentDbDate(
      entry,
      truck,
      preferEntryDbDate: widget.trucksOverride != null,
    );
  }

  bool _hasPendingChange(SledzikTrackingEntry entry, Truck? truck) {
    return _hasPendingPlannedDateChange(
      entry,
      truck,
      preferEntryDbDate: widget.trucksOverride != null,
    );
  }

  Future<void> _savePlannedUnloadingDates(Map<String, Truck> trucksById) async {
    final snapshot = _store.snapshot;
    if (snapshot == null || _isSavingDb || _savingTruckIds.isNotEmpty) return;

    final updates = <String, DateTime>{};
    for (final entry in snapshot.matchedEntries) {
      final id = entry.truckId;
      final date = entry.effectivePlannedUnloadingDate;
      if (id == null || date == null) continue;
      if (_hasPendingChange(entry, trucksById[id])) {
        updates[id] = date;
      }
    }
    if (updates.isEmpty) return;

    setState(() {
      _isSavingDb = true;
      _errorMessage = null;
    });

    try {
      await _persistPlannedUnloadingDates(
        updates,
        successMessage:
            'Zapisano planowane rozładowanie dla ${updates.length} '
            '${AppFormatters.pluralizePl(updates.length, one: 'auta', few: 'aut', many: 'aut')}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorMessage =
            'Błąd zapisu planowanego rozładowania: ${AppFormatters.cleanErrorMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _isSavingDb = false);
    }
  }

  Future<void> _saveSinglePlannedUnloadingDate(
    SledzikTrackingEntry entry, {
    DateTime? overrideDate,
  }) async {
    final truckId = entry.truckId;
    final plannedDate = overrideDate ?? entry.effectivePlannedUnloadingDate;
    if (truckId == null ||
        plannedDate == null ||
        _isSavingDb ||
        _savingTruckIds.contains(truckId)) {
      return;
    }

    setState(() {
      _savingTruckIds.add(truckId);
      _errorMessage = null;
    });

    try {
      await _persistPlannedUnloadingDates(
        {truckId: plannedDate},
        successMessage:
            'Zapisano planowane rozładowanie dla auta $truckId (${AppFormatters.formatDotDate(plannedDate)}).',
      );
      if (overrideDate != null) {
        await _store.updatePlannedUnloadingDate(truckId, plannedDate);
      }
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorMessage =
            'Błąd zapisu planowanego rozładowania ($truckId): ${AppFormatters.cleanErrorMessage(e)}',
      );
    } finally {
      if (mounted) {
        setState(() => _savingTruckIds.remove(truckId));
      }
    }
  }

  Future<void> _pickAndSavePlannedUnloadingDate(
    SledzikTrackingEntry entry,
    DateTime? currentDbDate,
  ) async {
    final truckId = entry.truckId;
    if (truckId == null || _isSavingDb || _savingTruckIds.contains(truckId)) {
      return;
    }
    final now = widget.nowOverride ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: currentDbDate ?? entry.effectivePlannedUnloadingDate ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked == null || !mounted) return;
    await _saveSinglePlannedUnloadingDate(entry, overrideDate: picked);
  }

  List<SledzikTrackingEntry> _filterEntries(List<SledzikTrackingEntry> list) {
    final q = SledzikParser.normalizeSearchText(_searchQuery);
    if (q.isEmpty) return list;
    return list.where((e) {
      final hay = SledzikParser.normalizeSearchText(
        '${e.truckId ?? ''} ${e.nrRejAuta} ${e.dostawca} ${e.towarySummary} ${e.rawLocation} ${e.matchedRuleName ?? ''}',
      );
      return hay.contains(q);
    }).toList(growable: false);
  }

  String _daysBackLabel(int usedDaysBack) {
    return switch (usedDaysBack) {
      0 => 'z dzisiaj',
      1 => 'wczoraj',
      > 1 => 'sprzed $usedDaysBack dni',
      _ => 'brak nowych raportów',
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final repo = TruckRepository.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([_store, repo]),
      builder: (context, _) {
        final snapshot = _store.snapshot;
        final configured = _store.isImapConfigured;
        final subtitle = snapshot == null
            ? (configured
                ? 'Kliknij „Sprawdź maile”, aby pobrać aktualne lokalizacje aut tureckich'
                : 'Skonfiguruj połączenie IMAP w ustawieniach, aby sprawdzać maile')
            : 'Ostatnie sprawdzenie: ${AppFormatters.formatDotDate(snapshot.checkedAt)} '
                '${AppFormatters.formatTimeHms(snapshot.checkedAt)} • '
                'Przeskanowano: ${snapshot.scannedEmailCount} '
                '(${_daysBackLabel(snapshot.usedDaysBack)})';

        return Column(
          children: [
            ExpressivePageHeader(
              icon: Icons.travel_explore_rounded,
              title: 'Śledzik',
              subtitle: subtitle,
              trailing: Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Szukaj auta, nr rej., lokalizacji...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Wyczyść',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _isCheckingMail ? null : _checkEmails,
                    icon: _isCheckingMail
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.mark_email_read_outlined, size: 19),
                    label: Text(
                      _isCheckingMail ? 'Sprawdzanie...' : 'Sprawdź maile',
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Ustawienia Śledzika (IMAP i reguły ETA)',
                    onPressed: () => _openSettings(),
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            if (_errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                child: Material(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(
                              color: scheme.onErrorContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Zamknij',
                          icon: Icon(
                            Icons.close,
                            size: 18,
                            color: scheme.onErrorContainer,
                          ),
                          onPressed: () =>
                              setState(() => _errorMessage = null),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(
              child: _buildBody(
                context,
                scheme,
                snapshot,
                configured,
                widget.trucksOverride ?? repo.trucks,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    ColorScheme scheme,
    SledzikSnapshot? snapshot,
    bool configured,
    List<Truck> allTrucks,
  ) {
    if (!configured && snapshot == null) {
      return EmptyStateView(
        icon: Icons.mark_email_unread_outlined,
        title: 'Skonfiguruj pocztę IMAP dla Śledzika',
        subtitle:
            'Podaj serwer IMAP, login i hasło (tylko do odczytu), aby sprawdzać maile z lokalizacjami aut tureckich.',
        action: FilledButton.icon(
          onPressed: () => _openSettings(),
          icon: const Icon(Icons.settings_outlined),
          label: const Text('Skonfiguruj IMAP i reguły'),
        ),
      );
    }

    if (snapshot == null) {
      return EmptyStateView(
        icon: Icons.travel_explore_outlined,
        title: 'Brak pobranych danych',
        subtitle:
            'Kliknij „Sprawdź maile”, aby pobrać najnowszy raport lokalizacji aut.',
        action: FilledButton.icon(
          onPressed: _isCheckingMail ? null : _checkEmails,
          icon: const Icon(Icons.mark_email_read_outlined),
          label: const Text('Sprawdź maile'),
        ),
      );
    }

    if (snapshot.matchedEntries.isEmpty && snapshot.unmatchedEntries.isEmpty) {
      return EmptyStateView(
        icon: Icons.inbox_outlined,
        title:
            'Brak maili z lokalizacjami aut z ostatnich ${_store.config.imap.maxLookbackDays} dni',
        subtitle:
            'Sprawdzono bieżący dzień oraz maksymalnie ${_store.config.imap.maxLookbackDays} dni wstecz.',
        action: FilledButton.tonalIcon(
          onPressed: _isCheckingMail ? null : _checkEmails,
          icon: const Icon(Icons.refresh),
          label: const Text('Sprawdź ponownie'),
        ),
      );
    }

    final matched = _filterEntries(snapshot.matchedEntries);
    final unmatched = _filterEntries(snapshot.unmatchedEntries);
    final totalMatched = snapshot.matchedEntries.length;
    final trucksById = {for (final t in allTrucks) t.id: t};
    final pendingChangesCount = snapshot.matchedEntries
        .where((e) => _hasPendingChange(e, e.truckId != null ? trucksById[e.truckId!] : null))
        .length;
    final imminentCount =
        snapshot.matchedEntries.where((e) => e.isImminent).length;

    return Column(
      children: [
        if (snapshot.matchedEntries.isNotEmpty)
          _buildPublishBar(
            context,
            scheme,
            snapshot: snapshot,
            trucksById: trucksById,
            totalMatched: totalMatched,
            pendingChangesCount: pendingChangesCount,
            imminentCount: imminentCount,
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
            children: [
              if (matched.isEmpty && _searchQuery.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'Brak dopasowanych aut dla zapytania „$_searchQuery”.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                for (var i = 0; i < matched.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _MatchedTrackingCard(
                    entry: matched[i],
                    truck: matched[i].truckId != null
                        ? trucksById[matched[i].truckId!]
                        : null,
                    currentDbDate: _currentDbDateFor(
                      matched[i],
                      matched[i].truckId != null
                          ? trucksById[matched[i].truckId!]
                          : null,
                    ),
                    isSaving: _isSavingDb ||
                        (matched[i].truckId != null &&
                            _savingTruckIds.contains(matched[i].truckId)),
                    onSaveSingle: matched[i].truckId != null
                        ? () => _saveSinglePlannedUnloadingDate(matched[i])
                        : null,
                    onEditPlannedDate: matched[i].truckId != null
                        ? () => _pickAndSavePlannedUnloadingDate(
                              matched[i],
                              _currentDbDateFor(
                                matched[i],
                                trucksById[matched[i].truckId!],
                              ),
                            )
                        : null,
                    onOpenTruck: matched[i].truckId != null
                        ? () {
                            showAppDialog(
                              context: context,
                              builder: (_) =>
                                  ShowTruckDialog(truckId: matched[i].truckId!),
                            );
                          }
                        : null,
                  ),
                ],
              if (unmatched.isNotEmpty) ...[
                const SizedBox(height: 22),
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  color: scheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: scheme.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    initiallyExpanded: matched.isEmpty,
                    leading: Icon(
                      Icons.info_outline_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: Text(
                      'Nieprzypisane wpisy z maila (${unmatched.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Wpisy bez aktywnego auta w bazie (np. oczekiwanie na załadunek lub brak nr rej.) — tylko podgląd lokalny.',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    children: [
                      for (var i = 0; i < unmatched.length; i++) ...[
                        if (i > 0) const Divider(height: 12),
                        _UnmatchedTrackingRow(entry: unmatched[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static DateTime? _latestEmailSentAt(SledzikSnapshot snapshot) {
    DateTime? latest;
    for (final entry in snapshot.matchedEntries) {
      if (latest == null || entry.emailSentAt.isAfter(latest)) {
        latest = entry.emailSentAt;
      }
    }
    for (final entry in snapshot.unmatchedEntries) {
      if (latest == null || entry.emailSentAt.isAfter(latest)) {
        latest = entry.emailSentAt;
      }
    }
    return latest;
  }

  Widget _buildPublishBar(
    BuildContext context,
    ColorScheme scheme, {
    required SledzikSnapshot snapshot,
    required Map<String, Truck> trucksById,
    required int totalMatched,
    required int pendingChangesCount,
    required int imminentCount,
  }) {
    final sem = AppSemanticColors.of(context);
    final latestEmailAt = _latestEmailSentAt(snapshot);
    final busy = _isSavingDb || _savingTruckIds.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Dopasowane: $totalMatched',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              if (imminentCount > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: sem.warningContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Możliwy dojazd jutro: $imminentCount',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: sem.onWarningContainer,
                    ),
                  ),
                ),
              if (pendingChangesCount > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Do zmiany: $pendingChangesCount',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 16,
                      color: sem.onProfitContainer,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Wszystkie daty aktualne',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: sem.onProfitContainer,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (latestEmailAt != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.75),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.mail_outline_rounded,
                        size: 15,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Data maila: ${_formatDateHm(latestEmailAt)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              FilledButton.tonalIcon(
                onPressed: (busy || pendingChangesCount == 0)
                    ? null
                    : () => _savePlannedUnloadingDates(trucksById),
                icon: _isSavingDb
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.event_available_rounded, size: 18),
                label: Text(
                  pendingChangesCount > 0
                      ? 'Zapisz wszystkie ($pendingChangesCount)'
                      : 'Zapisz wszystkie',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

bool _sameCalendarDay(DateTime? a, DateTime? b) {
  if (a == null || b == null) return false;
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

DateTime? _resolveCurrentDbDate(
  SledzikTrackingEntry entry,
  Truck? truck, {
  required bool preferEntryDbDate,
}) {
  return preferEntryDbDate
      ? (entry.dataRozladunku ?? truck?.dataRozladunku)
      : (truck?.dataRozladunku ?? entry.dataRozladunku);
}

bool _hasPendingPlannedDateChange(
  SledzikTrackingEntry entry,
  Truck? truck, {
  required bool preferEntryDbDate,
}) {
  final plannedDate = entry.effectivePlannedUnloadingDate;
  if (entry.truckId == null || plannedDate == null) return false;
  final currentDbDate = _resolveCurrentDbDate(
    entry,
    truck,
    preferEntryDbDate: preferEntryDbDate,
  );
  return currentDbDate == null || !_sameCalendarDay(currentDbDate, plannedDate);
}

String _formatDateHm(DateTime dt) {
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '${AppFormatters.formatDotDate(dt)} $hh:$mm';
}

class _MatchedTrackingCard extends StatelessWidget {
  const _MatchedTrackingCard({
    required this.entry,
    required this.truck,
    required this.currentDbDate,
    this.isSaving = false,
    this.onSaveSingle,
    this.onEditPlannedDate,
    this.onOpenTruck,
  });

  final SledzikTrackingEntry entry;
  final Truck? truck;
  final DateTime? currentDbDate;
  final bool isSaving;
  final VoidCallback? onSaveSingle;
  final VoidCallback? onEditPlannedDate;
  final VoidCallback? onOpenTruck;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final sem = AppSemanticColors.of(context);
    final imminent = entry.isImminent;
    final plannedDate = entry.effectivePlannedUnloadingDate;

    final cardBg = imminent
        ? sem.warningContainer.withValues(alpha: 0.34)
        : scheme.surfaceContainerLow;
    final borderColor = imminent
        ? sem.onWarningContainer.withValues(alpha: 0.72)
        : scheme.outlineVariant.withValues(alpha: 0.75);

    return Card(
      margin: EdgeInsets.zero,
      elevation: imminent ? 2 : 0,
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: borderColor,
          width: imminent ? 2.0 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 860;

            final leftIdentityAndCargo = _buildLeftIdentitySection(
              scheme: scheme,
              textTheme: textTheme,
              sem: sem,
              imminent: imminent,
            );
            final locationAndTimeSection = _buildLocationAndTimeSection(
              scheme: scheme,
              textTheme: textTheme,
              sem: sem,
              imminent: imminent,
            );
            final plannedDateBox = _buildPlannedUnloadingBox(
              scheme: scheme,
              textTheme: textTheme,
              sem: sem,
              imminent: imminent,
              plannedDate: plannedDate,
              currentDbDate: currentDbDate,
            );

            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: leftIdentityAndCargo),
                  const SizedBox(width: 14),
                  Container(
                    width: 260,
                    padding: const EdgeInsets.only(left: 14),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                    child: locationAndTimeSection,
                  ),
                  const SizedBox(width: 12),
                  SizedBox(width: 236, child: plannedDateBox),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leftIdentityAndCargo,
                const SizedBox(height: 10),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 220, maxWidth: 300),
                      child: locationAndTimeSection,
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 220, maxWidth: 260),
                      child: plannedDateBox,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildLeftIdentitySection({
    required ColorScheme scheme,
    required TextTheme textTheme,
    required AppSemanticColors sem,
    required bool imminent,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Material(
              color: imminent ? sem.onWarningContainer : scheme.primary,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onOpenTruck,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Text(
                    entry.truckId ?? '',
                    style: TextStyle(
                      color: imminent
                          ? sem.warningContainer
                          : scheme.onPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ),
            ),
            Text(
              entry.dostawca.isNotEmpty
                  ? entry.dostawca
                  : 'Brak dostawcy',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: imminent ? FontWeight.w800 : FontWeight.w700,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.directions_car_outlined,
                    size: 14,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      entry.nrRejAuta,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (entry.goodsLabels.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              if (truck != null && truck!.goods.isNotEmpty) ...[
                TruckProduceIconsRow(
                  goods: truck!.goods,
                  iconSize: 20,
                  showUnknownChips: false,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  entry.goodsLabels.join(' • '),
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              'Data maila: ${_formatDateHm(entry.emailSentAt)}',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (entry.previousSightings.isNotEmpty)
              Text(
                'Wcześniej: ${entry.previousSightings.map((h) => '${AppFormatters.formatDotDate(h.reportDate)}: ${h.rawLocation}').join(' | ')}',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildLocationAndTimeSection({
    required ColorScheme scheme,
    required TextTheme textTheme,
    required AppSemanticColors sem,
    required bool imminent,
  }) {
    final predictedValue = entry.etaDateRangeLabel.isNotEmpty
        ? '${entry.etaDaysLabel} • ${entry.etaDateRangeLabel}'
        : entry.etaDaysLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: imminent ? sem.warningContainer : scheme.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: imminent
                  ? sem.onWarningContainer.withValues(alpha: 0.55)
                  : scheme.outlineVariant,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.place_outlined,
                size: 16,
                color: imminent ? sem.onWarningContainer : scheme.primary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  entry.rawLocation,
                  style: TextStyle(
                    fontSize: imminent ? 14.5 : 13.5,
                    fontWeight: imminent ? FontWeight.w900 : FontWeight.w700,
                    color: imminent ? sem.onWarningContainer : scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (imminent) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: sem.warningContainer,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: sem.onWarningContainer.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.priority_high_rounded,
                  size: 14,
                  color: sem.onWarningContainer,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Możliwy dojazd jutro!',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: sem.onWarningContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.schedule_outlined,
                size: 15,
                color: imminent
                    ? sem.onWarningContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Przewidywany czas',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    predictedValue,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: imminent
                          ? sem.onWarningContainer
                          : scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (entry.supplierOffsetLabel != null) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: sem.profitContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              entry.supplierOffsetLabel!,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: sem.onProfitContainer,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPlannedUnloadingBox({
    required ColorScheme scheme,
    required TextTheme textTheme,
    required AppSemanticColors sem,
    required bool imminent,
    required DateTime? plannedDate,
    required DateTime? currentDbDate,
  }) {
    final isChanged = plannedDate != null &&
        (currentDbDate == null || !_sameCalendarDay(currentDbDate, plannedDate));

    if (plannedDate != null && isChanged) {
      final boxBg = imminent
          ? sem.warningContainer.withValues(alpha: 0.55)
          : scheme.primaryContainer.withValues(alpha: 0.65);
      final accent = imminent ? sem.onWarningContainer : scheme.primary;
      final onAccent =
          imminent ? sem.warningContainer : scheme.onPrimary;

      return Tooltip(
        message: 'Zapisz planowane rozładowanie dla tego auta',
        child: Material(
          elevation: 1,
          color: boxBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: accent, width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: isSaving ? null : onSaveSingle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isSaving)
                        SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accent,
                          ),
                        )
                      else
                        Icon(
                          Icons.event_available_rounded,
                          size: 16,
                          color: accent,
                        ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Zmień plan. rozładowanie',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: accent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        currentDbDate != null
                            ? AppFormatters.formatDotDate(currentDbDate)
                            : 'Brak w bazie',
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                          decoration: currentDbDate != null
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: accent,
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          AppFormatters.formatDotDate(plannedDate),
                          style: TextStyle(
                            color: onAccent,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (plannedDate != null) {
      return Tooltip(
        message: 'Kliknij, aby zmienić datę rozładowania tego auta',
        child: Material(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: isSaving ? null : onEditPlannedDate,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Planowane rozładowanie',
                    textAlign: TextAlign.center,
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.check_circle_outline_rounded,
                            size: 16,
                            color: sem.onProfitContainer,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Bez zmian',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                              color: sem.onProfitContainer,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Text(
                          AppFormatters.formatDotDate(plannedDate),
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Kliknij, aby ustawić datę rozładowania tego auta',
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isSaving ? null : onEditPlannedDate,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Planowane rozładowanie',
                  textAlign: TextAlign.center,
                  style: textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  currentDbDate != null
                      ? 'W bazie: ${AppFormatters.formatDotDate(currentDbDate)}'
                      : 'Brak daty w bazie',
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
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

class _UnmatchedTrackingRow extends StatelessWidget {
  const _UnmatchedTrackingRow({required this.entry});

  final SledzikTrackingEntry entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final predictedText = entry.etaDateRangeLabel.isNotEmpty
        ? '${entry.etaDaysLabel} • ${entry.etaDateRangeLabel}'
        : entry.etaDaysLabel;

    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                entry.nrRejAuta,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (entry.dostawca.isNotEmpty)
                Text(
                  entry.dostawca,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                entry.rawLocation,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              predictedText,
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              AppFormatters.formatDotDate(entry.emailSentAt),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ],
    );
  }
}
