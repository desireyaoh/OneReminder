#include <windows.h>
#include <shellapi.h>

#include <algorithm>
#include <chrono>
#include <map>
#include <string>

#include "alarm_codec.h"
#include "desktop_protocol.h"
#include "reminder_schedule.h"
#include "resource.h"

namespace shike {
namespace {

constexpr UINT_PTR kAlarmTimer = 1;
constexpr UINT_PTR kTrayRetryTimer = 2;
constexpr UINT_PTR kDeliveryTimer = 3;
enum TrayCommand { kOpen = 1, kCreate, kQuit };

int64_t Now() {
  using namespace std::chrono;
  return duration_cast<milliseconds>(system_clock::now().time_since_epoch())
      .count();
}

class TrayHost {
 public:
  int Run(HINSTANCE instance, const wchar_t* arguments);

 private:
  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam,
                                     LPARAM lparam);
  LRESULT Handle(UINT message, WPARAM wparam, LPARAM lparam);
  bool EnsureTrayIcon();
  void OpenTrayMenu();
  bool Launch(bool show_main, const wchar_t* arguments = L"");
  void Open(bool create = false);
  void Exit();
  void ChildExited();
  bool IsUi(HWND window) const;
  bool ReplaceSchedule(const COPYDATASTRUCT& packet);
  void Pump();

  HWND window_ = nullptr;
  NOTIFYICONDATA tray_icon_{};
  UINT taskbar_created_ = 0;
  bool tray_ready_ = false;

  HANDLE process_ = nullptr;
  DWORD pid_ = 0;
  HWND ui_ = nullptr;
  bool ready_ = false;
  bool show_main_ = false;
  bool synced_ = false;
  bool closing_ = false;
  bool quitting_ = false;
  bool reopen_ = false;
  bool create_ = false;
  bool exit_requested_ = false;

  ReminderSchedule schedule_;
  std::map<std::string, Alarm> pending_;
  std::vector<Alarm> sending_;
  UINT token_ = 0;
};

int TrayHost::Run(HINSTANCE instance, const wchar_t* arguments) {
  WNDCLASS wc{};
  wc.lpfnWndProc = WindowProc;
  wc.hInstance = instance;
  wc.lpszClassName = kHostClass;
  // A hidden top-level window receives time, power and Explorer broadcasts.
  if (!RegisterClass(&wc) ||
      !CreateWindowEx(WS_EX_TOOLWINDOW, kHostClass, kTitle, WS_POPUP,
                      0, 0, 0, 0, nullptr, nullptr, instance, this)) {
    return EXIT_FAILURE;
  }
  taskbar_created_ = RegisterWindowMessage(L"TaskbarCreated");
  tray_icon_.cbSize = sizeof(tray_icon_);
  tray_icon_.hWnd = window_;
  tray_icon_.uID = 1;
  tray_icon_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  tray_icon_.uCallbackMessage = kTrayEvent;
  tray_icon_.hIcon = LoadIcon(instance, MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_icon_.szTip, kTitle);
  EnsureTrayIcon();
  if (!Launch(true, arguments)) {
    DestroyWindow(window_);
    return EXIT_FAILURE;
  }

  // No idle polling. Wait for a native timer, a message or process teardown.
  for (;;) {
    const DWORD status = MsgWaitForMultipleObjectsEx(
        process_ ? 1 : 0, process_ ? &process_ : nullptr, INFINITE, QS_ALLINPUT,
        MWMO_INPUTAVAILABLE);
    if (status == WAIT_FAILED) {
      DestroyWindow(window_);
      return EXIT_FAILURE;
    }
    if (process_ && status == WAIT_OBJECT_0) {
      ChildExited();
    }
    MSG msg;
    while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
      if (msg.message == WM_QUIT) {
        return EXIT_SUCCESS;
      }
      TranslateMessage(&msg);
      DispatchMessage(&msg);
    }
  }
}

