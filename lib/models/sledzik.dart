import '../services/windows_dpapi_crypto.dart';

/// Security transport mode for connecting to an IMAP mail server.
enum ImapSecurityMode {
  sslTls('SSL/TLS (993)', 993),
  startTls('STARTTLS (143)', 143),
  none('Brak (143)', 143);

  const ImapSecurityMode(this.label, this.defaultPort);

  final String label;
  final int defaultPort;

  static ImapSecurityMode fromName(String? raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return ImapSecurityMode.sslTls;
  }
}

/// Read-only IMAP account settings for Śledzik.
/// Password is encrypted at rest with Windows DPAPI on Windows.
class SledzikImapConfig {
  const SledzikImapConfig({
    this.host = '',
    this.port = defaultSslPort,
    this.security = ImapSecurityMode.sslTls,
    this.username = '',
    this.password = '',
    this.folder = defaultFolder,
    this.maxLookbackDays = defaultMaxLookbackDays,
  });

  static const int defaultSslPort = 993;
  static const int defaultPlainPort = 143;
  static const String defaultFolder = 'INBOX';
  static const int defaultMaxLookbackDays = 2;

  final String host;
  final int port;
  final ImapSecurityMode security;
  final String username;
  final String password;
  final String folder;
  final int maxLookbackDays;

  bool get isConfigured =>
      host.trim().isNotEmpty &&
      port > 0 &&
      port <= 65535 &&
      username.trim().isNotEmpty &&
      password.isNotEmpty;

  SledzikImapConfig copyWith({
    String? host,
    int? port,
    ImapSecurityMode? security,
    String? username,
    String? password,
    String? folder,
    int? maxLookbackDays,
  }) {
    return SledzikImapConfig(
      host: host ?? this.host,
      port: port ?? this.port,
      security: security ?? this.security,
      username: username ?? this.username,
      password: password ?? this.password,
      folder: folder ?? this.folder,
      maxLookbackDays:
          (maxLookbackDays ?? this.maxLookbackDays).clamp(1, 7).toInt(),
    );
  }

  Map<String, dynamic> toProtectedJson() => {
        'host': host.trim(),
        'port': port,
        'security': security.name,
        'username': username.trim(),
        'password': WindowsDpapiCrypto.protect(password),
        'folder': folder.trim().isEmpty ? defaultFolder : folder.trim(),
        'maxLookbackDays': maxLookbackDays.clamp(1, 7).toInt(),
      };

  Map<String, dynamic> toBundleJson() => {
        'host': host.trim(),
        'port': port,
        'security': security.name,
        'username': username.trim(),
        'password': password,
        'folder': folder.trim().isEmpty ? defaultFolder : folder.trim(),
        'maxLookbackDays': maxLookbackDays.clamp(1, 7).toInt(),
      };

  factory SledzikImapConfig.fromProtectedJson(Map<String, dynamic> json) {
    return _fromJson(
      json,
      passwordResolver: (raw) => WindowsDpapiCrypto.unprotect(raw),
    );
  }

  factory SledzikImapConfig.fromBundleJson(Map<String, dynamic> json) {
    return _fromJson(
      json,
      passwordResolver: (raw) => raw,
    );
  }

  static SledzikImapConfig _fromJson(
    Map<String, dynamic> json, {
    required String Function(String raw) passwordResolver,
  }) {
    final security = ImapSecurityMode.fromName(json['security']?.toString());
    final parsedPort = int.tryParse(json['port']?.toString() ?? '');
    final parsedLookback =
        int.tryParse(json['maxLookbackDays']?.toString() ?? '') ??
            defaultMaxLookbackDays;
    final folderRaw = json['folder']?.toString().trim() ?? '';
    return SledzikImapConfig(
      host: json['host']?.toString().trim() ?? '',
      port: (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
          ? parsedPort
          : security.defaultPort,
      security: security,
      username: json['username']?.toString().trim() ?? '',
      password: passwordResolver(json['password']?.toString() ?? ''),
      folder: folderRaw.isEmpty ? defaultFolder : folderRaw,
      maxLookbackDays: parsedLookback.clamp(1, 7).toInt(),
    );
  }
}

/// Defines which sender addresses and optional subject fragments Śledzik scans.
class SledzikSenderRule {
  const SledzikSenderRule({
    required this.id,
    required this.label,
    required this.senderEmail,
    this.subjectContains = '',
    this.enabled = true,
  });

