#ifndef RUNNER_DESKTOP_PROTOCOL_H_
#define RUNNER_DESKTOP_PROTOCOL_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

namespace shike {

constexpr wchar_t kHostClass[] = L"Shike.Desktop.Reminders";
constexpr wchar_t kTitle[] = L"ONE提醒";
constexpr UINT kActivate = WM_APP + 1;
constexpr UINT kTrayEvent = WM_APP + 2;
constexpr UINT kExit = WM_APP + 3;
constexpr UINT kNewNote = WM_APP + 4;
constexpr UINT kAttachUi = WM_APP + 5;
constexpr UINT kTrayReady = WM_APP + 6;
constexpr UINT kClosing = WM_APP + 7;
constexpr UINT kDelivered = WM_APP + 8;
constexpr UINT kRefreshReminders = WM_APP + 9;
constexpr UINT kPump = WM_APP + 10;
constexpr UINT kFinishClose = WM_APP + 11;
constexpr UINT kReady = WM_APP + 12;
constexpr UINT kRemindersIdle = WM_APP + 13;
constexpr UINT kPresentReminder = WM_APP + 14;
constexpr UINT kAttachReminder = WM_APP + 15;
constexpr UINT kDismissReminder = WM_APP + 16;
constexpr UINT kSnoozeReminder = WM_APP + 17;
constexpr UINT kCompleteReminder = WM_APP + 18;
constexpr UINT kReminderExited = WM_APP + 19;

inline DWORD Owner(HWND window) {
  DWORD pid = 0;
  GetWindowThreadProcessId(window, &pid);
  return pid;
}

inline bool Request(HWND target, UINT message, WPARAM param, LPARAM value,
                    bool allow_nested = false) {
  // During notification delivery the host must still accept snapshots and
  // close requests. The UI never needs to re-enter Flutter while it waits.
  DWORD_PTR reply = 0;
  const UINT flags = SMTO_ABORTIFHUNG | (allow_nested ? SMTO_NORMAL : SMTO_BLOCK);
  return target &&
         SendMessageTimeout(target, message, param, value, flags, 3000, &reply) &&
         reply != 0;
}

// Token zero replaces the schedule. Nonzero tokens identify due batches.
inline bool SendAlarms(HWND source, HWND target, UINT token,
                       std::vector<uint8_t> bytes) {
  if (bytes.empty()) {
    return false;
  }
  COPYDATASTRUCT copy{token, static_cast<DWORD>(bytes.size()), bytes.data()};
  return Request(target, WM_COPYDATA, reinterpret_cast<WPARAM>(source),
                 reinterpret_cast<LPARAM>(&copy), token != 0);
}

inline bool StartSibling(const wchar_t* name, const wchar_t* arguments,
                         PROCESS_INFORMATION* info) {
  std::wstring path(32768, L'\0');
  const DWORD size = GetModuleFileName(nullptr, path.data(),
                                       static_cast<DWORD>(path.size()));
  if (!size || size >= path.size()) {
    return false;
  }
  path.resize(size);
  const auto directory = path.substr(0, path.find_last_of(L'\\'));
  path = directory + L"\\" + name;
  std::wstring line = L"\"" + path + L"\" " + arguments;
  STARTUPINFO startup{};
  startup.cb = sizeof(startup);
  return CreateProcess(path.c_str(), line.data(), nullptr, nullptr, FALSE, 0,
                       nullptr, directory.c_str(), &startup, info) != FALSE;
}

}  // namespace shike
#endif  // RUNNER_DESKTOP_PROTOCOL_H_
