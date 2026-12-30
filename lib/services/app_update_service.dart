import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'app_data_paths.dart';

/// Parsed semantic version (`MAJOR.MINOR.PATCH`) ignoring leading `v` and
/// optional `+build` or `-prerelease` suffixes when comparing core numbers.
class SemanticVersion implements Comparable<SemanticVersion> {
  const SemanticVersion(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  static final RegExp _versionPattern =
      RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:[-+].*)?$');

  static SemanticVersion? tryParse(String raw) {
    final match = _versionPattern.firstMatch(raw.trim());
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) return null;
    return SemanticVersion(major, minor, patch);
  }

  bool isNewerThan(SemanticVersion other) => compareTo(other) > 0;

  @override
  int compareTo(SemanticVersion other) {
    final majCmp = major.compareTo(other.major);
    if (majCmp != 0) return majCmp;
    final minCmp = minor.compareTo(other.minor);
    if (minCmp != 0) return minCmp;
    return patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';

  @override
  bool operator ==(Object other) =>
      other is SemanticVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch;

  @override
  int get hashCode => Object.hash(major, minor, patch);
}

/// Metadata describing a newer Windows release published on GitHub Releases.
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.tagName,
    required this.version,
    required this.releaseName,
    required this.releaseNotes,
    required this.htmlUrl,
    required this.installerUrl,
    required this.installerFileName,
    this.installerSizeBytes,
    this.checksumsUrl,
    this.publishedAt,
  });

  final String tagName;
  final SemanticVersion version;
  final String releaseName;
  final String releaseNotes;
  final String htmlUrl;
  final String installerUrl;
  final String installerFileName;
  final int? installerSizeBytes;
  final String? checksumsUrl;
  final DateTime? publishedAt;
}

enum AppUpdateCheckStatus {
  upToDate,
  updateAvailable,
  skipped,
  error,
}

class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.status,
    this.update,
    this.errorMessage,
  });

  final AppUpdateCheckStatus status;
  final AppUpdateInfo? update;
  final String? errorMessage;

  bool get hasUpdate =>
      status == AppUpdateCheckStatus.updateAvailable && update != null;
}

typedef UpdateInstallerLauncher = Future<void> Function(
  File installerFile,
  List<String> arguments,
);

/// Built-in GitHub Releases auto-updater for the Windows desktop app.
///
/// Checks `releases/latest` from the public `jzaluska/aps_rozliczenia` repo,
/// downloads the Inno Setup installer (`*-windows-x64-setup.exe`), verifies
/// its SHA-256 digest against `SHA256SUMS.txt` when available, launches the
/// installer silently with `/APS_RELAUNCH=1`, and exits the running process.
class AppUpdateService extends ChangeNotifier {
  AppUpdateService({
    this._httpClient,
    Directory? baseDirectory,
    Directory? tempDirectory,
    this._currentVersionOverride,
    this._operatingSystemOverride,
    this._installerLauncher,
    this._onExitApp,
    this.persistToDisk = true,
  })  : _overrideBaseDir = baseDirectory,
        _overrideTempDir = tempDirectory;

  static final AppUpdateService instance = AppUpdateService();

  static const String githubOwner = 'jzaluska';
  static const String githubRepo = 'aps_rozliczenia';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';
  static const String releasesWebUrl =
      'https://github.com/$githubOwner/$githubRepo/releases';

  /// Fallback version kept in sync with `pubspec.yaml`.
  /// CI release builds override this via `--dart-define=APP_VERSION=X.Y.Z`.
  static const String fallbackVersion = '1.5.0';
  static const String _definedVersion =
      String.fromEnvironment('APP_VERSION', defaultValue: '');

  static String get compiledVersion =>
      _definedVersion.trim().isNotEmpty ? _definedVersion.trim() : fallbackVersion;

  static const Duration _requestTimeout = Duration(seconds: 15);
  static const Duration _downloadTimeout = Duration(minutes: 5);