  final String id;
  final String label;
  final String senderEmail;
  final String subjectContains;
  final bool enabled;

  static List<SledzikSenderRule> defaults() => const [
        SledzikSenderRule(
          id: 'gulsan_default',
          label: 'Gulsan (Turcja)',
          senderEmail: 'onurgul@gulsantr.com',
          subjectContains: '',
          enabled: true,
        ),
      ];

  SledzikSenderRule copyWith({
    String? id,
    String? label,
    String? senderEmail,
    String? subjectContains,
    bool? enabled,
  }) {
    return SledzikSenderRule(
      id: id ?? this.id,
      label: label ?? this.label,
      senderEmail: senderEmail ?? this.senderEmail,
      subjectContains: subjectContains ?? this.subjectContains,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label.trim(),
        'senderEmail': senderEmail.trim(),
        'subjectContains': subjectContains.trim(),
        'enabled': enabled,
      };

  factory SledzikSenderRule.fromJson(Map<String, dynamic> json) {
    return SledzikSenderRule(
      id: json['id']?.toString().trim().isNotEmpty == true
          ? json['id'].toString().trim()
          : 'rule_${DateTime.now().microsecondsSinceEpoch}',
      label: json['label']?.toString().trim() ?? '',
      senderEmail: json['senderEmail']?.toString().trim() ?? '',
      subjectContains: json['subjectContains']?.toString().trim() ?? '',
      enabled: json['enabled'] != false,
    );
  }
}

/// Maps a location keyword pattern in email lines to an estimated arrival range
/// and whether the UI should highlight the truck as potentially arriving tomorrow.
class SledzikLocationRule {
  const SledzikLocationRule({
    required this.id,
    required this.name,
    required this.keywords,
    this.minDays,
    this.maxDays,
    this.highlightImminent = false,
  });

  final String id;
  final String name;
  final List<String> keywords;
  final int? minDays;
  final int? maxDays;
  final bool highlightImminent;

  bool get hasEta => minDays != null;

  /// Ordered from most-specific to least-specific so e.g. `Turkey Border`
  /// always matches before `Turkey`.
  static List<SledzikLocationRule> defaults() => const [
        SledzikLocationRule(
          id: 'sk_sahy',
          name: 'SK Sahy',
          keywords: ['sk sahy', 'sahy'],
          minDays: 1,
          maxDays: 1,
          highlightImminent: true,
        ),
        SledzikLocationRule(
          id: 'chyzne',
          name: 'Chyżne',
          keywords: ['chyzne', 'chyżne'],
          minDays: 1,
          maxDays: 1,
          highlightImminent: true,
        ),
        SledzikLocationRule(
          id: 'ro',
          name: 'RO',
          keywords: ['ro', 'romania', 'rumunia'],
          minDays: 2,
          maxDays: 3,
          highlightImminent: false,
        ),
        SledzikLocationRule(
          id: 'bg_vidin',
          name: 'BG Vidin',
          keywords: ['bg vidin', 'vidin'],
          minDays: 3,
          maxDays: 4,
          highlightImminent: false,
        ),
        SledzikLocationRule(
          id: 'bg_fito',
          name: 'BG Fito',
          keywords: ['bg fito', 'fito', 'kapitan andreevo'],
          minDays: 4,
          maxDays: 5,
          highlightImminent: false,
        ),
        SledzikLocationRule(
          id: 'turkey_border',
          name: 'Turkey Border',
          keywords: ['turkey border', 'tr border', 'kapikule'],
          minDays: 5,
          maxDays: 6,
          highlightImminent: false,
        ),
        SledzikLocationRule(
          id: 'turkey',
          name: 'Turkey',
          keywords: ['turkey', 'turcja'],
          minDays: 6,
          maxDays: 7,
          highlightImminent: false,
        ),
        SledzikLocationRule(
          id: 'waiting_for_load',
          name: 'Waiting for load',
          keywords: ['waiting for load', 'waiting'],
          minDays: null,
          maxDays: null,
          highlightImminent: false,
        ),
      ];

