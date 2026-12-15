import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/season.dart';
import '../services/app_data_paths.dart';

/// Column width scaling preset for desktop data tables (`Auta` and `Zakup`).
enum TableLayoutPreset {
  fitScreen('fitScreen', 'Do ekranu'),
  fitContent('fitContent', 'Do treści'),
  wide('wide', 'Szeroki');

  const TableLayoutPreset(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static TableLayoutPreset fromStorageKey(String? raw) {
    for (final value in values) {
      if (value.storageKey == raw) return value;
    }
    return TableLayoutPreset.fitContent;
  }
}

/// Shared semantic colors across profit, loss, corrections, and warnings so
/// pages and cards never duplicate hard-coded hex values.
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.profitContainer,
    required this.onProfitContainer,
    required this.profitBorder,
    required this.profitBar,
    required this.lossContainer,
    required this.onLossContainer,
    required this.lossBorder,
    required this.lossBar,
    required this.correctionContainer,
    required this.onCorrectionContainer,
    required this.correctionBorder,
    required this.warningContainer,
    required this.onWarningContainer,
  });

  final Color profitContainer;
  final Color onProfitContainer;
  final Color profitBorder;
  final Color profitBar;
  final Color lossContainer;
  final Color onLossContainer;
  final Color lossBorder;
  final Color lossBar;
  final Color correctionContainer;
  final Color onCorrectionContainer;
  final Color correctionBorder;
  final Color warningContainer;
  final Color onWarningContainer;

  static AppSemanticColors fromBrightness(
    Brightness brightness,
    ColorScheme scheme,
  ) {
    final isDark = brightness == Brightness.dark;
    final profitContainer =
        isDark ? const Color(0xFF143D22) : const Color(0xFFDDF5E4);
    final onProfitContainer =
        isDark ? const Color(0xFFB5F0C1) : const Color(0xFF0A431B);
    final profitBar =
        isDark ? const Color(0xFF53C876) : const Color(0xFF1B8A3C);
    final correctionContainer =
        isDark ? const Color(0xFF194E2B) : const Color(0xFFC5EED2);
    final correctionBorder = isDark
        ? const Color(0xFF53C876).withValues(alpha: 0.48)
        : const Color(0xFF1B8A3C).withValues(alpha: 0.42);
    final warningContainer =
        isDark ? const Color(0xFF4D3B00) : const Color(0xFFFFF1C2);
    final onWarningContainer =
        isDark ? const Color(0xFFFFDF8E) : const Color(0xFF4B3500);

    return AppSemanticColors(
      profitContainer: profitContainer,
      onProfitContainer: onProfitContainer,
      profitBorder:
          onProfitContainer.withValues(alpha: isDark ? 0.32 : 0.25),
      profitBar: profitBar,
      lossContainer: scheme.errorContainer,
      onLossContainer: scheme.onErrorContainer,
      lossBorder: scheme.error.withValues(alpha: 0.38),
      lossBar: scheme.error,
      correctionContainer: correctionContainer,
      onCorrectionContainer: onProfitContainer,
      correctionBorder: correctionBorder,
      warningContainer: warningContainer,
      onWarningContainer: onWarningContainer,
    );
  }

  static AppSemanticColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppSemanticColors>() ??
        fromBrightness(theme.brightness, theme.colorScheme);
  }

  @override
  AppSemanticColors copyWith({
    Color? profitContainer,
    Color? onProfitContainer,
    Color? profitBorder,
    Color? profitBar,
    Color? lossContainer,
    Color? onLossContainer,
    Color? lossBorder,
    Color? lossBar,
    Color? correctionContainer,
    Color? onCorrectionContainer,
    Color? correctionBorder,
    Color? warningContainer,
    Color? onWarningContainer,
  }) {
    return AppSemanticColors(
      profitContainer: profitContainer ?? this.profitContainer,
      onProfitContainer: onProfitContainer ?? this.onProfitContainer,
      profitBorder: profitBorder ?? this.profitBorder,
      profitBar: profitBar ?? this.profitBar,
      lossContainer: lossContainer ?? this.lossContainer,
      onLossContainer: onLossContainer ?? this.onLossContainer,
      lossBorder: lossBorder ?? this.lossBorder,
      lossBar: lossBar ?? this.lossBar,
      correctionContainer: correctionContainer ?? this.correctionContainer,
      onCorrectionContainer:
          onCorrectionContainer ?? this.onCorrectionContainer,
      correctionBorder: correctionBorder ?? this.correctionBorder,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
    );
  }

  @override
  AppSemanticColors lerp(covariant AppSemanticColors? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      profitContainer: Color.lerp(profitContainer, other.profitContainer, t)!,
      onProfitContainer:
          Color.lerp(onProfitContainer, other.onProfitContainer, t)!,
      profitBorder: Color.lerp(profitBorder, other.profitBorder, t)!,
      profitBar: Color.lerp(profitBar, other.profitBar, t)!,
      lossContainer: Color.lerp(lossContainer, other.lossContainer, t)!,
      onLossContainer: Color.lerp(onLossContainer, other.onLossContainer, t)!,
      lossBorder: Color.lerp(lossBorder, other.lossBorder, t)!,
      lossBar: Color.lerp(lossBar, other.lossBar, t)!,
      correctionContainer:
          Color.lerp(correctionContainer, other.correctionContainer, t)!,
      onCorrectionContainer:
          Color.lerp(onCorrectionContainer, other.onCorrectionContainer, t)!,
      correctionBorder:
          Color.lerp(correctionBorder, other.correctionBorder, t)!,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
    );
  }
}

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
  static const double defaultPanelSplitRatio = 0.45;
  static const double minPanelSplitRatio = 0.24;
  static const double maxPanelSplitRatio = 0.72;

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
  double _panelSplitRatio = defaultPanelSplitRatio;
  TableLayoutPreset _trucksTablePreset = TableLayoutPreset.fitContent;
  TableLayoutPreset _pricesTablePreset = TableLayoutPreset.fitContent;
  String _activeSeason = SeasonHelper.defaultSeason;
  List<String> _availableSeasons = const [SeasonHelper.defaultSeason];

  int? _cachedSeedValue;
  ThemeData? _cachedLightTheme;
  ThemeData? _cachedDarkTheme;

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;
  Color get seedColor => _seedColor;
  double get panelSplitRatio => _panelSplitRatio;
  TableLayoutPreset get trucksTablePreset => _trucksTablePreset;
  TableLayoutPreset get pricesTablePreset => _pricesTablePreset;
  String get activeSeason => _activeSeason;
  List<String> get availableSeasons => List.unmodifiable(_availableSeasons);
  String get latestSeason => _availableSeasons.first;
  bool get isArchivedSeason =>
      SeasonHelper.isSeasonArchived(_activeSeason, _availableSeasons);

  TableLayoutPreset tablePresetFor(String tableId) =>
      tableId == 'prices' ? _pricesTablePreset : _trucksTablePreset;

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

  Directory _resolveBaseDir() =>
      AppDataPaths.resolveBaseDir(overrideBaseDir: _overrideBaseDir);

  File get _settingsFile =>
      AppDataPaths.configFile('app_settings.json', overrideBaseDir: _overrideBaseDir);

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

      final splitRaw = decoded['panelSplitRatio'];
      if (splitRaw is num && splitRaw.isFinite) {
        _panelSplitRatio = splitRaw
            .toDouble()
            .clamp(minPanelSplitRatio, maxPanelSplitRatio);
      }

      _trucksTablePreset = TableLayoutPreset.fromStorageKey(
        decoded['trucksTablePreset']?.toString(),
      );
      _pricesTablePreset = TableLayoutPreset.fromStorageKey(
        decoded['pricesTablePreset']?.toString(),
      );

      final rawAvailable = decoded['availableSeasons'];
      final loadedSeasons = <String>[
        if (rawAvailable is List)
          for (final item in rawAvailable) item?.toString() ?? '',
      ];
      final rawActive = decoded['activeSeason']?.toString() ?? '';
      if (SeasonHelper.isValidSeasonId(rawActive)) {
        _activeSeason = SeasonHelper.normalizeOrDefault(rawActive);
      } else {
        _activeSeason = SeasonHelper.defaultSeason;
      }
      _availableSeasons = SeasonHelper.sortSeasonsDesc([
        if (loadedSeasons.isEmpty) SeasonHelper.defaultSeason,
        ...loadedSeasons,
        _activeSeason,
      ]);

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

  Future<void> setPanelSplitRatio(double ratio) async {
    final clamped = ratio.clamp(minPanelSplitRatio, maxPanelSplitRatio);
    if ((_panelSplitRatio - clamped).abs() < 0.0005) return;
    _panelSplitRatio = clamped;
    notifyListeners();
    await _persist();
  }

  Future<void> setTrucksTablePreset(TableLayoutPreset preset) async {
    if (_trucksTablePreset == preset) return;
    _trucksTablePreset = preset;
    notifyListeners();
    await _persist();
  }

  Future<void> setPricesTablePreset(TableLayoutPreset preset) async {
    if (_pricesTablePreset == preset) return;
    _pricesTablePreset = preset;
    notifyListeners();
    await _persist();
  }

  Future<void> setTablePresetFor(String tableId, TableLayoutPreset preset) {
    return tableId == 'prices'
        ? setPricesTablePreset(preset)
        : setTrucksTablePreset(preset);
  }

  /// Switches the active season, adding it to [availableSeasons] if needed.
  Future<void> setActiveSeason(String season) async {
    if (!SeasonHelper.isValidSeasonId(season)) return;
    final normalized = SeasonHelper.normalizeOrDefault(season);
    final nextAvailable = SeasonHelper.sortSeasonsDesc([
      ..._availableSeasons,
      normalized,
    ]);
    final listChanged = !_listsEqual(_availableSeasons, nextAvailable);
    if (_activeSeason == normalized && !listChanged) return;
    _activeSeason = normalized;
    _availableSeasons = nextAvailable;
    notifyListeners();
    await _persist();
  }

  /// Registers a season (forward or backward in time) and optionally selects it.
  Future<void> addSeason(String season, {bool select = true}) async {
    if (!SeasonHelper.isValidSeasonId(season)) return;
    final normalized = SeasonHelper.normalizeOrDefault(season);
    final nextAvailable = SeasonHelper.sortSeasonsDesc([
      ..._availableSeasons,
      normalized,
    ]);
    final listChanged = !_listsEqual(_availableSeasons, nextAvailable);
    final activeChanged = select && _activeSeason != normalized;
    if (!listChanged && !activeChanged) return;
    _availableSeasons = nextAvailable;
    if (select) {
      _activeSeason = normalized;
    }
    notifyListeners();
    await _persist();
  }

  /// Merges season identifiers discovered in MySQL or imported bundles into
  /// [availableSeasons] without altering the currently selected [activeSeason].
  Future<void> mergeDatabaseSeasons(Iterable<String> dbSeasons) async {
    final nextAvailable = SeasonHelper.sortSeasonsDesc([
      ..._availableSeasons,
      ...dbSeasons,
      _activeSeason,
    ]);
    if (_listsEqual(_availableSeasons, nextAvailable)) return;
    _availableSeasons = nextAvailable;
    notifyListeners();
    await _persist();
  }

  static bool _listsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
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
        'panelSplitRatio': double.parse(_panelSplitRatio.toStringAsFixed(4)),
        'trucksTablePreset': _trucksTablePreset.storageKey,
        'pricesTablePreset': _pricesTablePreset.storageKey,
        'activeSeason': _activeSeason,
        'availableSeasons': _availableSeasons,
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
      extensions: [
        AppSemanticColors.fromBrightness(brightness, scheme),
      ],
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
