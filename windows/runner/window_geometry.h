#ifndef RUNNER_WINDOW_GEOMETRY_H_
#define RUNNER_WINDOW_GEOMETRY_H_

#include <flutter/flutter_engine.h>
#include <windows.h>

#include <string>

// Settings file, relative to the working directory.
constexpr const char kWindowGeometrySettingsPath[] =
    "data/config/app_settings.json";

// Member holding the defaults, written by the app author (or by the installer).
// This library only reads it.
constexpr const char kWindowGeometryConfigKey[] = "window";

// Member holding the size of the last session, written by this library when
// the window closes. It takes precedence over the defaults at startup.
constexpr const char kWindowGeometryStateKey[] = "window_state";

// One dimension of the window: width or height.
struct WindowDimension {
  enum class Kind {
    pixels,   // `value` is logical pixels (96 DPI).
    percent,  // `value` is a percentage of the monitor work area, e.g. 80.
    margin,   // `value` is the gap from each work-area edge, e.g. 16.
  };

  Kind kind = Kind::pixels;

  // A `pixels` value of 0 means "95% of the work area".
  double value = 0;
};

// The `window` member of the settings file, plus compiled-in fallbacks.
struct WindowGeometryConfig {
  WindowDimension width{WindowDimension::Kind::pixels, 1260};
  WindowDimension height{WindowDimension::Kind::pixels, 940};

  // "center" (default), "x,y", "x,center" or "center,y".
  // A negative x/y means "margin from the right/bottom edge".
  std::string position = "center";

  bool maximized = false;

  // Remember the size and the maximized flag across runs, in `window_state`.
  // Off by default: a project that does not want the runner to write a
  // settings file never gets one. Without it the window opens at the defaults
  // on every launch.
  bool remember = false;

  // Smallest outer size the user can drag the window to, in logical pixels.
  // 0 disables the limit.
  int min_width = 0;
  int min_height = 0;

  // What to do when the window is larger than the work area:
  //   "crop"         - shrink the overflowing dimension(s) (default).
  //   "aspect_ratio" - scale down, keeping the aspect ratio.
  //   "keep"         - leave the size alone (the window hangs off screen).
  std::string oversize = "crop";

  // Gap left by "crop" so the window is not flush with the screen edges.
  int oversize_margin = 16;
};

// Resolved startup geometry, in logical pixels.
struct WindowGeometry {
  int x = 0;
  int y = 0;
  int width = 1260;
  int height = 940;
  bool maximized = false;
};

// Reads the `window` member of |settings_path|. Missing or unreadable values
// keep the defaults above, so a project works before it writes any settings.
WindowGeometryConfig LoadWindowGeometryConfig(const std::string& settings_path);

// Resolves |config| against a work area (logical pixels, taskbar excluded):
// dimensionless size rules, the oversize scheme, then the position.
WindowGeometry ComputeGeometry(const WindowGeometryConfig& config,
                               int work_left,
                               int work_top,
                               int work_width,
                               int work_height);

// Defaults from the settings file, ignoring `window_state`. This is what
// "restore default size" applies.
WindowGeometry LoadDefaultGeometry(const std::string& settings_path);

// Startup geometry of the primary monitor: `window_state` (if any) on top of
// the defaults, clamped and centered.
WindowGeometry LoadStartupGeometry(const std::string& settings_path);

// Saves |hwnd|'s restore size and maximized state into `window_state`, leaving
// every other member of the settings file untouched. Call it from WM_CLOSE.
void SaveWindowGeometry(HWND hwnd, const std::string& settings_path);

// Removes `window_state` so the next launch uses the defaults again.
void DropWindowGeometryState(const std::string& settings_path);

// Registers the `lkdev/window` method channel. Methods:
//   restoreDefaultSize - resizes and re-centers the window, drops the saved
//                        state, and returns null.
// See `window_actions.dart` for the Dart side.
void RegisterWindowGeometryChannel(flutter::FlutterEngine* engine,
                                   HWND hwnd,
                                   const std::string& settings_path);

#endif  // RUNNER_WINDOW_GEOMETRY_H_