  SledzikLocationRule copyWith({
    String? id,
    String? name,
    List<String>? keywords,
    int? minDays,
    int? maxDays,
    bool clearDays = false,
    bool? highlightImminent,
  }) {
    return SledzikLocationRule(
      id: id ?? this.id,
      name: name ?? this.name,
      keywords: keywords ?? this.keywords,
      minDays: clearDays ? null : (minDays ?? this.minDays),
      maxDays: clearDays ? null : (maxDays ?? this.maxDays),
      highlightImminent: highlightImminent ?? this.highlightImminent,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name.trim(),
        'keywords': keywords.map((k) => k.trim()).where((k) => k.isNotEmpty).toList(),
        'minDays': minDays,
        'maxDays': maxDays,
        'highlightImminent': highlightImminent,
      };

  factory SledzikLocationRule.fromJson(Map<String, dynamic> json) {
    final rawKeywords = json['keywords'];
    final keywords = rawKeywords is List
        ? rawKeywords
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];
    final minRaw = json['minDays'];
    final maxRaw = json['maxDays'];
    final parsedMin = minRaw is int
        ? minRaw
        : int.tryParse(minRaw?.toString() ?? '');
    final parsedMax = maxRaw is int
        ? maxRaw
        : int.tryParse(maxRaw?.toString() ?? '');
    return SledzikLocationRule(
      id: json['id']?.toString().trim().isNotEmpty == true
          ? json['id'].toString().trim()
          : 'loc_${DateTime.now().microsecondsSinceEpoch}',
      name: json['name']?.toString().trim() ?? '',
      keywords: keywords,
      minDays: parsedMin,
      maxDays: parsedMax ?? parsedMin,
      highlightImminent: json['highlightImminent'] == true,
    );
  }
}

/// Adjusts ETA days for a specific supplier on selected route stages
/// (e.g. Akan gets `-1` day after Turkey Border because customs are cleared in BG).
class SledzikSupplierOffsetRule {
  const SledzikSupplierOffsetRule({
    required this.id,
    required this.supplierKeyword,
    required this.daysOffset,
    required this.appliedLocationIds,
    this.minClampedDays = 1,
  });

  final String id;
  final String supplierKeyword;
  final int daysOffset;
  final List<String> appliedLocationIds;
  final int minClampedDays;

  static List<SledzikSupplierOffsetRule> defaults() => const [
        SledzikSupplierOffsetRule(
          id: 'akan_offset',
          supplierKeyword: 'akan',
          daysOffset: -1,
          appliedLocationIds: ['bg_fito', 'bg_vidin', 'ro'],
          minClampedDays: 1,
        ),
      ];

  SledzikSupplierOffsetRule copyWith({
    String? id,
    String? supplierKeyword,
    int? daysOffset,
    List<String>? appliedLocationIds,
    int? minClampedDays,
  }) {
    return SledzikSupplierOffsetRule(
      id: id ?? this.id,
      supplierKeyword: supplierKeyword ?? this.supplierKeyword,
      daysOffset: daysOffset ?? this.daysOffset,
      appliedLocationIds: appliedLocationIds ?? this.appliedLocationIds,
      minClampedDays: minClampedDays ?? this.minClampedDays,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'supplierKeyword': supplierKeyword.trim(),
        'daysOffset': daysOffset,
        'appliedLocationIds': appliedLocationIds,
        'minClampedDays': minClampedDays,
      };

  factory SledzikSupplierOffsetRule.fromJson(Map<String, dynamic> json) {
    final rawIds = json['appliedLocationIds'];
    final ids = rawIds is List
        ? rawIds
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];
    final parsedOffset = int.tryParse(json['daysOffset']?.toString() ?? '') ?? 0;
    final parsedClamp =
        int.tryParse(json['minClampedDays']?.toString() ?? '') ?? 1;
    return SledzikSupplierOffsetRule(
      id: json['id']?.toString().trim().isNotEmpty == true
          ? json['id'].toString().trim()
          : 'offset_${DateTime.now().microsecondsSinceEpoch}',
      supplierKeyword: json['supplierKeyword']?.toString().trim() ?? '',
      daysOffset: parsedOffset,
      appliedLocationIds: ids,
      minClampedDays: parsedClamp < 0 ? 0 : parsedClamp,
    );
  }
}

/// Complete persisted Śledzik configuration: IMAP connection + all editable rules.
class SledzikConfig {
  const SledzikConfig({
    this.imap = const SledzikImapConfig(),
    required this.senderRules,
    required this.locationRules,
    required this.supplierOffsetRules,
  });

