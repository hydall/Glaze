#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <string>

#include "flutter_window.h"
#include "runtime_check.h"
#include "utils.h"

namespace {

void EnableSoftwareWebView() {
  ::SetEnvironmentVariableW(L"GLAZE_WEBVIEW_SOFTWARE_CAPTURE", L"1");

  // The capture device and the WebView2 browser use separate renderers.
  // Set the browser flag before the first WebView2 environment is created.
  const wchar_t key[] = L"WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS";
  const DWORD size = ::GetEnvironmentVariableW(key, nullptr, 0);
  std::wstring arguments(size, L'\0');
  if (size != 0) {
    arguments.resize(::GetEnvironmentVariableW(key, arguments.data(), size));
  }
  arguments += L" --disable-gpu";
  ::SetEnvironmentVariableW(key, arguments.c_str());
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Before Flutter starts: a too-old msvcp140.dll would crash the app later,
  // with nothing on screen to say why.
  if (!CheckVisualCppRuntime()) {
    return EXIT_FAILURE;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  if (GLAZE_DEFAULT_SOFTWARE_WEBVIEW ||
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--software-webview") != command_line_arguments.end()) {
    EnableSoftwareWebView();
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Glaze", origin, size)) {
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