  final http.Client? _httpClient;
  final Directory? _overrideBaseDir;
  final Directory? _overrideTempDir;
  final String? _currentVersionOverride;
  final String? _operatingSystemOverride;
  final UpdateInstallerLauncher? _installerLauncher;
  final VoidCallback? _onExitApp;
  final bool persistToDisk;

  bool _loaded = false;
  bool _autoCheckEnabled = true;
  String _skippedVersion = '';
  bool _isChecking = false;
  bool _isDownloading = false;
  double? _downloadProgress;
  AppUpdateInfo? _availableUpdate;
  DateTime? _lastCheckedAt;
  String? _lastError;
  bool _lastCheckWasUpToDate = false;

  String get currentVersionRaw => _currentVersionOverride ?? compiledVersion;

  SemanticVersion get currentVersion =>
      SemanticVersion.tryParse(currentVersionRaw) ??
      SemanticVersion.tryParse(fallbackVersion)!;

  bool get autoCheckEnabled => _autoCheckEnabled;
  String get skippedVersion => _skippedVersion;
  bool get isChecking => _isChecking;
  bool get isDownloading => _isDownloading;
  double? get downloadProgress => _downloadProgress;
  AppUpdateInfo? get availableUpdate => _availableUpdate;
  DateTime? get lastCheckedAt => _lastCheckedAt;
  String? get lastError => _lastError;
  bool get lastCheckWasUpToDate => _lastCheckWasUpToDate;
  bool get isSupportedPlatform =>
      (_operatingSystemOverride ?? Platform.operatingSystem) == 'windows';

  File get _prefsFile => AppDataPaths.configFile(
        'app_update_settings.json',
        overrideBaseDir: _overrideBaseDir,
      );

  Directory get _downloadDir {
    final base = _overrideTempDir ?? Directory.systemTemp;
    return Directory(
      '${base.path}${Platform.pathSeparator}aps_rozliczenia_updates',
    );
  }

  Map<String, String> get _requestHeaders => {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'aps-rozliczenia/${currentVersion.toString()}',
      };

