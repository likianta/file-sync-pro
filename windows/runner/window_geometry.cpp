#include "window_geometry.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <filesystem>
#include <fstream>
#include <memory>
#include <sstream>
#include <string>

namespace {

constexpr double kOversizeRatio = 0.95;
constexpr int kMinSide = 1;

bool IsSpace(char c) {
  return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

std::string ReadFile(const std::filesystem::path& path) {
  std::ifstream stream(path, std::ios::binary);
  if (!stream) {
    return {};
  }
  std::ostringstream buffer;
  buffer << stream.rdbuf();
  return buffer.str();
}

bool WriteFile(const std::filesystem::path& path, const std::string& text) {
  std::error_code error;
  std::filesystem::create_directories(path.parent_path(), error);
  std::ofstream stream(path, std::ios::binary | std::ios::trunc);
  if (!stream) {
    return false;
  }
  stream << text;
  return stream.good();
}

// Finds the object assigned to "key" and returns its [begin, end) span,
// braces included. Only used on our own settings file, where these keys
// appear once at the top level.
bool FindObject(const std::string& text,
                const std::string& key,
                size_t* begin,
                size_t* end) {
  const std::string quoted = '"' + key + '"';
  size_t pos = text.find(quoted);
  if (pos == std::string::npos) {
    return false;
  }
  pos = text.find(':', pos + quoted.size());
  if (pos == std::string::npos) {
    return false;
  }
  pos = text.find('{', pos);
  if (pos == std::string::npos) {
    return false;
  }

  int depth = 0;
  bool in_string = false;
  bool escaped = false;
  for (size_t i = pos; i < text.size(); ++i) {
    const char c = text[i];
    if (in_string) {
      if (escaped) {
        escaped = false;
      } else if (c == '\\') {
        escaped = true;
      } else if (c == '"') {
        in_string = false;
      }
      continue;
    }
    if (c == '"') {
      in_string = true;
    } else if (c == '{') {
      ++depth;
    } else if (c == '}') {
      if (--depth == 0) {
        *begin = pos;
        *end = i + 1;
        return true;
      }
    }
  }
  return false;
}

// Offset just past the value of "key", or npos.
size_t ValueStart(const std::string& object, const std::string& key) {
  const std::string quoted = '"' + key + '"';
  size_t pos = object.find(quoted);
  if (pos == std::string::npos) {
    return std::string::npos;
  }
  pos = object.find(':', pos + quoted.size());
  if (pos == std::string::npos) {
    return std::string::npos;
  }
  pos += 1;
  while (pos < object.size() && IsSpace(object[pos])) {
    ++pos;
  }
  return pos;
}

bool ReadInt(const std::string& object, const std::string& key, int* value) {
  size_t pos = ValueStart(object, key);
  if (pos == std::string::npos) {
    return false;
  }
  int sign = 1;
  if (pos < object.size() && object[pos] == '-') {
    sign = -1;
    ++pos;
  }
  int result = 0;
  size_t digits = 0;
  while (pos < object.size() && object[pos] >= '0' && object[pos] <= '9') {
    result = result * 10 + (object[pos] - '0');
    ++pos;
    ++digits;
  }
  if (digits == 0) {
    return false;
  }
  *value = result * sign;
  return true;
}

bool ReadBool(const std::string& object, const std::string& key, bool* value) {
  size_t pos = ValueStart(object, key);
  if (pos == std::string::npos) {
    return false;
  }
  if (object.compare(pos, 4, "true") == 0) {
    *value = true;
    return true;
  }
  if (object.compare(pos, 5, "false") == 0) {
    *value = false;
    return true;
  }
  return false;
}

bool ReadString(const std::string& object,
                const std::string& key,
                std::string* value) {
  size_t pos = ValueStart(object, key);
  if (pos == std::string::npos || pos >= object.size() ||
      object[pos] != '"') {
    return false;
  }
  ++pos;
  std::string result;
  bool escaped = false;
  for (; pos < object.size(); ++pos) {
    const char c = object[pos];
    if (escaped) {
      result += c;
      escaped = false;
      continue;
    }
    if (c == '\\') {
      escaped = true;
      continue;
    }
    if (c == '"') {
      *value = result;
      return true;
    }
    result += c;
  }
  return false;
}

// Accepts a number (`1280`, `-16`) or a quoted percentage (`"80%"`).
bool ReadDimension(const std::string& object,
                   const std::string& key,
                   WindowDimension* dimension) {
  size_t pos = ValueStart(object, key);
  if (pos == std::string::npos || pos >= object.size()) {
    return false;
  }
  if (object[pos] == '"') {
    std::string text;
    if (!ReadString(object, key, &text) || text.empty() ||
        text.back() != '%') {
      return false;
    }
    text.pop_back();
    try {
      dimension->kind = WindowDimension::Kind::percent;
      dimension->value = std::stod(text);
      return true;
    } catch (...) {
      return false;
    }
  }

  int number = 0;
  if (!ReadInt(object, key, &number)) {
    return false;
  }
  if (number < 0) {
    // Negative: leave that much space on each side of the work area.
    dimension->kind = WindowDimension::Kind::margin;
    dimension->value = -number;
  } else {
    // Zero means "95% of the work area", see ResolveDimension.
    dimension->kind = WindowDimension::Kind::pixels;
    dimension->value = number;
  }
  return true;
}

int ResolveDimension(const WindowDimension& dimension, int work) {
  double result = 0;
  switch (dimension.kind) {
    case WindowDimension::Kind::pixels:
      result = dimension.value > 0 ? dimension.value : work * kOversizeRatio;
      break;
    case WindowDimension::Kind::percent:
      result = work * dimension.value / 100.0;
      break;
    case WindowDimension::Kind::margin:
      result = work - 2 * dimension.value;
      break;
  }
  const int value = static_cast<int>(std::lround(result));
  return std::max(value, kMinSide);
}

struct WorkArea {
  int left = 0;
  int top = 0;
  int width = 1920;
  int height = 1080;
  double scale = 1.0;
};

WorkArea WorkAreaOf(HMONITOR monitor) {
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) {
    monitor = MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY);
    info.cbSize = sizeof(info);
    GetMonitorInfoW(monitor, &info);
  }
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  WorkArea area;
  area.left = static_cast<int>(std::lround(info.rcWork.left / scale));
  area.top = static_cast<int>(std::lround(info.rcWork.top / scale));
  area.width =
      static_cast<int>(std::lround((info.rcWork.right - info.rcWork.left) /
                                   scale));
  area.height =
      static_cast<int>(std::lround((info.rcWork.bottom - info.rcWork.top) /
                                   scale));
  area.scale = scale;
  return area;
}

