#include "flutter_window.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <variant>

#include "alarm_codec.h"
#include "desktop_protocol.h"
#include "flutter/generated_plugin_registrant.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableValue;
using Reply = flutter::MethodResultFunctions<>;
constexpr UINT_PTR kAlertTimer = 101;
constexpr UINT kPositionFlags = SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE;

bool Accepted(const EncodableValue* value) {
  const auto* accepted = std::get_if<bool>(value);
  return accepted && *accepted;
}

std::optional<int64_t> ReadTime(const EncodableValue& value) {
  if (const auto* int_value = std::get_if<int32_t>(&value)) {
    return *int_value;
  }
  if (const auto* long_value = std::get_if<int64_t>(&value)) {
    return *long_value;
  }
  return std::nullopt;
}

bool SyncSchedule(HWND window, HWND host, const EncodableValue* arguments) {
  const auto* rows = std::get_if<EncodableList>(arguments);
  if (!rows) {
    return false;
  }
  std::vector<shike::Alarm> alarms;
  alarms.reserve(rows->size());
  for (const auto& item : *rows) {
    const auto* row = std::get_if<EncodableList>(&item);
    if (!row || row->size() != 4) {
      return false;
    }
    const auto* id = std::get_if<std::string>(&row->at(0));
    const auto due = ReadTime(row->at(1));
    const auto anchor = ReadTime(row->at(2));
    const auto* period = std::get_if<int32_t>(&row->at(3));
    if (!id || !due || !anchor || !period) {
      return false;
    }
    alarms.push_back({*id, *due, *anchor, *period});
  }
  return shike::SendAlarms(window, host, 0, shike::EncodeAlarms(alarms));
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, HWND host)
    : project_(project), host_(host) {}

FlutterWindow::~FlutterWindow() = default;

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate() ||
      !shike::Request(host_, shike::kAttachUi,
                      reinterpret_cast<WPARAM>(GetHandle()),
                      GetCurrentProcessId())) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  RegisterDesktopChannel();
  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    Show();
    PostMessage(host_, shike::kReady, reinterpret_cast<WPARAM>(GetHandle()), 0);
  });
  flutter_controller_->ForceRedraw();
  return true;
}

void FlutterWindow::OnDestroy() {
  if (desktop_channel_) {
    desktop_channel_->SetMethodCallHandler(nullptr);
    desktop_channel_.reset();
  }
  flutter_controller_.reset();
  Win32Window::OnDestroy();
}

void FlutterWindow::RegisterDesktopChannel() {
  desktop_channel_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(), "shike/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  desktop_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<>& call,
             std::unique_ptr<flutter::MethodResult<>> result) {
        if (call.method_name() == "version") {
          result->Success(EncodableValue(std::string(FLUTTER_VERSION)));
        } else if (call.method_name() == "appearance") {
          const auto* mode = std::get_if<std::string>(call.arguments());
          if (!mode || (*mode != "light" && *mode != "dark" && *mode != "system")) {
            result->Error("appearance", "Invalid appearance");
            return;
          }
          SetDarkMode(*mode == "system" ? std::nullopt
                                        : std::optional<bool>(*mode == "dark"));
          result->Success();
        } else if (call.method_name() == "alert") {
          Activate(true);
          const auto* sound = std::get_if<bool>(call.arguments());
          if (sound && *sound) {
            MessageBeep(MB_ICONINFORMATION);
          }
          result->Success();
        } else if (call.method_name() == "syncReminders") {
          result->Success(EncodableValue(
              SyncSchedule(GetHandle(), host_, call.arguments())));
        } else if (call.method_name() == "trayReady") {
          result->Success(EncodableValue(shike::Request(
              host_, shike::kTrayReady, reinterpret_cast<WPARAM>(GetHandle()), 0)));
        } else if (call.method_name() == "exit") {
          result->Success();
          PostMessage(GetHandle(), shike::kExit, 0, 0);
        } else {
          result->NotImplemented();
        }
      });
}