  Future<void> loadPreferences() async {
    if (_loaded) return;
    _loaded = true;
    if (!persistToDisk) return;
    try {
      final file = _prefsFile;
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['autoCheckEnabled'] is bool) {
        _autoCheckEnabled = decoded['autoCheckEnabled'] as bool;
      }
      _skippedVersion = decoded['skippedVersion']?.toString().trim() ?? '';
      notifyListeners();
    } catch (_) {
      // Ignore unreadable update prefs and use defaults.
    }
  }

  Future<void> setAutoCheckEnabled(bool enabled) async {
    if (_autoCheckEnabled == enabled) return;
    _autoCheckEnabled = enabled;
    notifyListeners();
    await _persistPreferences();
  }

  Future<void> skipVersion(String version) async {
    final clean = version.trim().replaceFirst(RegExp(r'^v'), '');
    if (_skippedVersion == clean && _availableUpdate == null) return;
    _skippedVersion = clean;
    if (_availableUpdate?.version.toString() == clean) {
      _availableUpdate = null;
    }
    notifyListeners();
    await _persistPreferences();
  }

  Future<void> clearSkippedVersion() async {
    if (_skippedVersion.isEmpty) return;
    _skippedVersion = '';
    notifyListeners();
    await _persistPreferences();
  }

  Future<void> _persistPreferences() async {
    if (!persistToDisk) return;
    try {
      final base =
          AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);
      if (!await base.exists()) {
        await base.create(recursive: true);
      }
      await _prefsFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'autoCheckEnabled': _autoCheckEnabled,
          'skippedVersion': _skippedVersion,
        }),
      );
    } catch (_) {
      // Non-fatal.
    }
  }

  /// Queries GitHub Releases for the latest Windows installer.
  ///
  /// When [manual] is `false`, returns [AppUpdateCheckStatus.skipped] if the
  /// user previously chose to skip that exact version.
  Future<AppUpdateCheckResult> checkForUpdates({bool manual = false}) async {
    await loadPreferences();
    if (_isChecking) {
      if (_availableUpdate != null) {
        return AppUpdateCheckResult(
          status: AppUpdateCheckStatus.updateAvailable,
          update: _availableUpdate,
        );
      }
      return const AppUpdateCheckResult(status: AppUpdateCheckStatus.upToDate);
    }

    _isChecking = true;
    _lastError = null;
    notifyListeners();

    final ownClient = _httpClient == null;
    final client = _httpClient ?? http.Client();
    try {
      final response = await client
          .get(Uri.parse(latestReleaseApiUrl), headers: _requestHeaders)
          .timeout(_requestTimeout);

      _lastCheckedAt = DateTime.now();

      if (response.statusCode == 404) {
        _availableUpdate = null;
        _lastCheckWasUpToDate = true;
        return const AppUpdateCheckResult(
          status: AppUpdateCheckStatus.upToDate,
        );
      }

      if (response.statusCode == 403 || response.statusCode == 429) {
        throw const HttpException(
          'Przekroczono limit zapytań GitHub API. Spróbuj ponownie za kilka minut.',
        );
      }

      if (response.statusCode != 200) {
        throw HttpException(
          'Nie udało się sprawdzić aktualizacji (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Nieprawidłowa odpowiedź serwera GitHub.');
      }

      final update = parseLatestRelease(decoded);
      if (update == null || !update.version.isNewerThan(currentVersion)) {
        _availableUpdate = null;
        _lastCheckWasUpToDate = true;
        return const AppUpdateCheckResult(
          status: AppUpdateCheckStatus.upToDate,
        );
      }

      _lastCheckWasUpToDate = false;
      if (!manual &&
          _skippedVersion.isNotEmpty &&
          _skippedVersion == update.version.toString()) {
        _availableUpdate = null;
        return AppUpdateCheckResult(
          status: AppUpdateCheckStatus.skipped,
          update: update,
        );
      }

      _availableUpdate = update;
      return AppUpdateCheckResult(
        status: AppUpdateCheckStatus.updateAvailable,
        update: update,
      );
    } on TimeoutException {
      const msg = 'Przekroczono czas oczekiwania na odpowiedź GitHub.';
      _lastError = msg;
      return const AppUpdateCheckResult(
        status: AppUpdateCheckStatus.error,
        errorMessage: msg,
      );
    } on SocketException {
      const msg = 'Brak połączenia z internetem lub serwerem GitHub.';
      _lastError = msg;
      return const AppUpdateCheckResult(
        status: AppUpdateCheckStatus.error,
        errorMessage: msg,
      );
    } catch (e) {
      final msg = e is HttpException
          ? e.message
          : e is FormatException
              ? e.message
              : 'Błąd sprawdzania aktualizacji: $e';
      _lastError = msg;
      return AppUpdateCheckResult(
        status: AppUpdateCheckStatus.error,
        errorMessage: msg,
      );
    } finally {
      if (ownClient) client.close();
      _isChecking = false;
      notifyListeners();
    }
  }

  /// Parses a GitHub `releases/latest` JSON payload into [AppUpdateInfo].
  static AppUpdateInfo? parseLatestRelease(Map<String, dynamic> json) {
    if (json['draft'] == true || json['prerelease'] == true) {
      return null;
    }

    final tagName = json['tag_name']?.toString().trim() ?? '';
    final version = SemanticVersion.tryParse(tagName);
    if (version == null) return null;

    final rawAssets = json['assets'];
    if (rawAssets is! List) return null;

    Map<String, dynamic>? installerAsset;
    Map<String, dynamic>? checksumsAsset;

    for (final item in rawAssets) {
      if (item is! Map<String, dynamic>) continue;
      final name = item['name']?.toString().trim() ?? '';
      final lower = name.toLowerCase();
      if (lower == 'sha256sums.txt') {
        checksumsAsset = item;
      } else if (lower.endsWith('-windows-x64-setup.exe')) {
        installerAsset = item;
      } else if (installerAsset == null && lower.endsWith('-setup.exe')) {
        installerAsset = item;
      }
    }

    if (installerAsset == null) return null;
    final installerUrl =
        installerAsset['browser_download_url']?.toString().trim() ?? '';
    final installerFileName = installerAsset['name']?.toString().trim() ?? '';
    if (installerUrl.isEmpty || installerFileName.isEmpty) return null;

    final sizeRaw = installerAsset['size'];
    final sizeBytes = sizeRaw is int ? sizeRaw : int.tryParse('$sizeRaw');
    final publishedRaw = json['published_at']?.toString();

    return AppUpdateInfo(
      tagName: tagName,
      version: version,
      releaseName: (json['name']?.toString().trim().isNotEmpty ?? false)
          ? json['name'].toString().trim()
          : 'APS Rozliczenia $tagName',
      releaseNotes: json['body']?.toString().trim() ?? '',
      htmlUrl: json['html_url']?.toString().trim() ?? releasesWebUrl,
      installerUrl: installerUrl,
      installerFileName: installerFileName,
      installerSizeBytes: sizeBytes,
      checksumsUrl: checksumsAsset?['browser_download_url']?.toString().trim(),
      publishedAt: publishedRaw != null ? DateTime.tryParse(publishedRaw) : null,
    );
  }

  /// Parses a `SHA256SUMS.txt` file and returns the lowercase SHA-256 hex
  /// digest matching [fileName], or `null` if not listed.
  static String? parseSha256ForFile(String sumsContent, String fileName) {
    final target = fileName.trim().toLowerCase();
    final lineRegex = RegExp(r'^([a-fA-F0-9]{64})\s+\*?(.+)$');

    for (final rawLine in sumsContent.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim().replaceFirst('\uFEFF', '');
      if (line.isEmpty) continue;
      final match = lineRegex.firstMatch(line);
      if (match == null) continue;
      final candidateName = match.group(2)!.trim().toLowerCase();
      if (candidateName == target) {
        return match.group(1)!.toLowerCase();
      }
    }
    return null;
  }

  /// Downloads the installer to a temp folder, verifies its SHA-256 checksum
  /// against `SHA256SUMS.txt` (when available), and returns the local [File].
  Future<File> downloadAndVerifyInstaller(
    AppUpdateInfo info, {
    void Function(double? progress)? onProgress,
  }) async {
    _isDownloading = true;
    _downloadProgress = 0.0;
    _lastError = null;
    notifyListeners();
    onProgress?.call(0.0);

    final ownClient = _httpClient == null;
    final client = _httpClient ?? http.Client();
    File? targetFile;

    try {
      String? expectedSha256;
      final checksumsUrl = info.checksumsUrl;
      if (checksumsUrl != null && checksumsUrl.isNotEmpty) {
        final sumsResponse = await client
            .get(Uri.parse(checksumsUrl), headers: {
              'User-Agent': _requestHeaders['User-Agent']!,
            })
            .timeout(_requestTimeout);
        if (sumsResponse.statusCode != 200) {
          throw HttpException(
            'Nie udało się pobrać pliku sum kontrolnych SHA256SUMS.txt '
            '(HTTP ${sumsResponse.statusCode}).',
          );
        }
        expectedSha256 = parseSha256ForFile(
          utf8.decode(sumsResponse.bodyBytes, allowMalformed: true),
          info.installerFileName,
        );
        if (expectedSha256 == null) {
          throw FormatException(
            'Nie znaleziono sumy SHA-256 dla ${info.installerFileName} w SHA256SUMS.txt.',
          );
        }
      }

      final dir = _downloadDir;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final safeName = info.installerFileName.replaceAll(
        RegExp(r'[^a-zA-Z0-9._-]'),
        '_',
      );
      targetFile = File('${dir.path}${Platform.pathSeparator}$safeName');
      final partFile = File('${targetFile.path}.part');
      if (await partFile.exists()) {
        await partFile.delete();
      }

      final request = http.Request('GET', Uri.parse(info.installerUrl))
        ..headers['User-Agent'] = _requestHeaders['User-Agent']!;
      final streamed = await client.send(request).timeout(_downloadTimeout);
      if (streamed.statusCode != 200) {
        throw HttpException(
          'Nie udało się pobrać instalatora (HTTP ${streamed.statusCode}).',
        );
      }

      final totalBytes = streamed.contentLength ?? info.installerSizeBytes;
      var receivedBytes = 0;

      final digestSink = _DigestCaptureSink();
      final hashInput = sha256.startChunkedConversion(digestSink);
      final fileSink = partFile.openWrite();

      try {
        await for (final chunk in streamed.stream.timeout(_downloadTimeout)) {
          fileSink.add(chunk);
          hashInput.add(chunk);
          receivedBytes += chunk.length;
          if (totalBytes != null && totalBytes > 0) {
            final ratio = (receivedBytes / totalBytes).clamp(0.0, 1.0);
            _downloadProgress = ratio;
            onProgress?.call(ratio);
            notifyListeners();
          } else if (_downloadProgress != null) {
            _downloadProgress = null;
            onProgress?.call(null);
            notifyListeners();
          }
        }
        await fileSink.flush();
      } finally {
        await fileSink.close();
        hashInput.close();
      }

      final actualSha256 = digestSink.digest?.toString().toLowerCase() ?? '';
      if (expectedSha256 != null && actualSha256 != expectedSha256) {
        if (await partFile.exists()) {
          await partFile.delete();
        }
        throw const FormatException(
          'Błąd weryfikacji sumy kontrolnej SHA-256 pobranego instalatora. '
          'Plik został usunięty ze względów bezpieczeństwa.',
        );
      }

      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      final finalFile = await partFile.rename(targetFile.path);
      _downloadProgress = 1.0;
      onProgress?.call(1.0);
      return finalFile;
    } catch (e) {
      final msg = e is HttpException
          ? e.message
          : e is FormatException
              ? e.message
              : 'Błąd pobierania aktualizacji: $e';
      _lastError = msg;
      rethrow;
    } finally {
      if (ownClient) client.close();
      _isDownloading = false;
      notifyListeners();
    }
  }

  /// Launches the verified Inno Setup installer silently with automatic
  /// relaunch (`/APS_RELAUNCH=1`) and exits the current process so files can
  /// be replaced cleanly.
  Future<void> installAndRestart(File installerFile) async {
    const args = <String>[
      '/SILENT',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
      '/APS_RELAUNCH=1',
    ];
    final launcher = _installerLauncher;
    if (launcher != null) {
      await launcher(installerFile, args);
    } else {
      await Process.start(
        installerFile.path,
        args,
        mode: ProcessStartMode.detached,
      );
    }
    final exitFn = _onExitApp;
    if (exitFn != null) {
      exitFn();
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      exit(0);
    }
  }

  /// Opens the GitHub Releases page in the default Windows browser.
  static Future<void> openReleaseUrl(String url) async {
    if (Platform.isWindows) {
      await Process.start(
        'cmd',
        ['/c', 'start', '', url],
        mode: ProcessStartMode.detached,
      );
    } else if (Platform.isMacOS) {
      await Process.start('open', [url], mode: ProcessStartMode.detached);
    } else if (Platform.isLinux) {
      await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
    }
  }
}

class _DigestCaptureSink implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) {
    digest = data;
  }

  @override
  void close() {}
}
