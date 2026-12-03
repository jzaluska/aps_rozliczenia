import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Standard curated seed color presets available in Settings.
class AppThemePreset {
  const AppThemePreset({
    required this.name,
    required this.color,
  });

  final String name;
  final Color color;
}

/// Manages app theme mode (light/dark), accent seed color, persistent local
/// storage, and cached [ThemeData] instances so theme switching is instant.
class AppSettingsController extends ChangeNotifier {
  AppSettingsController({
    Directory? baseDirectory,
    this.persistToDisk = true,
  }) : _overrideBaseDir = baseDirectory;

  static final AppSettingsController instance = AppSettingsController();

  static const Color defaultSeedColor = Color(0xFF263180);

  static const List<AppThemePreset> colorPresets = [
    AppThemePreset(name: 'Indygo', color: Color(0xFF263180)),
    AppThemePreset(name: 'Morski', color: Color(0xFF0E7490)),
    AppThemePreset(name: 'Zieleń', color: Color(0xFF2D6A4F)),
    AppThemePreset(name: 'Śliwka', color: Color(0xFF6B4C9A)),
    AppThemePreset(name: 'Kawa', color: Color(0xFF7A5638)),
    AppThemePreset(name: 'Grafit', color: Color(0xFF475569)),
  ];

  final Directory? _overrideBaseDir;
  final bool persistToDisk;

  ThemeMode _themeMode = ThemeMode.light;
  Color _seedColor = defaultSeedColor;

  int? _cachedSeedValue;
  ThemeData? _cachedLightTheme;
  ThemeData? _cachedDarkTheme;

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;
  Color get seedColor => _seedColor;

  ThemeData get lightTheme {
    _ensureThemeCache();
    return _cachedLightTheme!;
  }

  ThemeData get darkTheme {
    _ensureThemeCache();
    return _cachedDarkTheme!;
  }

  void _ensureThemeCache() {
    final seedValue = _seedColor.toARGB32();
    if (_cachedSeedValue == seedValue &&
        _cachedLightTheme != null &&
        _cachedDarkTheme != null) {
      return;
    }
    _cachedSeedValue = seedValue;
    _cachedLightTheme = _buildTheme(_seedColor, Brightness.light);
    _cachedDarkTheme = _buildTheme(_seedColor, Brightness.dark);
  }

  Directory _resolveBaseDir() {
    if (_overrideBaseDir != null) return _overrideBaseDir;
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return Directory('$appData${Platform.pathSeparator}aps_rozliczenia');
    }
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    return Directory('$home${Platform.pathSeparator}.aps_rozliczenia');
  }

  File get _settingsFile => File(
        '${_resolveBaseDir().path}${Platform.pathSeparator}app_settings.json',
      );

  Future<void> load() async {
    if (!persistToDisk) return;
    try {
      final file = _settingsFile;
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return;

      final modeStr = decoded['themeMode']?.toString();
      if (modeStr == 'dark') {
        _themeMode = ThemeMode.dark;
      } else if (modeStr == 'light') {
        _themeMode = ThemeMode.light;
      }

      final colorRaw = decoded['seedColor'];
      if (colorRaw is int) {
        final isKnownPreset =
            colorPresets.any((p) => p.color.toARGB32() == colorRaw);
        _seedColor = isKnownPreset ? Color(colorRaw) : defaultSeedColor;
      }
      _ensureThemeCache();
      notifyListeners();
    } catch (_) {
      // Fall back silently to defaults if settings file is unreadable.
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _persist();
  }

  Future<void> setSeedColor(Color color) async {
    if (_seedColor.toARGB32() == color.toARGB32()) return;
    _seedColor = color;
    _ensureThemeCache();
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    if (!persistToDisk) return;
    try {
      final dir = _resolveBaseDir();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final payload = {
        'themeMode': _themeMode == ThemeMode.dark ? 'dark' : 'light',
        'seedColor': _seedColor.toARGB32(),
      };
      await _settingsFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
      );
    } catch (_) {
      // Non-fatal: keep in-memory selection even if disk write fails.
    }
  }

  static ThemeData _buildTheme(Color seedColor, Brightness brightness) {
    final raw = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    // Keep neutral surfaces calm and legible across every accent color by
    // gently anchoring surface tones toward a clean slate neutral.
    final neutral = ColorScheme.fromSeed(
      seedColor: const Color(0xFF64748B),
      brightness: brightness,
    );
    Color calmSurface(Color neutralTone, Color accentTone) =>
        Color.lerp(neutralTone, accentTone, 0.30)!;

    final scheme = raw.copyWith(
      surface: calmSurface(neutral.surface, raw.surface),
      surfaceContainerLowest: calmSurface(
        neutral.surfaceContainerLowest,
        raw.surfaceContainerLowest,
      ),
      surfaceContainerLow: calmSurface(
        neutral.surfaceContainerLow,
        raw.surfaceContainerLow,
      ),
      surfaceContainer: calmSurface(
        neutral.surfaceContainer,
        raw.surfaceContainer,
      ),
      surfaceContainerHigh: calmSurface(
        neutral.surfaceContainerHigh,
        raw.surfaceContainerHigh,
      ),
      surfaceContainerHighest: calmSurface(
        neutral.surfaceContainerHighest,
        raw.surfaceContainerHighest,
      ),
      outlineVariant: calmSurface(neutral.outlineVariant, raw.outlineVariant),
    );
    final baseText =
        ThemeData(brightness: brightness, useMaterial3: true).textTheme;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: baseText.copyWith(
        headlineMedium:
            baseText.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        headlineSmall:
            baseText.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        titleLarge: baseText.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        titleMedium:
            baseText.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      ),
      cardTheme: CardThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
