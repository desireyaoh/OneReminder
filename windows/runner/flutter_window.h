#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

#include "reminder_window.h"
#include "speech.h"
#include "win32_window.h"

// The tray host may start this process just to handle a reminder.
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
  void Activate();
  bool ReceiveAlarms(const COPYDATASTRUCT& packet);

  flutter::DartProject project_;
  HWND host_;
  bool closing_ = false;
  bool closing_hidden_ = false;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<>> desktop_channel_;
  std::unique_ptr<shike::ReminderWindow> reminders_;
  std::unique_ptr<shike::Speech> speech_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