  factory SledzikConfig.defaults() => SledzikConfig(
        imap: const SledzikImapConfig(),
        senderRules: SledzikSenderRule.defaults(),
        locationRules: SledzikLocationRule.defaults(),
        supplierOffsetRules: SledzikSupplierOffsetRule.defaults(),
      );

  final SledzikImapConfig imap;
  final List<SledzikSenderRule> senderRules;
  final List<SledzikLocationRule> locationRules;
  final List<SledzikSupplierOffsetRule> supplierOffsetRules;

  List<SledzikSenderRule> get enabledSenderRules =>
      senderRules.where((r) => r.enabled).toList(growable: false);

  SledzikConfig copyWith({
    SledzikImapConfig? imap,
    List<SledzikSenderRule>? senderRules,
    List<SledzikLocationRule>? locationRules,
    List<SledzikSupplierOffsetRule>? supplierOffsetRules,
  }) {
    return SledzikConfig(
      imap: imap ?? this.imap,
      senderRules: senderRules ?? this.senderRules,
      locationRules: locationRules ?? this.locationRules,
      supplierOffsetRules: supplierOffsetRules ?? this.supplierOffsetRules,
    );
  }

  Map<String, dynamic> toProtectedJson() => {
        'version': 1,
        'imap': imap.toProtectedJson(),
        'senderRules': senderRules.map((r) => r.toJson()).toList(),
        'locationRules': locationRules.map((r) => r.toJson()).toList(),
        'supplierOffsetRules': supplierOffsetRules.map((r) => r.toJson()).toList(),
      };

  Map<String, dynamic> toBundleJson() => {
        'version': 1,
        'imap': imap.toBundleJson(),
        'senderRules': senderRules.map((r) => r.toJson()).toList(),
        'locationRules': locationRules.map((r) => r.toJson()).toList(),
        'supplierOffsetRules': supplierOffsetRules.map((r) => r.toJson()).toList(),
      };

  factory SledzikConfig.fromProtectedJson(Map<String, dynamic> json) {
    return _fromJson(
      json,
      imapParser: SledzikImapConfig.fromProtectedJson,
    );
  }

  factory SledzikConfig.fromBundleJson(Map<String, dynamic> json) {
    return _fromJson(
      json,
      imapParser: SledzikImapConfig.fromBundleJson,
    );
  }

  static SledzikConfig _fromJson(
    Map<String, dynamic> json, {
    required SledzikImapConfig Function(Map<String, dynamic>) imapParser,
  }) {
    final rawImap = json['imap'];
    final imap = rawImap is Map<String, dynamic>
        ? imapParser(rawImap)
        : const SledzikImapConfig();

    final rawSenders = json['senderRules'];
    final senders = rawSenders is List
        ? rawSenders
            .whereType<Map<String, dynamic>>()
            .map(SledzikSenderRule.fromJson)
            .toList()
        : SledzikSenderRule.defaults();

    final rawLocations = json['locationRules'];
    final locations = rawLocations is List
        ? rawLocations
            .whereType<Map<String, dynamic>>()
            .map(SledzikLocationRule.fromJson)
            .toList()
        : SledzikLocationRule.defaults();

    final rawOffsets = json['supplierOffsetRules'];
    final offsets = rawOffsets is List
        ? rawOffsets
            .whereType<Map<String, dynamic>>()
            .map(SledzikSupplierOffsetRule.fromJson)
            .toList()
        : SledzikSupplierOffsetRule.defaults();

    return SledzikConfig(
      imap: imap,
      senderRules:
          senders.isEmpty && rawSenders is! List ? SledzikSenderRule.defaults() : senders,
      locationRules: locations.isEmpty && rawLocations is! List
          ? SledzikLocationRule.defaults()
          : locations,
      supplierOffsetRules: offsets.isEmpty && rawOffsets is! List
          ? SledzikSupplierOffsetRule.defaults()
          : offsets,
    );
  }
}

/// Decoded IMAP email message ready for parsing by Śledzik.
class SledzikEmailMessage {
  const SledzikEmailMessage({
    required this.uid,
    required this.sender,
    required this.subject,
    required this.sentAt,
    required this.bodyText,
  });

  final int uid;
  final String sender;
  final String subject;
  final DateTime sentAt;
  final String bodyText;
}

/// A single truck status line parsed out of a location email body.
class SledzikParsedLine {
  const SledzikParsedLine({
    required this.rawLine,
    required this.plateText,
    required this.plateTokens,
    required this.emailSupplier,
    required this.emailReceiver,
    required this.rawLocation,
  });

