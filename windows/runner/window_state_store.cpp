#include "window_state_store.h"

#include <shlobj.h>

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <limits>
#include <vector>

namespace {

constexpr int kSchemaVersion = 1;
constexpr LONG kMinWindowWidth = 400;
constexpr LONG kMinWindowHeight = 300;
constexpr LONG kMaxWindowExtent = 16384;
constexpr LONG kMinValidCoord = -31000;
constexpr LONG kMaxValidCoord = 31000;
constexpr LONG kBorderMargin = 16;
constexpr LONG kMinVisibleWidth = 200;
constexpr LONG kMinVisibleHeight = 100;
constexpr LONG kMinTitleBarMargin = 40;
constexpr DWORD kMaxStateFileBytes = 65536;

constexpr const wchar_t kAppFolderName[] = L"aps_rozliczenia";
constexpr const wchar_t kStateFileName[] = L"window_state.json";

std::wstring TrimWhitespaceAndTrailingSeparators(std::wstring value) {
  auto is_space = [](wchar_t ch) {
    return ch == L' ' || ch == L'\t' || ch == L'\r' || ch == L'\n';
  };
  while (!value.empty() && is_space(value.front())) {
    value.erase(value.begin());
  }
  while (!value.empty() && is_space(value.back())) {
    value.pop_back();
  }
  while (value.size() > 1 && (value.back() == L'\\' || value.back() == L'/')) {
    if (value.size() == 3 && value[1] == L':') {
      break;
    }
    value.pop_back();
  }
  return value;
}

std::wstring JoinPath(const std::wstring& dir, const std::wstring& child) {
  if (dir.empty()) {
    return child;
  }
  if (dir.back() == L'\\' || dir.back() == L'/') {
    return dir + child;
  }
  return dir + L'\\' + child;
}

std::wstring GetEnvironmentVariableTrimmed(const wchar_t* name) {
  const DWORD required = GetEnvironmentVariableW(name, nullptr, 0);
  if (required == 0) {
    return {};
  }
  std::wstring buffer(required, L'\0');
  const DWORD written = GetEnvironmentVariableW(name, buffer.data(), required);
  if (written == 0 || written >= required) {
    return {};
  }
  buffer.resize(written);
  return TrimWhitespaceAndTrailingSeparators(std::move(buffer));
}

bool WriteAllBytesToFile(const std::wstring& path, const std::string& content) {
  HANDLE file = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr,
                            CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return false;
  }

  const char* ptr = content.data();
  size_t remaining = content.size();
  bool ok = true;
  while (remaining > 0) {
    const DWORD chunk = static_cast<DWORD>(
        std::min<size_t>(remaining, std::numeric_limits<DWORD>::max()));
    DWORD written = 0;
    if (WriteFile(file, ptr, chunk, &written, nullptr) == FALSE ||
        written == 0) {
      ok = false;
      break;
    }
    ptr += written;
    remaining -= written;
  }

  CloseHandle(file);
  return ok;
}

void SkipAsciiWhitespace(const std::string& text, size_t& pos) {
  while (pos < text.size() &&
         std::isspace(static_cast<unsigned char>(text[pos])) != 0) {
    ++pos;
  }
}

bool ParseJsonString(const std::string& text, size_t& pos, std::string& out) {
  if (pos >= text.size() || text[pos] != '"') {
    return false;
  }
  ++pos;
  out.clear();
  while (pos < text.size()) {
    const char ch = text[pos++];
    if (ch == '"') {
      return true;
    }
    if (ch == '\\') {
      if (pos >= text.size()) {
        return false;
      }
      const char escaped = text[pos++];
      switch (escaped) {
        case '"':
        case '\\':
        case '/':
          out.push_back(escaped);
          break;
        case 'b':
          out.push_back('\b');
          break;
        case 'f':
          out.push_back('\f');
          break;
        case 'n':
          out.push_back('\n');
          break;
        case 'r':
          out.push_back('\r');
          break;
        case 't':
          out.push_back('\t');
          break;
        default:
          out.push_back(escaped);
          break;
      }
      continue;
    }
    if (static_cast<unsigned char>(ch) < 0x20) {
      return false;
    }
    out.push_back(ch);
  }
  return false;
}

