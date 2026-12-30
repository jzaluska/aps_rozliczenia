import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/season.dart';
import '../models/truck.dart';
import '../state/app_settings.dart';
import '../utils/formatters.dart';
import 'app_data_paths.dart';
import 'windows_dpapi_crypto.dart';

/// How the read-only Excel workbook is accessed.
enum ExcelSourceMode {
  /// Local `.xlsx` file on disk (including a Windows OneDrive-synced folder).
  localFile,

  /// Live `.xlsx` file fetched read-only via Microsoft 365 / Graph API OAuth2.
  microsoft365,
}

/// Persisted read-only settings for Microsoft Excel / OneDrive import.
class MicrosoftExcelConfig {
  const MicrosoftExcelConfig({
    this.mode = ExcelSourceMode.localFile,
    this.localFilePath = '',
    this.clientId = '',
    this.tenantId = 'common',
    this.oneDriveFileUrl = '',
    this.sheetName = '',
    this.accountEmail = '',
    this.accessToken = '',
    this.refreshToken = '',
    this.tokenExpiresAt,
  });

  final ExcelSourceMode mode;
  final String localFilePath;
  final String clientId;
  final String tenantId;
  final String oneDriveFileUrl;
  final String sheetName;
  final String accountEmail;
  final String accessToken;
  final String refreshToken;
  final DateTime? tokenExpiresAt;

  bool get isSignedInToMicrosoft =>
      refreshToken.trim().isNotEmpty || accessToken.trim().isNotEmpty;

  bool get isConfigured => switch (mode) {
        ExcelSourceMode.localFile => localFilePath.trim().isNotEmpty,
        ExcelSourceMode.microsoft365 =>
          clientId.trim().isNotEmpty &&
              oneDriveFileUrl.trim().isNotEmpty &&
              isSignedInToMicrosoft,
      };

  /// Short human-readable display name of the configured file or account.
  String get displayLabel {
    if (mode == ExcelSourceMode.localFile) {
      final cleaned = localFilePath.trim();
      if (cleaned.isEmpty) return '';
      final parts = cleaned.split(RegExp(r'[/\\]'));
      return parts.isNotEmpty ? parts.last : cleaned;
    }
    if (accountEmail.trim().isNotEmpty) return accountEmail.trim();
    return 'Microsoft 365 / OneDrive';
  }

  MicrosoftExcelConfig copyWith({
    ExcelSourceMode? mode,
    String? localFilePath,
    String? clientId,
    String? tenantId,
    String? oneDriveFileUrl,
    String? sheetName,
    String? accountEmail,
    String? accessToken,
    String? refreshToken,
    DateTime? tokenExpiresAt,
    bool clearTokenExpiresAt = false,
  }) {
    return MicrosoftExcelConfig(
      mode: mode ?? this.mode,
      localFilePath: localFilePath ?? this.localFilePath,
      clientId: clientId ?? this.clientId,
      tenantId: tenantId ?? this.tenantId,
      oneDriveFileUrl: oneDriveFileUrl ?? this.oneDriveFileUrl,
      sheetName: sheetName ?? this.sheetName,
      accountEmail: accountEmail ?? this.accountEmail,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      tokenExpiresAt:
          clearTokenExpiresAt ? null : (tokenExpiresAt ?? this.tokenExpiresAt),
    );
  }

  Map<String, dynamic> toProtectedJson() => {
        'mode': mode.name,
        'localFilePath': localFilePath.trim(),
        'clientId': clientId.trim(),
        'tenantId': tenantId.trim().isEmpty ? 'common' : tenantId.trim(),
        'oneDriveFileUrl': oneDriveFileUrl.trim(),
        'sheetName': sheetName.trim(),
        'accountEmail': accountEmail.trim(),
        'accessToken': WindowsDpapiCrypto.protect(accessToken.trim()),
        'refreshToken': WindowsDpapiCrypto.protect(refreshToken.trim()),
        'tokenExpiresAt': tokenExpiresAt?.toIso8601String(),
      };

  Map<String, dynamic> toJson() => toProtectedJson();

