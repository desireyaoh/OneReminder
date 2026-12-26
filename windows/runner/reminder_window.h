#ifndef RUNNER_REMINDER_WINDOW_H_
#define RUNNER_REMINDER_WINDOW_H_

#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <vector>

namespace shike {

constexpr wchar_t kReminderArgument[] = L"--reminder-window";
int RunReminderWindow(HWND main);

// The main UI owns storage and the queue. A short-lived process renders the
// batch so the two Flutter engines never share a graphics context.
class ReminderWindow {
 public:
  ReminderWindow(HWND main, flutter::BinaryMessenger* messenger);
  ~ReminderWindow();

  bool pending() const { return reply_ != nullptr; }
  bool open() const { return process_ != nullptr || pending(); }
  bool Handle(UINT message, WPARAM wparam, LPARAM lparam);
  void Release();

 private:
  using Result = std::unique_ptr<flutter::MethodResult<>>;
  void HandleRequest(const flutter::MethodCall<>& call, Result result);
  void Present();
  void Finish(const char* action);
  void Retry();

  HWND main_;
  HWND window_ = nullptr;
  HANDLE process_ = nullptr;
  HANDLE wait_ = nullptr;
  flutter::MethodChannel<> requests_;
  Result reply_;
  std::unique_ptr<std::vector<uint8_t>> content_;
  int serial_ = 0;
};

}  // namespace shike

#endif  // RUNNER_REMINDER_WINDOW_H_