bool TrayHost::Launch(bool show_main, const wchar_t* arguments) {
  PROCESS_INFORMATION info{};
  if (!StartSibling(L"shike_ui.exe", arguments, &info)) {
    MessageBox(window_, L"无法打开ONE提醒界面，请检查安装目录是否完整。", kTitle,
               MB_OK | MB_ICONERROR);
    return false;
  }
  CloseHandle(info.hThread);
  process_ = info.hProcess;
  pid_ = info.dwProcessId;
  show_main_ = show_main;
  if (show_main) {
    AllowSetForegroundWindow(pid_);
  }
  return true;
}

void TrayHost::Open(bool create) {
  create_ |= create;
  show_main_ = true;
  if (!process_) {
    Launch(true);
  } else if (closing_) {
    reopen_ = true;
  } else if (ready_) {
    AllowSetForegroundWindow(pid_);
    PostMessage(ui_, create_ ? kNewNote : kActivate, 0, 0);
    create_ = false;
  }
}

void TrayHost::Exit() {
  if (!process_) {
    DestroyWindow(window_);
  } else if (closing_) {
    quitting_ = true;
  } else if (ready_) {
    AllowSetForegroundWindow(pid_);
    PostMessage(ui_, kExit, 0, 0);
  } else {
    exit_requested_ = true;
  }
}

void TrayHost::ChildExited() {
  CloseHandle(process_);
  process_ = nullptr;
  pid_ = 0;
  ui_ = nullptr;
  ready_ = false;
  synced_ = false;
  const bool unexpected = !closing_;
  closing_ = false;
  sending_.clear();
  KillTimer(window_, kDeliveryTimer);
  if (quitting_ || exit_requested_) {
    DestroyWindow(window_);
  } else if (unexpected) {
    // Avoid a launch loop if the UI cannot start.
    MessageBox(window_, L"ONE提醒界面意外退出，请重新打开以检查提醒。", kTitle,
               MB_OK | MB_ICONWARNING);
    if (!tray_ready_) {
      DestroyWindow(window_);
    }
  } else if (reopen_ || !pending_.empty()) {
    const bool show_main = reopen_;
    reopen_ = false;
    Launch(show_main);
  }
}

bool TrayHost::IsUi(HWND window) const {
  return window && window == ui_ && Owner(window) == pid_;
}

bool TrayHost::ReplaceSchedule(const COPYDATASTRUCT& packet) {
  std::vector<Alarm> alarms;
  if (packet.dwData || !DecodeAlarms(packet.lpData, packet.cbData, &alarms)) {
    return false;
  }
  schedule_.Replace(alarms);
  // An edit, snooze or deletion can overtake a notification in flight.
  if (!pending_.empty()) {
    std::map<std::string, Alarm> valid;
    for (const auto& alarm : alarms) {
      const auto it = pending_.find(alarm.id);
      if (it != pending_.end() && it->second.due_ms == alarm.due_ms) {
        valid.emplace(alarm.id, alarm);
      }
    }
    pending_.swap(valid);
  }
  synced_ = true;
  PostMessage(window_, kPump, 0, 0);
  return true;
}

void TrayHost::Pump() {
  KillTimer(window_, kAlarmTimer);
  const auto now = Now();
  for (const auto& alarm : schedule_.TakeDue(now)) {
    pending_.insert_or_assign(alarm.id, alarm);
  }
  if (const auto next = schedule_.Next()) {
    const auto delay = std::clamp<int64_t>(*next - Now(), 1, USER_TIMER_MAXIMUM);
    SetTimer(window_, kAlarmTimer, static_cast<UINT>(delay), nullptr);
  }

  if (closing_ || !sending_.empty()) {
    return;
  }
  if (pending_.empty()) {
    // A reload can retire a stale deadline before it reaches the queue.
    if (ready_ && synced_ && !show_main_) {
      PostMessage(ui_, kRemindersIdle, reinterpret_cast<WPARAM>(window_), 0);
    }
    return;
  }
  if (!process_) {
    // A timer needs the data owner, not a visible main window.
    Launch(false);
    return;
  }
  if (!synced_ || !ready_) {
    return;
  }
  for (const auto& item : pending_) {
    sending_.push_back(item.second);
  }
  if (++token_ == 0) {
    ++token_;
  }
  // Keep ownership until Dart confirms delivery, including across a cold start.
  SetTimer(window_, kDeliveryTimer, 5000, nullptr);
  SendAlarms(window_, ui_, token_, EncodeAlarms(sending_));
}

