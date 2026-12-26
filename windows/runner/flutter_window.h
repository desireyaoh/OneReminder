#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

#include "win32_window.h"

// Foreground-only process. The native tray host outlives this window.
class FlutterWindow : public Win32Window {
 public:
  FlutterWindow(const flutter::DartProject& project, HWND host);
  ~FlutterWindow() override;

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT message, WPARAM wparam,
                         LPARAM lparam) noexcept override;

 private:
  void RegisterDesktopChannel();
  void RequestClose(bool quit);
  void Activate(bool alert = false);
  void ClearAlert();
  bool ReceiveAlarms(const COPYDATASTRUCT& packet);

  flutter::DartProject project_;
  HWND host_;
  bool closing_ = false;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<>> desktop_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
