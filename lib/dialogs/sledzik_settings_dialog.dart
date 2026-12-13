import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sledzik.dart';
import '../services/imap_client.dart';
import '../services/sledzik_store.dart';
import '../state/app_settings.dart';
import '../utils/formatters.dart';
import '../widgets/expressive.dart';

/// Configuration dialog for Śledzik: read-only IMAP credentials,
/// sender filters, and editable location/ETA + supplier offset rules.
class SledzikSettingsDialog extends StatefulWidget {
  const SledzikSettingsDialog({
    super.key,
    this.storeOverride,
    this.imapClientOverride,
    this.initialTab = 0,
  });

  final SledzikStore? storeOverride;
  final SledzikImapClient? imapClientOverride;
  final int initialTab;

  @override
  State<SledzikSettingsDialog> createState() => _SledzikSettingsDialogState();
}

class _SledzikSettingsDialogState extends State<SledzikSettingsDialog> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _portController = TextEditingController();
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _folderController = TextEditingController();

  late int _activeTab = widget.initialTab.clamp(0, 2);
  ImapSecurityMode _security = ImapSecurityMode.sslTls;
  int _maxLookbackDays = SledzikImapConfig.defaultMaxLookbackDays;
  bool _obscurePassword = true;
  bool _isTesting = false;
  bool _isSaving = false;
  String? _testMessage;
  bool _testPassed = false;

  late List<SledzikSenderRule> _senderRules;
  late List<SledzikLocationRule> _locationRules;
  late List<SledzikSupplierOffsetRule> _offsetRules;

  SledzikStore get _store => widget.storeOverride ?? SledzikStore.instance;
  SledzikImapClient get _imapClient =>
      widget.imapClientOverride ?? const DartImapClient();

  @override
  void initState() {
    super.initState();
    final cfg = _store.config;
    _hostController.text = cfg.imap.host;
    _portController.text = cfg.imap.port.toString();
    _userController.text = cfg.imap.username;
    _passwordController.text = cfg.imap.password;
    _folderController.text = cfg.imap.folder;
    _security = cfg.imap.security;
    _maxLookbackDays = cfg.imap.maxLookbackDays.clamp(1, 7);
    _senderRules = List<SledzikSenderRule>.from(cfg.senderRules);
    _locationRules = List<SledzikLocationRule>.from(cfg.locationRules);
    _offsetRules = List<SledzikSupplierOffsetRule>.from(cfg.supplierOffsetRules);
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    _folderController.dispose();
    super.dispose();
  }

  SledzikImapConfig _draftImapConfig() {
    final parsedPort = int.tryParse(_portController.text.trim());
    return SledzikImapConfig(
      host: _hostController.text.trim(),
      port: (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
          ? parsedPort
          : _security.defaultPort,
      security: _security,
      username: _userController.text.trim(),
      password: _passwordController.text,
      folder: _folderController.text.trim().isEmpty
          ? SledzikImapConfig.defaultFolder
          : _folderController.text.trim(),
      maxLookbackDays: _maxLookbackDays,
    );
  }

  Future<void> _testConnection() async {
    if (_isTesting) return;
    final draft = _draftImapConfig();
    if (!draft.isConfigured) {
      setState(() {
        _testPassed = false;
        _testMessage = 'Uzupełnij serwer IMAP, port, login oraz hasło.';
      });
      return;
    }

    setState(() {
      _isTesting = true;
      _testMessage = null;
      _testPassed = false;
    });

    try {
      final result = await _imapClient.testConnection(draft);
      if (!mounted) return;
      setState(() {
        _testPassed = true;
        _testMessage =
            'Połączono z folderem „${result.folder}” (wiadomości w skrzynce: ${result.existsCount}).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testPassed = false;
        _testMessage = AppFormatters.cleanErrorMessage(e);
      });
    } finally {
      if (mounted) setState(() => _isTesting = false);
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final nextConfig = SledzikConfig(
      imap: _draftImapConfig(),
      senderRules: _senderRules,
      locationRules: _locationRules,
      supplierOffsetRules: _offsetRules,
    );

    setState(() => _isSaving = true);
    try {
      await _store.saveConfig(nextConfig);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Zapisano ustawienia Śledzika.')),
        );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Błąd zapisu ustawień: ${AppFormatters.cleanErrorMessage(e)}',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _addOrEditSenderRule([int? index]) async {
    final existing = index != null ? _senderRules[index] : null;
    final saved = await showAppDialog<SledzikSenderRule>(
      context: context,
      builder: (_) => _SenderRuleEditorDialog(existing: existing),
    );
    if (saved != null && mounted) {
      setState(() {
        if (index != null) {
          _senderRules[index] = saved;
        } else {
          _senderRules.add(saved);
        }
      });
    }
  }

  Future<void> _addOrEditLocationRule([int? index]) async {
    final existing = index != null ? _locationRules[index] : null;
    final saved = await showAppDialog<SledzikLocationRule>(
      context: context,
      builder: (_) => _LocationRuleEditorDialog(existing: existing),
    );
    if (saved != null && mounted) {
      setState(() {
        if (index != null) {
          _locationRules[index] = saved;
        } else {
          _locationRules.add(saved);
        }
      });
    }
  }

  Future<void> _addOrEditOffsetRule([int? index]) async {
    final existing = index != null ? _offsetRules[index] : null;
    final saved = await showAppDialog<SledzikSupplierOffsetRule>(
      context: context,
      builder: (_) => _OffsetRuleEditorDialog(
        existing: existing,
        locationRules: _locationRules,
      ),
    );
    if (saved != null && mounted) {
      setState(() {
        if (index != null) {
          _offsetRules[index] = saved;
        } else {
          _offsetRules.add(saved);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: const ExpressiveDialogHeader(
          icon: Icons.travel_explore_rounded,
          title: 'Ustawienia Śledzika',
          subtitle:
              'Połączenie IMAP, reguły nadawców oraz estymacja dojazdu',
        ),
        content: ResponsiveDialogContent(
          preferredWidth: 680,
          maxHeightFraction: 0.78,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: 0,
                      icon: Icon(Icons.dns_outlined, size: 17),
                      label: Text('Połączenie IMAP'),
                    ),
                    ButtonSegment(
                      value: 1,
                      icon: Icon(Icons.alternate_email_rounded, size: 17),
                      label: Text('Nadawcy'),
                    ),
                    ButtonSegment(
                      value: 2,
                      icon: Icon(Icons.schedule_outlined, size: 17),
                      label: Text('Lokalizacje i ETA'),
                    ),
                  ],
                  selected: {_activeTab},
                  onSelectionChanged: (sel) {
                    if (sel.isEmpty) return;
                    setState(() => _activeTab = sel.first);
                  },
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: switch (_activeTab) {
                      0 => _buildImapTab(scheme),
                      1 => _buildSendersTab(scheme),
                      _ => _buildLocationsAndOffsetsTab(scheme),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        actionsAlignment: _activeTab == 0
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.end,
        actions: [
          if (_activeTab == 0)
            OutlinedButton.icon(
              onPressed: (_isSaving || _isTesting) ? null : _testConnection,
              icon: _isTesting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.network_check_rounded, size: 18),
              label: const Text('Testuj połączenie'),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: _isSaving ? null : () => Navigator.pop(context, false),
                child: const Text('Anuluj'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _isSaving ? null : _save,
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined, size: 18),
                label: const Text('Zapisz ustawienia'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildImapTab(ColorScheme scheme) {
    final sem = AppSemanticColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextFormField(
                controller: _hostController,
                decoration: const InputDecoration(
                  labelText: 'Serwer IMAP',
                  hintText: 'np. imap.gmail.com lub poczta.twojadomena.pl',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _portController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Port'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Szyfrowanie:',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            for (final mode in ImapSecurityMode.values)
              ChoiceChip(
                label: Text(mode.label),
                selected: _security == mode,
                onSelected: (_) {
                  setState(() {
                    final prevDefault = _security.defaultPort.toString();
                    _security = mode;
                    if (_portController.text.trim().isEmpty ||
                        _portController.text.trim() == prevDefault) {
                      _portController.text = mode.defaultPort.toString();
                    }
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _userController,
                decoration: const InputDecoration(
                  labelText: 'Login / e-mail',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Hasło / hasło aplikacji',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _folderController,
                decoration: const InputDecoration(
                  labelText: 'Folder IMAP',
                  hintText: 'INBOX',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _maxLookbackDays,
                decoration: const InputDecoration(
                  labelText: 'Maks. cofnięcie przy braku maila',
                ),
                items: [
                  for (var d = 1; d <= 5; d++)
                    DropdownMenuItem(
                      value: d,
                      child: Text(
                        d == 1 ? '1 dzień wstecz' : '$d dni wstecz',
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _maxLookbackDays = v);
                },
              ),
            ),
          ],
        ),
        if (_testMessage != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: _testPassed
                  ? sem.profitContainer
                  : scheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _testMessage!,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: _testPassed
                    ? sem.onProfitContainer
                    : scheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSendersTab(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpressiveSectionTitle(
          title: 'Nadawcy raportów (${_senderRules.length})',
          icon: Icons.alternate_email_rounded,
          trailing: FilledButton.tonalIcon(
            onPressed: () => _addOrEditSenderRule(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Dodaj nadawcę'),
          ),
        ),
        const SizedBox(height: 10),
        if (_senderRules.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: const Text(
              'Brak reguł nadawców. Dodaj przynajmniej jeden adres e-mail.',
              textAlign: TextAlign.center,
            ),
          )
        else
          ..._senderRules.asMap().entries.map((entry) {
            final idx = entry.key;
            final rule = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: scheme.surfaceContainerLow,
                borderRadius: segmentedItemRadius(idx, _senderRules.length),
                child: ListTile(
                  leading: Switch(
                    value: rule.enabled,
                    onChanged: (v) {
                      setState(() {
                        _senderRules[idx] = rule.copyWith(enabled: v);
                      });
                    },
                  ),
                  title: Text(
                    rule.label.isNotEmpty ? rule.label : rule.senderEmail,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      rule.senderEmail,
                      if (rule.subjectContains.isNotEmpty)
                        'Temat zawiera: „${rule.subjectContains}”',
                    ].join(' • '),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Edytuj regułę',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _addOrEditSenderRule(idx),
                      ),
                      IconButton(
                        tooltip: 'Usuń regułę',
                        icon: Icon(
                          Icons.delete_outline,
                          size: 19,
                          color: scheme.error,
                        ),
                        onPressed: () =>
                            setState(() => _senderRules.removeAt(idx)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildLocationsAndOffsetsTab(ColorScheme scheme) {
    final locationNamesById = {
      for (final loc in _locationRules) loc.id: loc.name,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpressiveSectionTitle(
          title: 'Reguły lokalizacji i ETA (${_locationRules.length})',
          icon: Icons.place_outlined,
          trailing: Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _locationRules = SledzikLocationRule.defaults();
                    _offsetRules = SledzikSupplierOffsetRule.defaults();
                  });
                },
                icon: const Icon(Icons.restart_alt_rounded, size: 17),
                label: const Text('Przywróć domyślne'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _addOrEditLocationRule(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Dodaj etap'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ..._locationRules.asMap().entries.map((entry) {
          final idx = entry.key;
          final loc = entry.value;
          final etaLabel = !loc.hasEta
              ? 'Brak ETA'
              : (loc.maxDays == null || loc.maxDays == loc.minDays
                  ? (loc.minDays == 1 ? '1 dzień' : '${loc.minDays} dni')
                  : '${loc.minDays}–${loc.maxDays} dni');

          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Material(
              color: scheme.surfaceContainerLow,
              borderRadius: segmentedItemRadius(idx, _locationRules.length),
              child: ListTile(
                dense: true,
                title: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      loc.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        etaLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    if (loc.highlightImminent)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Wyróżnij (jutro)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                subtitle: Text('Słowa: ${loc.keywords.join(', ')}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Przesuń wyżej',
                      icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                      onPressed: idx == 0
                          ? null
                          : () {
                              setState(() {
                                final item = _locationRules.removeAt(idx);
                                _locationRules.insert(idx - 1, item);
                              });
                            },
                    ),
                    IconButton(
                      tooltip: 'Przesuń niżej',
                      icon: const Icon(Icons.arrow_downward_rounded, size: 17),
                      onPressed: idx == _locationRules.length - 1
                          ? null
                          : () {
                              setState(() {
                                final item = _locationRules.removeAt(idx);
                                _locationRules.insert(idx + 1, item);
                              });
                            },
                    ),
                    IconButton(
                      tooltip: 'Edytuj etap',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _addOrEditLocationRule(idx),
                    ),
                    IconButton(
                      tooltip: 'Usuń etap',
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: scheme.error,
                      ),
                      onPressed: () =>
                          setState(() => _locationRules.removeAt(idx)),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 16),
        ExpressiveSectionTitle(
          title: 'Korekty dni dla dostawców (${_offsetRules.length})',
          icon: Icons.tune_rounded,
          trailing: FilledButton.tonalIcon(
            onPressed: () => _addOrEditOffsetRule(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Dodaj korektę'),
          ),
        ),
        const SizedBox(height: 8),
        if (_offsetRules.isEmpty)
          Text(
            'Brak aktywnych korekt dla dostawców.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          )
        else
          ..._offsetRules.asMap().entries.map((entry) {
            final idx = entry.key;
            final rule = entry.value;
            final locLabels = rule.appliedLocationIds
                .map((id) => locationNamesById[id] ?? id)
                .join(', ');
            final sign = rule.daysOffset > 0 ? '+' : '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: scheme.surfaceContainerLow,
                borderRadius: segmentedItemRadius(idx, _offsetRules.length),
                child: ListTile(
                  dense: true,
                  title: Text(
                    '${rule.supplierKeyword.capitalizeFirst()} • $sign${rule.daysOffset} dni (min. ${rule.minClampedDays})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    locLabels.isEmpty
                        ? 'Brak wybranych etapów'
                        : 'Etapy: $locLabels',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Edytuj korektę',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _addOrEditOffsetRule(idx),
                      ),
                      IconButton(
                        tooltip: 'Usuń korektę',
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: scheme.error,
                        ),
                        onPressed: () =>
                            setState(() => _offsetRules.removeAt(idx)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _SenderRuleEditorDialog extends StatefulWidget {
  const _SenderRuleEditorDialog({this.existing});

  final SledzikSenderRule? existing;

  @override
  State<_SenderRuleEditorDialog> createState() =>
      _SenderRuleEditorDialogState();
}

class _SenderRuleEditorDialogState extends State<_SenderRuleEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _subjectCtrl;
  late bool _enabled;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _labelCtrl = TextEditingController(text: existing?.label ?? '');
    _emailCtrl = TextEditingController(text: existing?.senderEmail ?? '');
    _subjectCtrl = TextEditingController(text: existing?.subjectContains ?? '');
    _enabled = existing?.enabled ?? true;
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _emailCtrl.dispose();
    _subjectCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.alternate_email_rounded,
        title: widget.existing == null
            ? 'Dodaj regułę nadawcy'
            : 'Edytuj regułę nadawcy',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 440,
        scrollable: true,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _labelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nazwa reguły',
                  hintText: 'np. Gulsan (Turcja)',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _emailCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Adres e-mail nadawcy *',
                  hintText: 'np. onurgul@gulsantr.com',
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Podaj adres e-mail nadawcy';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _subjectCtrl,
                decoration: const InputDecoration(
                  labelText: 'Temat zawiera (opcjonalnie)',
                  hintText: 'Zostaw puste, aby sprawdzać wszystkie maile od nadawcy',
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reguła aktywna'),
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              SledzikSenderRule(
                id: widget.existing?.id ??
                    'sender_${DateTime.now().microsecondsSinceEpoch}',
                label: _labelCtrl.text.trim().isEmpty
                    ? _emailCtrl.text.trim()
                    : _labelCtrl.text.trim(),
                senderEmail: _emailCtrl.text.trim(),
                subjectContains: _subjectCtrl.text.trim(),
                enabled: _enabled,
              ),
            );
          },
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}

class _LocationRuleEditorDialog extends StatefulWidget {
  const _LocationRuleEditorDialog({this.existing});

  final SledzikLocationRule? existing;

  @override
  State<_LocationRuleEditorDialog> createState() =>
      _LocationRuleEditorDialogState();
}

class _LocationRuleEditorDialogState extends State<_LocationRuleEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _kwCtrl;
  late final TextEditingController _minCtrl;
  late final TextEditingController _maxCtrl;
  late bool _hasEta;
  late bool _highlight;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _kwCtrl = TextEditingController(text: existing?.keywords.join(', ') ?? '');
    _minCtrl = TextEditingController(text: existing?.minDays?.toString() ?? '');
    _maxCtrl = TextEditingController(text: existing?.maxDays?.toString() ?? '');
    _hasEta = existing == null ? true : existing.hasEta;
    _highlight = existing?.highlightImminent ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _kwCtrl.dispose();
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.place_outlined,
        title: widget.existing == null
            ? 'Dodaj regułę lokalizacji'
            : 'Edytuj regułę lokalizacji',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 460,
        scrollable: true,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Nazwa etapu *',
                  hintText: 'np. BG Vidin',
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Podaj nazwę etapu';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _kwCtrl,
                decoration: const InputDecoration(
                  labelText: 'Słowa kluczowe (po przecinku) *',
                  hintText: 'np. bg vidin, vidin',
                ),
                validator: (v) {
                  if (v == null ||
                      v
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .isEmpty) {
                    return 'Podaj co najmniej jedno słowo kluczowe';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Wyznaczaj szacowany dojazd (ETA)'),
                value: _hasEta,
                onChanged: (v) => setState(() => _hasEta = v),
              ),
              if (_hasEta) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _minCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Min. dni *',
                          hintText: 'np. 3',
                        ),
                        validator: (v) {
                          if (!_hasEta) return null;
                          final n = int.tryParse(v?.trim() ?? '');
                          if (n == null || n < 0) {
                            return 'Podaj liczbę dni';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _maxCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Maks. dni',
                          hintText: 'np. 4',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Wyróżnij i pogrub („możliwy dojazd jutro”)',
                ),
                value: _highlight,
                onChanged: (v) => setState(() => _highlight = v ?? false),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            final keywords = _kwCtrl.text
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            final minD = _hasEta ? int.tryParse(_minCtrl.text.trim()) : null;
            final rawMax = _hasEta ? int.tryParse(_maxCtrl.text.trim()) : null;
            final maxD = minD == null
                ? null
                : ((rawMax != null && rawMax >= minD) ? rawMax : minD);
            Navigator.pop(
              context,
              SledzikLocationRule(
                id: widget.existing?.id ??
                    'loc_${DateTime.now().microsecondsSinceEpoch}',
                name: _nameCtrl.text.trim(),
                keywords: keywords,
                minDays: minD,
                maxDays: maxD,
                highlightImminent: _highlight,
              ),
            );
          },
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}

class _OffsetRuleEditorDialog extends StatefulWidget {
  const _OffsetRuleEditorDialog({
    this.existing,
    required this.locationRules,
  });

  final SledzikSupplierOffsetRule? existing;
  final List<SledzikLocationRule> locationRules;

  @override
  State<_OffsetRuleEditorDialog> createState() =>
      _OffsetRuleEditorDialogState();
}

class _OffsetRuleEditorDialogState extends State<_OffsetRuleEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _supCtrl;
  late final TextEditingController _offsetCtrl;
  late final TextEditingController _minClampCtrl;
  late final Set<String> _selectedLocs;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _supCtrl = TextEditingController(text: existing?.supplierKeyword ?? '');
    _offsetCtrl = TextEditingController(
      text: (existing?.daysOffset ?? -1).toString(),
    );
    _minClampCtrl = TextEditingController(
      text: (existing?.minClampedDays ?? 1).toString(),
    );
    _selectedLocs = <String>{...?existing?.appliedLocationIds};
  }

  @override
  void dispose() {
    _supCtrl.dispose();
    _offsetCtrl.dispose();
    _minClampCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: ExpressiveDialogHeader(
        icon: Icons.tune_rounded,
        title: widget.existing == null
            ? 'Dodaj korektę dla dostawcy'
            : 'Edytuj korektę dostawcy',
      ),
      content: ResponsiveDialogContent(
        preferredWidth: 480,
        scrollable: true,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _supCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Dostawca / słowo kluczowe *',
                  hintText: 'np. Akan',
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Podaj nazwę dostawcy';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _offsetCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Korekta dni *',
                        hintText: 'np. -1',
                      ),
                      validator: (v) {
                        if (int.tryParse(v?.trim() ?? '') == null) {
                          return 'Podaj liczbę całkowitą (np. -1)';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _minClampCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Minimum dni',
                        hintText: '1',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Etapy trasy objęte korektą:',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final loc
                      in widget.locationRules.where((l) => l.hasEta))
                    FilterChip(
                      label: Text(loc.name),
                      selected: _selectedLocs.contains(loc.id),
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _selectedLocs.add(loc.id);
                          } else {
                            _selectedLocs.remove(loc.id);
                          }
                        });
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            final offset = int.parse(_offsetCtrl.text.trim());
            final minClamp = int.tryParse(_minClampCtrl.text.trim()) ?? 1;
            Navigator.pop(
              context,
              SledzikSupplierOffsetRule(
                id: widget.existing?.id ??
                    'offset_${DateTime.now().microsecondsSinceEpoch}',
                supplierKeyword: _supCtrl.text.trim(),
                daysOffset: offset,
                appliedLocationIds: _selectedLocs.toList(),
                minClampedDays: minClamp < 0 ? 0 : minClamp,
              ),
            );
          },
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}
