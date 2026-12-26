#include "flutter_window.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <variant>

#include "ai_credentials.h"
#include "alarm_codec.h"
#include "desktop_protocol.h"
#include "flutter/generated_plugin_registrant.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableValue;
using Reply = flutter::MethodResultFunctions<>;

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

  // Do not allow the navigator's initial focus request to activate a hidden
  // window during a background launch. Activate enables it on explicit open.
  EnableWindow(GetHandle(), FALSE);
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
  speech_ = std::make_unique<shike::Speech>(
      flutter_controller_->engine()->messenger());
  reminders_ = std::make_unique<shike::ReminderWindow>(
      GetHandle(), flutter_controller_->engine()->messenger());
  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    // Only an explicit open request from the tray may show this window.
    PostMessage(host_, shike::kReady, reinterpret_cast<WPARAM>(GetHandle()), 0);
  });
  flutter_controller_->ForceRedraw();
  return true;
}

void FlutterWindow::OnDestroy() {
  speech_.reset();
  reminders_.reset();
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
        } else if (call.method_name() == "readAiSettings" ||
                   call.method_name() == "writeAiSettings") {
          shike::HandleAiCredentials(call, result.get());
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
  closing_hidden_ = !IsWindowVisible(GetHandle());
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
  // A hidden UI was either started for this batch or already confirmed its
  // close. Flush the last save without opening a second, invisible dialog.
  desktop_channel_->InvokeMethod(
      closing_hidden_ ? "finishReminders" : "prepareForTray",
      std::make_unique<EncodableValue>(exit),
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

void FlutterWindow::Activate() {
  HWND hwnd = GetHandle();
  EnableWindow(hwnd, TRUE);
  if (IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  } else if (!IsWindowVisible(hwnd)) {
    ShowWindow(hwnd, SW_SHOW);
  }
  SetForegroundWindow(hwnd);

  if (GetForegroundWindow() != hwnd) {
    FLASHWINFO flash{sizeof(FLASHWINFO), hwnd, FLASHW_TRAY, 4, 0};
    FlashWindowEx(&flash);
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  switch (message) {
    case WM_CLOSE:
    case shike::kExit:
      if (message == shike::kExit && IsWindowVisible(hwnd)) {
        Activate();
      }
      RequestClose(message == shike::kExit);
      return 0;
    case shike::kFinishClose:
      if (closing_hidden_ && IsWindowVisible(hwnd)) {
        // The user reopened the main window while the final sync was in flight.
        closing_ = false;
        return 0;
      }
      if (!wparam && reminders_ && reminders_->open()) {
        ShowWindow(hwnd, SW_HIDE);
        closing_ = false;
        return 0;
      }
      if (closing_ &&
          (!IsWindow(host_) ||
           shike::Request(host_, shike::kClosing,
                          reinterpret_cast<WPARAM>(hwnd), wparam))) {
        DestroyWindow(hwnd);
      } else {
        closing_ = false;
      }
      return 0;
    case shike::kPresentReminder:
    case shike::kAttachReminder:
    case shike::kDismissReminder:
    case shike::kSnoozeReminder:
    case shike::kCompleteReminder:
    case shike::kReminderExited:
      return reminders_ && reminders_->Handle(message, wparam, lparam);
    case shike::kRemindersIdle:
      if (reinterpret_cast<HWND>(wparam) == host_ && reminders_ &&
          reminders_->open()) {
        // Only Dart knows when the current card and its queued siblings finish.
        return 0;
      }
      if (reminders_ && !reminders_->pending()) {
        reminders_->Release();
        if (!IsWindowVisible(hwnd)) {
          RequestClose(false);
        }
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
