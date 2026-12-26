#include "reminder_schedule.h"

#include <algorithm>
#include <limits>

namespace shike {
namespace {

constexpr int64_t kDayMs = 86400000;

std::tm LocalTime(int64_t ms) {
  // The Windows 64-bit CRT only supports years 1970 through 3000.
  std::tm local{};
  const std::time_t seconds = ms / 1000;
  if (ms < 0 || seconds > 32535215999LL ||
      localtime_s(&local, &seconds) != 0) {
    return {};
  }
  return local;
}

bool SameWallTime(const std::tm& a, const std::tm& b) {
  return a.tm_year == b.tm_year && a.tm_yday == b.tm_yday &&
         a.tm_hour == b.tm_hour && a.tm_min == b.tm_min && a.tm_sec == b.tm_sec;
}

std::optional<int64_t> EpochMs(std::tm local, int64_t millis) {
  const auto requested = local;
  local.tm_isdst = -1;
  auto seconds = std::mktime(&local);
  if (seconds == -1) {
    return std::nullopt;
  }
  // The CRT may roll a nonexistent spring-forward time backwards. Move it
  // forward across the gap instead, leaving the next day's anchor unchanged.
  if (local.tm_hour < requested.tm_hour) {
    local = requested;
    local.tm_isdst = 0;
    const auto later = std::mktime(&local);
    if (later > seconds) {
      seconds = later;
    }
  } else if (local.tm_isdst == 0) {
    // For an ambiguous autumn hour use its first occurrence. A reminder
    // already delivered in daylight time must not fire again an hour later.
    auto daylight = local;
    daylight.tm_isdst = 1;
    const auto earlier = std::mktime(&daylight);
    if (earlier != -1 && earlier < seconds && SameWallTime(local, daylight)) {
      seconds = earlier;
    }
  }
  return seconds * 1000 + millis;
}

void Reinterpret(const std::tm& saved, int64_t& ms) {
  if (saved.tm_mday == 0) {
    return;
  }
  if (SameWallTime(saved, LocalTime(ms))) {
    return;  // Includes repeated local times during the autumn DST change.
  }
  ms = EpochMs(saved, ms % 1000).value_or(ms);
}

std::optional<int64_t> NextOccurrence(const Alarm& alarm, const std::tm& anchor,
                                      int64_t now_ms) {
  const int period = alarm.period_days;
  if (period != 1 && period != 7) {
    return std::nullopt;
  }
  auto date = LocalTime(now_ms);
  if (anchor.tm_mday != 0 && date.tm_mday != 0) {
    // Compute directly from the local calendar, even after weeks asleep.
    int offset = (anchor.tm_wday - date.tm_wday + 7) % period;
    if (alarm.anchor_ms > now_ms) {
      date = anchor;
      offset = period;
    }
    date.tm_hour = anchor.tm_hour;
    date.tm_min = anchor.tm_min;
    date.tm_sec = anchor.tm_sec;
    date.tm_mday += offset;
    for (int attempt = 0; attempt < 2; ++attempt) {
      const auto candidate = EpochMs(date, alarm.anchor_ms % 1000);
      if (candidate && *candidate > now_ms) {
        return candidate;
      }
      date.tm_mday += period;
    }
  }

  // Keep extreme imported dates outside the CRT range schedulable.
  const int64_t step = period * kDayMs;
  const int64_t delta =
      (alarm.anchor_ms % step - now_ms % step + 2 * step) % step;
  const int64_t wait = delta == 0 ? step : delta;
  if (now_ms > (std::numeric_limits<int64_t>::max)() - wait) {
    return std::nullopt;
  }
  return now_ms + wait;
}

}  // namespace

void ReminderSchedule::Replace(const std::vector<Alarm>& alarms) {
  std::map<std::string, Entry> updated;
  for (const auto& alarm : alarms) {
    const auto existing = entries_.find(alarm.id);
    if (existing != entries_.end()) {
      const auto& old = existing->second.alarm;
      if (alarm.due_ms == old.due_ms && alarm.anchor_ms == old.anchor_ms &&
          alarm.period_days == old.period_days) {
        // Reuse unchanged nodes instead of copying the schedule on every edit.
        updated.insert(entries_.extract(existing));
        continue;
      }
    }
    const auto due = LocalTime(alarm.due_ms);
    updated.insert_or_assign(alarm.id, Entry{alarm, alarm.due_ms, due,
                                             LocalTime(alarm.anchor_ms), due});
  }
  entries_.swap(updated);
}

std::vector<Alarm> ReminderSchedule::TakeDue(int64_t now_ms) {
  std::vector<Entry*> ready;
  for (auto& item : entries_) {
    auto& entry = item.second;
    if (entry.next && *entry.next <= now_ms) {
      ready.push_back(&entry);
    }
  }
  std::sort(ready.begin(), ready.end(), [](const Entry* a, const Entry* b) {
    if (a->next == b->next) {
      return a->alarm.id < b->alarm.id;
    }
    return *a->next < *b->next;
  });
  std::vector<Alarm> fired;
  fired.reserve(ready.size());
  for (auto* entry : ready) {
    fired.push_back(entry->alarm);
    entry->next = NextOccurrence(entry->alarm, entry->anchor_local, now_ms);
    if (entry->next) {
      entry->next_local = LocalTime(*entry->next);
    }
  }
  return fired;
}

std::optional<int64_t> ReminderSchedule::Next() const {
  std::optional<int64_t> first;
  for (const auto& item : entries_) {
    const auto next = item.second.next;
    if (next && (!first || *next < *first)) {
      first = next;
    }
  }
  return first;
}

std::vector<Alarm> ReminderSchedule::RefreshTimeZone() {
  std::vector<Alarm> changed;
  _tzset();
  for (auto& item : entries_) {
    auto& entry = item.second;
    const auto old_due = entry.alarm.due_ms;
    Reinterpret(entry.due_local, entry.alarm.due_ms);
    Reinterpret(entry.anchor_local, entry.alarm.anchor_ms);
    if (old_due != entry.alarm.due_ms) {
      changed.push_back(entry.alarm);
    }
    if (entry.next) {
      Reinterpret(entry.next_local, *entry.next);
    }
  }
  return changed;
}

}  // namespace shike
