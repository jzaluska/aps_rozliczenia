import 'dart:convert';
import 'dart:io';

/// File type filter entry for native desktop open/save dialogs.
class FileDialogFilter {
  const FileDialogFilter({
    required this.label,
    required this.extensions,
  });

  /// Human-readable label shown in the file picker dropdown (e.g. `Plik ustawień APS`).
  final String label;

  /// Allowed file extensions without leading dots (e.g. `['apsconfig']`),
  /// or `['*']` to match all files.
  final List<String> extensions;

  bool get isAllFiles => extensions.isEmpty || extensions.contains('*');

  List<String> get _normalizedPatterns {
    if (isAllFiles) return const ['*'];
    return extensions
        .map((ext) => ext.trim().replaceFirst(RegExp(r'^\.+'), ''))
        .where((ext) => ext.isNotEmpty)
        .map((ext) => '*.$ext')
        .toList(growable: false);
  }

  /// Windows Forms filter segment, e.g. `Plik ustawień APS (*.apsconfig)|*.apsconfig`.
  String toWindowsSegment() {
    if (isAllFiles) return '$label (*.*)|*.*';
    final patterns = _normalizedPatterns.join(';');
    return '$label ($patterns)|$patterns';
  }

  /// Qt / kdialog filter segment, e.g. `Plik ustawień APS (*.apsconfig)`.
  String toKdialogSegment() {
    if (isAllFiles) return '$label (*)';
    final patterns = _normalizedPatterns.join(' ');
    return '$label ($patterns)';
  }

  /// Zenity / Qarma / Yad `--file-filter` argument, e.g. `Plik ustawień APS (*.apsconfig) | *.apsconfig`.
  String toZenityFilter() {
    if (isAllFiles) return '$label | *';
    final patterns = _normalizedPatterns.join(' ');
    return '$label ($patterns) | $patterns';
  }
}

/// Process runner signature used for dependency injection in tests.
typedef DesktopProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments, {
  Encoding? stdoutEncoding,
});

/// Cross-platform native file open/save dialog helper for Windows, Linux, and macOS.
///
/// - **Windows**: PowerShell `System.Windows.Forms` (`OpenFileDialog` / `SaveFileDialog`).
/// - **Linux**: Native `kdialog` (preferred on KDE/Plasma) or `zenity` (preferred on
///   GNOME/GTK), with automatic fallback to `qarma` and `yad`.
/// - **macOS**: AppleScript (`osascript`) `choose file` / `choose file name`.
class DesktopFileDialogService {
  const DesktopFileDialogService._();

  static const FileDialogFilter allFilesFilter = FileDialogFilter(
    label: 'Wszystkie pliki',
    extensions: ['*'],
  );

  /// Opens a native "Open File" dialog and returns the selected path,
  /// or `null` if the user cancelled.
  static Future<String?> pickOpenFile({
    required String title,
    required List<FileDialogFilter> filters,
    String? initialDirectory,
    DesktopProcessRunner? processRunner,
    Map<String, String>? environment,
    String? operatingSystemOverride,
  }) async {
    final os = operatingSystemOverride ?? Platform.operatingSystem;
    final run = processRunner ?? _defaultProcessRunner;
    final env = environment ?? Platform.environment;
    final effectiveFilters = _withAllFilesFallback(filters);

    switch (os) {
      case 'windows':
        return _pickWindows(
          isSave: false,
          title: title,
          filters: effectiveFilters,
          initialDirectory: initialDirectory,
          run: run,
        );
      case 'linux':
        return _pickLinux(
          isSave: false,
          title: title,
          filters: effectiveFilters,
          initialDirectory: initialDirectory,
          env: env,
          run: run,
        );
      case 'macos':
        return _pickMacOs(
          isSave: false,
          title: title,
          filters: effectiveFilters,
          initialDirectory: initialDirectory,
          run: run,
        );
      default:
        return null;
    }
  }

  /// Opens a native "Save File" dialog and returns the chosen path,
  /// or `null` if the user cancelled.
  static Future<String?> pickSaveFile({
    required String title,
    required List<FileDialogFilter> filters,
    String? defaultFileName,
    String? defaultExtension,
    String? initialDirectory,
    DesktopProcessRunner? processRunner,
    Map<String, String>? environment,
    String? operatingSystemOverride,
  }) async {
    final os = operatingSystemOverride ?? Platform.operatingSystem;
    final run = processRunner ?? _defaultProcessRunner;
    final env = environment ?? Platform.environment;
    final effectiveFilters = _withAllFilesFallback(filters);

    final String? selected;
    switch (os) {
      case 'windows':
        selected = await _pickWindows(
          isSave: true,
          title: title,
          filters: effectiveFilters,
          defaultFileName: defaultFileName,
          defaultExtension: defaultExtension,
          initialDirectory: initialDirectory,
          run: run,
        );
      case 'linux':
        selected = await _pickLinux(
          isSave: true,
          title: title,
          filters: effectiveFilters,
          defaultFileName: defaultFileName,
          initialDirectory: initialDirectory,
          env: env,
          run: run,
        );
      case 'macos':
        selected = await _pickMacOs(
          isSave: true,
          title: title,
          filters: effectiveFilters,
          defaultFileName: defaultFileName,
          initialDirectory: initialDirectory,
          run: run,
        );
      default:
        return null;
    }

    if (selected == null || selected.trim().isEmpty) return null;
    return ensureDefaultExtension(selected.trim(), defaultExtension);
  }

