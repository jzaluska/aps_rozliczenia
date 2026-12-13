#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr int kWindowStateSchemaVersion = 1;
constexpr int kMinWindowWidth = 400;
constexpr int kMinWindowHeight = 300;
constexpr int kMaxWindowExtent = 16384;
constexpr int kMinValidCoord = -31000;
constexpr int kMaxValidCoord = 31000;

struct LinuxWindowTracker {
  int left;
  int top;
  int width;
  int height;
  gboolean has_position;
  gboolean maximized;
  gboolean iconified;
  gboolean fullscreen;
};

int ClampInt(int value, int min_val, int max_val) {
  if (min_val > max_val) {
    return min_val;
  }
  return std::max(min_val, std::min(value, max_val));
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
                    int& int_value,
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
    if (end == start || errno == ERANGE || parsed < -100000 || parsed > 100000) {
      return false;
    }
    if (*end == '.' || *end == 'e' || *end == 'E') {
      return false;
    }
    pos = static_cast<size_t>(end - text.c_str());
    kind = JsonValueKind::kInteger;
    int_value = static_cast<int>(parsed);
    return true;
  }

  return false;
}

std::string ResolveLinuxWindowStatePath() {
  const gchar* home = g_get_home_dir();
  if (home == nullptr || *home == '\0') {
    return std::string();
  }
  gchar* path = g_build_filename(home, ".aps_rozliczenia",
                                 "window_state.json", nullptr);
  std::string result(path ? path : "");
  g_free(path);
  return result;
}

bool ParseLinuxWindowState(const std::string& json, LinuxWindowTracker* out) {
  size_t pos = 0;
  SkipAsciiWhitespace(json, pos);
  if (pos >= json.size() || json[pos] != '{') {
    return false;
  }
  ++pos;

  bool has_left = false;
  bool has_top = false;
  bool has_width = false;
  bool has_height = false;
  bool has_maximized = false;
  LinuxWindowTracker parsed{};
  parsed.has_position = TRUE;
  parsed.iconified = FALSE;
  parsed.fullscreen = FALSE;

  SkipAsciiWhitespace(json, pos);
  if (pos < json.size() && json[pos] == '}') {
    return false;
  }

  while (pos < json.size()) {
    SkipAsciiWhitespace(json, pos);
    std::string key;
    if (!ParseJsonString(json, pos, key)) {
      return false;
    }
    SkipAsciiWhitespace(json, pos);
    if (pos >= json.size() || json[pos] != ':') {
      return false;
    }
    ++pos;

    JsonValueKind kind = JsonValueKind::kOther;
    int int_val = 0;
    bool bool_val = false;
    if (!ParseJsonValue(json, pos, kind, int_val, bool_val)) {
      return false;
    }

    if (key == "left") {
      if (kind != JsonValueKind::kInteger) return false;
      parsed.left = int_val;
      has_left = true;
    } else if (key == "top") {
      if (kind != JsonValueKind::kInteger) return false;
      parsed.top = int_val;
      has_top = true;
    } else if (key == "width") {
      if (kind != JsonValueKind::kInteger) return false;
      parsed.width = int_val;
      has_width = true;
    } else if (key == "height") {
      if (kind != JsonValueKind::kInteger) return false;
      parsed.height = int_val;
      has_height = true;
    } else if (key == "maximized") {
      if (kind != JsonValueKind::kBool) return false;
      parsed.maximized = bool_val ? TRUE : FALSE;
      has_maximized = true;
    }

    SkipAsciiWhitespace(json, pos);
    if (pos >= json.size()) {
      return false;
    }
    if (json[pos] == ',') {
      ++pos;
      continue;
    }
    if (json[pos] == '}') {
      ++pos;
      break;
    }
    return false;
  }

  SkipAsciiWhitespace(json, pos);
  if (pos != json.size()) {
    return false;
  }

  if (!has_left || !has_top || !has_width || !has_height || !has_maximized) {
    return false;
  }
  if (parsed.width <= 0 || parsed.height <= 0 ||
      parsed.width > kMaxWindowExtent || parsed.height > kMaxWindowExtent) {
    return false;
  }
  if (parsed.left <= kMinValidCoord || parsed.top <= kMinValidCoord ||
      parsed.left >= kMaxValidCoord || parsed.top >= kMaxValidCoord) {
    return false;
  }

  *out = parsed;
  return true;
}

