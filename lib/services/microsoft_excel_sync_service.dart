import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'excel_reader_service.dart';
import 'google_sheets_sync_service.dart';
import 'sync_config_store.dart';

/// Result returned when verifying a read-only Excel / OneDrive connection.
class ExcelPingResult {
  const ExcelPingResult({
    required this.sheetName,
    required this.availableSheets,
    required this.rowCount,
  });

  final String sheetName;
  final List<String> availableSheets;
  final int rowCount;
}

/// Strictly read-only service for reading truck data from an Excel (`.xlsx`)
/// workbook — either from a local/OneDrive-synced file on disk or directly
/// from Microsoft 365 / OneDrive Online via Microsoft Graph API (`Files.Read`).
///
/// No write/upload/modify operations are implemented so the source Excel file
/// can never be altered or corrupted.
class MicrosoftExcelSyncService {
  MicrosoftExcelSyncService({http.Client? client}) : _injectedClient = client;

  static final MicrosoftExcelSyncService instance = MicrosoftExcelSyncService();

  final http.Client? _injectedClient;

  static const Duration _timeout = Duration(seconds: 30);
  // Strictly read-only delegated Microsoft Graph scopes.
  static const String _oauthScopes = 'offline_access User.Read Files.Read';

  Future<T> _withClient<T>(Future<T> Function(http.Client client) action) async {
    if (_injectedClient != null) return action(_injectedClient);
    final client = http.Client();
    try {
      return await action(client);
    } finally {
      client.close();
    }
  }

  /// Encodes a OneDrive or SharePoint sharing URL for Microsoft Graph's
  /// `/shares/{encodedShareUrl}/driveItem` endpoint.
  static String encodeShareUrlForGraph(String url) {
    final encoded = base64Url.encode(utf8.encode(url.trim())).replaceAll('=', '');
    return 'u!$encoded';
  }

  /// Opens the native Windows file picker filtered to `.xlsx` files,
  /// defaulting to the user's OneDrive folder when available.
  Future<String?> pickLocalExcelFile() async {
    if (!Platform.isWindows) return null;

    final initialDir = Platform.environment['OneDriveCommercial'] ??
        Platform.environment['OneDrive'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    final escapedDir = initialDir.replaceAll("'", "''");

    final script = '''
Add-Type -AssemblyName System.Windows.Forms
\$dialog = New-Object System.Windows.Forms.OpenFileDialog
\$dialog.Title = 'Wybierz plik Excel (.xlsx)'
\$dialog.Filter = 'Pliki Excel (*.xlsx)|*.xlsx|Wszystkie pliki (*.*)|*.*'
\$dialog.CheckFileExists = \$true
if ('$escapedDir' -ne '' -and (Test-Path '$escapedDir')) {
  \$dialog.InitialDirectory = '$escapedDir'
}
if (\$dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
  Write-Output \$dialog.FileName
}
''';

    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-STA', '-Command', script],
      stdoutEncoding: utf8,
    );

    if (result.exitCode != 0) return null;
    final selected = result.stdout.toString().trim();
    return selected.isEmpty ? null : selected;
  }

  /// Reads `.xlsx` bytes from disk strictly read-only. Falls back to a
  /// shared-read copy when desktop Excel currently holds the workbook open.
  Future<Uint8List> _readLocalBytesSafely(String filePath) async {
    final trimmed = filePath.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Wybierz plik Excel (.xlsx).');
    }
    final file = File(trimmed);
    if (!await file.exists()) {
      throw StateError('Plik Excel nie istnieje pod ścieżką: $trimmed');
    }