  /// Resolves the first existing directory from a list of candidate relative
  /// subdirectories under the user's home directory, falling back to home.
  static String? resolveInitialDirectory({
    required List<String> relativeCandidates,
    Map<String, String>? environment,
    bool Function(String path)? directoryExists,
  }) {
    final env = environment ?? Platform.environment;
    final exists = directoryExists ?? (p) => Directory(p).existsSync();
    final home = env['HOME'] ?? env['USERPROFILE'];
    if (home == null || home.trim().isEmpty) return null;
    final cleanHome = home.trim();
    final sep = Platform.pathSeparator;

    for (final candidate in relativeCandidates) {
      final path = '$cleanHome$sep$candidate';
      if (exists(path)) return path;
    }
    return exists(cleanHome) ? cleanHome : null;
  }

  /// Returns ordered Linux dialog backends based on the active desktop environment.
  static List<String> preferredLinuxBackends(Map<String, String> env) {
    final desktop =
        '${env['XDG_CURRENT_DESKTOP'] ?? ''} ${env['DESKTOP_SESSION'] ?? ''}'
            .toLowerCase();
    if (desktop.contains('kde') || desktop.contains('plasma')) {
      return const ['kdialog', 'zenity', 'qarma', 'yad'];
    }
    return const ['zenity', 'kdialog', 'qarma', 'yad'];
  }

  /// Appends [defaultExtension] if the basename in [filePath] has no extension.
  static String ensureDefaultExtension(
    String filePath,
    String? defaultExtension,
  ) {
    final ext = defaultExtension?.trim().replaceFirst(RegExp(r'^\.+'), '') ?? '';
    if (ext.isEmpty) return filePath;

    final lastSep = filePath.lastIndexOf(RegExp(r'[/\\]'));
    final baseName = lastSep >= 0 ? filePath.substring(lastSep + 1) : filePath;
    if (baseName.contains('.')) return filePath;
    return '$filePath.$ext';
  }

  static List<FileDialogFilter> _withAllFilesFallback(
    List<FileDialogFilter> filters,
  ) {
    if (filters.any((f) => f.isAllFiles)) return filters;
    return [...filters, allFilesFilter];
  }

  static Future<ProcessResult> _defaultProcessRunner(
    String executable,
    List<String> arguments, {
    Encoding? stdoutEncoding,
  }) {
    return Process.run(
      executable,
      arguments,
      stdoutEncoding: stdoutEncoding ?? utf8,
    );
  }

  static Future<String?> _pickWindows({
    required bool isSave,
    required String title,
    required List<FileDialogFilter> filters,
    String? defaultFileName,
    String? defaultExtension,
    String? initialDirectory,
    required DesktopProcessRunner run,
  }) async {
    String esc(String value) => value.replaceAll("'", "''");

    final dialogClass = isSave
        ? 'System.Windows.Forms.SaveFileDialog'
        : 'System.Windows.Forms.OpenFileDialog';
    final filterSpec = filters.map((f) => f.toWindowsSegment()).join('|');
    final cleanExt =
        defaultExtension?.trim().replaceFirst(RegExp(r'^\.+'), '') ?? '';
    final cleanDir = initialDirectory?.trim() ?? '';
    final cleanFileName = defaultFileName?.trim() ?? '';

    final buffer = StringBuffer()
      ..writeln('Add-Type -AssemblyName System.Windows.Forms')
      ..writeln('\$dialog = New-Object $dialogClass')
      ..writeln("\$dialog.Title = '${esc(title)}'")
      ..writeln("\$dialog.Filter = '${esc(filterSpec)}'");

    if (isSave) {
      if (cleanExt.isNotEmpty) {
        buffer
          ..writeln("\$dialog.DefaultExt = '${esc(cleanExt)}'")
          ..writeln('\$dialog.AddExtension = \$true');
      }
      if (cleanFileName.isNotEmpty) {
        buffer.writeln("\$dialog.FileName = '${esc(cleanFileName)}'");
      }
    } else {
      buffer.writeln('\$dialog.CheckFileExists = \$true');
    }

    if (cleanDir.isNotEmpty) {
      final escapedDir = esc(cleanDir);
      buffer
        ..writeln("if ('$escapedDir' -ne '' -and (Test-Path '$escapedDir')) {")
        ..writeln("  \$dialog.InitialDirectory = '$escapedDir'")
        ..writeln('}');
    }

    buffer
      ..writeln(
        'if (\$dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {',
      )
      ..writeln('  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8')
      ..writeln('  Write-Output \$dialog.FileName')
      ..writeln('}');

    final result = await run(
      'powershell',
      ['-NoProfile', '-STA', '-Command', buffer.toString()],
      stdoutEncoding: utf8,
    );
    if (result.exitCode != 0) return null;
    final selected = _extractSinglePath(result.stdout.toString());
    return selected;
  }