bool GetPrimaryMonitorWorkarea(GdkRectangle* out_work) {
  GdkDisplay* display = gdk_display_get_default();
  if (display == nullptr) {
    return false;
  }
  GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
  if (monitor == nullptr && gdk_display_get_n_monitors(display) > 0) {
    monitor = gdk_display_get_monitor(display, 0);
  }
  if (monitor == nullptr) {
    return false;
  }
  gdk_monitor_get_workarea(monitor, out_work);
  return out_work->width > 0 && out_work->height > 0;
}

void ComputeDefaultLinuxWindowState(LinuxWindowTracker* out) {
  out->has_position = FALSE;
  out->maximized = TRUE;
  out->iconified = FALSE;
  out->fullscreen = FALSE;

  GdkRectangle work{};
  if (GetPrimaryMonitorWorkarea(&work)) {
    const int min_h = std::min(kMinWindowHeight, work.height);
    const int height = ClampInt((work.height * 82) / 100, min_h, work.height);
    const int raw_w = (work.width * 82) / 100;
    const int aspect_cap_w = (height * 18) / 10;
    const int min_w = std::min(kMinWindowWidth, work.width);
    const int width =
        ClampInt(std::min(raw_w, aspect_cap_w), min_w, work.width);
    out->left = work.x + (work.width - width) / 2;
    out->top = work.y + (work.height - height) / 2;
    out->width = width;
    out->height = height;
  } else {
    out->left = 100;
    out->top = 100;
    out->width = 1280;
    out->height = 800;
  }
}

void SanitizeLinuxWindowState(LinuxWindowTracker* state) {
  state->width = std::max(state->width, kMinWindowWidth);
  state->height = std::max(state->height, kMinWindowHeight);

  GdkDisplay* display = gdk_display_get_default();
  if (display == nullptr) {
    return;
  }

  const GdkRectangle saved = {state->left, state->top, state->width,
                              state->height};
  const int n_monitors = gdk_display_get_n_monitors(display);
  bool visible_on_any_monitor = false;
  for (int i = 0; i < n_monitors; ++i) {
    GdkMonitor* monitor = gdk_display_get_monitor(display, i);
    if (monitor == nullptr) {
      continue;
    }
    GdkRectangle work{};
    gdk_monitor_get_workarea(monitor, &work);
    GdkRectangle intersection{};
    if (gdk_rectangle_intersect(&saved, &work, &intersection) != FALSE) {
      if (intersection.width >= std::min(200, state->width) &&
          intersection.height >= std::min(100, state->height) &&
          state->top >= work.y - 32 &&
          state->top <= work.y + work.height - 40) {
        visible_on_any_monitor = true;
        break;
      }
    }
  }

  if (visible_on_any_monitor) {
    return;
  }

  GdkRectangle primary_work{};
  if (GetPrimaryMonitorWorkarea(&primary_work)) {
    const int min_w = std::min(kMinWindowWidth, primary_work.width);
    const int min_h = std::min(kMinWindowHeight, primary_work.height);
    state->width = ClampInt(state->width, min_w, primary_work.width);
    state->height = ClampInt(state->height, min_h, primary_work.height);
    state->left = primary_work.x + (primary_work.width - state->width) / 2;
    state->top = primary_work.y + (primary_work.height - state->height) / 2;
  }
}

void SaveLinuxWindowState(const LinuxWindowTracker& state) {
  const std::string path = ResolveLinuxWindowStatePath();
  if (path.empty() || state.width <= 0 || state.height <= 0) {
    return;
  }

  gchar* dir = g_path_get_dirname(path.c_str());
  if (dir != nullptr) {
    g_mkdir_with_parents(dir, 0700);
    g_free(dir);
  }

  char buffer[256];
  const int written = std::snprintf(
      buffer, sizeof(buffer),
      "{\n"
      "  \"version\": %d,\n"
      "  \"left\": %d,\n"
      "  \"top\": %d,\n"
      "  \"width\": %d,\n"
      "  \"height\": %d,\n"
      "  \"maximized\": %s\n"
      "}\n",
      kWindowStateSchemaVersion, state.left, state.top, state.width,
      state.height, state.maximized ? "true" : "false");
  if (written > 0 && static_cast<size_t>(written) < sizeof(buffer)) {
    g_file_set_contents(path.c_str(), buffer, written, nullptr);
  }
}

