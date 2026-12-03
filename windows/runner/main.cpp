#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"
#include "window_geometry.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  const WindowGeometryConfig geometry_config =
      LoadWindowGeometryConfig(kWindowGeometrySettingsPath);
  const WindowGeometry geometry =
      LoadStartupGeometry(kWindowGeometrySettingsPath);
  Win32Window::Point origin(static_cast<unsigned int>(geometry.x),
                            static_cast<unsigned int>(geometry.y));
  Win32Window::Size size(static_cast<unsigned int>(geometry.width),
                         static_cast<unsigned int>(geometry.height));
  window.SetShowMaximized(geometry.maximized);
  window.SetMinSize(geometry_config.min_width, geometry_config.min_height);
  if (!window.Create(L"file_sync_pro", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