  final String rawLine;
  final String plateText;
  final List<String> plateTokens;
  final String emailSupplier;
  final String emailReceiver;
  final String rawLocation;
}

/// Previous sighting of the same truck within the scanned emails.
class SledzikHistoryEntry {
  const SledzikHistoryEntry({
    required this.reportDate,
    required this.rawLocation,
    this.matchedRuleName,
  });

  final DateTime reportDate;
  final String rawLocation;
  final String? matchedRuleName;

  Map<String, dynamic> toJson() => {
        'reportDate': reportDate.toIso8601String(),
        'rawLocation': rawLocation,
        'matchedRuleName': matchedRuleName,
      };

  factory SledzikHistoryEntry.fromJson(Map<String, dynamic> json) {
    return SledzikHistoryEntry(
      reportDate:
          DateTime.tryParse(json['reportDate']?.toString() ?? '') ?? DateTime.now(),
      rawLocation: json['rawLocation']?.toString() ?? '',
      matchedRuleName: json['matchedRuleName']?.toString(),
    );
  }
}

/// Matched or unmatched truck tracking item displayed on `SledzikPage`,
/// with optional per-truck planned unloading date saved to `trucks.data_rozladunku`.
class SledzikTrackingEntry {
  const SledzikTrackingEntry({
    required this.trackingKey,
    this.truckId,
    required this.nrRejAuta,
    required this.dostawca,
    required this.towarySummary,
    this.goodsLabels = const [],
    this.dataRozladunku,
    this.plannedUnloadingOverride,
    required this.rawLocation,
    this.matchedRuleId,
    this.matchedRuleName,
    this.etaMinDays,
    this.etaMaxDays,
    this.etaDateFrom,
    this.etaDateTo,
    this.isImminent = false,
    this.supplierOffsetDays = 0,
    this.supplierOffsetLabel,
    required this.reportDate,
    required this.emailSentAt,
    required this.emailSender,
    required this.emailSubject,
    this.previousSightings = const [],
  });

  final String trackingKey;
  final String? truckId;
  final String nrRejAuta;
  final String dostawca;
  final String towarySummary;
  final List<String> goodsLabels;
  final DateTime? dataRozladunku;
  final DateTime? plannedUnloadingOverride;
  final String rawLocation;
  final String? matchedRuleId;
  final String? matchedRuleName;
  final int? etaMinDays;
  final int? etaMaxDays;
  final DateTime? etaDateFrom;
  final DateTime? etaDateTo;
  final bool isImminent;
  final int supplierOffsetDays;
  final String? supplierOffsetLabel;
  final DateTime reportDate;
  final DateTime emailSentAt;
  final String emailSender;
  final String emailSubject;
  final List<SledzikHistoryEntry> previousSightings;

  bool get isMatched => truckId != null && truckId!.trim().isNotEmpty;

  /// Default planned unloading date uses the upper bound (later date) of the
  /// ETA range (e.g. +3d for 2–3 dni, +7d for 6–7 dni, +1d for 1 dzień).
  DateTime? get defaultPlannedUnloadingDate => etaDateTo ?? etaDateFrom;

  /// Effective planned unloading date shown and saved as `Planowane rozładowanie`.
  DateTime? get effectivePlannedUnloadingDate =>
      plannedUnloadingOverride ?? defaultPlannedUnloadingDate;

  bool get hasPlannedUnloadingOverride => plannedUnloadingOverride != null;

  String get etaDaysLabel {
    final minD = etaMinDays;
    if (minD == null) return 'Brak szac. czasu';
    final maxD = etaMaxDays ?? minD;
    if (maxD == minD) {
      return minD == 1 ? '1 dzień' : '$minD dni';
    }
    return '$minD–$maxD dni';
  }

