import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../models/season.dart';
import '../models/sledzik.dart';
import '../state/app_settings.dart';
import 'database_config_store.dart';
import 'desktop_file_dialog_service.dart';
import 'sledzik_store.dart';
import 'symfonia_pz_service.dart';
import 'sync_config_store.dart';
import 'windows_odbc_helper.dart';

/// Exception thrown when an imported `.apsconfig` file is password-protected
/// and requires the user to provide the transfer password.
class SettingsBundleNeedsPasswordException implements Exception {
  const SettingsBundleNeedsPasswordException();

  @override
  String toString() => 'Plik ustawień jest zaszyfrowany — podaj hasło.';
}

/// Exception thrown when the provided password cannot decrypt the `.apsconfig` file.
class SettingsBundleWrongPasswordException implements Exception {
  const SettingsBundleWrongPasswordException();

  @override
  String toString() => 'Nieprawidłowe hasło do pliku ustawień.';
}

/// Decrypted contents of a portable `.apsconfig` settings bundle.
class SettingsBundle {
  const SettingsBundle({
    this.exportedAt,
    this.database,
    this.symfonia,
    this.sync,
    this.seasonSyncConfigs,
    this.activeSeason,
    this.availableSeasons,
    this.sledzik,
    this.themeMode,
    this.seedColorValue,
  });

  final DateTime? exportedAt;
  final DatabaseConfig? database;
  final SymfoniaOdbcConfig? symfonia;
  final SyncConfig? sync;
  final Map<String, SyncConfig>? seasonSyncConfigs;
  final String? activeSeason;
  final List<String>? availableSeasons;
  final SledzikConfig? sledzik;
  final ThemeMode? themeMode;
  final int? seedColorValue;

  bool get hasDatabase => database != null && database!.isConfigured;
  bool get hasSymfonia => symfonia != null && symfonia!.isValid;
  bool get hasGoogleSheets =>
      (sync != null && sync!.isGoogleConfigured) ||
      (seasonSyncConfigs?.values.any((c) => c.isGoogleConfigured) ?? false);
  bool get hasMicrosoftExcel =>
      (sync != null && sync!.isMicrosoftConfigured) ||
      (seasonSyncConfigs?.values.any((c) => c.isMicrosoftConfigured) ?? false);
  bool get hasSledzik => sledzik != null && sledzik!.imap.isConfigured;
  bool get hasAppearance => themeMode != null || seedColorValue != null;
  bool get hasSeasons =>
      (activeSeason != null && SeasonHelper.isValidSeasonId(activeSeason!)) ||
      (availableSeasons != null && availableSeasons!.isNotEmpty);

  bool get isEmpty =>
      !hasDatabase &&
      !hasSymfonia &&
      !hasGoogleSheets &&
      !hasMicrosoftExcel &&
      !hasSledzik &&
      !hasAppearance &&
      !hasSeasons;

  static Map<String, dynamic> _syncConfigToJson(SyncConfig cfg) => {
        'webAppUrl': cfg.webAppUrl.trim(),
        'token': cfg.token.trim(),
        'sheetGid': cfg.sheetGid,
        'spreadsheetUrl': cfg.spreadsheetUrl.trim(),
        if (cfg.microsoftExcel.mode == ExcelSourceMode.microsoft365 &&
            cfg.isMicrosoftConfigured)
          'microsoftExcel': {
            'mode': cfg.microsoftExcel.mode.name,
            'clientId': cfg.microsoftExcel.clientId.trim(),
            'tenantId': cfg.microsoftExcel.tenantId.trim(),
            'oneDriveFileUrl': cfg.microsoftExcel.oneDriveFileUrl.trim(),
            'sheetName': cfg.microsoftExcel.sheetName.trim(),
            'accountEmail': cfg.microsoftExcel.accountEmail.trim(),
            'accessToken': cfg.microsoftExcel.accessToken.trim(),
            'refreshToken': cfg.microsoftExcel.refreshToken.trim(),
            'tokenExpiresAt':
                cfg.microsoftExcel.tokenExpiresAt?.toIso8601String(),
          },
      };

  static SyncConfig? _syncConfigFromJson(Map<String, dynamic> rawSync) {
    final rawMs = rawSync['microsoftExcel'];
    var ms = const MicrosoftExcelConfig();
    if (rawMs is Map<String, dynamic> &&
        rawMs['mode']?.toString() == ExcelSourceMode.microsoft365.name) {
      ms = MicrosoftExcelConfig(
        mode: ExcelSourceMode.microsoft365,
        localFilePath: '',
        clientId: rawMs['clientId']?.toString() ?? '',
        tenantId: rawMs['tenantId']?.toString().trim().isNotEmpty == true
            ? rawMs['tenantId'].toString().trim()
            : 'common',
        oneDriveFileUrl: rawMs['oneDriveFileUrl']?.toString() ?? '',
        sheetName: rawMs['sheetName']?.toString() ?? '',
        accountEmail: rawMs['accountEmail']?.toString() ?? '',
        accessToken: rawMs['accessToken']?.toString() ?? '',
        refreshToken: rawMs['refreshToken']?.toString() ?? '',
        tokenExpiresAt:
            DateTime.tryParse(rawMs['tokenExpiresAt']?.toString() ?? ''),
      );
    }
    final candidate = SyncConfig(
      webAppUrl: rawSync['webAppUrl']?.toString().trim() ?? '',
      token: rawSync['token']?.toString().trim() ?? '',
      sheetGid: int.tryParse(rawSync['sheetGid']?.toString() ?? '') ??
          SyncConfig.defaultSheetGid,
      spreadsheetUrl: rawSync['spreadsheetUrl']?.toString().trim() ?? '',
      microsoftExcel: ms,
    );
    return candidate.hasAnySourceConfigured ? candidate : null;
  }