bool TryParseInt(const std::string& text, int* value) {
  if (text.empty()) {
    return false;
  }
  size_t index = 0;
  int sign = 1;
  if (text[index] == '-') {
    sign = -1;
    ++index;
  }
  if (index >= text.size()) {
    return false;
  }
  int result = 0;
  for (; index < text.size(); ++index) {
    const char c = text[index];
    if (c < '0' || c > '9') {
      return false;
    }
    result = result * 10 + (c - '0');
  }
  *value = result * sign;
  return true;
}

// Resolves "center", "x,y", "x,center" or "center,y". Negative values are
// margins from the right/bottom edge.
void ResolvePosition(const std::string& spec,
                     int work_width,
                     int work_height,
                     int width,
                     int height,
                     int* x,
                     int* y) {
  int resolved_x = (work_width - width) / 2;
  int resolved_y = (work_height - height) / 2;

  if (!spec.empty() && spec != "center") {
    const size_t comma = spec.find(',');
    if (comma != std::string::npos) {
      const std::string first = spec.substr(0, comma);
      const std::string second = spec.substr(comma + 1);
      int value = 0;
      if (first == "center") {
        // keep the centered value
      } else if (TryParseInt(first, &value)) {
        resolved_x = value < 0 ? work_width + value - width : value;
      }
      if (second == "center") {
        // keep the centered value
      } else if (TryParseInt(second, &value)) {
        resolved_y = value < 0 ? work_height + value - height : value;
      }
    }
  }

  // Keep the window on screen; a window bigger than the work area starts at
  // its top-left corner.
  resolved_x = std::clamp(resolved_x, 0, std::max(0, work_width - width));
  resolved_y = std::clamp(resolved_y, 0, std::max(0, work_height - height));
  *x = resolved_x;
  *y = resolved_y;
}