bool LoadLinuxWindowState(LinuxWindowTracker* out) {
  const std::string path = ResolveLinuxWindowStatePath();
  if (path.empty()) {
    return false;
  }

  gchar* contents = nullptr;
  gsize length = 0;
  if (!g_file_get_contents(path.c_str(), &contents, &length, nullptr)) {
    return false;
  }

  std::string json(contents, length);
  g_free(contents);
  if (!ParseLinuxWindowState(json, out)) {
    return false;
  }
  SanitizeLinuxWindowState(out);
  return true;
}

gboolean OnWindowConfigureEvent(GtkWidget* widget,
                                GdkEventConfigure* event,
                                gpointer user_data) {
  (void)event;
  LinuxWindowTracker* tracker = static_cast<LinuxWindowTracker*>(user_data);
  if (tracker != nullptr && !tracker->maximized && !tracker->iconified &&
      !tracker->fullscreen) {
    gtk_window_get_position(GTK_WINDOW(widget), &tracker->left, &tracker->top);
    gtk_window_get_size(GTK_WINDOW(widget), &tracker->width, &tracker->height);
    tracker->has_position = TRUE;
  }
  return FALSE;
}

gboolean OnWindowStateEvent(GtkWidget* widget,
                            GdkEventWindowState* event,
                            gpointer user_data) {
  (void)widget;
  LinuxWindowTracker* tracker = static_cast<LinuxWindowTracker*>(user_data);
  if (tracker != nullptr && event != nullptr) {
    tracker->iconified =
        (event->new_window_state & GDK_WINDOW_STATE_ICONIFIED) != 0;
    tracker->fullscreen =
        (event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
    if ((event->changed_mask & GDK_WINDOW_STATE_MAXIMIZED) != 0 &&
        !tracker->iconified) {
      tracker->maximized =
          (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
    }
  }
  return FALSE;
}

gboolean OnWindowDeleteEvent(GtkWidget* widget,
                             GdkEvent* event,
                             gpointer user_data) {
  (void)event;
  LinuxWindowTracker* tracker = static_cast<LinuxWindowTracker*>(user_data);
  if (tracker != nullptr) {
    if (!tracker->maximized && !tracker->iconified && !tracker->fullscreen) {
      gtk_window_get_position(GTK_WINDOW(widget), &tracker->left,
                              &tracker->top);
      gtk_window_get_size(GTK_WINDOW(widget), &tracker->width,
                          &tracker->height);
      tracker->has_position = TRUE;
    }
    SaveLinuxWindowState(*tracker);
  }
  return FALSE;
}

}  // namespace

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "aps_rozliczenia");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "aps_rozliczenia");
  }

  LinuxWindowTracker* tracker = g_new0(LinuxWindowTracker, 1);
  if (!LoadLinuxWindowState(tracker)) {
    ComputeDefaultLinuxWindowState(tracker);
    SaveLinuxWindowState(*tracker);
  }

  g_object_set_data_full(G_OBJECT(window), "aps-window-tracker", tracker,
                         g_free);
  g_signal_connect(window, "configure-event",
                   G_CALLBACK(OnWindowConfigureEvent), tracker);
  g_signal_connect(window, "window-state-event",
                   G_CALLBACK(OnWindowStateEvent), tracker);
  g_signal_connect(window, "delete-event",
                   G_CALLBACK(OnWindowDeleteEvent), tracker);

  gtk_window_set_default_size(window, tracker->width, tracker->height);
  if (tracker->has_position) {
    gtk_window_move(window, tracker->left, tracker->top);
  }
  if (tracker->maximized) {
    gtk_window_maximize(window);
  }
  gtk_widget_show(GTK_WIDGET(window));

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application, gchar*** arguments, int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
     g_warning("Failed to register: %s", error->message);
     *exit_status = 1;
     return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line = my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     "flags", G_APPLICATION_NON_UNIQUE,
                                     nullptr));
}