  Map<String, dynamic> toPayloadJson() {
    final exportSeasonConfigs = <String, Map<String, dynamic>>{};
    if (seasonSyncConfigs != null) {
      for (final entry in seasonSyncConfigs!.entries) {
        if (entry.value.hasAnySourceConfigured &&
            SeasonHelper.isValidSeasonId(entry.key)) {
          exportSeasonConfigs[SeasonHelper.normalizeOrDefault(entry.key)] =
              _syncConfigToJson(entry.value);
        }
      }
    }

    return {
      'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
      'app': 'APS Rozliczenia',
      if (database != null && database!.isConfigured)
        'database': {
          'host': database!.host.trim(),
          'port': database!.port,
          'user': database!.user.trim(),
          'password': database!.password,
          'database': database!.database.trim(),
        },
      if (symfonia != null && symfonia!.isValid)
        'symfonia': {
          'dsn': symfonia!.dsn.trim(),
          'server': symfonia!.server.trim(),
          'database': symfonia!.database.trim(),
          'odbcDriver': symfonia!.odbcDriver.trim(),
          'trustServerCertificate': symfonia!.trustServerCertificate,
          'username': symfonia!.username.trim(),
          'password': symfonia!.password,
          'pathToDriver': symfonia!.pathToDriver.trim(),
        },
      if (sync != null && sync!.hasAnySourceConfigured)
        'sync': _syncConfigToJson(sync!),
      if (exportSeasonConfigs.isNotEmpty)
        'seasonSyncConfigs': exportSeasonConfigs,
      if (activeSeason != null && SeasonHelper.isValidSeasonId(activeSeason!))
        'activeSeason': SeasonHelper.normalizeOrDefault(activeSeason),
      if (availableSeasons != null && availableSeasons!.isNotEmpty)
        'availableSeasons': SeasonHelper.sortSeasonsDesc(availableSeasons!),
      if (hasSledzik) 'sledzik': sledzik!.toBundleJson(),
      if (themeMode != null || seedColorValue != null)
        'appearance': {
          if (themeMode != null)
            'themeMode': themeMode == ThemeMode.dark ? 'dark' : 'light',
          if (seedColorValue != null) 'seedColor': seedColorValue,
        },
    };
  }

  factory SettingsBundle.fromPayloadJson(Map<String, dynamic> json) {
    DatabaseConfig? db;
    final rawDb = json['database'];
    if (rawDb is Map<String, dynamic>) {
      final parsedPort = int.tryParse(rawDb['port']?.toString() ?? '');
      final candidate = DatabaseConfig(
        host: rawDb['host']?.toString().trim() ?? '',
        port: (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
            ? parsedPort
            : DatabaseConfig.defaultPort,
        user: rawDb['user']?.toString().trim() ?? '',
        password: rawDb['password']?.toString() ?? '',
        database: rawDb['database']?.toString().trim() ?? '',
      );
      if (candidate.isConfigured) {
        db = candidate;
      }
    }

    SymfoniaOdbcConfig? sym;
    final rawSym = json['symfonia'];
    if (rawSym is Map<String, dynamic>) {
      final trustRaw = rawSym['trustServerCertificate'];
      final trustCert = trustRaw is bool
          ? trustRaw
          : (trustRaw?.toString().toLowerCase() != 'false');
      final candidate = SymfoniaOdbcConfig(
        dsn: rawSym['dsn']?.toString().trim() ?? '',
        server: rawSym['server']?.toString().trim() ?? '',
        database: rawSym['database']?.toString().trim() ?? '',
        odbcDriver: rawSym['odbcDriver']?.toString().trim() ?? '',
        trustServerCertificate: trustCert,
        username: rawSym['username']?.toString().trim() ?? '',
        password: rawSym['password']?.toString() ?? '',
        pathToDriver: rawSym['pathToDriver']?.toString().trim() ?? '',
      );
      if (candidate.isValid) {
        sym = candidate;
      }
    }

    SyncConfig? sync;
    final rawSync = json['sync'];
    if (rawSync is Map<String, dynamic>) {
      sync = _syncConfigFromJson(rawSync);
    }

    Map<String, SyncConfig>? seasonSyncConfigs;
    final rawSeasonSync = json['seasonSyncConfigs'];
    if (rawSeasonSync is Map<String, dynamic>) {
      final parsedMap = <String, SyncConfig>{};
      for (final entry in rawSeasonSync.entries) {
        if (!SeasonHelper.isValidSeasonId(entry.key)) continue;
        final rawCfg = entry.value;
        if (rawCfg is Map<String, dynamic>) {
          final parsedCfg = _syncConfigFromJson(rawCfg);
          if (parsedCfg != null) {
            parsedMap[SeasonHelper.normalizeOrDefault(entry.key)] = parsedCfg;
          }
        }
      }
      if (parsedMap.isNotEmpty) {
        seasonSyncConfigs = parsedMap;
      }
    }

    final rawActiveSeason = json['activeSeason']?.toString() ?? '';
    final activeSeason = SeasonHelper.isValidSeasonId(rawActiveSeason)
        ? SeasonHelper.normalizeOrDefault(rawActiveSeason)
        : null;
    final rawSeasons = json['availableSeasons'];
    final availableSeasons = rawSeasons is List
        ? SeasonHelper.sortSeasonsDesc([
            for (final item in rawSeasons) item?.toString() ?? '',
            ?activeSeason,
          ])
        : null;

    SledzikConfig? sledzik;
    final rawSledzik = json['sledzik'];
    if (rawSledzik is Map<String, dynamic>) {
      final candidate = SledzikConfig.fromBundleJson(rawSledzik);
      if (candidate.imap.isConfigured) {
        sledzik = candidate;
      }
    }

    ThemeMode? themeMode;
    int? seedColorValue;
    final rawApp = json['appearance'];
    if (rawApp is Map<String, dynamic>) {
      final modeStr = rawApp['themeMode']?.toString();
      if (modeStr == 'dark') {
        themeMode = ThemeMode.dark;
      } else if (modeStr == 'light') {
        themeMode = ThemeMode.light;
      }
      final rawColor = rawApp['seedColor'];
      if (rawColor is int) {
        seedColorValue = rawColor;
      }
    }

    return SettingsBundle(
      exportedAt: DateTime.tryParse(json['exportedAt']?.toString() ?? ''),
      database: db,
      symfonia: sym,
      sync: sync,
      seasonSyncConfigs: seasonSyncConfigs,
      activeSeason: activeSeason,
      availableSeasons: availableSeasons,
      sledzik: sledzik,
      themeMode: themeMode,
      seedColorValue: seedColorValue,
    );
  }
}

/// Decoded contents of an `APSDB1:` encrypted QR code for the Android companion app.
class AndroidQrPayload {
  const AndroidQrPayload({
    required this.database,
    this.imap,
    this.activeSeason,
    this.availableSeasons,
  });