  factory MicrosoftExcelConfig.fromJson(Map<String, dynamic> json) {
    final modeStr = json['mode']?.toString();
    final mode = modeStr == ExcelSourceMode.microsoft365.name
        ? ExcelSourceMode.microsoft365
        : ExcelSourceMode.localFile;
    return MicrosoftExcelConfig(
      mode: mode,
      localFilePath: json['localFilePath']?.toString() ?? '',
      clientId: json['clientId']?.toString() ?? '',
      tenantId: json['tenantId']?.toString().trim().isNotEmpty == true
          ? json['tenantId'].toString().trim()
          : 'common',
      oneDriveFileUrl: json['oneDriveFileUrl']?.toString() ?? '',
      sheetName: json['sheetName']?.toString() ?? '',
      accountEmail: json['accountEmail']?.toString() ?? '',
      accessToken:
          WindowsDpapiCrypto.unprotect(json['accessToken']?.toString() ?? ''),
      refreshToken:
          WindowsDpapiCrypto.unprotect(json['refreshToken']?.toString() ?? ''),
      tokenExpiresAt: DateTime.tryParse(json['tokenExpiresAt']?.toString() ?? ''),
    );
  }
}

/// Persisted settings for connecting to Google Sheets and Microsoft Excel / OneDrive.
class SyncConfig {
  const SyncConfig({
    this.webAppUrl = '',
    this.token = '',
    this.sheetGid = defaultSheetGid,
    this.spreadsheetUrl = defaultSpreadsheetUrl,
    this.microsoftExcel = const MicrosoftExcelConfig(),
  });

  static const int defaultSheetGid = 0;
  static const String defaultSpreadsheetUrl = '';

  final String webAppUrl;
  final String token;
  final int sheetGid;
  final String spreadsheetUrl;
  final MicrosoftExcelConfig microsoftExcel;

  bool get isConfigured => webAppUrl.trim().startsWith('https://');
  bool get isGoogleConfigured => isConfigured;
  bool get isMicrosoftConfigured => microsoftExcel.isConfigured;
  bool get hasAnySourceConfigured => isGoogleConfigured || isMicrosoftConfigured;

  SyncConfig copyWith({
    String? webAppUrl,
    String? token,
    int? sheetGid,
    String? spreadsheetUrl,
    MicrosoftExcelConfig? microsoftExcel,
  }) {
    return SyncConfig(
      webAppUrl: webAppUrl ?? this.webAppUrl,
      token: token ?? this.token,
      sheetGid: sheetGid ?? this.sheetGid,
      spreadsheetUrl: spreadsheetUrl ?? this.spreadsheetUrl,
      microsoftExcel: microsoftExcel ?? this.microsoftExcel,
    );
  }

  Map<String, dynamic> toProtectedJson() => {
        'webAppUrl': webAppUrl.trim(),
        'token': WindowsDpapiCrypto.protect(token.trim()),
        'sheetGid': sheetGid,
        'spreadsheetUrl': spreadsheetUrl.trim(),
        'microsoftExcel': microsoftExcel.toProtectedJson(),
      };

  Map<String, dynamic> toJson() => toProtectedJson();

  factory SyncConfig.fromJson(Map<String, dynamic> json) {
    final msRaw = json['microsoftExcel'];
    return SyncConfig(
      webAppUrl: json['webAppUrl']?.toString() ?? '',
      token: WindowsDpapiCrypto.unprotect(json['token']?.toString() ?? ''),
      sheetGid: int.tryParse(json['sheetGid']?.toString() ?? '') ?? defaultSheetGid,
      spreadsheetUrl: json['spreadsheetUrl']?.toString().isNotEmpty == true
          ? json['spreadsheetUrl'].toString()
          : defaultSpreadsheetUrl,
      microsoftExcel: msRaw is Map<String, dynamic>
          ? MicrosoftExcelConfig.fromJson(msRaw)
          : const MicrosoftExcelConfig(),
    );
  }
}

/// Origin / retention category for a local backup snapshot file.
enum BackupKind {
  autoDaily('Automatyczna'),
  manual('Ręczna'),
  preImport('Przed importem'),
  preRestore('Przed przywróceniem');