bool SkipNestedJsonValue(const std::string& text, size_t& pos) {
  int depth = 0;
  bool in_string = false;
  while (pos < text.size()) {
    const char ch = text[pos++];
    if (in_string) {
      if (ch == '\\') {
        if (pos >= text.size()) {
          return false;
        }
        ++pos;
      } else if (ch == '"') {
        in_string = false;
      }
      continue;
    }
    if (ch == '"') {
      in_string = true;
    } else if (ch == '{' || ch == '[') {
      ++depth;
    } else if (ch == '}' || ch == ']') {
      --depth;
      if (depth == 0) {
        return true;
      }
    }
  }
  return false;
}

enum class JsonValueKind {
  kInteger,
  kBool,
  kOther,
};

bool ParseJsonValue(const std::string& text,
                    size_t& pos,
                    JsonValueKind& kind,
                    LONG& int_value,
                    bool& bool_value) {
  SkipAsciiWhitespace(text, pos);
  if (pos >= text.size()) {
    return false;
  }

  const char ch = text[pos];
  if (ch == '"') {
    std::string ignored;
    kind = JsonValueKind::kOther;
    return ParseJsonString(text, pos, ignored);
  }
  if (ch == '{' || ch == '[') {
    kind = JsonValueKind::kOther;
    return SkipNestedJsonValue(text, pos);
  }
  if (text.compare(pos, 4, "true") == 0) {
    pos += 4;
    kind = JsonValueKind::kBool;
    bool_value = true;
    return true;
  }
  if (text.compare(pos, 5, "false") == 0) {
    pos += 5;
    kind = JsonValueKind::kBool;
    bool_value = false;
    return true;
  }
  if (text.compare(pos, 4, "null") == 0) {
    pos += 4;
    kind = JsonValueKind::kOther;
    return true;
  }

  if (ch == '-' || std::isdigit(static_cast<unsigned char>(ch)) != 0) {
    const char* start = text.c_str() + pos;
    char* end = nullptr;
    errno = 0;
    const long parsed = std::strtol(start, &end, 10);
    if (end == start || errno == ERANGE) {
      return false;
    }
    if (*end == '.' || *end == 'e' || *end == 'E') {
      return false;
    }
    pos = static_cast<size_t>(end - text.c_str());
    kind = JsonValueKind::kInteger;
    int_value = static_cast<LONG>(parsed);
    return true;
  }

  return false;
}

}  // namespace

std::string SerializeWindowBoundsState(const WindowBoundsState& state) {
  char buffer[256];
  const int written = std::snprintf(
      buffer, sizeof(buffer),
      "{\n"
      "  \"version\": %d,\n"
      "  \"left\": %ld,\n"
      "  \"top\": %ld,\n"
      "  \"width\": %ld,\n"
      "  \"height\": %ld,\n"
      "  \"maximized\": %s\n"
      "}\n",
      kSchemaVersion, static_cast<long>(state.left),
      static_cast<long>(state.top), static_cast<long>(state.width),
      static_cast<long>(state.height), state.maximized ? "true" : "false");
  if (written <= 0 || static_cast<size_t>(written) >= sizeof(buffer)) {
    return {};
  }
  return std::string(buffer, static_cast<size_t>(written));
}

