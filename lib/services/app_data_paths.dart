import 'dart:io';

/// Single source of truth for per-user application data storage outside the
/// installed program directory (`%APPDATA%\aps_rozliczenia` on Windows).
class AppDataPaths {
  const AppDataPaths._();

  static const String folderName = 'aps_rozliczenia';

  /// Resolves the per-user configuration directory (or [overrideBaseDir] in tests).
  static Directory resolveBaseDir({Directory? overrideBaseDir}) {
    if (overrideBaseDir != null) return overrideBaseDir;

    // Never touch the developer's real %APPDATA% credentials during `flutter test`.
    if (Platform.environment['FLUTTER_TEST'] == 'true') {
      return Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}${folderName}_flutter_test',
      );
    }

    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.trim().isNotEmpty) {
      return Directory('${appData.trim()}${Platform.pathSeparator}$folderName');
    }

    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.systemTemp.path;
    return Directory('$home${Platform.pathSeparator}.$folderName');
  }

  static File configFile(String fileName, {Directory? overrideBaseDir}) {
    final base = resolveBaseDir(overrideBaseDir: overrideBaseDir);
    return File('${base.path}${Platform.pathSeparator}$fileName');
  }

  static Directory subDir(String name, {Directory? overrideBaseDir}) {
    final base = resolveBaseDir(overrideBaseDir: overrideBaseDir);
    return Directory('${base.path}${Platform.pathSeparator}$name');
  }
}