  const BackupKind(this.label);

  final String label;

  static BackupKind fromStorage(String? raw, {String? fileName}) {
    switch (raw?.trim()) {
      case 'autoDaily':
        return BackupKind.autoDaily;
      case 'manual':
        return BackupKind.manual;
      case 'preImport':
        return BackupKind.preImport;
      case 'preRestore':
        return BackupKind.preRestore;
    }
    final name = (fileName ?? '').toLowerCase();
    if (name.startsWith('auto_backup_')) return BackupKind.autoDaily;
    if (name.startsWith('manual_backup_')) return BackupKind.manual;
    if (name.startsWith('pre_restore_')) return BackupKind.preRestore;
    return BackupKind.preImport;
  }
}

/// Metadata for a local JSON backup snapshot.
class BackupSnapshotMeta {
  const BackupSnapshotMeta({
    required this.filePath,
    required this.createdAt,
    required this.truckCount,
    required this.goodCount,
    required this.reason,
    this.csvFilePath,
    this.seasons = const [],
    this.kind = BackupKind.preImport,
    this.sizeBytes = 0,
  });

  final String filePath;
  final String? csvFilePath;
  final DateTime createdAt;
  final int truckCount;
  final int goodCount;
  final String reason;
  final List<String> seasons;
  final BackupKind kind;
  final int sizeBytes;
}

/// Stores sync configuration and pre-import JSON backups in the user's app data
/// directory (`%APPDATA%\aps_rozliczenia` on Windows) so secrets and snapshots
/// stay outside the project repository.
class SyncConfigStore with ChangeNotifier {
  SyncConfigStore({Directory? baseDirectory}) : _overrideBaseDir = baseDirectory;

  static final SyncConfigStore instance = SyncConfigStore();

  final Directory? _overrideBaseDir;

  static const int _maxBackupsToKeep = 5;

