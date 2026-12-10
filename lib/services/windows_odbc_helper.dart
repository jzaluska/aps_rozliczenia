import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Metadata discovered from a local Windows ODBC Data Source Name (DSN).
class OdbcDsnDetails {
  const OdbcDsnDetails({
    required this.dsnName,
    this.driverName = '',
    this.server = '',
    this.database = '',
    this.lastUser = '',
    this.encrypt = '',
    this.trustServerCertificate = true,
    this.trustedConnection = false,
  });

  final String dsnName;
  final String driverName;
  final String server;
  final String database;
  final String lastUser;
  final String encrypt;
  final bool trustServerCertificate;
  final bool trustedConnection;

  bool get hasServerAndDatabase =>
      server.trim().isNotEmpty && database.trim().isNotEmpty;
}

typedef _RegOpenKeyExWNative = Int32 Function(
  IntPtr hKey,
  Pointer<Utf16> lpSubKey,
  Uint32 ulOptions,
  Uint32 samDesired,
  Pointer<IntPtr> phkResult,
);
typedef _RegOpenKeyExWDart = int Function(
  int hKey,
  Pointer<Utf16> lpSubKey,
  int ulOptions,
  int samDesired,
  Pointer<IntPtr> phkResult,
);

typedef _RegQueryValueExWNative = Int32 Function(
  IntPtr hKey,
  Pointer<Utf16> lpValueName,
  Pointer<Uint32> lpReserved,
  Pointer<Uint32> lpType,
  Pointer<Uint8> lpData,
  Pointer<Uint32> lpcbData,
);
typedef _RegQueryValueExWDart = int Function(
  int hKey,
  Pointer<Utf16> lpValueName,
  Pointer<Uint32> lpReserved,
  Pointer<Uint32> lpType,
  Pointer<Uint8> lpData,
  Pointer<Uint32> lpcbData,
);

typedef _RegEnumValueWNative = Int32 Function(
  IntPtr hKey,
  Uint32 dwIndex,
  Pointer<Utf16> lpValueName,
  Pointer<Uint32> lpcchValueName,
  Pointer<Uint32> lpReserved,
  Pointer<Uint32> lpType,
  Pointer<Uint8> lpData,
  Pointer<Uint32> lpcbData,
);
typedef _RegEnumValueWDart = int Function(
  int hKey,
  int dwIndex,
  Pointer<Utf16> lpValueName,
  Pointer<Uint32> lpcchValueName,
  Pointer<Uint32> lpReserved,
  Pointer<Uint32> lpType,
  Pointer<Uint8> lpData,
  Pointer<Uint32> lpcbData,
);

typedef _RegCloseKeyNative = Int32 Function(IntPtr hKey);
typedef _RegCloseKeyDart = int Function(int hKey);

/// Inspects Windows ODBC Registry keys and builds DSN-less SQL Server
/// connection strings so the app can connect on another computer without
/// requiring manual setup in `odbcad32.exe`.
class WindowsOdbcHelper {
  const WindowsOdbcHelper._();

  static const int _hkeyCurrentUser = -2147483647; // 0x80000001 sign-extended
  static const int _hkeyLocalMachine = -2147483646; // 0x80000002 sign-extended
  static const int _keyRead = 0x20019;
  static const int _errorSuccess = 0;
  static const int _errorNoMoreItems = 259;

  /// Ordered preference of Windows SQL Server ODBC drivers.
  static const List<String> sqlServerDriverPriority = [
    'ODBC Driver 18 for SQL Server',
    'ODBC Driver 17 for SQL Server',
    'ODBC Driver 13 for SQL Server',
    'SQL Server Native Client 11.0',
    'SQL Server Native Client 10.0',
    'SQL Server',
  ];

  static bool _initialized = false;
  static _RegOpenKeyExWDart? _regOpenKeyExW;
  static _RegQueryValueExWDart? _regQueryValueExW;
  static _RegEnumValueWDart? _regEnumValueW;
  static _RegCloseKeyDart? _regCloseKey;

  static void _ensureLoaded() {
    if (_initialized) return;
    _initialized = true;
    if (!Platform.isWindows) return;

    final advapi32 = DynamicLibrary.open('advapi32.dll');
    _regOpenKeyExW = advapi32
        .lookupFunction<_RegOpenKeyExWNative, _RegOpenKeyExWDart>(
            'RegOpenKeyExW');
    _regQueryValueExW = advapi32
        .lookupFunction<_RegQueryValueExWNative, _RegQueryValueExWDart>(
            'RegQueryValueExW');
    _regEnumValueW = advapi32
        .lookupFunction<_RegEnumValueWNative, _RegEnumValueWDart>(
            'RegEnumValueW');
    _regCloseKey =
        advapi32.lookupFunction<_RegCloseKeyNative, _RegCloseKeyDart>(
            'RegCloseKey');
  }

