#include "reminder_window.h"

#include <flutter/flutter_view_controller.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <algorithm>
#include <cmath>

#include "desktop_protocol.h"

namespace shike {
namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
constexpr wchar_t kClassName[] = L"Shike.Desktop.ReminderWindow";
constexpr char kChannel[] = "shike/reminder";
constexpr UINT kReposition = WM_APP + 1;
constexpr UINT_PTR kRetryTimer = 0x524D;

struct Bounds {
  RECT screen;
  RECT work;
  int dpi;
  int width;
  int max_height;
};

Bounds PrimaryBounds() {
  const HMONITOR monitor = MonitorFromPoint(POINT{}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info{sizeof(info)};
  GetMonitorInfo(monitor, &info);
  const int dpi = static_cast<int>(FlutterDesktopGetDpiForMonitor(monitor));
  const int width = info.rcWork.right - info.rcWork.left;
  const int height = info.rcWork.bottom - info.rcWork.top;
  return {info.rcMonitor, info.rcWork, dpi,
          std::min(width, MulDiv(420, dpi, 96)),
          std::min(height, MulDiv(520, dpi, 96))};
}

void CALLBACK OnExit(void* context, BOOLEAN) {
  PostMessage(static_cast<HWND>(context), kReminderExited, 0, 0);
}

void CALLBACK RetryPresentation(HWND main, UINT, UINT_PTR timer, DWORD) {
  KillTimer(main, timer);
  PostMessage(main, kPresentReminder, 0, 0);
}

class Popup {
 public:
  explicit Popup(HWND main) : main_(main) {}
  ~Popup();
  bool Create();

 private:
  using Result = std::unique_ptr<flutter::MethodResult<>>;
  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT message, WPARAM wparam,
                                     LPARAM lparam);
  void HandleCard(const flutter::MethodCall<>& call, Result result);
  void Choose(UINT message);
  void Position();

  HWND main_;
  HWND window_ = nullptr;
  std::unique_ptr<flutter::FlutterViewController> controller_;
  std::unique_ptr<flutter::MethodChannel<>> card_;
  int serial_ = 0;
  double height_ = 0;
};

}  // namespace

ReminderWindow::ReminderWindow(HWND main, flutter::BinaryMessenger* messenger)
    : main_(main),
      requests_(messenger, kChannel,
                &flutter::StandardMethodCodec::GetInstance()) {
  requests_.SetMethodCallHandler([this](const auto& call, Result result) {
    HandleRequest(call, std::move(result));
  });
}

ReminderWindow::~ReminderWindow() {
  requests_.SetMethodCallHandler(nullptr);
  Release();
}

void ReminderWindow::HandleRequest(const flutter::MethodCall<>& call,
                                   Result result) {
  if (call.method_name() == "show") {
    const auto* data = std::get_if<EncodableMap>(call.arguments());
    const auto key = EncodableValue("serial");
    const auto* serial = data && data->count(key)
                             ? std::get_if<int32_t>(&data->at(key))
                             : nullptr;
    if (!serial || pending()) {
      result->Error("reminder", "Invalid or overlapping reminder");
      return;
    }
    serial_ = *serial;
    // Keep the encoded snapshot until a choice arrives. If the popup exits
    // unexpectedly we can replay it without touching the note or its schedule.
    content_ = flutter::StandardMethodCodec::GetInstance().EncodeMethodCall(
        flutter::MethodCall<>("present",
                              std::make_unique<EncodableValue>(*data)));
    reply_ = std::move(result);
    PostMessage(main_, kPresentReminder, 0, 0);
  } else if (call.method_name() == "refresh") {
    const auto* serial = std::get_if<int32_t>(call.arguments());
    if (serial && *serial == serial_) {
      Finish("refresh");
    }
    result->Success();
  } else if (call.method_name() == "idle") {
    PostMessage(main_, kRemindersIdle, 0, 0);
    result->Success();
  } else {
    result->NotImplemented();
  }
}

bool ReminderWindow::Handle(UINT message, WPARAM wparam, LPARAM lparam) {
  const HWND sender = reinterpret_cast<HWND>(wparam);
  switch (message) {
    case kPresentReminder:
      if (pending()) {
        Present();
      }
      return true;
    case kReminderExited:
      if (process_ && WaitForSingleObject(process_, 0) == WAIT_OBJECT_0) {
        Retry();
      }
      return true;
    case kAttachReminder:
      if (!process_ || Owner(sender) != GetProcessId(process_)) {
        return false;
      }
      window_ = sender;
      PostMessage(main_, kPresentReminder, 0, 0);
      return true;
  }
  // A delayed click from the previous card must not affect its successor.
  if (sender != window_ || !sender || lparam != serial_) {
    return false;
  }
  if (message == kCompleteReminder) {
    Finish("done");
  } else if (message == kSnoozeReminder) {
    Finish("snooze");
  } else if (message == kDismissReminder) {
    Finish("dismiss");
  }
  return true;
}

