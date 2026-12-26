#ifndef RUNNER_REMINDER_SCHEDULE_H_
#define RUNNER_REMINDER_SCHEDULE_H_

#include <cstdint>
#include <ctime>
#include <map>
#include <optional>
#include <string>
#include <vector>

namespace shike {

struct Alarm {
  std::string id;
  int64_t due_ms;     // Effective deadline, including a possible snooze.
  int64_t anchor_ms;  // Original local schedule expressed in epoch milliseconds.
  int period_days;    // 0 (once), 1 (daily), or 7 (weekly).
};

class ReminderSchedule {
 public:
  // A full snapshot. Unchanged reminders keep their in-session delivery state.
  void Replace(const std::vector<Alarm>& alarms);

  // Return the original records in firing order. Coalesce missed cycles.
  std::vector<Alarm> TakeDue(int64_t now_ms);
  std::optional<int64_t> Next() const;

  // Reinterpret saved local clock readings when the system time zone changes.
  std::vector<Alarm> RefreshTimeZone();

 private:
  struct Entry {
    Alarm alarm;
    std::optional<int64_t> next;
    std::tm due_local;
    std::tm anchor_local;
    std::tm next_local;
  };

  std::map<std::string, Entry> entries_;
};

}  // namespace shike

#endif  // RUNNER_REMINDER_SCHEDULE_H_
