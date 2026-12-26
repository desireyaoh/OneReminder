#include <flutter/dart_project.h>
#include <flutter_windows.h>
#include <windows.h>

#include "desktop_protocol.h"
#include "flutter_window.h"
#include "reminder_window.h"
#include "utils.h"

namespace {

int RunApplication(HWND host) {
  flutter::DartProject project(L"data");
  // Skia uses smaller backing stores when resizing high-DPI windows.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  project.set_dart_entrypoint_arguments(GetCommandLineArguments());

  FlutterWindow window(project, host);
  // Use the compact layout on high-DPI displays without scaling the content.
  const auto primary = MonitorFromPoint(POINT{}, MONITOR_DEFAULTTOPRIMARY);
  const auto initial = FlutterDesktopGetDpiForMonitor(primary) >= 168
                           ? Win32Window::Size(960, 660)
                           : Win32Window::Size(1140, 760);
  if (!window.Create(shike::kTitle, initial, {760, 530})) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  MSG msg;
  while (GetMessage(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessage(&msg);
  }
  return EXIT_SUCCESS;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  if (wcscmp(command_line, shike::kReminderArgument) == 0) {
    const HRESULT com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    const int result = shike::RunReminderWindow(
        FindWindow(Win32Window::kWindowClassName, nullptr));
    if (SUCCEEDED(com)) {
      CoUninitialize();
    }
    return result;
  }
  HWND host = FindWindow(shike::kHostClass, nullptr);
  // Launching the UI executable directly must not create a second writer.
  if (!host || !shike::Request(host, shike::kAttachUi, 0, GetCurrentProcessId())) {
    PROCESS_INFORMATION info{};
    if (!shike::StartSibling(L"shike.exe", command_line, &info)) {
      return EXIT_FAILURE;
    }
    CloseHandle(info.hThread);
    CloseHandle(info.hProcess);
    return EXIT_SUCCESS;
  }
  if (!AttachConsole(ATTACH_PARENT_PROCESS) && IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }
  const HRESULT com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const int result = RunApplication(host);
  if (SUCCEEDED(com)) {
    CoUninitialize();
  }
  return result;
}