  String get etaDateRangeLabel {
    final from = etaDateFrom;
    if (from == null) return '';
    final to = etaDateTo ?? from;
    String fmtFull(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    String fmtShort(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

    if (from.year == to.year && from.month == to.month && from.day == to.day) {
      return fmtFull(from);
    }
    if (from.year == to.year) {
      return '${fmtShort(from)} – ${fmtFull(to)}';
    }
    return '${fmtFull(from)} – ${fmtFull(to)}';
  }

  SledzikTrackingEntry copyWith({
    DateTime? dataRozladunku,
    DateTime? plannedUnloadingOverride,
    bool clearPlannedUnloadingOverride = false,
    List<SledzikHistoryEntry>? previousSightings,
  }) {
    return SledzikTrackingEntry(
      trackingKey: trackingKey,
      truckId: truckId,
      nrRejAuta: nrRejAuta,
      dostawca: dostawca,
      towarySummary: towarySummary,
      goodsLabels: goodsLabels,
      dataRozladunku: dataRozladunku ?? this.dataRozladunku,
      plannedUnloadingOverride: clearPlannedUnloadingOverride
          ? null
          : (plannedUnloadingOverride ?? this.plannedUnloadingOverride),
      rawLocation: rawLocation,
      matchedRuleId: matchedRuleId,
      matchedRuleName: matchedRuleName,
      etaMinDays: etaMinDays,
      etaMaxDays: etaMaxDays,
      etaDateFrom: etaDateFrom,
      etaDateTo: etaDateTo,
      isImminent: isImminent,
      supplierOffsetDays: supplierOffsetDays,
      supplierOffsetLabel: supplierOffsetLabel,
      reportDate: reportDate,
      emailSentAt: emailSentAt,
      emailSender: emailSender,
      emailSubject: emailSubject,
      previousSightings: previousSightings ?? this.previousSightings,
    );
  }

  Map<String, dynamic> toJson() => {
        'trackingKey': trackingKey,
        'truckId': truckId,
        'nrRejAuta': nrRejAuta,
        'dostawca': dostawca,
        'towarySummary': towarySummary,
        'goodsLabels': goodsLabels,
        'dataRozladunku': dataRozladunku?.toIso8601String(),
        'plannedUnloadingOverride':
            plannedUnloadingOverride?.toIso8601String(),
        'rawLocation': rawLocation,
        'matchedRuleId': matchedRuleId,
        'matchedRuleName': matchedRuleName,
        'etaMinDays': etaMinDays,
        'etaMaxDays': etaMaxDays,
        'etaDateFrom': etaDateFrom?.toIso8601String(),
        'etaDateTo': etaDateTo?.toIso8601String(),
        'isImminent': isImminent,
        'supplierOffsetDays': supplierOffsetDays,
        'supplierOffsetLabel': supplierOffsetLabel,
        'reportDate': reportDate.toIso8601String(),
        'emailSentAt': emailSentAt.toIso8601String(),
        'emailSender': emailSender,
        'emailSubject': emailSubject,
        'previousSightings': previousSightings.map((e) => e.toJson()).toList(),
      };

  factory SledzikTrackingEntry.fromJson(Map<String, dynamic> json) {
    final rawGoods = json['goodsLabels'];
    final goods = rawGoods is List
        ? rawGoods.map((e) => e?.toString() ?? '').where((e) => e.isNotEmpty).toList()
        : <String>[];
    final rawPrev = json['previousSightings'];
    final prev = rawPrev is List
        ? rawPrev
            .whereType<Map<String, dynamic>>()
            .map(SledzikHistoryEntry.fromJson)
            .toList()
        : <SledzikHistoryEntry>[];

    return SledzikTrackingEntry(
      trackingKey: json['trackingKey']?.toString() ?? '',
      truckId: json['truckId']?.toString(),
      nrRejAuta: json['nrRejAuta']?.toString() ?? '',
      dostawca: json['dostawca']?.toString() ?? '',
      towarySummary: json['towarySummary']?.toString() ?? '',
      goodsLabels: goods,
      dataRozladunku:
          DateTime.tryParse(json['dataRozladunku']?.toString() ?? ''),
      plannedUnloadingOverride: DateTime.tryParse(
        json['plannedUnloadingOverride']?.toString() ?? '',
      ),
      rawLocation: json['rawLocation']?.toString() ?? '',
      matchedRuleId: json['matchedRuleId']?.toString(),
      matchedRuleName: json['matchedRuleName']?.toString(),
      etaMinDays: int.tryParse(json['etaMinDays']?.toString() ?? ''),
      etaMaxDays: int.tryParse(json['etaMaxDays']?.toString() ?? ''),
      etaDateFrom: DateTime.tryParse(json['etaDateFrom']?.toString() ?? ''),
      etaDateTo: DateTime.tryParse(json['etaDateTo']?.toString() ?? ''),
      isImminent: json['isImminent'] == true,
      supplierOffsetDays:
          int.tryParse(json['supplierOffsetDays']?.toString() ?? '') ?? 0,
      supplierOffsetLabel: json['supplierOffsetLabel']?.toString(),
      reportDate:
          DateTime.tryParse(json['reportDate']?.toString() ?? '') ?? DateTime.now(),
      emailSentAt:
          DateTime.tryParse(json['emailSentAt']?.toString() ?? '') ?? DateTime.now(),
      emailSender: json['emailSender']?.toString() ?? '',
      emailSubject: json['emailSubject']?.toString() ?? '',
      previousSightings: prev,
    );
  }
}

/// Locally cached snapshot of the most recent Śledzik IMAP scan.
class SledzikSnapshot {
  const SledzikSnapshot({
    required this.checkedAt,
    this.lastDbSyncAt,
    required this.scannedEmailCount,
    required this.usedDaysBack,
    required this.matchedEntries,
    required this.unmatchedEntries,
    required this.selectedTruckIds,
  });

  final DateTime checkedAt;
  final DateTime? lastDbSyncAt;
  final int scannedEmailCount;

  /// `0` = today's mail, `1` = yesterday's mail, `2` = 2 days back, `-1` = none found.
  final int usedDaysBack;
  final List<SledzikTrackingEntry> matchedEntries;
  final List<SledzikTrackingEntry> unmatchedEntries;
  final List<String> selectedTruckIds;

  SledzikSnapshot copyWith({
    DateTime? checkedAt,
    DateTime? lastDbSyncAt,
    int? scannedEmailCount,
    int? usedDaysBack,
    List<SledzikTrackingEntry>? matchedEntries,
    List<SledzikTrackingEntry>? unmatchedEntries,
    List<String>? selectedTruckIds,
  }) {
    return SledzikSnapshot(
      checkedAt: checkedAt ?? this.checkedAt,
      lastDbSyncAt: lastDbSyncAt ?? this.lastDbSyncAt,
      scannedEmailCount: scannedEmailCount ?? this.scannedEmailCount,
      usedDaysBack: usedDaysBack ?? this.usedDaysBack,
      matchedEntries: matchedEntries ?? this.matchedEntries,
      unmatchedEntries: unmatchedEntries ?? this.unmatchedEntries,
      selectedTruckIds: selectedTruckIds ?? this.selectedTruckIds,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'checkedAt': checkedAt.toIso8601String(),
        'lastDbSyncAt': lastDbSyncAt?.toIso8601String(),
        'scannedEmailCount': scannedEmailCount,
        'usedDaysBack': usedDaysBack,
        'matchedEntries': matchedEntries.map((e) => e.toJson()).toList(),
        'unmatchedEntries': unmatchedEntries.map((e) => e.toJson()).toList(),
        'selectedTruckIds': selectedTruckIds,
      };

  factory SledzikSnapshot.fromJson(Map<String, dynamic> json) {
    final rawMatched = json['matchedEntries'];
    final matched = rawMatched is List
        ? rawMatched
            .whereType<Map<String, dynamic>>()
            .map(SledzikTrackingEntry.fromJson)
            .toList()
        : <SledzikTrackingEntry>[];

    final rawUnmatched = json['unmatchedEntries'];
    final unmatched = rawUnmatched is List
        ? rawUnmatched
            .whereType<Map<String, dynamic>>()
            .map(SledzikTrackingEntry.fromJson)
            .toList()
        : <SledzikTrackingEntry>[];

    final rawSelected = json['selectedTruckIds'];
    final selected = rawSelected is List
        ? rawSelected
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList()
        : matched
            .where((e) =>
                e.truckId != null && e.effectivePlannedUnloadingDate != null)
            .map((e) => e.truckId!)
            .toList();

    return SledzikSnapshot(
      checkedAt:
          DateTime.tryParse(json['checkedAt']?.toString() ?? '') ?? DateTime.now(),
      lastDbSyncAt: DateTime.tryParse(json['lastDbSyncAt']?.toString() ?? ''),
      scannedEmailCount:
          int.tryParse(json['scannedEmailCount']?.toString() ?? '') ?? 0,
      usedDaysBack: int.tryParse(json['usedDaysBack']?.toString() ?? '') ?? -1,
      matchedEntries: matched,
      unmatchedEntries: unmatched,
      selectedTruckIds: selected,
    );
  }
}
