import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dart_odbc/dart_odbc.dart';
import 'package:flutter/foundation.dart';

import '../models/season.dart';
import '../utils/pz_calculator.dart';
import 'app_data_paths.dart';
import 'windows_dpapi_crypto.dart';
import 'windows_odbc_helper.dart';

/// Connection settings for read-only ODBC access to the Symfonia database.
///
/// Supports both direct DSN-less connections ([server] + [database] via
/// `SQLDriverConnectW`, which requires zero manual `odbcad32.exe` setup) and
/// traditional Windows DSN names ([dsn]).
class SymfoniaOdbcConfig {
  const SymfoniaOdbcConfig({
    this.dsn = defaultDsn,
    this.server = '',
    this.database = '',
    this.odbcDriver = '',
    this.trustServerCertificate = true,
    this.username = defaultUsername,
    this.password = defaultPassword,
    this.pathToDriver = '',
  });

  static const String defaultDsn = 'Symfonia2';
  static const String defaultUsername = '';
  static const String defaultPassword = '';

  final String dsn;
  final String server;
  final String database;
  final String odbcDriver;
  final bool trustServerCertificate;
  final String username;
  final String password;
  final String pathToDriver;

  bool get isDirectConfigured =>
      server.trim().isNotEmpty && database.trim().isNotEmpty;

  bool get isValid => isDirectConfigured || dsn.trim().isNotEmpty;

  SymfoniaOdbcConfig copyWith({
    String? dsn,
    String? server,
    String? database,
    String? odbcDriver,
    bool? trustServerCertificate,
    String? username,
    String? password,
    String? pathToDriver,
  }) {
    return SymfoniaOdbcConfig(
      dsn: dsn ?? this.dsn,
      server: server ?? this.server,
      database: database ?? this.database,
      odbcDriver: odbcDriver ?? this.odbcDriver,
      trustServerCertificate:
          trustServerCertificate ?? this.trustServerCertificate,
      username: username ?? this.username,
      password: password ?? this.password,
      pathToDriver: pathToDriver ?? this.pathToDriver,
    );
  }

  Map<String, dynamic> toProtectedJson() => {
        'dsn': dsn.trim(),
        'server': server.trim(),
        'database': database.trim(),
        'odbcDriver': odbcDriver.trim(),
        'trustServerCertificate': trustServerCertificate,
        'username': username.trim(),
        'password': WindowsDpapiCrypto.protect(password),
        'pathToDriver': pathToDriver.trim(),
      };

  Map<String, dynamic> toJson() => toProtectedJson();

  factory SymfoniaOdbcConfig.fromJson(Map<String, dynamic> json) {
    final hasDsnKey = json.containsKey('dsn');
    final dsn = json['dsn']?.toString().trim() ?? '';
    final server = json['server']?.toString().trim() ?? '';
    final database = json['database']?.toString().trim() ?? '';
    final odbcDriver = json['odbcDriver']?.toString().trim() ?? '';
    final trustCertRaw = json['trustServerCertificate'];
    final trustCert = trustCertRaw is bool
        ? trustCertRaw
        : (trustCertRaw?.toString().toLowerCase() != 'false');
    final username = json['username']?.toString().trim() ?? '';
    final rawPassword = json['password']?.toString();
    final password = rawPassword == null
        ? defaultPassword
        : WindowsDpapiCrypto.unprotect(rawPassword);

    final resolvedDsn = dsn.isNotEmpty
        ? dsn
        : (hasDsnKey || (server.isNotEmpty && database.isNotEmpty)
            ? ''
            : defaultDsn);

    return SymfoniaOdbcConfig(
      dsn: resolvedDsn,
      server: server,
      database: database,
      odbcDriver: odbcDriver,
      trustServerCertificate: trustCert,
      username: username.isNotEmpty ? username : defaultUsername,
      password: password,
      pathToDriver: json['pathToDriver']?.toString().trim() ?? '',
    );
  }
}

/// Summary of a PZ document fetched read-only from Symfonia (`HM.MG` + `SSCommon.STContractors`).
class SymfoniaPzItem {
  const SymfoniaPzItem({
    required this.kod,
    this.dostawca = '',
    this.opis = '',
  });

  final String kod;
  final String dostawca;
  final String opis;
}

/// Lists of recent PZ documents (with supplier names & descriptions) for autocomplete and stepping.
class SymfoniaAutocompleteData {
  const SymfoniaAutocompleteData({
    required this.pzItems,
  });

  final List<SymfoniaPzItem> pzItems;
}

/// Header supplier, description, and distinct product codes discovered for a single PZ document.
class SymfoniaPzDetails {
  const SymfoniaPzDetails({
    required this.pz,
    required this.dostawca,
    this.opis = '',
    required this.goods,
  });

  final String pz;
  final String dostawca;
  final String opis;
  final List<String> goods;
}

/// Combined headers (supplier + description per PZ) and union of distinct product
/// codes across one or more PZ documents.
class SymfoniaMultiPzDetails {
  const SymfoniaMultiPzDetails({
    required this.pzCodes,
    required this.headers,
    required this.goods,
  });