bool TrayHost::EnsureTrayIcon() {
  // A restart of Explorer may remove the icon while the app is running.
  if (tray_ready_ && Shell_NotifyIconW(NIM_MODIFY, &tray_icon_)) {
    return true;
  }
  tray_ready_ = Shell_NotifyIconW(NIM_ADD, &tray_icon_) ||
                Shell_NotifyIconW(NIM_MODIFY, &tray_icon_);
  if (tray_ready_) {
    tray_icon_.uVersion = NOTIFYICON_VERSION_4;
    Shell_NotifyIconW(NIM_SETVERSION, &tray_icon_);
    KillTimer(window_, kTrayRetryTimer);
  } else {
    SetTimer(window_, kTrayRetryTimer, 3000, nullptr);
  }
  return tray_ready_;
}

void TrayHost::OpenTrayMenu() {
  HMENU menu = CreatePopupMenu();
  if (!menu) {
    Open();
    return;
  }
  AppendMenu(menu, MF_STRING, kOpen, L"打开ONE提醒");
  AppendMenu(menu, MF_STRING, kCreate, L"新建事项");
  AppendMenu(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenu(menu, MF_STRING, kQuit, L"退出");
  SetMenuDefaultItem(menu, kOpen, FALSE);
  POINT cursor{};
  GetCursorPos(&cursor);
  HWND hwnd = window_;
  SetForegroundWindow(hwnd);
  const int command = TrackPopupMenu(
      menu, TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY, cursor.x, cursor.y,
      0, hwnd, nullptr);
  PostMessage(hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);
  if (command == kQuit) {
    PostMessage(hwnd, kExit, 0, 0);
  } else if (command == kOpen || command == kCreate) {
    Open(command == kCreate);
  }
}

LRESULT CALLBACK TrayHost::WindowProc(HWND window, UINT message, WPARAM wparam,
                                      LPARAM lparam) {
  auto* host = reinterpret_cast<TrayHost*>(GetWindowLongPtr(window, GWLP_USERDATA));
  if (message == WM_NCCREATE) {
    auto* data = reinterpret_cast<CREATESTRUCT*>(lparam);
    host = static_cast<TrayHost*>(data->lpCreateParams);
    host->window_ = window;
    SetWindowLongPtr(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(host));
  }
  return host ? host->Handle(message, wparam, lparam)
              : DefWindowProc(window, message, wparam, lparam);
}

LRESULT TrayHost::Handle(UINT message, WPARAM wparam, LPARAM lparam) {
  HWND sender = reinterpret_cast<HWND>(wparam);
  if (taskbar_created_ && message == taskbar_created_) {
    tray_ready_ = false;
    EnsureTrayIcon();
    return 0;
  }
  switch (message) {
    case kAttachUi:
      if (!process_ || static_cast<DWORD>(lparam) != pid_ ||
          (sender && Owner(sender) != pid_)) {
        return FALSE;
      }
      if (sender) {
        ui_ = sender;
      }
      return TRUE;
    case kReady:
      if (IsUi(sender)) {
        ready_ = true;
        if (exit_requested_) {
          exit_requested_ = false;
          Exit();
        } else if (show_main_) {
          Open();
        }
        PostMessage(window_, kPump, 0, 0);
      }
      return 0;
    case kTrayReady:
      return IsUi(sender) && EnsureTrayIcon();
    case WM_COPYDATA:
      return IsUi(sender) && !closing_ && lparam &&
             ReplaceSchedule(*reinterpret_cast<COPYDATASTRUCT*>(lparam));
    case kClosing:
      if (!IsUi(sender) || (!lparam && (!synced_ || !pending_.empty()))) {
        return FALSE;
      }
      quitting_ = lparam != 0;
      closing_ = true;
      return TRUE;
    case kDelivered:
      if (IsUi(sender) && token_ == static_cast<UINT>(lparam)) {
        KillTimer(window_, kDeliveryTimer);
        for (const auto& sent : sending_) {
          auto it = pending_.find(sent.id);
          if (it != pending_.end() && it->second.due_ms == sent.due_ms) {
            pending_.erase(it);
          }
        }
        sending_.clear();
        PostMessage(window_, kPump, 0, 0);
      }
      return 0;
    case kPump:
      Pump();
      return 0;
    case WM_TIMER:
      if (wparam == kTrayRetryTimer) {
        EnsureTrayIcon();
      } else if (wparam == kAlarmTimer || wparam == kDeliveryTimer) {
        if (wparam == kDeliveryTimer) {
          KillTimer(window_, kDeliveryTimer);
          sending_.clear();
        }
        Pump();
      }
      return 0;
    case WM_SETTINGCHANGE:
      if (!lparam || wcscmp(reinterpret_cast<LPCWSTR>(lparam),
                            L"TimeZoneInformation") != 0) {
        break;
      }
      [[fallthrough]];
    case WM_POWERBROADCAST:
      if (message == WM_POWERBROADCAST && wparam != PBT_APMRESUMEAUTOMATIC &&
          wparam != PBT_APMRESUMESUSPEND) {
        break;
      }
      [[fallthrough]];
    case WM_TIMECHANGE:
      for (const auto& alarm : schedule_.RefreshTimeZone()) {
        auto pending = pending_.find(alarm.id);
        if (pending != pending_.end()) {
          pending->second = alarm;
        }
      }
      if (ready_ && !closing_) {
        // Wait for the UI to parse the same local times in the new zone.
        synced_ = false;
        PostMessage(ui_, kRefreshReminders, 0, 0);
      }
      PostMessage(window_, kPump, 0, 0);
      return TRUE;
    case kActivate:
    case kNewNote:
      Open(message == kNewNote);
      return 0;
    case WM_CLOSE:
    case kExit:
      Exit();
      return 0;
    case kTrayEvent:
      switch (LOWORD(lparam)) {
        case WM_LBUTTONUP:
        case NIN_SELECT:
        case NIN_KEYSELECT:
          Open();
          break;
        case WM_RBUTTONUP:
          // Legacy callbacks have no icon ID in the high word. With v4
          // Explorer follows this notification with WM_CONTEXTMENU.
          if (!HIWORD(lparam)) {
            OpenTrayMenu();
          }
          break;
        case WM_CONTEXTMENU:
          OpenTrayMenu();
          break;
      }
      return 0;
    case WM_DESTROY:
      if (tray_ready_) {
        Shell_NotifyIcon(NIM_DELETE, &tray_icon_);
      }
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProc(window_, message, wparam, lparam);
}

bool AcquireInstance(HANDLE mutex) {
  for (int attempt = 0; attempt < 100; ++attempt) {
    const DWORD status = WaitForSingleObject(mutex, attempt ? 50 : 0);
    if (status == WAIT_OBJECT_0 || status == WAIT_ABANDONED) {
      return true;
    }
    if (status != WAIT_TIMEOUT) {
      break;
    }
    HWND existing = FindWindow(kHostClass, nullptr);
    if (!existing) {
      // Versions up to 1.0.1 use the same mutex in their Flutter process.
      existing = FindWindow(L"Shike.Desktop.MainWindow", nullptr);
    }
    if (existing) {
      AllowSetForegroundWindow(Owner(existing));
      if (PostMessage(existing, kActivate, 0, 0)) {
        break;
      }
    }
  }
  return false;
}

}  // namespace
}  // namespace shike

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  HANDLE mutex = CreateMutex(nullptr, FALSE, L"Local\\Shike.Desktop.Instance");
  if (!mutex) {
    return EXIT_FAILURE;
  }
  int result = EXIT_SUCCESS;
  if (shike::AcquireInstance(mutex)) {
    shike::TrayHost host;
    result = host.Run(instance, command_line);
    ReleaseMutex(mutex);
  }
  CloseHandle(mutex);
  return result;
}