  static Future<String?> _pickLinux({
    required bool isSave,
    required String title,
    required List<FileDialogFilter> filters,
    String? defaultFileName,
    String? initialDirectory,
    required Map<String, String> env,
    required DesktopProcessRunner run,
  }) async {
    final backends = preferredLinuxBackends(env);
    final dir = (initialDirectory ?? '').trim();
    final fileName = (defaultFileName ?? '').trim();

    for (final backend in backends) {
      final args = _buildLinuxArgs(
        backend: backend,
        isSave: isSave,
        title: title,
        filters: filters,
        initialDirectory: dir,
        defaultFileName: fileName,
      );

      try {
        final result = await run(backend, args, stdoutEncoding: utf8);
        if (result.exitCode == 0) {
          return _extractSinglePath(result.stdout.toString());
        }
        // Standard cancel exit codes (1 for kdialog/zenity/qarma/yad, 252 for yad Escape).
        if (result.exitCode == 1 || result.exitCode == 252) {
          return null;
        }
        // Other non-zero exit code (e.g. broken backend) — try next candidate.
      } on ProcessException {
        // Binary not installed — try next candidate.
        continue;
      }
    }

    throw StateError(
      'Nie znaleziono systemowego okna wyboru plików (kdialog / zenity). '
      'Zainstaluj pakiet kdialog lub zenity i spróbuj ponownie.',
    );
  }

  static List<String> _buildLinuxArgs({
    required String backend,
    required bool isSave,
    required String title,
    required List<FileDialogFilter> filters,
    required String initialDirectory,
    required String defaultFileName,
  }) {
    if (backend == 'kdialog') {
      final startTarget = _joinLinuxStartPath(
        initialDirectory: initialDirectory,
        defaultFileName: isSave ? defaultFileName : '',
        trailingSlashForDir: false,
      );
      final kdialogFilter = filters.map((f) => f.toKdialogSegment()).join(';;');
      return [
        '--title',
        title,
        isSave ? '--getsavefilename' : '--getopenfilename',
        startTarget.isNotEmpty ? startTarget : '.',
        kdialogFilter,
      ];
    }

    if (backend == 'yad') {
      final startTarget = _joinLinuxStartPath(
        initialDirectory: initialDirectory,
        defaultFileName: isSave ? defaultFileName : '',
        trailingSlashForDir: !isSave,
      );
      return [
        '--file',
        '--title=$title',
        if (isSave) '--save',
        if (isSave) '--confirm-overwrite',
        if (startTarget.isNotEmpty) '--filename=$startTarget',
        for (final filter in filters)
          '--file-filter=${filter.toZenityFilter()}',
      ];
    }

    // zenity & qarma
    final startTarget = _joinLinuxStartPath(
      initialDirectory: initialDirectory,
      defaultFileName: isSave ? defaultFileName : '',
      trailingSlashForDir: !isSave,
    );
    return [
      '--file-selection',
      '--title=$title',
      if (isSave) '--save',
      if (startTarget.isNotEmpty) '--filename=$startTarget',
      for (final filter in filters) '--file-filter=${filter.toZenityFilter()}',
    ];
  }

  static String _joinLinuxStartPath({
    required String initialDirectory,
    required String defaultFileName,
    required bool trailingSlashForDir,
  }) {
    final cleanDir = initialDirectory.endsWith('/')
        ? initialDirectory.substring(0, initialDirectory.length - 1)
        : initialDirectory;

    if (defaultFileName.isNotEmpty) {
      if (cleanDir.isNotEmpty) return '$cleanDir/$defaultFileName';
      return defaultFileName;
    }

    if (cleanDir.isEmpty) return '';
    return trailingSlashForDir ? '$cleanDir/' : cleanDir;
  }

  static Future<String?> _pickMacOs({
    required bool isSave,
    required String title,
    required List<FileDialogFilter> filters,
    String? defaultFileName,
    String? initialDirectory,
    required DesktopProcessRunner run,
  }) async {
    String esc(String value) =>
        value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

    final parts = <String>[
      isSave ? 'choose file name' : 'choose file',
      'with prompt "${esc(title)}"',
    ];

    if (isSave && defaultFileName != null && defaultFileName.trim().isNotEmpty) {
      parts.add('default name "${esc(defaultFileName.trim())}"');
    }

    if (initialDirectory != null && initialDirectory.trim().isNotEmpty) {
      parts.add(
        'default location (POSIX file "${esc(initialDirectory.trim())}")',
      );
    }

    final script = 'POSIX path of (${parts.join(' ')})';
    try {
      final result = await run(
        'osascript',
        ['-e', script],
        stdoutEncoding: utf8,
      );
      if (result.exitCode != 0) return null;
      return _extractSinglePath(result.stdout.toString());
    } on ProcessException {
      return null;
    }
  }

  static String? _extractSinglePath(String stdout) {
    for (final line in stdout.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }
}