std::optional<WindowBoundsState> ParseWindowBoundsState(
    const std::string& json) {
  size_t pos = 0;
  SkipAsciiWhitespace(json, pos);
  if (pos >= json.size() || json[pos] != '{') {
    return std::nullopt;
  }
  ++pos;

  bool has_left = false;
  bool has_top = false;
  bool has_width = false;
  bool has_height = false;
  bool has_maximized = false;
  WindowBoundsState result{};

  SkipAsciiWhitespace(json, pos);
  if (pos < json.size() && json[pos] == '}') {
    return std::nullopt;
  }

  while (pos < json.size()) {
    SkipAsciiWhitespace(json, pos);
    std::string key;
    if (!ParseJsonString(json, pos, key)) {
      return std::nullopt;
    }

    SkipAsciiWhitespace(json, pos);
    if (pos >= json.size() || json[pos] != ':') {
      return std::nullopt;
    }
    ++pos;

    JsonValueKind kind = JsonValueKind::kOther;
    LONG int_value = 0;
    bool bool_value = false;
    if (!ParseJsonValue(json, pos, kind, int_value, bool_value)) {
      return std::nullopt;
    }

    if (key == "left") {
      if (kind != JsonValueKind::kInteger) return std::nullopt;
      result.left = int_value;
      has_left = true;
    } else if (key == "top") {
      if (kind != JsonValueKind::kInteger) return std::nullopt;
      result.top = int_value;
      has_top = true;
    } else if (key == "width") {
      if (kind != JsonValueKind::kInteger) return std::nullopt;
      result.width = int_value;
      has_width = true;
    } else if (key == "height") {
      if (kind != JsonValueKind::kInteger) return std::nullopt;
      result.height = int_value;
      has_height = true;
    } else if (key == "maximized") {
      if (kind != JsonValueKind::kBool) return std::nullopt;
      result.maximized = bool_value;
      has_maximized = true;
    }

    SkipAsciiWhitespace(json, pos);
    if (pos >= json.size()) {
      return std::nullopt;
    }
    if (json[pos] == ',') {
      ++pos;
      continue;
    }
    if (json[pos] == '}') {
      ++pos;
      break;
    }
    return std::nullopt;
  }

  SkipAsciiWhitespace(json, pos);
  if (pos != json.size()) {
    return std::nullopt;
  }

  if (!has_left || !has_top || !has_width || !has_height || !has_maximized) {
    return std::nullopt;
  }

  if (result.width <= 0 || result.height <= 0 ||
      result.width > kMaxWindowExtent || result.height > kMaxWindowExtent) {
    return std::nullopt;
  }
  if (result.left <= kMinValidCoord || result.top <= kMinValidCoord ||
      result.left >= kMaxValidCoord || result.top >= kMaxValidCoord) {
    return std::nullopt;
  }

  return result;
}

std::wstring ResolveWindowStateFilePath() {
  const std::wstring app_data = GetEnvironmentVariableTrimmed(L"APPDATA");
  if (!app_data.empty()) {
    return JoinPath(JoinPath(app_data, kAppFolderName), kStateFileName);
  }

  PWSTR known_path = nullptr;
  const HRESULT hr = SHGetKnownFolderPath(FOLDERID_RoamingAppData,
                                          KF_FLAG_CREATE, nullptr, &known_path);
  if (SUCCEEDED(hr) && known_path != nullptr) {
    std::wstring base = TrimWhitespaceAndTrailingSeparators(known_path);
    CoTaskMemFree(known_path);
    if (!base.empty()) {
      return JoinPath(JoinPath(base, kAppFolderName), kStateFileName);
    }
  } else if (known_path != nullptr) {
    CoTaskMemFree(known_path);
  }

  const std::wstring user_profile =
      GetEnvironmentVariableTrimmed(L"USERPROFILE");
  if (!user_profile.empty()) {
    const std::wstring dot_folder = std::wstring(L".") + kAppFolderName;
    return JoinPath(JoinPath(user_profile, dot_folder), kStateFileName);
  }

  return {};
}

