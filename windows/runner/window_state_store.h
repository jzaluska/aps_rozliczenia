#ifndef RUNNER_WINDOW_STATE_STORE_H_
#define RUNNER_WINDOW_STATE_STORE_H_

#include <windows.h>

#include <optional>
#include <string>

// Physical screen-space window bounds and maximized state persisted across
// launches. Coordinates are signed physical pixels so multi-monitor setups
// with negative coordinates (monitors left/above primary) round-trip cleanly.
struct WindowBoundsState {
  LONG left = 0;
  LONG top = 0;
  LONG width = 0;
  LONG height = 0;
  bool maximized = true;

  bool operator==(const WindowBoundsState& other) const {
    return left == other.left && top == other.top && width == other.width &&
           height == other.height && maximized == other.maximized;
  }

  bool operator!=(const WindowBoundsState& other) const {
    return !(*this == other);
  }
};

// Serializes |state| to a flat JSON object.
std::string SerializeWindowBoundsState(const WindowBoundsState& state);

// Parses a serialized JSON object into WindowBoundsState, returning
// std::nullopt if the payload is malformed or has out-of-range coordinates.
std::optional<WindowBoundsState> ParseWindowBoundsState(
    const std::string& json);

// Resolves %APPDATA%\aps_rozliczenia\window_state.json (falling back to
// FOLDERID_RoamingAppData and %USERPROFILE%\.aps_rozliczenia\window_state.json).
std::wstring ResolveWindowStateFilePath();

// Loads persisted window bounds from disk, or std::nullopt on first launch or
// unreadable/invalid data.
std::optional<WindowBoundsState> LoadWindowBoundsState();

// Atomically writes |state| to disk.
bool SaveWindowBoundsState(const WindowBoundsState& state);

// Computes the default first-launch window state (maximized = true, restored
// rect centered at ~82% of |work| capped at 1.8:1 aspect ratio).
WindowBoundsState ComputeDefaultWindowBoundsStateForWorkArea(const RECT& work);

// Computes the default first-launch window state for the primary monitor's
// work area.
WindowBoundsState ComputeDefaultWindowBoundsState();

// Validates and, if needed, clamps or recenters |loaded| against |work|.
// Preserves exact coordinates (including Windows Aero-snap invisible borders)
// when visibly on-screen with a reachable title bar.
WindowBoundsState SanitizeWindowBoundsStateForWorkArea(
    const WindowBoundsState& loaded,
    const RECT& work,
    bool far_corner_on_another_monitor);

// Validates |loaded| against connected monitors and sanitizes if off-screen
// or oversized.
WindowBoundsState SanitizeWindowBoundsState(const WindowBoundsState& loaded);

// Relocates |source_rect| onto |target_work|, preserving size (clamped to fit)
// and centering within |target_work|.
RECT RelocateRectToWorkArea(const RECT& source_rect, const RECT& target_work);

#endif  // RUNNER_WINDOW_STATE_STORE_H_