  static String? _readRegistryString(
    int rootKey,
    String subKey,
    String valueName,
  ) {
    if (!Platform.isWindows) return null;
    _ensureLoaded();
    final openFn = _regOpenKeyExW;
    final queryFn = _regQueryValueExW;
    final closeFn = _regCloseKey;
    if (openFn == null || queryFn == null || closeFn == null) return null;

    final subKeyPtr = subKey.toNativeUtf16();
    final phKey = calloc<IntPtr>();
    try {
      if (openFn(rootKey, subKeyPtr, 0, _keyRead, phKey) != _errorSuccess) {
        return null;
      }
      final hKey = phKey.value;
      final valuePtr = valueName.toNativeUtf16();
      final sizePtr = calloc<Uint32>();
      final typePtr = calloc<Uint32>();
      try {
        final probeStatus =
            queryFn(hKey, valuePtr, nullptr, typePtr, nullptr, sizePtr);
        if (probeStatus != _errorSuccess || sizePtr.value <= 0) {
          return null;
        }
        final bufBytes = sizePtr.value;
        final dataBuf = calloc<Uint8>(bufBytes);
        try {
          if (queryFn(hKey, valuePtr, nullptr, typePtr, dataBuf, sizePtr) !=
              _errorSuccess) {
            return null;
          }
          // REG_SZ / REG_EXPAND_SZ are UTF-16LE strings.
          if (typePtr.value == 1 || typePtr.value == 2) {
            return dataBuf.cast<Utf16>().toDartString();
          }
          return null;
        } finally {
          calloc.free(dataBuf);
        }
      } finally {
        calloc.free(valuePtr);
        calloc.free(sizePtr);
        calloc.free(typePtr);
        closeFn(hKey);
      }
    } finally {
      calloc.free(subKeyPtr);
      calloc.free(phKey);
    }
  }

  static List<String> _listRegistryValueNames(int rootKey, String subKey) {
    if (!Platform.isWindows) return const [];
    _ensureLoaded();
    final openFn = _regOpenKeyExW;
    final enumFn = _regEnumValueW;
    final closeFn = _regCloseKey;
    if (openFn == null || enumFn == null || closeFn == null) return const [];

    final subKeyPtr = subKey.toNativeUtf16();
    final phKey = calloc<IntPtr>();
    try {
      if (openFn(rootKey, subKeyPtr, 0, _keyRead, phKey) != _errorSuccess) {
        return const [];
      }
      final hKey = phKey.value;
      const maxChars = 512;
      final nameBuf = calloc<Uint16>(maxChars);
      final nameLen = calloc<Uint32>();
      final typePtr = calloc<Uint32>();
      final result = <String>[];
      try {
        var index = 0;
        while (true) {
          nameLen.value = maxChars;
          final status = enumFn(
            hKey,
            index,
            nameBuf.cast(),
            nameLen,
            nullptr,
            typePtr,
            nullptr,
            nullptr,
          );
          if (status == _errorNoMoreItems) break;
          if (status == _errorSuccess && nameLen.value > 0) {
            final name =
                nameBuf.cast<Utf16>().toDartString(length: nameLen.value);
            if (name.trim().isNotEmpty) {
              result.add(name.trim());
            }
          } else if (status != _errorSuccess) {
            break;
          }
          index++;
        }
        return result;
      } finally {
        calloc.free(nameBuf);
        calloc.free(nameLen);
        calloc.free(typePtr);
        closeFn(hKey);
      }
    } finally {
      calloc.free(subKeyPtr);
      calloc.free(phKey);
    }
  }

  /// Lists installed SQL Server ODBC drivers on Windows ordered by capability.
  static List<String> listInstalledSqlServerDrivers() {
    if (!Platform.isWindows) return const [];
    final all = _listRegistryValueNames(
      _hkeyLocalMachine,
      r'SOFTWARE\ODBC\ODBCINST.INI\ODBC Drivers',
    );
    final sqlDrivers = all
        .where((name) => name.toLowerCase().contains('sql server'))
        .toList();

    sqlDrivers.sort((a, b) {
      final ia = sqlServerDriverPriority.indexOf(a);
      final ib = sqlServerDriverPriority.indexOf(b);
      if (ia != -1 && ib != -1) return ia.compareTo(ib);
      if (ia != -1) return -1;
      if (ib != -1) return 1;
      return a.compareTo(b);
    });
    return sqlDrivers;
  }