    try {
      return await file.readAsBytes();
    } on FileSystemException {
      if (!Platform.isWindows) rethrow;
      // Fallback when desktop Excel holds a write lock: open with FileShare.ReadWrite.
      final tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'aps_excel_ro_${DateTime.now().microsecondsSinceEpoch}.xlsx',
      );
      try {
        final srcEsc = trimmed.replaceAll("'", "''");
        final dstEsc = tempFile.path.replaceAll("'", "''");
        final copyCmd = '''
\$in = [System.IO.File]::Open('$srcEsc', [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
try {
  \$out = [System.IO.File]::Create('$dstEsc')
  try { \$in.CopyTo(\$out) } finally { \$out.Dispose() }
} finally {
  \$in.Dispose()
}
''';
        final proc = await Process.run(
          'powershell',
          ['-NoProfile', '-Command', copyCmd],
        );
        if (proc.exitCode != 0 || !await tempFile.exists()) {
          throw StateError(
            'Nie udało się odczytać otwartego pliku Excel. '
            'Zapisz plik i spróbuj ponownie.',
          );
        }
        return await tempFile.readAsBytes();
      } finally {
        if (await tempFile.exists()) {
          try {
            await tempFile.delete();
          } catch (_) {}
        }
      }
    }
  }

  /// Lists worksheet names in a local `.xlsx` file without modifying it.
  Future<List<String>> listLocalSheets(String filePath) async {
    final bytes = await _readLocalBytesSafely(filePath);
    return ExcelReaderService.listSheetNames(bytes);
  }

  /// Runs interactive OAuth 2.0 Authorization Code + PKCE login against
  /// Microsoft 365 using a temporary `http://localhost:<port>/callback` server
  /// and strictly read-only scopes (`Files.Read`).
  Future<MicrosoftExcelConfig> signInMicrosoft365(
    MicrosoftExcelConfig config,
  ) async {
    final clientId = config.clientId.trim();
    if (clientId.isEmpty) {
      throw const FormatException(
        'Podaj Client ID aplikacji z portalu Microsoft Entra (Azure).',
      );
    }
    final tenant =
        config.tenantId.trim().isEmpty ? 'common' : config.tenantId.trim();

    final verifier = _generateCodeVerifier();
    final challenge = base64Url
        .encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _generateCodeVerifier(length: 24);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://localhost:${server.port}/callback';

    try {
      final authUri = Uri.https(
        'login.microsoftonline.com',
        '/$tenant/oauth2/v2.0/authorize',
        {
          'client_id': clientId,
          'response_type': 'code',
          'redirect_uri': redirectUri,
          'response_mode': 'query',
          'scope': _oauthScopes,
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          'state': state,
          'prompt': 'select_account',
        },
      );

      await _openInBrowser(authUri.toString());

      final code = await _awaitOAuthCallback(server, expectedState: state);

      return await _withClient((client) async {
        final tokenUri = Uri.https(
          'login.microsoftonline.com',
          '/$tenant/oauth2/v2.0/token',
        );
        final tokenResp = await client
            .post(
              tokenUri,
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: {
                'client_id': clientId,
                'grant_type': 'authorization_code',
                'code': code,
                'redirect_uri': redirectUri,
                'code_verifier': verifier,
                'scope': _oauthScopes,
              },
            )
            .timeout(_timeout);

        final tokenJson = _decodeJsonMap(
          tokenResp.body,
          tokenResp.statusCode,
          contextLabel: 'logowania Microsoft',
        );

        final accessToken = tokenJson['access_token']?.toString() ?? '';
        final refreshToken = tokenJson['refresh_token']?.toString() ?? '';
        final expiresIn =
            int.tryParse(tokenJson['expires_in']?.toString() ?? '') ?? 3600;
        if (accessToken.isEmpty) {
          throw StateError('Microsoft nie zwrócił tokenu dostępu.');
        }

        final email = await _fetchAccountEmail(client, accessToken);

        return config.copyWith(
          mode: ExcelSourceMode.microsoft365,
          accountEmail: email,
          accessToken: accessToken,
          refreshToken: refreshToken.isNotEmpty ? refreshToken : config.refreshToken,
          tokenExpiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
        );
      });
    } finally {
      await server.close(force: true);
    }
  }

  Future<String> _awaitOAuthCallback(
    HttpServer server, {
    required String expectedState,
  }) async {
    final completer = Completer<String>();
    late final StreamSubscription<HttpRequest> sub;

    sub = server.listen((request) async {
      if (request.uri.path != '/callback') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final error = request.uri.queryParameters['error'];
      final errorDesc = request.uri.queryParameters['error_description'];
      final returnedState = request.uri.queryParameters['state'];
      final code = request.uri.queryParameters['code'];

      final isSuccess = error == null &&
          code != null &&
          code.isNotEmpty &&
          returnedState == expectedState;

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        isSuccess
            ? '<!DOCTYPE html><html><meta charset="utf-8"><body style="font-family:Segoe UI,sans-serif;text-align:center;padding:48px">'
                '<h2>Zalogowano do Microsoft 365</h2>'
                '<p>Możesz zamknąć tę kartę i wrócić do programu <b>APS Rozliczenia</b>.</p>'
                '</body></html>'
            : '<!DOCTYPE html><html><meta charset="utf-8"><body style="font-family:Segoe UI,sans-serif;text-align:center;padding:48px">'
                '<h2>Logowanie nie powiodło się</h2>'
                '<p>${htmlEscape.convert(errorDesc ?? error ?? 'Błąd autoryzacji.')}</p>'
                '</body></html>',
      );
      await request.response.close();

      if (!completer.isCompleted) {
        if (isSuccess) {
          completer.complete(code);
        } else {
          completer.completeError(
            StateError(errorDesc ?? error ?? 'Logowanie Microsoft zostało anulowane.'),
          );
        }
      }
    });

    try {
      return await completer.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => throw TimeoutException(
          'Przekroczono czas oczekiwania na logowanie w przeglądarce.',
        ),
      );
    } finally {
      await sub.cancel();
    }
  }

  Future<void> _openInBrowser(String url) async {
    if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', url]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [url]);
    } else {
      await Process.run('xdg-open', [url]);
    }
  }

  Future<String> _fetchAccountEmail(
    http.Client client,
    String accessToken,
  ) async {
    try {
      final resp = await client
          .get(
            Uri.parse('https://graph.microsoft.com/v1.0/me'),
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(_timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final map = jsonDecode(resp.body);
        if (map is Map<String, dynamic>) {
          return (map['mail'] ?? map['userPrincipalName'] ?? map['displayName'] ?? '')
              .toString()
              .trim();
        }
      }
    } catch (_) {}
    return '';
  }

  Future<MicrosoftExcelConfig> _ensureFreshToken(
    http.Client client,
    MicrosoftExcelConfig config,
  ) async {
    final now = DateTime.now();
    final expiresAt = config.tokenExpiresAt;
    final hasValidAccess = config.accessToken.trim().isNotEmpty &&
        (expiresAt == null || expiresAt.isAfter(now.add(const Duration(minutes: 2))));
    if (hasValidAccess) return config;

    if (config.refreshToken.trim().isEmpty) {
      throw StateError(
        'Sesja Microsoft wygasła. Kliknij „Zaloguj przez Microsoft” w Ustawieniach.',
      );
    }

    final tenant =
        config.tenantId.trim().isEmpty ? 'common' : config.tenantId.trim();
    final tokenUri = Uri.https(
      'login.microsoftonline.com',
      '/$tenant/oauth2/v2.0/token',
    );
    final resp = await client
        .post(
          tokenUri,
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'client_id': config.clientId.trim(),
            'grant_type': 'refresh_token',
            'refresh_token': config.refreshToken.trim(),
            'scope': _oauthScopes,
          },
        )
        .timeout(_timeout);

    final json = _decodeJsonMap(
      resp.body,
      resp.statusCode,
      contextLabel: 'odświeżania sesji Microsoft',
    );
    final newAccess = json['access_token']?.toString() ?? '';
    final newRefresh = json['refresh_token']?.toString() ?? '';
    final expiresIn =
        int.tryParse(json['expires_in']?.toString() ?? '') ?? 3600;
    if (newAccess.isEmpty) {
      throw StateError('Nie udało się odświeżyć tokenu Microsoft.');
    }

    return config.copyWith(
      accessToken: newAccess,
      refreshToken: newRefresh.isNotEmpty ? newRefresh : config.refreshToken,
      tokenExpiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  Future<({Uint8List bytes, MicrosoftExcelConfig updatedConfig})>
      _loadWorkbookBytes(MicrosoftExcelConfig config) async {
    if (config.mode == ExcelSourceMode.localFile) {
      final bytes = await _readLocalBytesSafely(config.localFilePath);
      return (bytes: bytes, updatedConfig: config);
    }

    final fileRef = config.oneDriveFileUrl.trim();
    if (fileRef.isEmpty) {
      throw const FormatException(
        'Podaj link do pliku OneDrive / SharePoint lub ścieżkę w OneDrive.',
      );
    }

    return _withClient((client) async {
      final fresh = await _ensureFreshToken(client, config);
      final Uri downloadUri;
      if (fileRef.startsWith('https://') || fileRef.startsWith('http://')) {
        final shareToken = encodeShareUrlForGraph(fileRef);
        downloadUri = Uri.parse(
          'https://graph.microsoft.com/v1.0/shares/$shareToken/driveItem/content',
        );
      } else {
        final cleanedPath = fileRef.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
        final encodedSegments =
            cleanedPath.split('/').map(Uri.encodeComponent).join('/');
        downloadUri = Uri.parse(
          'https://graph.microsoft.com/v1.0/me/drive/root:/$encodedSegments:/content',
        );
      }

      final resp = await client
          .get(
            downloadUri,
            headers: {'Authorization': 'Bearer ${fresh.accessToken}'},
          )
          .timeout(_timeout);

      if (resp.statusCode == 401) {
        throw StateError(
          'Brak autoryzacji Microsoft 365 (HTTP 401). Zaloguj się ponownie w Ustawieniach.',
        );
      }
      if (resp.statusCode == 403 || resp.statusCode == 404) {
        throw StateError(
          'Nie znaleziono pliku w OneDrive lub brak uprawnień odczytu (HTTP ${resp.statusCode}). '
          'Sprawdź link/ścieżkę pliku oraz uprawnienie Files.Read.',
        );
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw StateError('Microsoft Graph zwrócił błąd HTTP ${resp.statusCode}.');
      }

      return (bytes: resp.bodyBytes, updatedConfig: fresh);
    });
  }

  /// Verifies read-only access to the configured Excel workbook and returns
  /// detected sheet names and row count.
  Future<({ExcelPingResult ping, MicrosoftExcelConfig updatedConfig})>
      testConnection(MicrosoftExcelConfig config) async {
    final loaded = await _loadWorkbookBytes(config);
    final table = ExcelReaderService.readWorkbook(
      loaded.bytes,
      preferredSheetName: config.sheetName,
    );
    // Validate headers contain NR AUTA right away so misconfigured sheets fail fast.
    final parsed = GoogleSheetsSyncService.parseSheetRows(
      headers: table.headers,
      rows: table.rows,
      rowNumbers: table.rowNumbers,
    );
    return (
      ping: ExcelPingResult(
        sheetName: table.sheetName,
        availableSheets: table.availableSheets,
        rowCount: parsed.trucks.fold<int>(
          0,
          (sum, t) => sum + (t.goods.isEmpty ? 1 : t.goods.length),
        ),
      ),
      updatedConfig: loaded.updatedConfig,
    );
  }

  /// Fetches and parses trucks strictly read-only from the configured Excel file.
  Future<({ParsedSheetResult parsed, MicrosoftExcelConfig updatedConfig})>
      fetchExcel(MicrosoftExcelConfig config) async {
    final loaded = await _loadWorkbookBytes(config);
    final table = ExcelReaderService.readWorkbook(
      loaded.bytes,
      preferredSheetName: config.sheetName,
    );
    final parsed = GoogleSheetsSyncService.parseSheetRows(
      headers: table.headers,
      rows: table.rows,
      rowNumbers: table.rowNumbers,
    );
    return (
      parsed: ParsedSheetResult(
        sheetName: table.sheetName,
        gid: 0,
        fetchedAt: DateTime.now(),
        trucks: parsed.trucks,
        warnings: parsed.warnings,
      ),
      updatedConfig: loaded.updatedConfig,
    );
  }

  static Map<String, dynamic> _decodeJsonMap(
    String body,
    int statusCode, {
    required String contextLabel,
  }) {
    Map<String, dynamic>? map;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) map = decoded;
    } catch (_) {}

    if (statusCode < 200 || statusCode >= 300) {
      final msg = map?['error_description']?.toString() ??
          map?['error']?.toString() ??
          'HTTP $statusCode';
      throw StateError('Błąd $contextLabel: $msg');
    }
    if (map == null) {
      throw FormatException('Nieprawidłowa odpowiedź podczas $contextLabel.');
    }
    return map;
  }

  static String _generateCodeVerifier({int length = 64}) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rand = Random.secure();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)])
        .join();
  }
}