std::optional<WindowBoundsState> LoadWindowBoundsState() {
  const std::wstring path = ResolveWindowStateFilePath();
  if (path.empty()) {
    return std::nullopt;
  }

  HANDLE file = CreateFileW(
      path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return std::nullopt;
  }

  LARGE_INTEGER file_size{};
  if (GetFileSizeEx(file, &file_size) == FALSE || file_size.QuadPart <= 0 ||
      file_size.QuadPart > kMaxStateFileBytes) {
    CloseHandle(file);
    return std::nullopt;
  }

  const size_t expected_size = static_cast<size_t>(file_size.QuadPart);
  std::string content(expected_size, '\0');
  size_t total_read = 0;
  while (total_read < expected_size) {
    const DWORD to_read =
        static_cast<DWORD>(expected_size - total_read);
    DWORD bytes_read = 0;
    if (ReadFile(file, content.data() + total_read, to_read, &bytes_read,
                 nullptr) == FALSE) {
      CloseHandle(file);
      return std::nullopt;
    }
    if (bytes_read == 0) {
      break;
    }
    total_read += bytes_read;
  }
  CloseHandle(file);

  content.resize(total_read);
  if (content.empty()) {
    return std::nullopt;
  }

  return ParseWindowBoundsState(content);
}

bool SaveWindowBoundsState(const WindowBoundsState& state) {
  const std::wstring path = ResolveWindowStateFilePath();
  if (path.empty()) {
    return false;
  }

  const size_t last_sep = path.find_last_of(L"\\/");
  if (last_sep != std::wstring::npos && last_sep > 0) {
    const std::wstring dir = path.substr(0, last_sep);
    const int dir_res = SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
    if (dir_res != ERROR_SUCCESS && dir_res != ERROR_FILE_EXISTS &&
        dir_res != ERROR_ALREADY_EXISTS) {
      return false;
    }
  }

  const std::string json = SerializeWindowBoundsState(state);
  if (json.empty()) {
    return false;
  }

  const std::wstring tmp_path = path + L".tmp";
  if (WriteAllBytesToFile(tmp_path, json)) {
    if (MoveFileExW(tmp_path.c_str(), path.c_str(),
                    MOVEFILE_REPLACE_EXISTING) != FALSE) {
      return true;
    }
    DeleteFileW(tmp_path.c_str());
  }

  return WriteAllBytesToFile(path, json);
}

WindowBoundsState ComputeDefaultWindowBoundsStateForWorkArea(const RECT& work) {
  const LONG work_w = work.right - work.left;
  const LONG work_h = work.bottom - work.top;
  if (work_w <= 0 || work_h <= 0) {
    return WindowBoundsState{100, 100, 1280, 720, true};
  }

  const LONG min_h = std::min<LONG>(kMinWindowHeight, work_h);
  const LONG height = std::clamp((work_h * 82) / 100, min_h, work_h);

  const LONG raw_w = (work_w * 82) / 100;
  const LONG aspect_cap_w = (height * 18) / 10;
  const LONG min_w = std::min<LONG>(kMinWindowWidth, work_w);
  const LONG width =
      std::clamp(std::min(raw_w, aspect_cap_w), min_w, work_w);

  const LONG left = work.left + (work_w - width) / 2;
  const LONG top = work.top + (work_h - height) / 2;
  return WindowBoundsState{left, top, width, height, true};
}

WindowBoundsState ComputeDefaultWindowBoundsState() {
  const POINT origin{0, 0};
  HMONITOR primary = MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (primary != nullptr && GetMonitorInfoW(primary, &mi) != FALSE) {
    return ComputeDefaultWindowBoundsStateForWorkArea(mi.rcWork);
  }

  RECT work{};
  if (SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0) != FALSE) {
    return ComputeDefaultWindowBoundsStateForWorkArea(work);
  }

  return WindowBoundsState{100, 100, 1280, 720, true};
}