// The `window_state` / `window` member as written to the settings file.
std::string StateBlock(const WindowGeometry& geometry) {
  std::ostringstream out;
  out << "{\n"
      << "    \"width\": " << geometry.width << ",\n"
      << "    \"height\": " << geometry.height << ",\n"
      << "    \"maximized\": " << (geometry.maximized ? "true" : "false")
      << "\n  }";
  return out.str();
}

std::string MergeObject(const std::string& text,
                        const std::string& key,
                        const std::string& block) {
  size_t begin = 0;
  size_t end = 0;
  if (FindObject(text, key, &begin, &end)) {
    std::string merged = text;
    merged.replace(begin, end - begin, block);
    return merged;
  }

  size_t last = text.size();
  while (last > 0 && IsSpace(text[last - 1])) {
    --last;
  }
  if (last == 0) {
    return "{\n  \"" + key + "\": " + block + "\n}\n";
  }

  const size_t brace = text.rfind('}');
  if (brace == std::string::npos) {
    // Not a JSON object: leave the file untouched.
    return {};
  }

  size_t before = brace;
  while (before > 0 && IsSpace(text[before - 1])) {
    --before;
  }
  const bool empty_object = before > 0 && text[before - 1] == '{';
  const std::string member = "\"" + key + "\": " + block;

  std::string merged = text;
  if (empty_object) {
    merged.insert(brace, "\n  " + member + "\n");
  } else {
    merged.replace(before, brace - before, ",\n  " + member + "\n");
  }
  return merged;
}

bool ReadState(const std::string& text, WindowGeometry* geometry) {
  size_t begin = 0;
  size_t end = 0;
  if (!FindObject(text, kWindowGeometryStateKey, &begin, &end)) {
    return false;
  }
  const std::string block = text.substr(begin, end - begin);
  bool found = false;
  int value = 0;
  if (ReadInt(block, "width", &value) && value > 0) {
    geometry->width = value;
    found = true;
  }
  if (ReadInt(block, "height", &value) && value > 0) {
    geometry->height = value;
    found = true;
  }
  bool maximized = false;
  if (ReadBool(block, "maximized", &maximized)) {
    geometry->maximized = maximized;
    found = true;
  }
  return found;
}

// Shared by startup and "restore default": resolves the config for |monitor|,
// then lays the saved state on top when asked to.
WindowGeometry BuildGeometry(const std::string& settings_path,
                             bool use_saved_state,
                             HMONITOR monitor) {
  const WindowGeometryConfig config =
      LoadWindowGeometryConfig(settings_path);
  const WorkArea area = WorkAreaOf(monitor);
  WindowGeometry geometry =
      ComputeGeometry(config, area.left, area.top, area.width, area.height);

  if (!use_saved_state || !config.remember) {
    return geometry;
  }

  const std::string text = ReadFile(settings_path);
  if (text.empty()) {
    return geometry;
  }

  // Only the size and the maximized flag are restored; the position stays
  // centered, and the oversize rules re-run in case the display shrank.
  WindowGeometry state = geometry;
  if (!ReadState(text, &state)) {
    return geometry;
  }

  int width = state.width;
  int height = state.height;
  if (config.oversize == "keep") {
    // Leave the size alone.
  } else if (config.oversize == "aspect_ratio") {
    const double factor = std::min(
        {1.0, area.width * kOversizeRatio / std::max(width, 1),
         area.height * kOversizeRatio / std::max(height, 1)});
    width = static_cast<int>(std::lround(width * factor));
    height = static_cast<int>(std::lround(height * factor));
  } else {  // "crop"
    // An edge-margin size already leaves the margin on both sides; cropping it
    // again would eat into that margin.
    if (config.width.kind != WindowDimension::Kind::margin) {
      width = std::min(width, area.width - config.oversize_margin);
    }
    if (config.height.kind != WindowDimension::Kind::margin) {
      height = std::min(height, area.height - config.oversize_margin);
    }
  }
  geometry.width = std::max(width, kMinSide);
  geometry.height = std::max(height, kMinSide);
  geometry.maximized = state.maximized;

  int x = 0;
  int y = 0;
  ResolvePosition(config.position, area.width, area.height, geometry.width,
                  geometry.height, &x, &y);
  geometry.x = area.left + x;
  geometry.y = area.top + y;
  return geometry;
}

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_channel;