  final List<String> pzCodes;
  final List<SymfoniaPzItem> headers;
  final List<String> goods;
}

/// Raw read-only sales dataset fetched from Symfonia for one or more combined PZs and a single Towar.
class SymfoniaPzFetchResult {
  const SymfoniaPzFetchResult({
    required this.pz,
    required this.towar,
    required this.rows,
    required this.totalPzQuantity,
  });

  final String pz;
  final String towar;
  final List<PzSaleRow> rows;
  final double totalPzQuantity;
}

/// Combined details + initial sales result fetched in a single ODBC session.
class SymfoniaMultiPzBundle {
  const SymfoniaMultiPzBundle({
    required this.details,
    this.initialSales,
    this.initialSalesError,
  });

  final SymfoniaMultiPzDetails details;
  final SymfoniaPzFetchResult? initialSales;
  final String? initialSalesError;
}

/// Optional bundled capability implemented by [SymfoniaPzService] to fetch
/// PZ headers, product list, and initial sales rows in one worker isolate and
/// one ODBC connection.
abstract interface class SymfoniaBundledPzClient {
  Future<SymfoniaMultiPzBundle> fetchMultiPzBundle(
    List<String> pzCodes, {
    String? preferredTowar,
    SymfoniaOdbcConfig? config,
  });
}

/// Read-only client interface for Symfonia PZ lookups (mockable in tests).
abstract class SymfoniaPzClient {
  Future<SymfoniaOdbcConfig> loadConfig();
  Future<void> saveConfig(SymfoniaOdbcConfig config);
  Future<SymfoniaAutocompleteData> fetchAutocompleteLists({
    String? season,
    SymfoniaOdbcConfig? config,
  });
  Future<SymfoniaPzDetails> fetchPzDetails(
    String pz, {
    SymfoniaOdbcConfig? config,
  });
  Future<SymfoniaMultiPzDetails> fetchMultiPzDetails(
    List<String> pzCodes, {
    SymfoniaOdbcConfig? config,
  });
  Future<SymfoniaPzItem?> findPzBySequenceNumber(
    int sequenceNumber, {
    String? preferredYearSuffix,
    String? season,
    SymfoniaOdbcConfig? config,
  });
  Future<SymfoniaPzFetchResult> fetchPzSalesData({
    required String pz,
    required String towar,
    SymfoniaOdbcConfig? config,
  });
  Future<SymfoniaPzFetchResult> fetchMultiPzSalesData({
    required List<String> pzCodes,
    required String towar,
    SymfoniaOdbcConfig? config,
  });
}

/// Strictly read-only ODBC adapter for Symfonia accounting database.
///
/// Every SQL statement passes [assertReadOnlySql] before execution, making it
/// impossible for this service to modify data in the accounting database.
class SymfoniaPzService implements SymfoniaPzClient, SymfoniaBundledPzClient {
  SymfoniaPzService({Directory? baseDirectory})
      : _overrideBaseDir = baseDirectory;

  static final SymfoniaPzService instance = SymfoniaPzService();

  final Directory? _overrideBaseDir;

  static final RegExp _forbiddenSqlKeywords = RegExp(
    r'\b('
    r'INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|TRUNCATE|MERGE|'
    r'EXEC|EXECUTE|INTO|GRANT|REVOKE|DENY|COMMIT|ROLLBACK|'
    r'BEGIN|SET|CALL|REPLACE|BULK|OPENROWSET|OPENDATASOURCE|'
    r'SHUTDOWN|KILL|BACKUP|RESTORE|DBCC'
    r')\b',
    caseSensitive: false,
  );

  /// Hard safety barrier guaranteeing that ONLY single-statement `SELECT` or
  /// `WITH ... SELECT` queries can ever be sent to the Symfonia ODBC driver.
  @visibleForTesting
  static void assertReadOnlySql(String sql) {
    final sanitized = _stripSqlCommentsAndLiterals(sql).trim();
    if (sanitized.isEmpty) {
      throw StateError('Odrzucono puste zapytanie SQL do bazy Symfonia.');
    }

    final withoutTrailingSemicolon = sanitized.endsWith(';')
        ? sanitized.substring(0, sanitized.length - 1).trimRight()
        : sanitized;

    if (withoutTrailingSemicolon.contains(';')) {
      throw StateError(
        'Odrzucono wielokrotne zapytanie SQL (dozwolony jest wyłącznie pojedynczy SELECT).',
      );
    }

    final upperStart = withoutTrailingSemicolon.toUpperCase();
    final startsReadOnly =
        RegExp(r'^(SELECT|WITH)\b').hasMatch(upperStart);
    if (!startsReadOnly) {
      throw StateError(
        'Odrzucono zapytanie niezgodne z trybem tylko do odczytu (wymagany SELECT/WITH).',
      );
    }

    final forbidden = _forbiddenSqlKeywords.firstMatch(withoutTrailingSemicolon);
    if (forbidden != null) {
      throw StateError(
        'Zablokowano niedozwolone słowo kluczowe SQL (${forbidden.group(0)}) w trybie tylko do odczytu.',
      );
    }
  }