  /// Reads details of an existing Windows User or System DSN (case-insensitive).
  static OdbcDsnDetails? readDsnDetails(String dsnName) {
    final trimmed = dsnName.trim();
    if (!Platform.isWindows || trimmed.isEmpty) return null;

    for (final root in const [_hkeyCurrentUser, _hkeyLocalMachine]) {
      final dsnKey = 'SOFTWARE\\ODBC\\ODBC.INI\\$trimmed';
      final server = _readRegistryString(root, dsnKey, 'Server')?.trim() ?? '';
      final database =
          _readRegistryString(root, dsnKey, 'Database')?.trim() ?? '';
      final driverPath =
          _readRegistryString(root, dsnKey, 'Driver')?.trim() ?? '';
      final lastUser =
          _readRegistryString(root, dsnKey, 'LastUser')?.trim() ?? '';
      final encrypt =
          _readRegistryString(root, dsnKey, 'Encrypt')?.trim() ?? '';
      final trustRaw =
          _readRegistryString(root, dsnKey, 'TrustServerCertificate')
                  ?.trim()
                  .toLowerCase() ??
              '';
      final trustedConnRaw =
          _readRegistryString(root, dsnKey, 'Trusted_Connection')
                  ?.trim()
                  .toLowerCase() ??
              '';

      if (server.isEmpty && database.isEmpty && driverPath.isEmpty) {
        continue;
      }

      var driverName = _readRegistryString(
            root,
            r'SOFTWARE\ODBC\ODBC.INI\ODBC Data Sources',
            trimmed,
          )?.trim() ??
          '';

      if (driverName.isEmpty && driverPath.isNotEmpty) {
        final lowerPath = driverPath.toLowerCase();
        if (lowerPath.contains('msodbcsql18')) {
          driverName = 'ODBC Driver 18 for SQL Server';
        } else if (lowerPath.contains('msodbcsql17')) {
          driverName = 'ODBC Driver 17 for SQL Server';
        } else if (lowerPath.contains('msodbcsql13')) {
          driverName = 'ODBC Driver 13 for SQL Server';
        } else if (lowerPath.contains('sqlncli11')) {
          driverName = 'SQL Server Native Client 11.0';
        } else if (lowerPath.contains('sqlsrv32')) {
          driverName = 'SQL Server';
        }
      }

      final trustCert = trustRaw.isEmpty
          ? true
          : (trustRaw == 'yes' || trustRaw == '1' || trustRaw == 'true');
      final trustedConn = trustedConnRaw == 'yes' ||
          trustedConnRaw == '1' ||
          trustedConnRaw == 'true';

      return OdbcDsnDetails(
        dsnName: trimmed,
        driverName: driverName,
        server: server,
        database: database,
        lastUser: lastUser,
        encrypt: encrypt,
        trustServerCertificate: trustCert,
        trustedConnection: trustedConn,
      );
    }
    return null;
  }

  /// Picks the best matching installed SQL Server ODBC driver.
  static String pickBestSqlDriver({
    String preferred = '',
    List<String>? installedDrivers,
  }) {
    final available = installedDrivers ?? listInstalledSqlServerDrivers();
    final pref = preferred.trim();
    if (pref.isNotEmpty) {
      if (available.isEmpty) return pref;
      final exact = available.where(
        (d) => d.toLowerCase() == pref.toLowerCase(),
      );
      if (exact.isNotEmpty) return exact.first;
    }

    for (final candidate in sqlServerDriverPriority) {
      final match = available.where(
        (d) => d.toLowerCase() == candidate.toLowerCase(),
      );
      if (match.isNotEmpty) return match.first;
    }

    if (available.isNotEmpty) return available.first;
    return pref.isNotEmpty ? pref : sqlServerDriverPriority.first;
  }

  /// Wraps ODBC connection string values containing special characters in `{...}`.
  static String escapeOdbcValue(String value) {
    if (value.isEmpty) return '';
    final needsBraces = value.contains(';') ||
        value.contains('{') ||
        value.contains('}') ||
        value.contains('=') ||
        value.startsWith(' ') ||
        value.endsWith(' ');
    if (!needsBraces) return value;
    final escaped = value.replaceAll('}', '}}');
    return '{$escaped}';
  }

  /// Builds a DSN-less ODBC connection string for `SQLDriverConnectW`
  /// (`DartOdbc.connectWithConnectionString`).
  static String buildDirectConnectionString({
    required String server,
    required String database,
    String username = '',
    String password = '',
    String preferredDriver = '',
    bool trustServerCertificate = true,
    List<String>? installedDrivers,
  }) {
    final driver = pickBestSqlDriver(
      preferred: preferredDriver,
      installedDrivers: installedDrivers,
    );
    final parts = <String>[
      'Driver={$driver}',
      'Server=${escapeOdbcValue(server.trim())}',
      'Database=${escapeOdbcValue(database.trim())}',
    ];

    final user = username.trim();
    if (user.isNotEmpty) {
      parts.add('UID=${escapeOdbcValue(user)}');
      parts.add('PWD=${escapeOdbcValue(password)}');
    } else {
      parts.add('Trusted_Connection=Yes');
    }

    final lowerDriver = driver.toLowerCase();
    if (lowerDriver.contains('odbc driver 18') ||
        lowerDriver.contains('odbc driver 19')) {
      parts.add('Encrypt=Optional');
      parts.add(
        'TrustServerCertificate=${trustServerCertificate ? 'Yes' : 'No'}',
      );
      parts.add('ApplicationIntent=ReadOnly');
    } else if (lowerDriver.contains('odbc driver 1') ||
        lowerDriver.contains('native client')) {
      parts.add(
        'TrustServerCertificate=${trustServerCertificate ? 'Yes' : 'No'}',
      );
      parts.add('ApplicationIntent=ReadOnly');
    }

    return '${parts.join(';')};';
  }
}