WindowBoundsState SanitizeWindowBoundsStateForWorkArea(
    const WindowBoundsState& loaded,
    const RECT& work,
    bool far_corner_on_another_monitor) {
  const LONG work_w = work.right - work.left;
  const LONG work_h = work.bottom - work.top;
  if (work_w <= 0 || work_h <= 0) {
    WindowBoundsState fallback = ComputeDefaultWindowBoundsStateForWorkArea(work);
    fallback.maximized = loaded.maximized;
    return fallback;
  }

  const LONG min_w = std::min<LONG>(kMinWindowWidth, work_w);
  const LONG min_h = std::min<LONG>(kMinWindowHeight, work_h);
  LONG width = std::max<LONG>(loaded.width, min_w);
  LONG height = std::max<LONG>(loaded.height, min_h);

  const RECT saved{loaded.left, loaded.top, loaded.left + width,
                   loaded.top + height};
  RECT visible{};
  IntersectRect(&visible, &saved, &work);
  const LONG vis_w = std::max<LONG>(0, visible.right - visible.left);
  const LONG vis_h = std::max<LONG>(0, visible.bottom - visible.top);

  const bool top_visible = (saved.top >= work.top - kBorderMargin) &&
                           (saved.top <= work.bottom - kMinTitleBarMargin);
  const bool oversized = (width > work_w + 2 * kBorderMargin ||
                          height > work_h + 2 * kBorderMargin) &&
                         !far_corner_on_another_monitor;

  if (vis_w >= std::min<LONG>(kMinVisibleWidth, width) &&
      vis_h >= std::min<LONG>(kMinVisibleHeight, height) && top_visible &&
      !oversized) {
    return WindowBoundsState{loaded.left, loaded.top, width, height,
                             loaded.maximized};
  }

  width = std::clamp(width, min_w, work_w);
  height = std::clamp(height, min_h, work_h);

  LONG left = loaded.left;
  LONG top = loaded.top;
  if (vis_w == 0 || vis_h == 0) {
    left = work.left + (work_w - width) / 2;
    top = work.top + (work_h - height) / 2;
  } else {
    left = std::clamp(left, work.left, work.right - width);
    top = std::clamp(top, work.top, work.bottom - height);
  }

  return WindowBoundsState{left, top, width, height, loaded.maximized};
}

WindowBoundsState SanitizeWindowBoundsState(const WindowBoundsState& loaded) {
  const RECT saved{loaded.left, loaded.top, loaded.left + loaded.width,
                   loaded.top + loaded.height};
  HMONITOR monitor = MonitorFromRect(&saved, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (monitor == nullptr || GetMonitorInfoW(monitor, &mi) == FALSE) {
    WindowBoundsState fallback = ComputeDefaultWindowBoundsState();
    fallback.maximized = loaded.maximized;
    return fallback;
  }

  const POINT far_corner{saved.right - 20, saved.top + 20};
  HMONITOR far_mon = MonitorFromPoint(far_corner, MONITOR_DEFAULTTONULL);
  const bool far_on_other = (far_mon != nullptr && far_mon != monitor);
  return SanitizeWindowBoundsStateForWorkArea(loaded, mi.rcWork, far_on_other);
}

RECT RelocateRectToWorkArea(const RECT& source_rect, const RECT& target_work) {
  const LONG work_w = target_work.right - target_work.left;
  const LONG work_h = target_work.bottom - target_work.top;
  if (work_w <= 0 || work_h <= 0) {
    return source_rect;
  }

  const LONG min_w = std::min<LONG>(kMinWindowWidth, work_w);
  const LONG min_h = std::min<LONG>(kMinWindowHeight, work_h);

  LONG width = source_rect.right - source_rect.left;
  LONG height = source_rect.bottom - source_rect.top;
  if (width <= 0 || height <= 0) {
    const WindowBoundsState defaults =
        ComputeDefaultWindowBoundsStateForWorkArea(target_work);
    width = defaults.width;
    height = defaults.height;
  } else {
    width = std::clamp(width, min_w, work_w);
    height = std::clamp(height, min_h, work_h);
  }

  const LONG left = target_work.left + (work_w - width) / 2;
  const LONG top = target_work.top + (work_h - height) / 2;
  return RECT{left, top, left + width, top + height};
}