void ReminderWindow::Present() {
  if (!process_) {
    PROCESS_INFORMATION info{};
    if (!StartSibling(L"shike_ui.exe", kReminderArgument, &info)) {
      Retry();
      return;
    }
    CloseHandle(info.hThread);
    process_ = info.hProcess;
    if (!RegisterWaitForSingleObject(&wait_, process_, OnExit, main_, INFINITE,
                                     WT_EXECUTEONLYONCE)) {
      Retry();
    }
    return;
  }
  if (window_) {
    COPYDATASTRUCT copy{static_cast<ULONG_PTR>(serial_),
                        static_cast<DWORD>(content_->size()), content_->data()};
    if (!Request(window_, WM_COPYDATA, reinterpret_cast<WPARAM>(main_),
                 reinterpret_cast<LPARAM>(&copy))) {
      Retry();
    }
  }
}

void ReminderWindow::Finish(const char* action) {
  if (pending()) {
    content_.reset();
    auto reply = std::move(reply_);
    reply->Success(EncodableValue(action));
  }
}

void ReminderWindow::Retry() {
  Release();
  if (pending()) {
    SetTimer(main_, kRetryTimer, 2000, RetryPresentation);
  }
}

void ReminderWindow::Release() {
  KillTimer(main_, kRetryTimer);
  if (wait_) {
    UnregisterWaitEx(wait_, INVALID_HANDLE_VALUE);
    wait_ = nullptr;
  }
  if (process_) {
    if (window_ && Owner(window_) == GetProcessId(process_)) {
      PostMessage(window_, kExit, reinterpret_cast<WPARAM>(main_), 0);
    }
    window_ = nullptr;
    CloseHandle(process_);
    process_ = nullptr;
  }
}

int RunReminderWindow(HWND main) {
  if (!main) {
    return EXIT_FAILURE;
  }
  HANDLE parent = OpenProcess(SYNCHRONIZE, FALSE, Owner(main));
  if (!parent) {
    return EXIT_FAILURE;
  }
  Popup popup(main);
  if (!popup.Create()) {
    CloseHandle(parent);
    return EXIT_FAILURE;
  }
  // A crash or exit of the main UI must never strand a topmost window.
  bool running = true;
  while (running && MsgWaitForMultipleObjectsEx(
                        1, &parent, INFINITE, QS_ALLINPUT,
                        MWMO_INPUTAVAILABLE) == WAIT_OBJECT_0 + 1) {
    MSG msg;
    while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
      if (msg.message == WM_QUIT) {
        running = false;
        break;
      }
      TranslateMessage(&msg);
      DispatchMessage(&msg);
    }
  }
  CloseHandle(parent);
  return EXIT_SUCCESS;
}