void RestoreDefaultGeometry(HWND hwnd, const std::string& settings_path) {
  if (hwnd == nullptr) {
    return;
  }

  // A maximized window ignores a new size until its restore rect is active.
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (GetWindowPlacement(hwnd, &placement) &&
      placement.showCmd != SW_SHOWNORMAL) {
    ShowWindow(hwnd, SW_RESTORE);
  }

  const HMONITOR monitor =
      MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  const WindowGeometry geometry =
      BuildGeometry(settings_path, /*use_saved_state=*/false, monitor);
  const double scale = WorkAreaOf(monitor).scale;
  SetWindowPos(hwnd, nullptr,
               static_cast<int>(std::lround(geometry.x * scale)),
               static_cast<int>(std::lround(geometry.y * scale)),
               static_cast<int>(std::lround(geometry.width * scale)),
               static_cast<int>(std::lround(geometry.height * scale)),
               SWP_NOZORDER | SWP_NOACTIVATE);

  DropWindowGeometryState(settings_path);
}

}  // namespace

WindowGeometryConfig LoadWindowGeometryConfig(
    const std::string& settings_path) {
  WindowGeometryConfig config;
  const std::string text = ReadFile(settings_path);
  if (text.empty()) {
    return config;
  }
  size_t begin = 0;
  size_t end = 0;
  if (!FindObject(text, kWindowGeometryConfigKey, &begin, &end)) {
    return config;
  }
  const std::string block = text.substr(begin, end - begin);

  ReadDimension(block, "width", &config.width);
  ReadDimension(block, "height", &config.height);
  ReadString(block, "pos", &config.position);
  ReadBool(block, "maximized", &config.maximized);
  ReadBool(block, "remember", &config.remember);

  int number = 0;
  if (ReadInt(block, "min_width", &number) && number > 0) {
    config.min_width = number;
  }
  if (ReadInt(block, "min_height", &number) && number > 0) {
    config.min_height = number;
  }
  std::string oversize;
  if (ReadString(block, "oversize", &oversize)) {
    config.oversize = oversize;
  }
  if (ReadInt(block, "oversize_margin", &number) && number >= 0) {
    config.oversize_margin = number;
  }
  return config;
}

