#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  remember_placement_ = false;
  initial_maximized_ = false;
  is_shown_ = false;
  in_size_move_ = false;
  applying_initial_placement_ = false;
  was_maximized_ = false;
  has_last_normal_rect_ = false;
  last_normal_rect_ = {};
  last_saved_state_.reset();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::CreateWithPlacement(const std::wstring& title,
                                      const WindowBoundsState& placement,
                                      bool mark_as_already_saved) {
  Destroy();

  remember_placement_ = true;
  initial_maximized_ = placement.maximized;
  was_maximized_ = placement.maximized;
  last_normal_rect_ = RECT{placement.left, placement.top,
                           placement.left + placement.width,
                           placement.top + placement.height};
  has_last_normal_rect_ = true;
  is_shown_ = false;
  in_size_move_ = false;
  if (mark_as_already_saved) {
    last_saved_state_ = placement;
  } else {
    last_saved_state_.reset();
  }

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  applying_initial_placement_ = true;
  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      placement.left, placement.top, placement.width, placement.height,
      nullptr, nullptr, GetModuleHandle(nullptr), this);
  if (window != nullptr) {
    SetWindowPos(window, nullptr, placement.left, placement.top,
                 placement.width, placement.height,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  }
  applying_initial_placement_ = false;

  if (!window) {
    remember_placement_ = false;
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  const int show_cmd =
      (!is_shown_ && initial_maximized_) ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  const BOOL was_visible = ShowWindow(window_handle_, show_cmd);
  if (!is_shown_) {
    is_shown_ = true;
    if (remember_placement_) {
      was_maximized_ = (IsZoomed(window_handle_) != FALSE);
      if (!was_maximized_ && IsIconic(window_handle_) == FALSE) {
        RECT current{};
        if (GetWindowRect(window_handle_, &current) != FALSE &&
            current.left > -31000 && current.top > -31000 &&
            (current.right - current.left) >= 100 &&
            (current.bottom - current.top) >= 100) {
          last_normal_rect_ = current;
          has_last_normal_rect_ = true;
        }
      }
      if (!last_saved_state_.has_value()) {
        CaptureAndSaveWindowState();
      }
    }
  }
  return was_visible != FALSE;
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_CLOSE:
      CaptureAndSaveWindowState();
      break;

    case WM_ENDSESSION:
      if (wparam != 0) {
        CaptureAndSaveWindowState();
      }
      break;

    case WM_DESTROY:
      CaptureAndSaveWindowState();
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      if (applying_initial_placement_) {
        return 0;
      }
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }

    case WM_ENTERSIZEMOVE:
      in_size_move_ = true;
      break;

    case WM_EXITSIZEMOVE:
      in_size_move_ = false;
      CaptureAndSaveWindowState();
      break;

    case WM_MOVE:
      if (!in_size_move_) {
        CaptureAndSaveWindowState();
      }
      break;

    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      if (!in_size_move_ &&
          (wparam == SIZE_RESTORED || wparam == SIZE_MAXIMIZED)) {
        CaptureAndSaveWindowState();
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}

void Win32Window::CaptureAndSaveWindowState() {
  if (!remember_placement_ || !is_shown_ || window_handle_ == nullptr) {
    return;
  }

  RECT normal_rect = last_normal_rect_;
  bool maximized = was_maximized_;

  if (IsIconic(window_handle_) != FALSE) {
    WINDOWPLACEMENT wp{};
    wp.length = sizeof(wp);
    if (GetWindowPlacement(window_handle_, &wp) != FALSE) {
      maximized = (wp.flags & WPF_RESTORETOMAXIMIZED) != 0;
    }
  } else if (IsZoomed(window_handle_) != FALSE) {
    maximized = true;
    was_maximized_ = true;

    HMONITOR cur_mon =
        MonitorFromWindow(window_handle_, MONITOR_DEFAULTTONEAREST);
    if (cur_mon != nullptr &&
        (!has_last_normal_rect_ ||
         MonitorFromRect(&last_normal_rect_, MONITOR_DEFAULTTONEAREST) !=
             cur_mon)) {
      MONITORINFO mi{};
      mi.cbSize = sizeof(mi);
      if (GetMonitorInfoW(cur_mon, &mi) != FALSE) {
        last_normal_rect_ = RelocateRectToWorkArea(last_normal_rect_, mi.rcWork);
        has_last_normal_rect_ = true;
      }
    }
    normal_rect = last_normal_rect_;
  } else {
    maximized = false;
    was_maximized_ = false;
    RECT current{};
    if (GetWindowRect(window_handle_, &current) != FALSE &&
        current.left > -31000 && current.top > -31000 &&
        (current.right - current.left) >= 100 &&
        (current.bottom - current.top) >= 100) {
      last_normal_rect_ = current;
      has_last_normal_rect_ = true;
      normal_rect = current;
    }
  }

  if (!has_last_normal_rect_) {
    return;
  }

  const WindowBoundsState state{
      normal_rect.left,
      normal_rect.top,
      normal_rect.right - normal_rect.left,
      normal_rect.bottom - normal_rect.top,
      maximized,
  };
  if (state.width <= 0 || state.height <= 0) {
    return;
  }
  if (last_saved_state_.has_value() && *last_saved_state_ == state) {
    return;
  }

  if (SaveWindowBoundsState(state)) {
    last_saved_state_ = state;
  }
}
