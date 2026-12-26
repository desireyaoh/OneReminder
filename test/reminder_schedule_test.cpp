#include "../windows/runner/reminder_schedule.h"

#include <cstdlib>
#include <iostream>
#include <limits>

namespace {

using shike::Alarm;
using shike::ReminderSchedule;

void Check(bool passed, const char* message) {
  if (!passed) {
    std::cerr << "FAIL: " << message << '\n';
    std::exit(1);
  }
}

int64_t At(int year, int month, int day, int hour, int minute = 0,
           int second = 0, int millis = 0, int dst = -1) {
  std::tm date{};
  date.tm_year = year - 1900;
  date.tm_mon = month - 1;
  date.tm_mday = day;
  date.tm_hour = hour;
  date.tm_min = minute;
  date.tm_sec = second;
  date.tm_isdst = dst;
  const auto seconds = std::mktime(&date);
  Check(seconds != -1, "valid test time");
  return seconds * 1000 + millis;
}

void TestSnapshots() {
  ReminderSchedule schedule;
  const auto now = At(2026, 1, 1, 10);
  const Alarm once{"b", now, now, 0};
  const Alarm earlier{"c", now - 1, now - 1, 0};
  const Alarm same_time{"a", now, now, 0};
  Check(!schedule.Next(), "empty schedule");
  schedule.Replace({once, earlier, same_time});
  Check(schedule.Next() == now - 1, "earliest deadline");
  Check(schedule.TakeDue(now - 2).empty(), "not early");
  const auto due = schedule.TakeDue(now);
  Check(due.size() == 3 && due[0].id == "c" && due[1].id == "a" &&
            due[2].id == "b",
        "chronological order and deterministic ties");
  Check(!schedule.Next(), "retire one-shot reminders");
  schedule.Replace({once});
  Check(schedule.TakeDue(now).empty(), "snapshot does not rearm");
  Check(schedule.TakeDue(now - 1).empty() && schedule.TakeDue(now + 1).empty(),
        "clock rollback does not rearm");
  schedule.Replace({{"b", now + 300000, now, 0}});
  Check(schedule.Next() == now + 300000, "snooze");
  schedule.Replace({});
  Check(!schedule.Next(), "remove completed and deleted reminders");
  schedule.Replace({once});
  Check(schedule.TakeDue(now).size() == 1, "re-enable");
  ReminderSchedule fresh;
  fresh.Replace({once});
  Check(fresh.TakeDue(now + 1).size() == 1, "catch up after restart");
}

void TestRecurrence() {
  ReminderSchedule schedule;
  const auto anchor = At(2024, 2, 28, 23, 55, 33, 122);
  const auto snooze = At(2024, 2, 29, 0, 5);
  Alarm alarm{"daily", snooze, anchor, 1};
  schedule.Replace({alarm});
  Check(schedule.TakeDue(snooze - 1).empty(), "snooze overrides anchor");
  const auto fired = schedule.TakeDue(snooze);
  Check(fired.size() == 1 && fired.front().due_ms == snooze &&
            fired.front().anchor_ms == anchor,
        "original record");
  const auto next = At(2024, 2, 29, 23, 55, 33, 122);
  Check(schedule.Next() == next, "leap day and subsecond precision");
  schedule.Replace({alarm});
  Check(schedule.TakeDue(next - 1).empty(), "retain next on re-sync");
  Check(schedule.TakeDue(next).size() == 1 &&
            schedule.Next() == At(2024, 3, 1, 23, 55, 33, 122),
        "repeat without user intervention");
  const auto sleep_end = At(2029, 12, 31, 23, 59);
  Check(schedule.TakeDue(sleep_end).size() == 1 &&
            schedule.TakeDue(sleep_end).empty() &&
            schedule.Next() == At(2030, 1, 1, 23, 55, 33, 122),
        "missed cycles coalesced");
  alarm.period_days = 7;
  schedule.Replace({alarm});
  Check(schedule.Next() == snooze, "rule change rearms");
  Check(schedule.TakeDue(sleep_end).size() == 1 &&
            schedule.Next() == At(2030, 1, 2, 23, 55, 33, 122),
        "resume original weekday after snooze");
  alarm.anchor_ms = At(2024, 2, 27, 8);
  schedule.Replace({alarm});
  Check(schedule.TakeDue(sleep_end).size() == 1 &&
            schedule.Next() == At(2030, 1, 1, 8),
        "anchor change rearms");
  const auto early = At(2030, 1, 1, 7, 59);
  schedule.Replace({alarm, {"earlier", early, early, 0}});
  const auto both = schedule.TakeDue(At(2030, 1, 1, 8));
  Check(both.size() == 2 && both.front().id == "earlier",
        "sort by actual firing time");
  Check(schedule.Next() == At(2030, 1, 8, 8), "weekly on same weekday");
}

void TestTimeZone() {
  ReminderSchedule schedule;
  const auto anchor = At(2026, 4, 16, 9);
  const auto snooze = At(2026, 4, 16, 9, 15);
  const auto once = At(2026, 4, 16, 8);
  schedule.Replace({{"daily", snooze, anchor, 1}, {"one", once, once, 0}});
  Check(schedule.TakeDue(snooze).size() == 2, "initial deliveries");
  _putenv_s("TZ", "CST-8");
  schedule.RefreshTimeZone();
  const auto next = At(2026, 4, 17, 9);
  Check(next == anchor + 16 * 3600000 && schedule.Next() == next,
        "local time retained after timezone change");
  const auto changed = At(2026, 4, 16, 8);
  schedule.Replace({{"one", changed, changed, 0},
                    {"daily", At(2026, 4, 16, 9, 15), At(2026, 4, 16, 9), 1}});
  Check(schedule.Next() == next, "timezone re-sync keeps deliveries");
  Check(schedule.TakeDue(next).size() == 1, "repeat after timezone change");
  const auto future = At(2026, 4, 17, 10, 1, 2, 999);
  schedule.Replace({{"pending", future, future, 0}});
  _putenv_s("TZ", "UTC0");
  schedule.RefreshTimeZone();
  const auto restored = At(2026, 4, 17, 10, 1, 2, 999);
  Check(schedule.Next() == restored && schedule.TakeDue(future).empty(),
        "retime a pending one-shot");
  const auto fired = schedule.TakeDue(restored);
  Check(fired.size() == 1 && fired[0].due_ms == restored &&
            fired[0].anchor_ms == restored,
        "retimed record sent to UI");
}

void TestDST() {
  _putenv_s("TZ", "PST8PDT");
  _tzset();
  ReminderSchedule schedule;
  const auto march = At(2026, 3, 7, 9);
  schedule.Replace({{"spring", march, march, 1}});
  schedule.TakeDue(march);
  Check(schedule.Next() == march + 23 * 3600000 &&
            schedule.Next() == At(2026, 3, 8, 9),
        "23-hour day");
  const auto gap = At(2026, 3, 7, 2, 30);
  schedule.Replace({{"gap", gap, gap, 1}});
  schedule.TakeDue(gap);
  Check(schedule.Next() == At(2026, 3, 8, 3, 30), "nonexistent spring hour");
  schedule.TakeDue(At(2026, 3, 8, 3, 30));
  Check(schedule.Next() == At(2026, 3, 9, 2, 30), "restore anchor after gap");
  const auto october = At(2026, 10, 31, 9);
  schedule.Replace({{"fall", october, october, 1}});
  schedule.TakeDue(october);
  Check(schedule.Next() == october + 25 * 3600000 &&
            schedule.Next() == At(2026, 11, 1, 9),
        "25-hour day");
  const auto fold = At(2026, 11, 1, 1, 30, 0, 0, 1);
  schedule.Replace({{"fold", fold, fold, 1}});
  schedule.RefreshTimeZone();
  Check(schedule.Next() == fold, "retain exact repeated hour");
  schedule.TakeDue(fold);
  Check(schedule.Next() == At(2026, 11, 2, 1, 30), "one alert on repeated hour");
}

void TestExtremeDates() {
  ReminderSchedule schedule;
  constexpr int64_t past = -8640000000000000LL;
  constexpr int64_t future = 8640000000000000LL;
  schedule.Replace({{"old", past, past, 1}, {"future", future, future, 0}});
  Check(schedule.TakeDue(0).size() == 1 && schedule.Next() == 86400000,
        "outside CRT calendar range");
  Check(schedule.TakeDue((std::numeric_limits<int64_t>::max)()).size() == 2 &&
            !schedule.Next(),
        "avoid integer overflow");
}

}  // namespace

int main() {
  // Process-local CRT settings only. The system clock and zone are untouched.
  _putenv_s("TZ", "UTC0");
  _tzset();
  TestSnapshots();
  TestRecurrence();
  TestTimeZone();
  TestDST();
  TestExtremeDates();
  std::cout << "ReminderSchedule tests passed\n";
  return 0;
}