  /// Strips comments and quoted string literals so product/PZ text values
  /// cannot trigger false positives while still inspecting every SQL keyword.
  static String _stripSqlCommentsAndLiterals(String sql) {
    final out = StringBuffer();
    var i = 0;
    while (i < sql.length) {
      final ch = sql[i];
      final next = i + 1 < sql.length ? sql[i + 1] : '';

      // Single-line comment `-- ...`
      if (ch == '-' && next == '-') {
        i += 2;
        while (i < sql.length && sql[i] != '\n') {
          i++;
        }
        out.write(' ');
        continue;
      }

      // Block comment `/* ... */`
      if (ch == '/' && next == '*') {
        i += 2;
        while (i + 1 < sql.length && !(sql[i] == '*' && sql[i + 1] == '/')) {
          i++;
        }
        i = (i + 2 <= sql.length) ? i + 2 : sql.length;
        out.write(' ');
        continue;
      }

      // Single-quoted SQL string literal `'...'` (with escaped `''`).
      if (ch == "'") {
        i++;
        while (i < sql.length) {
          if (sql[i] == "'") {
            if (i + 1 < sql.length && sql[i + 1] == "'") {
              i += 2;
              continue;
            }
            i++;
            break;
          }
          i++;
        }
        out.write("''");
        continue;
      }

      out.write(ch);
      i++;
    }
    return out.toString();
  }

  /// Escapes single quotes inside a SQL Server string literal.
  @visibleForTesting
  static String escapeSqlLiteral(String value) {
    return value.replaceAll("'", "''");
  }