  Directory _resolveBaseDir() =>
      AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);

  File get _configFile =>
      AppDataPaths.configFile('sync_config.json', overrideBaseDir: _overrideBaseDir);

  Directory get _backupsDir =>
      AppDataPaths.subDir('backups', overrideBaseDir: _overrideBaseDir);

  Future<SyncConfig> loadConfig({String? season}) async {
    final targetSeason = _resolveSeason(season);
    final envFallback = _envFallback();
    final diskData = _readDiskData();

    final seasonMap = Map<String, SyncConfig>.from(diskData.seasonConfigs);
    var resolved = seasonMap[targetSeason];
    if (resolved == null) {
      resolved = targetSeason == SeasonHelper.defaultSeason
          ? envFallback
          : const SyncConfig();
    } else if (targetSeason == SeasonHelper.defaultSeason) {
      resolved = resolved.copyWith(
        webAppUrl:
            resolved.webAppUrl.isNotEmpty ? resolved.webAppUrl : envFallback.webAppUrl,
        token: resolved.token.isNotEmpty ? resolved.token : envFallback.token,
      );
    }

    final sharedAuth = _findSharedMicrosoftAuth(
      explicitShared: diskData.sharedMicrosoftAuth,
      seasonConfigs: seasonMap,
    );
    if (sharedAuth != null) {
      resolved = _applySharedMicrosoftAuthIfMissing(resolved, sharedAuth);
    }
    return resolved;
  }

  Future<void> saveConfig(SyncConfig config, {String? season}) async {
    final targetSeason = _resolveSeason(season);
    final diskData = _readDiskData();
    final seasonMap = Map<String, SyncConfig>.from(diskData.seasonConfigs);
    seasonMap[targetSeason] = config;

    var sharedAuth = diskData.sharedMicrosoftAuth;
    if (config.microsoftExcel.isSignedInToMicrosoft ||
        config.microsoftExcel.clientId.trim().isNotEmpty) {
      sharedAuth = _extractSharedMicrosoftAuth(config.microsoftExcel);
    }

    await _writeDiskData(
      seasonConfigs: seasonMap,
      sharedMicrosoftAuth: sharedAuth,
    );
    notifyListeners();
  }

  /// Loads every season's stored sync/Excel configuration keyed by season ID.
  Future<Map<String, SyncConfig>> loadAllSeasonConfigs() async {
    final diskData = _readDiskData();
    final result = <String, SyncConfig>{};
    final envFallback = _envFallback();
    final sharedAuth = _findSharedMicrosoftAuth(
      explicitShared: diskData.sharedMicrosoftAuth,
      seasonConfigs: diskData.seasonConfigs,
    );

    if (diskData.seasonConfigs.isEmpty &&
        (envFallback.webAppUrl.isNotEmpty || envFallback.token.isNotEmpty)) {
      result[SeasonHelper.defaultSeason] = envFallback;
    }

    for (final entry in diskData.seasonConfigs.entries) {
      var cfg = entry.value;
      if (entry.key == SeasonHelper.defaultSeason) {
        cfg = cfg.copyWith(
          webAppUrl: cfg.webAppUrl.isNotEmpty ? cfg.webAppUrl : envFallback.webAppUrl,
          token: cfg.token.isNotEmpty ? cfg.token : envFallback.token,
        );
      }
      if (sharedAuth != null) {
        cfg = _applySharedMicrosoftAuthIfMissing(cfg, sharedAuth);
      }
      result[entry.key] = cfg;
    }
    return result;
  }

  /// Replaces/merges all per-season sync/Excel configurations on disk.
  Future<void> saveAllSeasonConfigs(Map<String, SyncConfig> configs) async {
    final diskData = _readDiskData();
    final merged = Map<String, SyncConfig>.from(diskData.seasonConfigs);
    var sharedAuth = diskData.sharedMicrosoftAuth;

    for (final entry in configs.entries) {
      if (!SeasonHelper.isValidSeasonId(entry.key)) continue;
      final normalized = SeasonHelper.normalizeOrDefault(entry.key);
      merged[normalized] = entry.value;
      if (entry.value.microsoftExcel.isSignedInToMicrosoft ||
          entry.value.microsoftExcel.clientId.trim().isNotEmpty) {
        sharedAuth = _extractSharedMicrosoftAuth(entry.value.microsoftExcel);
      }
    }

    await _writeDiskData(
      seasonConfigs: merged,
      sharedMicrosoftAuth: sharedAuth,
    );
    notifyListeners();
  }

  String _resolveSeason(String? season) {
    final raw = season?.trim();
    if (raw != null && SeasonHelper.isValidSeasonId(raw)) {
      return SeasonHelper.normalizeOrDefault(raw);
    }
    return SeasonHelper.normalizeOrDefault(
      AppSettingsController.instance.activeSeason,
    );
  }

  SyncConfig _envFallback() {
    final env = Platform.environment;
    final envUrl = env['GOOGLE_APPS_SCRIPT_URL'] ?? '';
    final envToken = env['GOOGLE_APPS_SCRIPT_TOKEN'] ?? '';
    final envGid = int.tryParse(env['GOOGLE_SHEET_GID'] ?? '');
    return SyncConfig(
      webAppUrl: envUrl.trim(),
      token: envToken.trim(),
      sheetGid: envGid ?? SyncConfig.defaultSheetGid,
    );
  }

  ({
    Map<String, SyncConfig> seasonConfigs,
    MicrosoftExcelConfig? sharedMicrosoftAuth,
  }) _readDiskData() {
    try {
      final file = _configFile;
      if (!file.existsSync()) {
        return (seasonConfigs: const {}, sharedMicrosoftAuth: null);
      }
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) {
        return (seasonConfigs: const {}, sharedMicrosoftAuth: null);
      }

      final seasonConfigs = <String, SyncConfig>{};
      final rawSeasonConfigs = decoded['seasonConfigs'];
      if (rawSeasonConfigs is Map<String, dynamic>) {
        for (final entry in rawSeasonConfigs.entries) {
          if (!SeasonHelper.isValidSeasonId(entry.key)) continue;
          final rawVal = entry.value;
          if (rawVal is Map<String, dynamic>) {
            seasonConfigs[SeasonHelper.normalizeOrDefault(entry.key)] =
                SyncConfig.fromJson(rawVal);
          }
        }
      }

      // Backward compatibility: top-level fields map to defaultSeason when
      // defaultSeason isn't explicitly defined in seasonConfigs.
      final hasLegacyTopLevel = decoded.containsKey('webAppUrl') ||
          decoded.containsKey('microsoftExcel') ||
          decoded.containsKey('spreadsheetUrl') ||
          decoded.containsKey('token');
      if (hasLegacyTopLevel &&
          !seasonConfigs.containsKey(SeasonHelper.defaultSeason)) {
        seasonConfigs[SeasonHelper.defaultSeason] = SyncConfig.fromJson(decoded);
      }

      MicrosoftExcelConfig? sharedAuth;
      final rawSharedAuth = decoded['sharedMicrosoftAuth'];
      if (rawSharedAuth is Map<String, dynamic>) {
        sharedAuth = MicrosoftExcelConfig.fromJson(rawSharedAuth);
      }

      return (
        seasonConfigs: seasonConfigs,
        sharedMicrosoftAuth: sharedAuth,
      );
    } catch (_) {
      return (seasonConfigs: const {}, sharedMicrosoftAuth: null);
    }
  }

  Future<void> _writeDiskData({
    required Map<String, SyncConfig> seasonConfigs,
    MicrosoftExcelConfig? sharedMicrosoftAuth,
  }) async {
    final dir = _resolveBaseDir();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final defaultCfg =
        seasonConfigs[SeasonHelper.defaultSeason] ?? const SyncConfig();
    final payload = <String, dynamic>{
      ...defaultCfg.toProtectedJson(),
      if (sharedMicrosoftAuth != null)
        'sharedMicrosoftAuth': sharedMicrosoftAuth.toProtectedJson(),
      'seasonConfigs': {
        for (final entry in seasonConfigs.entries)
          entry.key: entry.value.toProtectedJson(),
      },
    };
    _configFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(payload),
    );
  }

  static MicrosoftExcelConfig _extractSharedMicrosoftAuth(
    MicrosoftExcelConfig ms,
  ) {
    return MicrosoftExcelConfig(
      mode: ExcelSourceMode.microsoft365,
      localFilePath: '',
      clientId: ms.clientId.trim(),
      tenantId: ms.tenantId.trim().isEmpty ? 'common' : ms.tenantId.trim(),
      oneDriveFileUrl: '',
      sheetName: '',
      accountEmail: ms.accountEmail.trim(),
      accessToken: ms.accessToken.trim(),
      refreshToken: ms.refreshToken.trim(),
      tokenExpiresAt: ms.tokenExpiresAt,
    );
  }

  static MicrosoftExcelConfig? _findSharedMicrosoftAuth({
    required MicrosoftExcelConfig? explicitShared,
    required Map<String, SyncConfig> seasonConfigs,
  }) {
    if (explicitShared != null &&
        (explicitShared.isSignedInToMicrosoft ||
            explicitShared.clientId.trim().isNotEmpty)) {
      return explicitShared;
    }
    for (final cfg in seasonConfigs.values) {
      final ms = cfg.microsoftExcel;
      if (ms.isSignedInToMicrosoft || ms.clientId.trim().isNotEmpty) {
        return _extractSharedMicrosoftAuth(ms);
      }
    }
    return null;
  }

  static SyncConfig _applySharedMicrosoftAuthIfMissing(
    SyncConfig cfg,
    MicrosoftExcelConfig sharedAuth,
  ) {
    final ms = cfg.microsoftExcel;
    if (ms.isSignedInToMicrosoft || ms.clientId.trim().isNotEmpty) {
      return cfg;
    }
    return cfg.copyWith(
      microsoftExcel: ms.copyWith(
        clientId: sharedAuth.clientId,
        tenantId: sharedAuth.tenantId,
        accountEmail: sharedAuth.accountEmail,
        accessToken: sharedAuth.accessToken,
        refreshToken: sharedAuth.refreshToken,
        tokenExpiresAt: sharedAuth.tokenExpiresAt,
      ),
    );
  }

  /// Saves a full snapshot of all trucks and goods before an import overwrite.
  Future<BackupSnapshotMeta> saveBackup(
    List<Truck> trucks, {
    String reason = 'Automatyczna kopia przed importem',
    String? season,
  }) async {
    final dir = _backupsDir;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final targetSeason = _resolveSeason(season);
    final now = DateTime.now();
    final stamp = '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final file = File('${dir.path}${Platform.pathSeparator}backup_$stamp.json');

    final goodCount = trucks.fold<int>(0, (sum, t) => sum + t.goods.length);
    final payload = {
      'format': 'aps_backup_v2',
      'kind': BackupKind.preImport.name,
      'createdAt': now.toIso8601String(),
      'reason': reason,
      'season': targetSeason,
      'truckCount': trucks.length,
      'goodCount': goodCount,
      'seasons': {
        targetSeason: {
          'trucks': trucks.map(truckToBackupJson).toList(),
        },
      },
      'trucks': trucks.map(truckToBackupJson).toList(),
    };

    final encoded = const JsonEncoder.withIndent('  ').convert(payload);
    await file.writeAsString(encoded);
    await _pruneOldBackups();

    return BackupSnapshotMeta(
      filePath: file.path,
      createdAt: now,
      truckCount: trucks.length,
      goodCount: goodCount,
      reason: reason,
      seasons: [targetSeason],
      kind: BackupKind.preImport,
      sizeBytes: encoded.length,
    );
  }

  Future<List<BackupSnapshotMeta>> listBackups() async {
    final dir = _backupsDir;
    if (!await dir.exists()) return const [];

    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .cast<File>()
        .toList();

    final metas = <BackupSnapshotMeta>[];
    for (final file in files) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map<String, dynamic>) continue;
        final fileName = file.uri.pathSegments.isNotEmpty
            ? file.uri.pathSegments.last
            : file.path.split(Platform.pathSeparator).last;
        final createdAt = DateTime.tryParse(decoded['createdAt']?.toString() ?? '') ??
            (await file.stat()).modified;
        final seasons = <String>[];
        if (decoded['seasons'] is Map<String, dynamic>) {
          seasons.addAll(
            (decoded['seasons'] as Map<String, dynamic>).keys.where(
                  SeasonHelper.isValidSeasonId,
                ),
          );
          seasons.sort((a, b) => b.compareTo(a));
        } else if (decoded['season'] is String &&
            SeasonHelper.isValidSeasonId(decoded['season'] as String)) {
          seasons.add(decoded['season'] as String);
        }
        final pairedCsvPath = file.path.replaceFirst(RegExp(r'\.json$'), '.csv');
        final hasCsv = await File(pairedCsvPath).exists();
        metas.add(
          BackupSnapshotMeta(
            filePath: file.path,
            csvFilePath: hasCsv ? pairedCsvPath : null,
            createdAt: createdAt,
            truckCount: parseNullableInt(decoded['truckCount']) ?? 0,
            goodCount: parseNullableInt(decoded['goodCount']) ?? 0,
            reason: decoded['reason']?.toString() ?? 'Kopia zapasowa',
            seasons: seasons,
            kind: BackupKind.fromStorage(
              decoded['kind']?.toString(),
              fileName: fileName,
            ),
            sizeBytes: await file.length(),
          ),
        );
      } catch (_) {
        // Ignore malformed files in backup folder.
      }
    }

    metas.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return metas;
  }

  Future<List<Truck>> loadBackup(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw StateError('Plik kopii zapasowej nie istnieje.');
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Nieprawidłowy format pliku kopii zapasowej.');
    }
    if (decoded['trucks'] is List) {
      final list = decoded['trucks'] as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(truckFromBackupJson)
          .toList();
    }
    if (decoded['seasons'] is Map<String, dynamic>) {
      final seasonsMap = decoded['seasons'] as Map<String, dynamic>;
      final active = _resolveSeason(null);
      final chosen = seasonsMap[active] ??
          (seasonsMap.values.isNotEmpty ? seasonsMap.values.first : null);
      if (chosen is Map<String, dynamic> && chosen['trucks'] is List) {
        return (chosen['trucks'] as List)
            .whereType<Map<String, dynamic>>()
            .map(truckFromBackupJson)
            .toList();
      }
    }
    throw const FormatException('Nieprawidłowy format pliku kopii zapasowej.');
  }

  Future<void> _pruneOldBackups() async {
    final metas = (await listBackups())
        .where((m) => m.kind == BackupKind.preImport)
        .toList();
    if (metas.length <= _maxBackupsToKeep) return;
    for (final old in metas.skip(_maxBackupsToKeep)) {
      try {
        await File(old.filePath).delete();
      } catch (_) {}
    }
  }

  static Map<String, dynamic> truckToBackupJson(Truck t) => {
        'id': t.id,
        'data_zaladunku': AppFormatters.toSqlDate(t.dataZaladunku),
        'data_rozladunku': AppFormatters.toSqlDate(t.dataRozladunku),
        'dok': t.dok,
        'sad': t.sad,
        'zc': t.zc299291,
        'dojechalo': t.dojechalo,
        'czy_kg': t.czyKg,
        'vat_transport': t.vatTransport,
        'dostawca': t.dostawca,
        'stawka_za_fracht_euro': t.stawkaZaFrachtEuro,
        'koszt_agencji': t.kosztAgencji,
        'nr_rej_auta': t.nrRejAuta,
        'uwagi': t.uwagi,
        'firma_transportowa': t.firmaTransportowa,
        'fv_za_transport': t.fvZaTransport,
        'agencja_celna': t.agencjaCelna,
        'fv_od_agencji': t.fvOdAgencji,
        'ilosc_kg_auto': t.iloscKgAuto,
        'kurs_eur': t.kursEur,
        'nr_pz': t.nrPz,
        'korekta': t.korekta,
        'korekta_notatka': t.korektaNotatka,
        'zysk_reczny': t.zyskReczny,
        'zysk_reczny_notatka': t.zyskRecznyNotatka,
        'anulowane': t.anulowane,
        'goods': t.goods
            .map(
              (g) => {
                'id': g.id,
                'towar': g.towar,
                'cena': g.cena,
                'ilosc_palet': g.iloscPalet,
                'ilosc_kg_w_op': g.iloscKgWOp,
                'ilosc_opakowan': g.iloscOpakowan,
                'ilosc_kg': g.iloscKg,
                'cena_opakowanie': g.cenaOpakowanie,
                'cena_pl': g.cenaPl,
                'cena_sprzedazy': g.cenaSprzedazy,
                'cena_sprzedazy_jednostka': g.cenaSprzedazyJednostka,
              },
            )
            .toList(),
      };

  static Truck truckFromBackupJson(Map<String, dynamic> map) {
    final id = map['id']?.toString() ?? '';
    final rawGoods = map['goods'] is List ? (map['goods'] as List) : const [];
    final goods = rawGoods.whereType<Map<String, dynamic>>().map((g) {
      final rawUnit = g['cena_sprzedazy_jednostka']?.toString().trim();
      return GoodItem(
        id: parseNullableInt(g['id']),
        truckId: id,
        towar: g['towar']?.toString() ?? '',
        cena: g['cena']?.toString() ?? '',
        iloscPalet: g['ilosc_palet']?.toString() ?? '',
        iloscKgWOp: g['ilosc_kg_w_op']?.toString() ?? '',
        iloscOpakowan: g['ilosc_opakowan']?.toString() ?? '',
        iloscKg: g['ilosc_kg']?.toString() ?? '',
        cenaOpakowanie: g['cena_opakowanie']?.toString() ?? '',
        cenaPl: g['cena_pl']?.toString() ?? '',
        cenaSprzedazy: g['cena_sprzedazy']?.toString() ?? '',
        cenaSprzedazyJednostka: rawUnit == 'op' ? 'op' : 'kg',
      );
    }).toList();

    return Truck.fromRow(map, goods);
  }
}
