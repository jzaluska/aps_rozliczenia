import 'package:flutter/foundation.dart';

/// Canonical indices for top-level destinations in [MyHomePage].
abstract final class AppTabIndex {
  static const int panel = 0;
  static const int trucks = 1;
  static const int sledzik = 2;
  static const int prices = 3;
  static const int activePrices = 4;
  static const int pz = 5;
  static const int profit = 6;
  static const int profitSummary = 7;
  static const int sync = 8;
  static const int settings = 9;
  static const int totalCount = 10;
}

/// Callback pair registered by mounted tab pages for global desktop shortcuts
/// (`Ctrl+F` to focus search, `F5` to refresh the active tab).
class TabShortcutActions {
  const TabShortcutActions({
    this.onFocusSearch,
    this.onRefresh,
  });

  final VoidCallback? onFocusSearch;
  final VoidCallback? onRefresh;
}

/// Lightweight navigation and shortcut coordinator shared across top-level tabs.
class AppNavigationController extends ChangeNotifier {
  static final AppNavigationController instance = AppNavigationController();

  int _selectedIndex = AppTabIndex.panel;
  bool _showingSettings = false;

  String? _pendingProfitTruckId;
  List<String>? _pendingPzCodes;
  String? _pendingPzTruckId;

  int _profitHighlightSeq = 0;
  String? _highlightedProfitTruckId;
  int _pzHighlightSeq = 0;

  final Map<int, TabShortcutActions> _tabActions = {};

  int get selectedIndex => _selectedIndex;
  bool get showingSettings => _showingSettings;
  int get activeTabIndex =>
      _showingSettings ? AppTabIndex.settings : _selectedIndex;

  String? get pendingProfitTruckId => _pendingProfitTruckId;
  List<String>? get pendingPzCodes => _pendingPzCodes;
  String? get pendingPzTruckId => _pendingPzTruckId;

  int get profitHighlightSeq => _profitHighlightSeq;
  String? get highlightedProfitTruckId => _highlightedProfitTruckId;
  int get pzHighlightSeq => _pzHighlightSeq;

  void selectTab(int index) {
    if (index == AppTabIndex.settings) {
      openSettings();
      return;
    }
    if (!_showingSettings && _selectedIndex == index) return;
    _showingSettings = false;
    _selectedIndex = index;
    notifyListeners();
  }

  void openSettings() {
    if (_showingSettings) return;
    _showingSettings = true;
    notifyListeners();
  }

  void openSync() => selectTab(AppTabIndex.sync);

  /// Switches to the Profit (`Zysk`) tab and pre-filters for [truckId],
  /// triggering a subtle arrival highlight on the target card.
  void openProfitForTruck(String truckId) {
    final trimmed = truckId.trim();
    if (trimmed.isNotEmpty) {
      _pendingProfitTruckId = trimmed;
      _highlightedProfitTruckId = trimmed;
      _profitHighlightSeq++;
    }
    _showingSettings = false;
    _selectedIndex = AppTabIndex.profit;
    notifyListeners();
  }

  /// Switches to the `PZ` tab and queues [pzCodes] to load automatically,
  /// triggering a subtle arrival highlight on the PZ workspace.
  void openPzForCodes(List<String> pzCodes) {
    final cleaned = pzCodes
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    _pendingPzTruckId = null;
    if (cleaned.isNotEmpty) {
      _pendingPzCodes = cleaned;
      _pzHighlightSeq++;
    }
    _showingSettings = false;
    _selectedIndex = AppTabIndex.pz;
    notifyListeners();
  }

  /// Switches to the `PZ` tab for [truckId].
  ///
  /// Uses [knownPzCodes] immediately when available; otherwise queues
  /// [truckId] so `PzPage` automatically matches its PZ document(s) in Symfonia.
  void openPzForTruckId(
    String truckId, {
    List<String> knownPzCodes = const [],
  }) {
    final cleanedCodes = knownPzCodes
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    final trimmedId = truckId.trim();
    if (cleanedCodes.isNotEmpty) {
      _pendingPzCodes = cleanedCodes;
      _pendingPzTruckId = null;
      _pzHighlightSeq++;
    } else if (trimmedId.isNotEmpty) {
      _pendingPzCodes = null;
      _pendingPzTruckId = trimmedId;
      _pzHighlightSeq++;
    }
    _showingSettings = false;
    _selectedIndex = AppTabIndex.pz;
    notifyListeners();
  }

  String? takePendingProfitTruckId() {
    final id = _pendingProfitTruckId;
    _pendingProfitTruckId = null;
    return id;
  }

  List<String>? takePendingPzCodes() {
    final codes = _pendingPzCodes;
    _pendingPzCodes = null;
    return codes;
  }

  String? takePendingPzTruckId() {
    final id = _pendingPzTruckId;
    _pendingPzTruckId = null;
    return id;
  }

  void registerTabActions(
    int tabIndex, {
    VoidCallback? onFocusSearch,
    VoidCallback? onRefresh,
  }) {
    _tabActions[tabIndex] = TabShortcutActions(
      onFocusSearch: onFocusSearch,
      onRefresh: onRefresh,
    );
  }

  void unregisterTabActions(int tabIndex) {
    _tabActions.remove(tabIndex);
  }

  /// Focuses the search input of the currently active tab (`Ctrl+F`).
  bool triggerFocusSearchForActiveTab() {
    final action = _tabActions[activeTabIndex]?.onFocusSearch;
    if (action == null) return false;
    action();
    return true;
  }

  /// Triggers a refresh on the currently active tab (`F5`).
  bool triggerRefreshForActiveTab() {
    final action = _tabActions[activeTabIndex]?.onRefresh;
    if (action == null) return false;
    action();
    return true;
  }

  /// Resets state to initial values (intended for tests).
  @visibleForTesting
  void reset() {
    _selectedIndex = AppTabIndex.panel;
    _showingSettings = false;
    _pendingProfitTruckId = null;
    _pendingPzCodes = null;
    _pendingPzTruckId = null;
    _profitHighlightSeq = 0;
    _highlightedProfitTruckId = null;
    _pzHighlightSeq = 0;
    _tabActions.clear();
  }
}