namespace {

Popup::~Popup() {
  if (card_) {
    card_->SetMethodCallHandler(nullptr);
  }
  controller_.reset();
  if (window_) {
    DestroyWindow(window_);
  }
}

bool Popup::Create() {
  const HINSTANCE instance = GetModuleHandle(nullptr);
  WNDCLASS wc{};
  wc.lpfnWndProc = WindowProc;
  wc.hInstance = instance;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  wc.lpszClassName = kClassName;
  wc.style = CS_DROPSHADOW;
  if (!RegisterClass(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    return false;
  }
  const auto bounds = PrimaryBounds();
  window_ = CreateWindowEx(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
                           kClassName, L"到点提醒", WS_POPUP | WS_CLIPCHILDREN,
                           bounds.work.left, bounds.work.top, bounds.width,
                           bounds.max_height, nullptr, nullptr, instance, this);
  if (!window_) {
    return false;
  }

  flutter::DartProject project(L"data");
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  project.set_dart_entrypoint("reminderMain");
  controller_ = std::make_unique<flutter::FlutterViewController>(
      bounds.width, bounds.max_height, project);
  if (!controller_->engine() || !controller_->view()) {
    return false;
  }
  const HWND child = controller_->view()->GetNativeWindow();
  SetParent(child, window_);
  SetWindowPos(child, nullptr, 0, 0, bounds.width, bounds.max_height,
               SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW);
  card_ = std::make_unique<flutter::MethodChannel<>>(
      controller_->engine()->messenger(), kChannel,
      &flutter::StandardMethodCodec::GetInstance());
  card_->SetMethodCallHandler([this](const auto& call, Result result) {
    HandleCard(call, std::move(result));
  });
  return true;
}

void Popup::HandleCard(const flutter::MethodCall<>& call, Result result) {
  if (call.method_name() == "ready") {
    result->Success();
    if (!Request(main_, kAttachReminder, reinterpret_cast<WPARAM>(window_),
                 0)) {
      PostQuitMessage(0);
    }
    return;
  }
  const auto* args = std::get_if<EncodableList>(call.arguments());
  const auto* serial = args && args->size() == 2
                           ? std::get_if<int32_t>(&args->front())
                           : nullptr;
  if (!serial || *serial != serial_) {
    // A double click on the previous card must not affect the next one.
    result->Success();
    return;
  }
  if (call.method_name() == "fit") {
    if (const auto* height = std::get_if<double>(&args->back())) {
      height_ = *height;
      controller_->engine()->SetNextFrameCallback([this, id = *serial]() {
        if (serial_ == id) {
          Position();
        }
      });
      controller_->ForceRedraw();
    }
  } else if (call.method_name() == "action") {
    if (const auto* action = std::get_if<std::string>(&args->back())) {
      if (*action == "done") {
        Choose(kCompleteReminder);
      } else if (*action == "snooze") {
        Choose(kSnoozeReminder);
      } else if (*action == "dismiss") {
        Choose(kDismissReminder);
      }
    }
  }
  result->Success();
}

void Popup::Choose(UINT message) {
  if (serial_) {
    PostMessage(main_, message, reinterpret_cast<WPARAM>(window_), serial_);
    serial_ = 0;
  }
}

void Popup::Position() {
  const auto bounds = PrimaryBounds();
  const int width = bounds.width;
  const int height =
      std::min(bounds.max_height,
               static_cast<int>(std::ceil(height_ * bounds.dpi / 96)));
  // The Flutter child lays out at the available height. Only the enclosing
  // top-level window is clipped to the actual content height.
  SetWindowPos(controller_->view()->GetNativeWindow(), nullptr, 0, 0,
               bounds.width, bounds.max_height, SWP_NOZORDER | SWP_NOACTIVATE);
  const auto& screen = bounds.screen;
  const auto& work = bounds.work;
  const int left = std::clamp((screen.left + screen.right - width) / 2,
                              work.left, work.right - width);
  const int top = std::clamp((screen.top + screen.bottom - height) / 2,
                             work.top, work.bottom - height);
  const int corner = MulDiv(40, bounds.dpi, 96);
  HRGN region = CreateRoundRectRgn(0, 0, width + 1, height + 1, corner, corner);
  if (region && !SetWindowRgn(window_, region, FALSE)) {
    DeleteObject(region);
  }
  SetWindowPos(window_, HWND_TOPMOST, left, top, width, height,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
}

LRESULT CALLBACK Popup::WindowProc(HWND hwnd, UINT message, WPARAM wparam,
                                   LPARAM lparam) {
  if (message == WM_NCCREATE) {
    const auto* create = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(hwnd, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  }
  auto* self = reinterpret_cast<Popup*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  if (self) {
    switch (message) {
      case WM_MOUSEACTIVATE:
        return MA_NOACTIVATE;
      case WM_COPYDATA: {
        if (reinterpret_cast<HWND>(wparam) != self->main_ || !lparam ||
            !self->card_) {
          return FALSE;
        }
        const auto* copy = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
        if (!copy->lpData || !copy->cbData || !copy->dwData) {
          return FALSE;
        }
        self->serial_ = static_cast<int>(copy->dwData);
        self->controller_->engine()->messenger()->Send(
            kChannel, static_cast<const uint8_t*>(copy->lpData), copy->cbData);
        return TRUE;
      }
      case kExit:
        if (reinterpret_cast<HWND>(wparam) == self->main_) {
          PostQuitMessage(0);
        }
        return 0;
      case WM_CLOSE:
        self->Choose(kDismissReminder);
        return 0;
      case WM_DISPLAYCHANGE:
      case WM_DPICHANGED:
      case WM_SETTINGCHANGE:
        PostMessage(hwnd, kReposition, 0, 0);
        break;
      case kReposition:
        if (self->serial_ && self->height_ > 0) {
          self->Position();
        }
        return 0;
    }
    if (self->controller_) {
      const auto result = self->controller_->HandleTopLevelWindowProc(
          hwnd, message, wparam, lparam);
      if (result) {
        return *result;
      }
    }
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}

}  // namespace
}  // namespace shike