  final DatabaseConfig database;
  final SledzikImapConfig? imap;
  final String? activeSeason;
  final List<String>? availableSeasons;

  bool get hasImap => imap != null && imap!.isConfigured;
}

/// Summary returned after applying an imported [SettingsBundle].
class SettingsImportSummary {
  const SettingsImportSummary({
    required this.importedDatabase,
    required this.importedSymfonia,
    required this.importedSymfoniaDirect,
    required this.importedGoogleSheets,
    required this.importedMicrosoftExcel,
    this.importedSledzik = false,
    required this.importedAppearance,
  });

  final bool importedDatabase;
  final bool importedSymfonia;
  final bool importedSymfoniaDirect;
  final bool importedGoogleSheets;
  final bool importedMicrosoftExcel;
  final bool importedSledzik;
  final bool importedAppearance;
}

/// Exports and imports all application settings (MySQL, Symfonia ODBC with
/// auto-resolved DSN connection parameters, Google Sheets / Microsoft 365,
/// and theme) into a single portable `.apsconfig` file.
class SettingsBundleService {
  const SettingsBundleService._();

  static const String bundleFormat = 'aps_rozliczenia_settings_bundle';
  static const int bundleVersion = 1;
  static const int defaultPbkdf2Iterations = 60000;
  static const String fileExtension = 'apsconfig';

  /// Prefix for compact encrypted QR codes transferring ONLY the primary
  /// MySQL database connection (never Symfonia ODBC or spreadsheets) to the
  /// Android companion app.
  ///
  /// Uses a fixed built-in app key ([dbQrAppSecret]) shared with the Android
  /// app so scanning works immediately in one step without typing a password,
  /// while keeping credentials unreadable to generic QR scanners.
  ///
  /// Binary layout after `APSDB1:` (encoded as unpadded Base64Url):
  /// - `bytes[0..3]`   : uint32 big-endian PBKDF2 iteration count (default 10000)
  /// - `bytes[4..19]`  : 16-byte random salt
  /// - `bytes[20..35]` : 16-byte random nonce
  /// - `bytes[36..67]` : 32-byte HMAC-SHA256(macKey, "APSDB1" || iter || salt || nonce || ciphertext)
  /// - `bytes[68..]`   : ciphertext = UTF-8 JSON XOR HMAC-SHA256-CTR(encKey, nonce)
  ///
  /// Plaintext JSON keys: `h` (host), `p` (port), `u` (user), `w` (password),
  /// `d` (database), and optional `imap` (`h`, `p`, `s`, `u`, `w`, `f`, `l`)
  /// when Śledzik IMAP is configured.
  static const String dbQrPrefix = 'APSDB1:';
  static const String _dbQrMacDomain = 'APSDB1';
  static const int dbQrIterations = 10000;
  static const String dbQrAppSecret = 'APS-Rozliczenia-QR-v1#9f3c7e2a4b8d1065';