bool FlutterWindow::ReceiveAlarms(const COPYDATASTRUCT& packet) {
  std::vector<shike::Alarm> alarms;
  if (closing_ || !desktop_channel_ || !packet.dwData ||
      !shike::DecodeAlarms(packet.lpData, packet.cbData, &alarms)) {
    return false;
  }
  EncodableList events;
  for (const auto& alarm : alarms) {
    events.emplace_back(EncodableList{EncodableValue(alarm.id),
                                      EncodableValue(alarm.due_ms)});
  }
  // Acknowledge only once Dart has taken responsibility for the batch.
  desktop_channel_->InvokeMethod(
      "remindersDue", std::make_unique<EncodableValue>(std::move(events)),
      std::make_unique<Reply>(
          [this, token = packet.dwData](const EncodableValue* value) {
            if (Accepted(value)) {
              PostMessage(host_, shike::kDelivered,
                          reinterpret_cast<WPARAM>(GetHandle()), token);
            }
          },
          nullptr, nullptr));
  return true;
}

void FlutterWindow::RequestClose(bool quit) {
  if (closing_ || !desktop_channel_) {
    return;
  }
  closing_ = true;
  bool exit = quit || !IsWindow(host_);
  if (!exit) {
    DWORD_PTR ready = 0;
    if (!SendMessageTimeout(host_, shike::kTrayReady,
                            reinterpret_cast<WPARAM>(GetHandle()), 0,
                            SMTO_ABORTIFHUNG | SMTO_BLOCK, 3000, &ready)) {
      closing_ = false;
      MessageBox(GetHandle(), L"后台暂时没有响应，请稍后再收起窗口。",
                 shike::kTitle, MB_OK | MB_ICONWARNING);
      return;
    }
    exit = ready == 0;
  }
  auto cancel = [this]() { closing_ = false; };
  desktop_channel_->InvokeMethod(
      "prepareForTray", std::make_unique<EncodableValue>(exit),
      std::make_unique<Reply>(
          [this, exit](const EncodableValue* value) {
            if (Accepted(value)) {
              // Never destroy the engine from inside its reply callback.
              PostMessage(GetHandle(), shike::kFinishClose, exit, 0);
            } else {
              closing_ = false;
            }
          },
          [cancel](const auto&, const auto&, const auto*) { cancel(); },
          cancel));
}

void FlutterWindow::Activate(bool alert) {
  HWND hwnd = GetHandle();
  if (IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  } else if (!IsWindowVisible(hwnd)) {
    ShowWindow(hwnd, SW_SHOW);
  }
  SetForegroundWindow(hwnd);

  // Windows may prevent a background app from taking focus. Briefly raise the
  // reminder above other windows without permanently pinning it there.
  if (alert) {
    SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, kPositionFlags);
    if (!SetTimer(hwnd, kAlertTimer, 1800, nullptr)) {
      ClearAlert();
    }
  }
  if (GetForegroundWindow() != hwnd) {
    FLASHWINFO flash{sizeof(FLASHWINFO), hwnd, FLASHW_TRAY, 4, 0};
    FlashWindowEx(&flash);
  }
}

void FlutterWindow::ClearAlert() {
  HWND hwnd = GetHandle();
  KillTimer(hwnd, kAlertTimer);
  SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0, kPositionFlags);
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  switch (message) {
    case WM_CLOSE:
    case shike::kExit:
      if (message == shike::kExit) {
        Activate();
      }
      RequestClose(message == shike::kExit);
      return 0;
    case shike::kFinishClose:
      if (closing_ &&
          (!IsWindow(host_) ||
           shike::Request(host_, shike::kClosing,
                          reinterpret_cast<WPARAM>(hwnd), wparam))) {
        DestroyWindow(hwnd);
      } else {
        closing_ = false;
      }
      return 0;
    case shike::kActivate:
    case shike::kNewNote:
      Activate();
      if (message == shike::kNewNote && desktop_channel_) {
        desktop_channel_->InvokeMethod("newNote", nullptr);
      }
      return 0;
    case shike::kRefreshReminders:
      if (desktop_channel_) {
        desktop_channel_->InvokeMethod("refreshReminders", nullptr);
      }
      return 0;
    case WM_COPYDATA:
      return reinterpret_cast<HWND>(wparam) == host_ && lparam &&
             ReceiveAlarms(*reinterpret_cast<COPYDATASTRUCT*>(lparam));
    case WM_TIMER:
      if (wparam == kAlertTimer) {
        ClearAlert();
        return 0;
      }
      break;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