WindowGeometry ComputeGeometry(const WindowGeometryConfig& config,
                               int work_left,
                               int work_top,
                               int work_width,
                               int work_height) {
  WindowGeometry geometry;
  geometry.maximized = config.maximized;
  int width = ResolveDimension(config.width, work_width);
  int height = ResolveDimension(config.height, work_height);

  if (config.oversize == "keep") {
    // Leave the size alone.
  } else if (config.oversize == "aspect_ratio") {
    const double factor = std::min(
        {1.0, work_width * kOversizeRatio / std::max(width, 1),
         work_height * kOversizeRatio / std::max(height, 1)});
    width = static_cast<int>(std::lround(width * factor));
    height = static_cast<int>(std::lround(height * factor));
  } else {  // "crop"
    // An edge-margin size already leaves the margin on both sides; cropping it
    // again would eat into that margin.
    if (config.width.kind != WindowDimension::Kind::margin) {
      width = std::min(width, work_width - config.oversize_margin);
    }
    if (config.height.kind != WindowDimension::Kind::margin) {
      height = std::min(height, work_height - config.oversize_margin);
    }
  }
  geometry.width = std::max(width, kMinSide);
  geometry.height = std::max(height, kMinSide);

  int x = 0;
  int y = 0;
  ResolvePosition(config.position, work_width, work_height, geometry.width,
                  geometry.height, &x, &y);
  geometry.x = work_left + x;
  geometry.y = work_top + y;
  return geometry;
}

WindowGeometry LoadDefaultGeometry(const std::string& settings_path) {
  return BuildGeometry(settings_path, /*use_saved_state=*/false,
                       MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY));
}

WindowGeometry LoadStartupGeometry(const std::string& settings_path) {
  return BuildGeometry(settings_path, /*use_saved_state=*/true,
                       MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY));
}

void SaveWindowGeometry(HWND hwnd, const std::string& settings_path) {
  if (hwnd == nullptr) {
    return;
  }
  // Writing the file is opt-in: a project that does not ask for it must never
  // get a settings file created behind its back.
  const WindowGeometryConfig config =
      LoadWindowGeometryConfig(settings_path);
  if (!config.remember) {
    return;
  }
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!GetWindowPlacement(hwnd, &placement)) {
    return;
  }

  // rcNormalPosition is the restore rect, so a maximized window still stores
  // the size it would go back to.
  const RECT rect = placement.rcNormalPosition;
  HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;

  WindowGeometry geometry;
  geometry.width = static_cast<int>(std::lround((rect.right - rect.left) /
                                                scale));
  geometry.height = static_cast<int>(std::lround((rect.bottom - rect.top) /
                                                 scale));
  geometry.maximized = placement.showCmd == SW_SHOWMAXIMIZED;

  const std::filesystem::path path(settings_path);
  const std::string text = ReadFile(path);
  const std::string merged =
      MergeObject(text, kWindowGeometryStateKey, StateBlock(geometry));
  if (merged.empty()) {
    return;
  }
  WriteFile(path, merged);
}

void DropWindowGeometryState(const std::string& settings_path) {
  const std::filesystem::path path(settings_path);
  const std::string text = ReadFile(path);
  if (text.empty()) {
    return;
  }
  size_t begin = 0;
  size_t end = 0;
  if (!FindObject(text, kWindowGeometryStateKey, &begin, &end)) {
    return;
  }

  std::string merged = text;
  size_t erase_from = begin;
  size_t erase_to = end;
  // Also swallow a preceding comma (and whitespace) so the object stays valid.
  size_t back = erase_from;
  while (back > 0 && IsSpace(text[back - 1])) {
    --back;
  }
  if (back > 0 && text[back - 1] == ',') {
    erase_from = back - 1;
  } else {
    size_t forward = erase_to;
    while (forward < text.size() && IsSpace(text[forward])) {
      ++forward;
    }
    if (forward < text.size() && text[forward] == ',') {
      erase_to = forward + 1;
    }
  }
  merged.erase(erase_from, erase_to - erase_from);
  WriteFile(path, merged);
}

void RegisterWindowGeometryChannel(flutter::FlutterEngine* engine,
                                   HWND hwnd,
                                   const std::string& settings_path) {
  if (engine == nullptr) {
    return;
  }
  g_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          engine->messenger(), "lkdev/window",
          &flutter::StandardMethodCodec::GetInstance());
  g_channel->SetMethodCallHandler(
      [hwnd, settings_path](
          const flutter::MethodCall<flutter::EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (call.method_name() == "restoreDefaultSize") {
          RestoreDefaultGeometry(hwnd, settings_path);
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}