  Directory _resolveBaseDir() =>
      AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);

  File get _configFile => AppDataPaths.configFile(
        'symfonia_config.json',
        overrideBaseDir: _overrideBaseDir,
      );

  SymfoniaOdbcConfig _envFallbackConfig() {
    final env = Platform.environment;
    final envDsn = (env['SYMFONIA_DSN'] ?? '').trim();
    final envServer = (env['SYMFONIA_SERVER'] ?? '').trim();
    final envDb = (env['SYMFONIA_DATABASE'] ?? '').trim();
    final envOdbcDriver = (env['SYMFONIA_DRIVER'] ?? '').trim();
    final envUser = (env['SYMFONIA_USER'] ?? '').trim();
    final envPass = env['SYMFONIA_PASSWORD'] ?? '';
    final envDriver = (env['SYMFONIA_ODBC_DRIVER_PATH'] ?? '').trim();

    return SymfoniaOdbcConfig(
      dsn: envDsn,
      server: envServer,
      database: envDb,
      odbcDriver: envOdbcDriver,
      username: envUser.isNotEmpty ? envUser : SymfoniaOdbcConfig.defaultUsername,
      password: envPass,
      pathToDriver: envDriver,
    );
  }

  /// Enriches a DSN-based config with Server, Database and Driver name read
  /// from the current Windows Registry (`HKCU/HKLM ODBC.INI`), enabling
  /// seamless export to another computer without manual `odbcad32.exe` setup.
  static SymfoniaOdbcConfig enrichFromWindowsRegistry(
    SymfoniaOdbcConfig config, {
    OdbcDsnDetails? Function(String dsn)? dsnReader,
  }) {
    final dsn = config.dsn.trim();
    if (dsn.isEmpty) return config;
    final details = (dsnReader ?? WindowsOdbcHelper.readDsnDetails)(dsn);
    if (details == null) return config;

    return config.copyWith(
      server: config.server.trim().isNotEmpty ? config.server : details.server,
      database: config.database.trim().isNotEmpty
          ? config.database
          : details.database,
      odbcDriver: config.odbcDriver.trim().isNotEmpty
          ? config.odbcDriver
          : details.driverName,
      trustServerCertificate: details.trustServerCertificate,
      username: config.username.trim().isNotEmpty
          ? config.username
          : details.lastUser,
    );
  }

  @override
  Future<SymfoniaOdbcConfig> loadConfig() async {
    final fallback = _envFallbackConfig();
    try {
      final file = _configFile;
      if (!file.existsSync()) return fallback;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return fallback;
      return SymfoniaOdbcConfig.fromJson(decoded);
    } catch (_) {
      return fallback;
    }
  }

  @override
  Future<void> saveConfig(SymfoniaOdbcConfig config) async {
    final dir = _resolveBaseDir();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    _configFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(config.toProtectedJson()),
    );
  }

  /// Removes the saved Symfonia ODBC config file.
  Future<void> clearConfig() async {
    final file = _configFile;
    if (file.existsSync()) {
      file.deleteSync();
    }
  }

  /// Tests read-only ODBC connectivity to Symfonia using a `SELECT 1` probe.
  Future<void> testConnection(SymfoniaOdbcConfig config) async {
    final resolved = await _resolveConfig(config);
    await _runReadOnlyBatchInIsolate(resolved, const ['SELECT 1 AS ok']);
  }

  Future<SymfoniaOdbcConfig> _resolveConfig(
    SymfoniaOdbcConfig? overrideConfig,
  ) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Połączenie ODBC z bazą Symfonia działa wyłącznie w wersji Windows Desktop.',
      );
    }

    final config = overrideConfig ?? await loadConfig();
    if (!config.isValid) {
      throw StateError(
        'Podaj serwer i bazę danych lub nazwę źródła ODBC (DSN) dla bazy Symfonia.',
      );
    }
    return config;
  }

  /// Ensures all values returned from a worker isolate are plain sendable primitives.
  static Object? _sanitizeOdbcValue(dynamic value) {
    if (value == null || value is bool || value is num || value is String) {
      return value;
    }
    if (value is DateTime) return value.toIso8601String();
    return value.toString();
  }

  static List<Map<String, dynamic>> _sanitizeOdbcRows(
    List<Map<String, dynamic>> rows,
  ) {
    return [
      for (final row in rows)
        {
          for (final entry in row.entries)
            entry.key: _sanitizeOdbcValue(entry.value),
        },
    ];
  }

  /// Opens a short-lived ODBC connection inside a worker isolate, retrying once
  /// after [retryDelay] if a transient [ODBCException] occurs.
  ///
  /// `dart_odbc` calls synchronous blocking FFI functions (`SQLConnectW`,
  /// `SQLDriverConnectW`, `SQLExecDirectW`, `SQLDisconnect`), so executing them
  /// via [Isolate.run] keeps the Flutter UI isolate responsive at 60 FPS.
  static Future<T> _withWorkerOdbcConnection<T>(
    SymfoniaOdbcConfig config,
    Future<T> Function(DartOdbc odbc) action, {
    int maxRetries = 1,
    Duration retryDelay = const Duration(seconds: 1),
  }) async {
    final driverPath = config.pathToDriver.trim();
    final dsn = config.dsn.trim();

    for (var attempt = 0; ; attempt++) {
      final odbc = DartOdbc(
        dsn: dsn.isEmpty ? null : dsn,
        pathToDriver: driverPath.isEmpty ? null : driverPath,
      );

      var connected = false;
      try {
        if (config.isDirectConfigured) {
          final connStr = WindowsOdbcHelper.buildDirectConnectionString(
            server: config.server,
            database: config.database,
            username: config.username,
            password: config.password,
            preferredDriver: config.odbcDriver,
            trustServerCertificate: config.trustServerCertificate,
          );
          try {
            await odbc.connectWithConnectionString(connStr);
          } on ODBCException {
            // If a local Windows DSN also exists with custom attributes, fall back to it.
            if (dsn.isNotEmpty && WindowsOdbcHelper.readDsnDetails(dsn) != null) {
              await odbc.connect(
                username: config.username.trim(),
                password: config.password,
              );
            } else {
              rethrow;
            }
          }
        } else {
          await odbc.connect(
            username: config.username.trim(),
            password: config.password,
          );
        }
        connected = true;
        return await action(odbc);
      } on ODBCException catch (e) {
        if (attempt < maxRetries) {
          if (connected) {
            try {
              await odbc.disconnect();
            } catch (_) {}
            connected = false;
          }
          if (retryDelay > Duration.zero) {
            await Future<void>.delayed(retryDelay);
          }
          continue;
        }
        final target = config.isDirectConfigured
            ? '${config.server.trim()}/${config.database.trim()}'
            : dsn;
        throw StateError(
          'Błąd połączenia ODBC ($target): ${e.message}',
        );
      } finally {
        if (connected) {
          try {
            await odbc.disconnect();
          } catch (_) {
            // Never mask query errors during cleanup.
          }
        }
      }
    }
  }

  static Future<List<Map<String, dynamic>>> _executeReadOnlyWorker(
    DartOdbc odbc,
    String sql,
  ) async {
    assertReadOnlySql(sql);
    final rows = await odbc.execute(sql);
    return _sanitizeOdbcRows(rows);
  }

  static Future<List<List<Map<String, dynamic>>>> _runReadOnlyBatchInIsolate(
    SymfoniaOdbcConfig config,
    List<String> queries,
  ) {
    for (final sql in queries) {
      assertReadOnlySql(sql);
    }
    return Isolate.run(() {
      return _withWorkerOdbcConnection(config, (odbc) async {
        final results = <List<Map<String, dynamic>>>[];
        for (final sql in queries) {
          results.add(await _executeReadOnlyWorker(odbc, sql));
        }
        return results;
      });
    });
  }

  /// Builds an exclusive-upper-bound date filter (`[01.09.YYYY .. 01.09.(YYYY+1))`)
  /// using unhyphenated ISO `YYYYMMDD` literals so SQL Server `DATEFORMAT dmy`
  /// cannot misinterpret day/month order. Returns `null` when [season] is omitted/invalid.
  @visibleForTesting
  static String? buildSeasonDateFilterClause(
    String? season, {
    String column = 'm.data',
  }) {
    if (season == null) return null;
    final startYear = SeasonHelper.parseStartYear(season);
    if (startYear == null) return null;
    final startIso = '${startYear}0901';
    final endExclusiveIso = '${startYear + 1}0901';
    return "CAST($column AS DATE) >= CAST('$startIso' AS DATE) "
        "AND CAST($column AS DATE) < CAST('$endExclusiveIso' AS DATE)";
  }

  /// Builds the read-only SQL query fetching PZ autocomplete items, optionally
  /// scoped to [season] (`TOP 5000` for a full season, `TOP 130` otherwise).
  @visibleForTesting
  static String buildAutocompleteListsSql({String? season}) {
    final seasonClause = buildSeasonDateFilterClause(season);
    final limit = seasonClause != null ? 5000 : 130;
    final whereClause = seasonClause != null
        ? "WHERE m.seria = 'PZ' AND $seasonClause"
        : "WHERE m.seria = 'PZ'";
    return '''
      SELECT TOP $limit
        CAST(m.kod AS NVARCHAR(100)) AS kod,
        COALESCE(
          NULLIF(LTRIM(RTRIM(CAST(c.Name AS NVARCHAR(200)))), ''),
          CAST(c.Shortcut AS NVARCHAR(100)),
          ''
        ) AS dostawca,
        COALESCE(LTRIM(RTRIM(CAST(m.opis AS NVARCHAR(255)))), '') AS opis
      FROM HM.MG m
      LEFT JOIN SSCommon.STContractors c ON c.Id = m.khid
      $whereClause
      ORDER BY m.data DESC, m.serianr DESC, m.id DESC
      ''';
  }

  /// Builds the read-only SQL query locating a PZ by sequence number, optionally
  /// constrained to [season].
  @visibleForTesting
  static String buildFindPzBySequenceNumberSql(
    int sequenceNumber, {
    String? season,
  }) {
    final seasonClause = buildSeasonDateFilterClause(season);
    final whereClause = seasonClause != null
        ? "WHERE m.seria = 'PZ' AND m.serianr = $sequenceNumber AND $seasonClause"
        : "WHERE m.seria = 'PZ' AND m.serianr = $sequenceNumber";
    return '''
      SELECT TOP 10
        CAST(m.kod AS NVARCHAR(100)) AS kod,
        COALESCE(
          NULLIF(LTRIM(RTRIM(CAST(c.Name AS NVARCHAR(200)))), ''),
          CAST(c.Shortcut AS NVARCHAR(100)),
          ''
        ) AS dostawca,
        COALESCE(LTRIM(RTRIM(CAST(m.opis AS NVARCHAR(255)))), '') AS opis
      FROM HM.MG m
      LEFT JOIN SSCommon.STContractors c ON c.Id = m.khid
      $whereClause
      ORDER BY m.data DESC, m.id DESC
      ''';
  }

  @override
  Future<SymfoniaAutocompleteData> fetchAutocompleteLists({
    String? season,
    SymfoniaOdbcConfig? config,
  }) async {
    final resolvedConfig = await _resolveConfig(config);
    final sql = buildAutocompleteListsSql(season: season);
    final batch = await _runReadOnlyBatchInIsolate(resolvedConfig, [sql]);

    final pzItems = <SymfoniaPzItem>[];
    for (final row in batch.first) {
      final kod = _readStringField(row, const ['kod', 'KOD']);
      if (kod.isEmpty) continue;
      final dostawca =
          _readStringField(row, const ['dostawca', 'DOSTAWCA']);
      final opis = _readStringField(row, const ['opis', 'OPIS']);
      pzItems.add(SymfoniaPzItem(kod: kod, dostawca: dostawca, opis: opis));
    }

    return SymfoniaAutocompleteData(pzItems: pzItems);
  }

  static List<String> _dedupePzCodes(Iterable<String> pzCodes) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in pzCodes) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed.toLowerCase())) {
        result.add(trimmed);
      }
    }
    return result;
  }

  static String _buildSqlInList(List<String> values) {
    return values.map((v) => "'${escapeSqlLiteral(v)}'").join(', ');
  }

  @override
  Future<SymfoniaPzDetails> fetchPzDetails(
    String pz, {
    SymfoniaOdbcConfig? config,
  }) async {
    final trimmedPz = pz.trim();
    if (trimmedPz.isEmpty) {
      return const SymfoniaPzDetails(pz: '', dostawca: '', opis: '', goods: []);
    }
    final multi = await fetchMultiPzDetails([trimmedPz], config: config);
    final header = multi.headers.isNotEmpty ? multi.headers.first : null;
    return SymfoniaPzDetails(
      pz: trimmedPz,
      dostawca: header?.dostawca ?? '',
      opis: header?.opis ?? '',
      goods: multi.goods,
    );
  }

  @override
  Future<SymfoniaMultiPzDetails> fetchMultiPzDetails(
    List<String> pzCodes, {
    SymfoniaOdbcConfig? config,
  }) async {
    final uniquePzs = _dedupePzCodes(pzCodes);
    if (uniquePzs.isEmpty) {
      return const SymfoniaMultiPzDetails(
        pzCodes: [],
        headers: [],
        goods: [],
      );
    }

    final resolvedConfig = await _resolveConfig(config);
    final pzInList = _buildSqlInList(uniquePzs);
    final headerSql = _buildMultiPzHeaderSql(pzInList);
    final goodsSql = _buildMultiPzGoodsSql(pzInList);

    final batch = await _runReadOnlyBatchInIsolate(resolvedConfig, [
      headerSql,
      goodsSql,
    ]);

    return _parseMultiPzDetails(
      uniquePzs: uniquePzs,
      headerResults: batch[0],
      goodsResults: batch[1],
    );
  }

  @override
  Future<SymfoniaMultiPzBundle> fetchMultiPzBundle(
    List<String> pzCodes, {
    String? preferredTowar,
    SymfoniaOdbcConfig? config,
  }) async {
    final uniquePzs = _dedupePzCodes(pzCodes);
    if (uniquePzs.isEmpty) {
      return const SymfoniaMultiPzBundle(
        details: SymfoniaMultiPzDetails(
          pzCodes: [],
          headers: [],
          goods: [],
        ),
      );
    }

    final resolvedConfig = await _resolveConfig(config);
    final pzInList = _buildSqlInList(uniquePzs);
    final combinedLabel = formatCombinedPzCodes(uniquePzs);
    final headerSql = _buildMultiPzHeaderSql(pzInList);
    final goodsSql = _buildMultiPzGoodsSql(pzInList);
    final safePreferred = preferredTowar?.trim() ?? '';
    assertReadOnlySql(headerSql);
    assertReadOnlySql(goodsSql);

    return Isolate.run(() {
      return _withWorkerOdbcConnection(resolvedConfig, (odbc) async {
        final headerResults = await _executeReadOnlyWorker(odbc, headerSql);
        final goodsResults = await _executeReadOnlyWorker(odbc, goodsSql);
        final details = _parseMultiPzDetails(
          uniquePzs: uniquePzs,
          headerResults: headerResults,
          goodsResults: goodsResults,
        );

        if (details.goods.isEmpty) {
          return SymfoniaMultiPzBundle(details: details);
        }

        final targetTowar = (safePreferred.isNotEmpty &&
                details.goods.contains(safePreferred))
            ? safePreferred
            : details.goods.first;
        final safeGoods = escapeSqlLiteral(targetTowar);

        try {
          final sales = await _executeMultiPzSalesWorker(
            odbc: odbc,
            uniquePzs: uniquePzs,
            combinedLabel: combinedLabel,
            pzInList: pzInList,
            trimmedTowar: targetTowar,
            safeGoods: safeGoods,
          );
          return SymfoniaMultiPzBundle(
            details: details,
            initialSales: sales,
          );
        } on StateError catch (e) {
          return SymfoniaMultiPzBundle(
            details: details,
            initialSalesError: e.message,
          );
        }
      });
    });
  }

  static String _buildMultiPzHeaderSql(String pzInList) => '''
      SELECT
        CAST(m.kod AS NVARCHAR(100)) AS kod,
        COALESCE(
          NULLIF(LTRIM(RTRIM(CAST(c.Name AS NVARCHAR(200)))), ''),
          CAST(c.Shortcut AS NVARCHAR(100)),
          ''
        ) AS dostawca,
        COALESCE(LTRIM(RTRIM(CAST(m.opis AS NVARCHAR(255)))), '') AS opis
      FROM HM.MG m
      LEFT JOIN SSCommon.STContractors c ON c.Id = m.khid
      WHERE m.kod IN ($pzInList)
      ''';

  static String _buildMultiPzGoodsSql(String pzInList) => '''
      SELECT DISTINCT CAST(t.kod AS NVARCHAR(100)) AS kod
      FROM HM.MZ m
      JOIN HM.TW t ON t.id = m.idtw
      WHERE m.superkoryg IN (SELECT id FROM HM.MG WHERE kod IN ($pzInList))
      ORDER BY kod
      ''';

  static String _buildMultiPzQuantitySql(String pzInList, String safeGoods) => '''
      SELECT CAST(ilosc AS NVARCHAR(100)) AS ilosc
      FROM HM.MZ
      WHERE idtw IN (SELECT id FROM HM.TW WHERE kod = '$safeGoods')
      AND superkoryg IN (SELECT id FROM HM.MG WHERE kod IN ($pzInList))
    ''';

  @visibleForTesting
  static String buildMultiPzGoodsSqlForTest(List<String> pzCodes) =>
      _buildMultiPzGoodsSql(_buildSqlInList(pzCodes));

  @visibleForTesting
  static String buildMultiPzQuantitySqlForTest(
    List<String> pzCodes,
    String towar,
  ) =>
      _buildMultiPzQuantitySql(
        _buildSqlInList(pzCodes),
        escapeSqlLiteral(towar),
      );

  static SymfoniaMultiPzDetails _parseMultiPzDetails({
    required List<String> uniquePzs,
    required List<Map<String, dynamic>> headerResults,
    required List<Map<String, dynamic>> goodsResults,
  }) {
    final headerByKey = <String, SymfoniaPzItem>{};
    for (final row in headerResults) {
      final kod = _readStringField(row, const ['kod', 'KOD']);
      if (kod.isEmpty) continue;
      headerByKey.putIfAbsent(
        kod.toLowerCase(),
        () => SymfoniaPzItem(
          kod: kod,
          dostawca: _readStringField(row, const ['dostawca', 'DOSTAWCA']),
          opis: _readStringField(row, const ['opis', 'OPIS']),
        ),
      );
    }

    final headers = [
      for (final code in uniquePzs)
        headerByKey[code.toLowerCase()] ?? SymfoniaPzItem(kod: code),
    ];

    final goods = goodsResults
        .map((row) => _readStringField(row, const ['kod', 'KOD']))
        .where((s) => s.isNotEmpty)
        .toList();

    return SymfoniaMultiPzDetails(
      pzCodes: uniquePzs,
      headers: headers,
      goods: goods,
    );
  }

  @override
  Future<SymfoniaPzItem?> findPzBySequenceNumber(
    int sequenceNumber, {
    String? preferredYearSuffix,
    String? season,
    SymfoniaOdbcConfig? config,
  }) async {
    if (sequenceNumber < 1) return null;

    final resolvedConfig = await _resolveConfig(config);
    final sql = buildFindPzBySequenceNumberSql(sequenceNumber, season: season);
    final batch = await _runReadOnlyBatchInIsolate(resolvedConfig, [sql]);

    final candidates = <SymfoniaPzItem>[];
    for (final row in batch.first) {
      final kod = _readStringField(row, const ['kod', 'KOD']);
      if (kod.isEmpty) continue;
      final dostawca =
          _readStringField(row, const ['dostawca', 'DOSTAWCA']);
      final opis = _readStringField(row, const ['opis', 'OPIS']);
      candidates.add(SymfoniaPzItem(kod: kod, dostawca: dostawca, opis: opis));
    }

    if (candidates.isEmpty) return null;

    if (preferredYearSuffix != null && preferredYearSuffix.isNotEmpty) {
      for (final item in candidates) {
        if (parsePzYearSuffix(item.kod) == preferredYearSuffix) {
          return item;
        }
      }
    }
    return candidates.first;
  }

  @override
  Future<SymfoniaPzFetchResult> fetchPzSalesData({
    required String pz,
    required String towar,
    SymfoniaOdbcConfig? config,
  }) {
    return fetchMultiPzSalesData(
      pzCodes: [pz],
      towar: towar,
      config: config,
    );
  }

  @override
  Future<SymfoniaPzFetchResult> fetchMultiPzSalesData({
    required List<String> pzCodes,
    required String towar,
    SymfoniaOdbcConfig? config,
  }) async {
    final uniquePzs = _dedupePzCodes(pzCodes);
    final trimmedTowar = towar.trim();

    if (uniquePzs.isEmpty || trimmedTowar.isEmpty) {
      throw ArgumentError('Wypełnij pola PZ oraz Towar.');
    }

    final resolvedConfig = await _resolveConfig(config);
    final combinedLabel = formatCombinedPzCodes(uniquePzs);
    final pzInList = _buildSqlInList(uniquePzs);
    final safeGoods = escapeSqlLiteral(trimmedTowar);

    return _fetchMultiPzSalesInIsolate(
      config: resolvedConfig,
      uniquePzs: uniquePzs,
      combinedLabel: combinedLabel,
      pzInList: pzInList,
      trimmedTowar: trimmedTowar,
      safeGoods: safeGoods,
    );
  }

  static Future<SymfoniaPzFetchResult> _fetchMultiPzSalesInIsolate({
    required SymfoniaOdbcConfig config,
    required List<String> uniquePzs,
    required String combinedLabel,
    required String pzInList,
    required String trimmedTowar,
    required String safeGoods,
  }) {
    return Isolate.run(() {
      return _withWorkerOdbcConnection(config, (odbc) {
        return _executeMultiPzSalesWorker(
          odbc: odbc,
          uniquePzs: uniquePzs,
          combinedLabel: combinedLabel,
          pzInList: pzInList,
          trimmedTowar: trimmedTowar,
          safeGoods: safeGoods,
        );
      });
    });
  }

  static Future<SymfoniaPzFetchResult> _executeMultiPzSalesWorker({
    required DartOdbc odbc,
    required List<String> uniquePzs,
    required String combinedLabel,
    required String pzInList,
    required String trimmedTowar,
    required String safeGoods,
  }) async {
    final idsSql = 'SELECT id FROM HM.DW WHERE kod IN ($pzInList)';
    final iloscSql = _buildMultiPzQuantitySql(pzInList, safeGoods);

    // 1. Resolve internal delivery IDs (`HM.DW.id`) for all requested PZ codes.
    final pzIdsResults = await _executeReadOnlyWorker(odbc, idsSql);

    final validIds = pzIdsResults
        .map((row) => _readStringField(row, const ['id', 'ID']))
        .map((raw) => int.tryParse(raw))
        .whereType<int>()
        .toSet()
        .toList();

    if (validIds.isEmpty) {
      final label = uniquePzs.length == 1
          ? 'dokumentu PZ „$combinedLabel”'
          : 'dokumentów PZ „$combinedLabel”';
      throw StateError('Nie znaleziono $label w bazie Symfonia.');
    }

    final pzIdsClause = '(${validIds.join(',')})';

    // 2. Fetch combined WZ / invoice breakdown for all requested PZs and product.
    // Grouping `pw` by (idtw, iddkmg) merges quantities when a single WZ draws
    // stock across multiple combined PZs, avoiding false duplicate WZ rows.
    final salesResults = await _executeReadOnlyWorker(
      odbc,
      '''
      WITH pw AS (
        SELECT
          idtw,
          iddkmg,
          SUM(ilosc) AS ilosc
        FROM HM.PW
        WHERE iddw IN $pzIdsClause
        GROUP BY idtw, iddkmg
      ),
      id_tw AS (
        SELECT id
        FROM HM.TW
        WHERE kod = '$safeGoods'
      )
      SELECT DISTINCT
        CAST(m.kod AS NVARCHAR(100)) AS wz,
        CAST(f.kod AS NVARCHAR(100)) AS towar,
        CAST(CAST(inv.data AS DATE) AS NVARCHAR(100)) AS data,
        CAST(inv.ilosc AS NVARCHAR(100)) AS ilosc_fv,
        CAST(pw.ilosc AS NVARCHAR(100)) AS ilosc_pz,
        CAST(inv.cena AS NVARCHAR(100)) AS cena
      FROM HM.MZ f
      JOIN HM.RLKS r ON r.idmz = f.id
      LEFT JOIN HM.DP inv ON inv.id = r.iddp
      LEFT JOIN HM.MG m ON m.id = f.super
      LEFT JOIN pw ON m.id = pw.iddkmg
      WHERE f.idtw IN (SELECT id FROM id_tw)
      AND pw.idtw IN (SELECT id FROM id_tw)
      AND pw.ilosc IS NOT NULL
      ORDER BY wz DESC
      ''',
    );

    // 3. Fetch summed total delivered PZ quantity across all combined PZs for RW.
    final iloscResults = await _executeReadOnlyWorker(odbc, iloscSql);

    if (iloscResults.isEmpty) {
      final label = uniquePzs.length == 1
          ? 'dokumentu „$combinedLabel”'
          : 'dokumentów „$combinedLabel”';
      throw StateError(
        'Brak ilości PZ dla $label i towaru „$trimmedTowar”.',
      );
    }

    final rawIloscPz = iloscResults.fold<double>(
      0.0,
      (sum, row) => sum + parsePzNumber(row['ilosc'] ?? row['ILOSC']),
    );
    final totalPzQuantity = -rawIloscPz;

    if (salesResults.isEmpty) {
      final label = uniquePzs.length == 1
          ? 'dokumentu „$combinedLabel”'
          : 'dokumentów „$combinedLabel”';
      throw StateError(
        'Brak danych sprzedaży (WZ/FV) dla $label i towaru „$trimmedTowar”.',
      );
    }

    final parsedRows = <PzSaleRow>[];
    for (var i = 0; i < salesResults.length; i++) {
      final row = salesResults[i];
      parsedRows.add(
        PzSaleRow(
          index: i,
          wz: _readStringField(row, const ['wz', 'WZ']),
          towar: _readStringField(row, const ['towar', 'Towar', 'TOWAR']),
          data: _readStringField(row, const ['data', 'Data', 'DATA']),
          iloscFv: parsePzNumber(
            row['ilosc_fv'] ?? row['Ilość FV'] ?? row['ILOSC_FV'],
          ),
          iloscPz: parsePzNumber(
            row['ilosc_pz'] ?? row['Ilość PZ'] ?? row['ILOSC_PZ'],
          ),
          cena: parsePzNumber(row['cena'] ?? row['Cena'] ?? row['CENA']),
        ),
      );
    }

    return SymfoniaPzFetchResult(
      pz: combinedLabel,
      towar: trimmedTowar,
      rows: parsedRows,
      totalPzQuantity: totalPzQuantity,
    );
  }

  static String _readStringField(
    Map<String, dynamic> row,
    List<String> candidates,
  ) {
    for (final key in candidates) {
      if (row.containsKey(key) && row[key] != null) {
        return row[key].toString().trim();
      }
    }
    return '';
  }
}