  /// Returns `true` if [rawText] starts with the [dbQrPrefix] header.
  static bool isDatabaseQrPayload(String rawText) =>
      rawText.trim().startsWith(dbQrPrefix);

  /// Encrypts the primary MySQL [config], optional Śledzik [imapConfig],
  /// and optional season list (`sz`, `szs`) (never Symfonia or spreadsheets)
  /// using the built-in shared app key into a compact `APSDB1:<base64url>`
  /// string for immediate 1-step QR scanning in the Android app.
  static String encodeDatabaseForQr(
    DatabaseConfig config, {
    SledzikImapConfig? imapConfig,
    String? activeSeason,
    List<String>? availableSeasons,
    int iterations = dbQrIterations,
  }) {
    if (!config.isConfigured) {
      throw StateError(
        'Brak skonfigurowanego połączenia z główną bazą danych MySQL.',
      );
    }
    if (iterations < 1000 || iterations > 2000000) {
      throw ArgumentError.value(
        iterations,
        'iterations',
        'Nieprawidłowa liczba iteracji PBKDF2.',
      );
    }

    final payloadMap = <String, dynamic>{
      'h': config.host.trim(),
      'p': config.port,
      'u': config.user.trim(),
      'w': config.password,
      'd': config.database.trim(),
    };
    if (imapConfig != null && imapConfig.isConfigured) {
      payloadMap['imap'] = {
        'h': imapConfig.host.trim(),
        'p': imapConfig.port,
        's': imapConfig.security.name,
        'u': imapConfig.username.trim(),
        'w': imapConfig.password,
        'f': imapConfig.folder.trim().isEmpty
            ? SledzikImapConfig.defaultFolder
            : imapConfig.folder.trim(),
        'l': imapConfig.maxLookbackDays.clamp(1, 7).toInt(),
      };
    }
    if (activeSeason != null && SeasonHelper.isValidSeasonId(activeSeason)) {
      payloadMap['sz'] = SeasonHelper.normalizeOrDefault(activeSeason);
    }
    if (availableSeasons != null && availableSeasons.isNotEmpty) {
      final sortedSeasons = SeasonHelper.sortSeasonsDesc(availableSeasons);
      payloadMap['szs'] = sortedSeasons;
    }
    final payloadJson = jsonEncode(payloadMap);

    final rng = Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => rng.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(16, (_) => rng.nextInt(256)),
    );

    final iterBytes = Uint8List(4)
      ..[0] = (iterations >> 24) & 0xFF
      ..[1] = (iterations >> 16) & 0xFF
      ..[2] = (iterations >> 8) & 0xFF
      ..[3] = iterations & 0xFF;

    final keys = _deriveKeys(dbQrAppSecret, salt, iterations);
    final encKey = keys.sublist(0, 32);
    final macKey = keys.sublist(32, 64);

    final plainBytes = Uint8List.fromList(utf8.encode(payloadJson));
    final cipherBytes = _xorKeystream(plainBytes, encKey, nonce);
    final macBytes = _computeQrMac(
      macKey,
      iterBytes,
      salt,
      nonce,
      cipherBytes,
    );

    final packed = BytesBuilder(copy: false)
      ..add(iterBytes)
      ..add(salt)
      ..add(nonce)
      ..add(macBytes)
      ..add(cipherBytes);

    final encoded = base64UrlEncode(packed.toBytes()).replaceAll('=', '');
    return '$dbQrPrefix$encoded';
  }

  /// Decrypts an `APSDB1:<base64url>` QR payload back into [DatabaseConfig]
  /// using the built-in shared app key.
  static DatabaseConfig decodeDatabaseFromQr(String rawQrText) =>
      decodeAndroidQrPayload(rawQrText).database;

