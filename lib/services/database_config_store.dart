import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_data_paths.dart';
import 'windows_dpapi_crypto.dart';

/// Per-user MySQL connection configuration stored securely in `%APPDATA%\aps_rozliczenia`
/// with the password encrypted via Windows DPAPI.
class DatabaseConfig {
  const DatabaseConfig({
    this.host = '',
    this.port = defaultPort,
    this.user = '',
    this.password = '',
    this.database = '',
  });

  static const int defaultPort = 3306;

  final String host;
  final int port;
  final String user;
  final String password;
  final String database;

  bool get isConfigured =>
      host.trim().isNotEmpty &&
      port > 0 &&
      port <= 65535 &&
      user.trim().isNotEmpty &&
      database.trim().isNotEmpty;

  DatabaseConfig copyWith({
    String? host,
    int? port,
    String? user,
    String? password,
    String? database,
  }) {
    return DatabaseConfig(
      host: host ?? this.host,
      port: port ?? this.port,
      user: user ?? this.user,
      password: password ?? this.password,
      database: database ?? this.database,
    );
  }

  Map<String, dynamic> toProtectedJson() => {
        'host': host.trim(),
        'port': port,
        'user': user.trim(),
        'password': WindowsDpapiCrypto.protect(password),
        'database': database.trim(),
      };

  factory DatabaseConfig.fromProtectedJson(Map<String, dynamic> json) {
    final parsedPort = int.tryParse(json['port']?.toString() ?? '');
    final storedPassword = json['password']?.toString() ?? '';
    return DatabaseConfig(
      host: json['host']?.toString().trim() ?? '',
      port: (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
          ? parsedPort
          : defaultPort,
      user: json['user']?.toString().trim() ?? '',
      password: WindowsDpapiCrypto.unprotect(storedPassword),
      database: json['database']?.toString().trim() ?? '',
    );
  }
}

/// Manages persistent per-user MySQL database credentials outside the application
/// installation directory (`%APPDATA%\aps_rozliczenia\database_config.json`).
class DatabaseConfigStore with ChangeNotifier {
  DatabaseConfigStore({Directory? baseDirectory})
      : _overrideBaseDir = baseDirectory;

  static final DatabaseConfigStore instance = DatabaseConfigStore();

  static const String fileName = 'database_config.json';

  final Directory? _overrideBaseDir;

  DatabaseConfig _current = const DatabaseConfig();
  bool _loaded = false;

  DatabaseConfig get current => _current;
  bool get isLoaded => _loaded;
  bool get isConfigured => _current.isConfigured;

  File get configFile =>
      AppDataPaths.configFile(fileName, overrideBaseDir: _overrideBaseDir);

  String get configDirectoryPath =>
      AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir).path;

  DatabaseConfig _envFallback() {
    final env = Platform.environment;
    final host = (env['APS_DB_HOST'] ?? env['DB_HOST'] ?? '').trim();
    final port =
        int.tryParse((env['APS_DB_PORT'] ?? env['DB_PORT'] ?? '').trim()) ??
            DatabaseConfig.defaultPort;
    final user = (env['APS_DB_USER'] ?? env['DB_USER'] ?? '').trim();
    final password = env['APS_DB_PASSWORD'] ?? env['DB_PASSWORD'] ?? '';
    final database = (env['APS_DB_NAME'] ?? env['DB_NAME'] ?? '').trim();

    return DatabaseConfig(
      host: host,
      port: port,
      user: user,
      password: password,
      database: database,
    );
  }

  /// Loads MySQL configuration from the current Windows user's AppData folder
  /// (falling back to process environment variables if no config file exists).
  Future<DatabaseConfig> load() async {
    final fallback = _envFallback();
    try {
      final file = configFile;
      if (file.existsSync()) {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is Map<String, dynamic>) {
          _current = DatabaseConfig.fromProtectedJson(decoded);
          _loaded = true;
          notifyListeners();
          return _current;
        }
      }
    } catch (_) {
      // Fall back safely to environment variables or empty config.
    }

    _current = fallback;
    _loaded = true;
    notifyListeners();
    return _current;
  }

  /// Persists [config] to `%APPDATA%\aps_rozliczenia\database_config.json`
  /// with the password encrypted via Windows DPAPI.
  Future<void> save(DatabaseConfig config) async {
    final dir = AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    configFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(config.toProtectedJson()),
    );
    _current = config;
    _loaded = true;
    notifyListeners();
  }

  /// Removes the saved MySQL configuration file and clears in-memory credentials.
  Future<void> clear() async {
    final file = configFile;
    if (file.existsSync()) {
      file.deleteSync();
    }
    _current = const DatabaseConfig();
    _loaded = true;
    notifyListeners();
  }
}