  /// Decrypts an `APSDB1:<base64url>` QR payload back into [AndroidQrPayload]
  /// containing the primary MySQL [DatabaseConfig] and optional
  /// [SledzikImapConfig].
  static AndroidQrPayload decodeAndroidQrPayload(String rawQrText) {
    final trimmed = rawQrText.trim();
    if (!trimmed.startsWith(dbQrPrefix)) {
      throw const FormatException(
        'Zeskanowany kod QR nie zawiera danych połączenia APS MySQL.',
      );
    }

    final encodedBody = trimmed.substring(dbQrPrefix.length).trim();
    final Uint8List rawBytes;
    try {
      rawBytes = base64Url.decode(base64Url.normalize(encodedBody));
    } catch (_) {
      throw const FormatException('Uszkodzony format danych w kodzie QR.');
    }

    // Header: 4B iterations + 16B salt + 16B nonce + 32B MAC = 68 bytes.
    if (rawBytes.length <= 68) {
      throw const FormatException('Niepełne dane w kodzie QR.');
    }

    final iterBytes = rawBytes.sublist(0, 4);
    final iterations = (iterBytes[0] << 24) |
        (iterBytes[1] << 16) |
        (iterBytes[2] << 8) |
        iterBytes[3];
    if (iterations < 1000 || iterations > 2000000) {
      throw const FormatException('Nieprawidłowe parametry szyfrowania QR.');
    }

    final salt = rawBytes.sublist(4, 20);
    final nonce = rawBytes.sublist(20, 36);
    final expectedMac = rawBytes.sublist(36, 68);
    final cipherBytes = rawBytes.sublist(68);

    final keys = _deriveKeys(dbQrAppSecret, salt, iterations);
    final encKey = keys.sublist(0, 32);
    final macKey = keys.sublist(32, 64);

    final actualMac = _computeQrMac(
      macKey,
      iterBytes,
      salt,
      nonce,
      cipherBytes,
    );
    if (!_constantTimeEquals(actualMac, expectedMac)) {
      throw const FormatException(
        'Uszkodzony lub nieautoryzowany kod QR połączenia APS.',
      );
    }

    final plainBytes = _xorKeystream(cipherBytes, encKey, nonce);
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(plainBytes));
    } catch (_) {
      throw const FormatException('Nie udało się odszyfrować danych z kodu QR.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Nieprawidłowa struktura danych w kodzie QR.');
    }

    final parsedPort = int.tryParse(decoded['p']?.toString() ?? '');
    final config = DatabaseConfig(
      host: decoded['h']?.toString().trim() ?? '',
      port: (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
          ? parsedPort
          : DatabaseConfig.defaultPort,
      user: decoded['u']?.toString().trim() ?? '',
      password: decoded['w']?.toString() ?? '',
      database: decoded['d']?.toString().trim() ?? '',
    );
    if (!config.isConfigured) {
      throw const FormatException('Kod QR zawiera niekompletne dane bazy MySQL.');
    }

    SledzikImapConfig? imap;
    final rawImap = decoded['imap'];
    if (rawImap is Map<String, dynamic>) {
      final security = ImapSecurityMode.fromName(rawImap['s']?.toString());
      final imapPort = int.tryParse(rawImap['p']?.toString() ?? '');
      final lookback = int.tryParse(rawImap['l']?.toString() ?? '') ??
          SledzikImapConfig.defaultMaxLookbackDays;
      final folder = rawImap['f']?.toString().trim() ?? '';
      final candidate = SledzikImapConfig(
        host: rawImap['h']?.toString().trim() ?? '',
        port: (imapPort != null && imapPort > 0 && imapPort <= 65535)
            ? imapPort
            : security.defaultPort,
        security: security,
        username: rawImap['u']?.toString().trim() ?? '',
        password: rawImap['w']?.toString() ?? '',
        folder: folder.isEmpty ? SledzikImapConfig.defaultFolder : folder,
        maxLookbackDays: lookback.clamp(1, 7).toInt(),
      );
      if (candidate.isConfigured) {
        imap = candidate;
      }
    }

    final rawSz = decoded['sz']?.toString() ?? '';
    final activeSeason = SeasonHelper.isValidSeasonId(rawSz)
        ? SeasonHelper.normalizeOrDefault(rawSz)
        : null;
    final rawSzs = decoded['szs'];
    final availableSeasons = rawSzs is List
        ? SeasonHelper.sortSeasonsDesc([
            for (final item in rawSzs) item?.toString() ?? '',
            ?activeSeason,
          ])
        : null;

    return AndroidQrPayload(
      database: config,
      imap: imap,
      activeSeason: activeSeason,
      availableSeasons: availableSeasons,
    );
  }

  /// Collects current settings into a [SettingsBundle], enriching DSN-only
  /// Symfonia configs from the local Windows Registry so the target PC can
  /// connect directly without manually creating an ODBC DSN.
  ///
  /// Local `.xlsx` file paths are intentionally omitted because they are
  /// machine-specific.
  static Future<SettingsBundle> collectCurrentBundle({
    required DatabaseConfigStore databaseStore,
    required SymfoniaPzService symfoniaService,
    required SyncConfigStore syncStore,
    required AppSettingsController settingsController,
    SledzikStore? sledzikStore,
    OdbcDsnDetails? Function(String dsn)? dsnReader,
  }) async {
    final results = await Future.wait<Object>([
      databaseStore.load(),
      symfoniaService.loadConfig(),
      syncStore.loadConfig(season: settingsController.activeSeason),
      syncStore.loadAllSeasonConfigs(),
      if (sledzikStore != null) sledzikStore.load(),
    ]);

    final db = results[0] as DatabaseConfig;
    var sym = results[1] as SymfoniaOdbcConfig;
    final rawSync = results[2] as SyncConfig;
    final allSeasonRaw = results[3] as Map<String, SyncConfig>;
    final sledzik =
        sledzikStore != null ? results[4] as SledzikConfig : null;

    SyncConfig sanitizeSync(SyncConfig src) {
      final sanitizedMs =
          src.microsoftExcel.mode == ExcelSourceMode.microsoft365
              ? src.microsoftExcel.copyWith(localFilePath: '')
              : const MicrosoftExcelConfig();
      return src.copyWith(microsoftExcel: sanitizedMs);
    }

    // Never export machine-specific local Excel file paths.
    final sync = sanitizeSync(rawSync);
    final sanitizedSeasons = <String, SyncConfig>{};
    for (final entry in allSeasonRaw.entries) {
      final sanitized = sanitizeSync(entry.value);
      if (sanitized.hasAnySourceConfigured) {
        sanitizedSeasons[entry.key] = sanitized;
      }
    }

    if (sym.isValid) {
      sym = SymfoniaPzService.enrichFromWindowsRegistry(
        sym,
        dsnReader: dsnReader,
      );
    }

    return SettingsBundle(
      exportedAt: DateTime.now(),
      database: db.isConfigured ? db : null,
      symfonia: sym.isValid ? sym : null,
      sync: sync.hasAnySourceConfigured ? sync : null,
      seasonSyncConfigs:
          sanitizedSeasons.isNotEmpty ? sanitizedSeasons : null,
      activeSeason: settingsController.activeSeason,
      availableSeasons: settingsController.availableSeasons,
      sledzik: sledzik != null && sledzik.imap.isConfigured ? sledzik : null,
      themeMode: settingsController.themeMode,
      seedColorValue: settingsController.seedColor.toARGB32(),
    );
  }

  /// Serializes [bundle] into a single `.apsconfig` string, encrypted with
  /// [password] (PBKDF2-HMAC-SHA256 + HMAC-SHA256-CTR + Encrypt-then-MAC)
  /// when [password] is non-empty.
  static String encodeBundle(
    SettingsBundle bundle, {
    String? password,
    int iterations = defaultPbkdf2Iterations,
  }) {
    final payloadMap = bundle.toPayloadJson();
    final pass = password ?? '';

    if (pass.isEmpty) {
      final envelope = {
        'format': bundleFormat,
        'version': bundleVersion,
        'encrypted': false,
        'payload': payloadMap,
      };
      return const JsonEncoder.withIndent('  ').convert(envelope);
    }

    final rng = Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => rng.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(16, (_) => rng.nextInt(256)),
    );

    final keys = _deriveKeys(pass, salt, iterations);
    final encKey = keys.sublist(0, 32);
    final macKey = keys.sublist(32, 64);

    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(payloadMap)));
    final cipherBytes = _xorKeystream(plainBytes, encKey, nonce);
    final macBytes = _computeMac(macKey, salt, nonce, cipherBytes);

    final envelope = {
      'format': bundleFormat,
      'version': bundleVersion,
      'encrypted': true,
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(cipherBytes),
      'mac': base64Encode(macBytes),
    };
    return const JsonEncoder.withIndent('  ').convert(envelope);
  }

  /// Async wrapper executing [encodeBundle] in a worker isolate so PBKDF2
  /// derivation never stalls desktop animations.
  static Future<String> encodeBundleAsync(
    SettingsBundle bundle, {
    String? password,
    int iterations = defaultPbkdf2Iterations,
  }) {
    final payloadJson = bundle.toPayloadJson();
    final exportedAt = bundle.exportedAt;
    final pass = password ?? '';
    return Isolate.run(() {
      final restored = SettingsBundle.fromPayloadJson(payloadJson);
      final rebuilt = SettingsBundle(
        exportedAt: exportedAt,
        database: restored.database,
        symfonia: restored.symfonia,
        sync: restored.sync,
        seasonSyncConfigs: restored.seasonSyncConfigs,
        activeSeason: restored.activeSeason,
        availableSeasons: restored.availableSeasons,
        sledzik: restored.sledzik,
        themeMode: restored.themeMode,
        seedColorValue: restored.seedColorValue,
      );
      return encodeBundle(rebuilt, password: pass, iterations: iterations);
    });
  }

  /// Async wrapper executing [decodeBundle] in a worker isolate.
  static Future<SettingsBundle> decodeBundleAsync(
    String rawContent, {
    String? password,
  }) {
    final pass = password;
    return Isolate.run(() => decodeBundle(rawContent, password: pass));
  }

  /// Returns `true` if [rawContent] is a valid encrypted `.apsconfig` bundle.
  static bool isEncryptedBundleContent(String rawContent) {
    final envelope = _parseEnvelope(rawContent);
    return envelope['encrypted'] == true;
  }

  /// Decodes and validates a `.apsconfig` bundle string.
  ///
  /// Throws [SettingsBundleNeedsPasswordException] if the bundle is encrypted
  /// and [password] is empty, or [SettingsBundleWrongPasswordException] if
  /// the password is incorrect.
  static SettingsBundle decodeBundle(
    String rawContent, {
    String? password,
  }) {
    final envelope = _parseEnvelope(rawContent);
    final encrypted = envelope['encrypted'] == true;

    if (!encrypted) {
      final payload = envelope['payload'];
      if (payload is! Map<String, dynamic>) {
        throw const FormatException(
          'Nieprawidłowa zawartość pliku ustawień (.apsconfig).',
        );
      }
      return SettingsBundle.fromPayloadJson(payload);
    }

    final pass = password ?? '';
    if (pass.isEmpty) {
      throw const SettingsBundleNeedsPasswordException();
    }

    final iterationsRaw = envelope['iterations'];
    final iterations = iterationsRaw is int
        ? iterationsRaw
        : (int.tryParse(iterationsRaw?.toString() ?? '') ?? 0);
    if (iterations < 1000 || iterations > 2000000) {
      throw const FormatException('Nieprawidłowe parametry szyfrowania pliku.');
    }

    final Uint8List salt;
    final Uint8List nonce;
    final Uint8List cipherBytes;
    final Uint8List expectedMac;
    try {
      salt = base64Decode(envelope['salt']?.toString() ?? '');
      nonce = base64Decode(envelope['nonce']?.toString() ?? '');
      cipherBytes = base64Decode(envelope['ciphertext']?.toString() ?? '');
      expectedMac = base64Decode(envelope['mac']?.toString() ?? '');
    } catch (_) {
      throw const FormatException('Uszkodzone dane zaszyfrowanego pliku.');
    }

    if (salt.length != 16 || nonce.length != 16 || expectedMac.length != 32) {
      throw const FormatException('Uszkodzony nagłówek pliku ustawień.');
    }

    final keys = _deriveKeys(pass, salt, iterations);
    final encKey = keys.sublist(0, 32);
    final macKey = keys.sublist(32, 64);

    final actualMac = _computeMac(macKey, salt, nonce, cipherBytes);
    if (!_constantTimeEquals(actualMac, expectedMac)) {
      throw const SettingsBundleWrongPasswordException();
    }

    final plainBytes = _xorKeystream(cipherBytes, encKey, nonce);
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(plainBytes));
    } catch (_) {
      throw const SettingsBundleWrongPasswordException();
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Nieprawidłowa struktura odszyfrowanych danych.');
    }
    return SettingsBundle.fromPayloadJson(decoded);
  }

  /// Applies [bundle] into the current Windows user's DPAPI-protected stores.
  static Future<SettingsImportSummary> applyBundle(
    SettingsBundle bundle, {
    required DatabaseConfigStore databaseStore,
    required SymfoniaPzService symfoniaService,
    required SyncConfigStore syncStore,
    required AppSettingsController settingsController,
    SledzikStore? sledzikStore,
  }) async {
    var importedDb = false;
    if (bundle.database != null && bundle.database!.isConfigured) {
      await databaseStore.save(bundle.database!);
      importedDb = true;
    }

    var importedSym = false;
    var importedSymDirect = false;
    if (bundle.symfonia != null && bundle.symfonia!.isValid) {
      await symfoniaService.saveConfig(bundle.symfonia!);
      importedSym = true;
      importedSymDirect = bundle.symfonia!.isDirectConfigured;
    }

    if (bundle.availableSeasons != null && bundle.availableSeasons!.isNotEmpty) {
      await settingsController.mergeDatabaseSeasons(bundle.availableSeasons!);
    }
    if (bundle.activeSeason != null &&
        SeasonHelper.isValidSeasonId(bundle.activeSeason!)) {
      await settingsController.setActiveSeason(bundle.activeSeason!);
    }

    var importedGoogle = false;
    var importedExcel = false;
    SyncConfig mergeSyncConfig(SyncConfig existing, SyncConfig incoming) {
      final incomingCloudExcel =
          incoming.microsoftExcel.mode == ExcelSourceMode.microsoft365 &&
              incoming.isMicrosoftConfigured;
      if (incoming.isGoogleConfigured) importedGoogle = true;
      if (incomingCloudExcel) importedExcel = true;
      return existing.copyWith(
        webAppUrl:
            incoming.isGoogleConfigured ? incoming.webAppUrl : existing.webAppUrl,
        token: incoming.isGoogleConfigured ? incoming.token : existing.token,
        sheetGid:
            incoming.isGoogleConfigured ? incoming.sheetGid : existing.sheetGid,
        spreadsheetUrl: incoming.isGoogleConfigured
            ? incoming.spreadsheetUrl
            : existing.spreadsheetUrl,
        microsoftExcel: incomingCloudExcel
            ? incoming.microsoftExcel.copyWith(localFilePath: '')
            : existing.microsoftExcel,
      );
    }

    final bundleSeasonMap = bundle.seasonSyncConfigs;
    if (bundleSeasonMap != null && bundleSeasonMap.isNotEmpty) {
      final existingMap = await syncStore.loadAllSeasonConfigs();
      final updatedMap = <String, SyncConfig>{};
      for (final entry in bundleSeasonMap.entries) {
        final existing = existingMap[entry.key] ?? const SyncConfig();
        updatedMap[entry.key] = mergeSyncConfig(existing, entry.value);
      }
      await syncStore.saveAllSeasonConfigs(updatedMap);
    }
    if (bundle.sync != null && bundle.sync!.hasAnySourceConfigured) {
      final targetSeason =
          bundle.activeSeason ?? settingsController.activeSeason;
      final existing = await syncStore.loadConfig(season: targetSeason);
      final merged = mergeSyncConfig(existing, bundle.sync!);
      await syncStore.saveConfig(merged, season: targetSeason);
    }

    var importedSledzik = false;
    if (sledzikStore != null &&
        bundle.sledzik != null &&
        bundle.sledzik!.imap.isConfigured) {
      await sledzikStore.saveConfig(bundle.sledzik!);
      importedSledzik = true;
    }

    var importedAppearance = false;
    if (bundle.themeMode != null) {
      await settingsController.setThemeMode(bundle.themeMode!);
      importedAppearance = true;
    }
    if (bundle.seedColorValue != null) {
      final matching = AppSettingsController.colorPresets.where(
        (p) => p.color.toARGB32() == bundle.seedColorValue,
      );
      if (matching.isNotEmpty) {
        await settingsController.setSeedColor(matching.first.color);
        importedAppearance = true;
      }
    }

    return SettingsImportSummary(
      importedDatabase: importedDb,
      importedSymfonia: importedSym,
      importedSymfoniaDirect: importedSymDirect,
      importedGoogleSheets: importedGoogle,
      importedMicrosoftExcel: importedExcel,
      importedSledzik: importedSledzik,
      importedAppearance: importedAppearance,
    );
  }

  static const FileDialogFilter _bundleFilter = FileDialogFilter(
    label: 'Plik ustawień APS',
    extensions: [fileExtension],
  );

  /// Opens native desktop Save File dialog for `.apsconfig` export.
  static Future<String?> pickExportFilePath() async {
    final initialDir = DesktopFileDialogService.resolveInitialDirectory(
      relativeCandidates: const ['Desktop', 'Pulpit'],
    );
    return DesktopFileDialogService.pickSaveFile(
      title: 'Eksportuj ustawienia APS Rozliczenia',
      filters: const [_bundleFilter],
      defaultFileName: 'aps_rozliczenia_ustawienia.$fileExtension',
      defaultExtension: fileExtension,
      initialDirectory: initialDir,
    );
  }

  /// Opens native desktop Open File dialog for `.apsconfig` import.
  static Future<String?> pickImportFilePath() async {
    final initialDir = DesktopFileDialogService.resolveInitialDirectory(
      relativeCandidates: const ['Downloads', 'Pobrane'],
    );
    return DesktopFileDialogService.pickOpenFile(
      title: 'Importuj ustawienia APS Rozliczenia',
      filters: const [_bundleFilter],
      initialDirectory: initialDir,
    );
  }

  static Map<String, dynamic> _parseEnvelope(String rawContent) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawContent);
    } catch (_) {
      throw const FormatException(
        'Wybrany plik nie jest poprawnym plikiem ustawień APS (.apsconfig).',
      );
    }
    if (decoded is! Map<String, dynamic> || decoded['format'] != bundleFormat) {
      throw const FormatException(
        'Wybrany plik nie jest plikiem ustawień APS Rozliczenia.',
      );
    }
    return decoded;
  }

  /// PBKDF2-HMAC-SHA256 deriving 64 bytes (32B encryption key + 32B MAC key).
  static Uint8List _deriveKeys(String password, Uint8List salt, int iterations) {
    final hmac = Hmac(sha256, utf8.encode(password));
    const blockCount = 2; // 2 * 32 = 64 bytes
    final out = Uint8List(blockCount * 32);

    for (var blockIndex = 1; blockIndex <= blockCount; blockIndex++) {
      final initBlock = Uint8List(salt.length + 4)
        ..setAll(0, salt)
        ..[salt.length] = (blockIndex >> 24) & 0xFF
        ..[salt.length + 1] = (blockIndex >> 16) & 0xFF
        ..[salt.length + 2] = (blockIndex >> 8) & 0xFF
        ..[salt.length + 3] = blockIndex & 0xFF;

      var u = hmac.convert(initBlock).bytes;
      final t = Uint8List.fromList(u);

      for (var iter = 1; iter < iterations; iter++) {
        u = hmac.convert(u).bytes;
        for (var i = 0; i < 32; i++) {
          t[i] ^= u[i];
        }
      }

      out.setAll((blockIndex - 1) * 32, t);
    }

    return out;
  }

  static Uint8List _xorKeystream(
    Uint8List input,
    Uint8List encKey,
    Uint8List nonce,
  ) {
    final output = Uint8List(input.length);
    final prf = Hmac(sha256, encKey);
    final counterInput = Uint8List(nonce.length + 4)..setAll(0, nonce);

    var offset = 0;
    var counter = 0;
    while (offset < input.length) {
      counterInput[nonce.length] = (counter >> 24) & 0xFF;
      counterInput[nonce.length + 1] = (counter >> 16) & 0xFF;
      counterInput[nonce.length + 2] = (counter >> 8) & 0xFF;
      counterInput[nonce.length + 3] = counter & 0xFF;

      final block = prf.convert(counterInput).bytes;
      final remaining = input.length - offset;
      final chunkLen = remaining < 32 ? remaining : 32;
      for (var i = 0; i < chunkLen; i++) {
        output[offset + i] = input[offset + i] ^ block[i];
      }

      offset += chunkLen;
      counter++;
    }
    return output;
  }

  static Uint8List _computeMac(
    Uint8List macKey,
    Uint8List salt,
    Uint8List nonce,
    Uint8List ciphertext,
  ) {
    final data = BytesBuilder(copy: false)
      ..add(salt)
      ..add(nonce)
      ..add(ciphertext);
    return Uint8List.fromList(Hmac(sha256, macKey).convert(data.toBytes()).bytes);
  }

  static Uint8List _computeQrMac(
    Uint8List macKey,
    Uint8List iterBytes,
    Uint8List salt,
    Uint8List nonce,
    Uint8List ciphertext,
  ) {
    final data = BytesBuilder(copy: false)
      ..add(utf8.encode(_dbQrMacDomain))
      ..add(iterBytes)
      ..add(salt)
      ..add(nonce)
      ..add(ciphertext);
    return Uint8List.fromList(Hmac(sha256, macKey).convert(data.toBytes()).bytes);
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
