import 'package:material_ui/material_ui.dart';

import 'notes.dart';

enum Section {
  all('全部事项', Icons.inbox_outlined),
  today('今天', Icons.today_rounded),
  upcoming('即将到期', Icons.schedule_rounded),
  done('已完成', Icons.check_circle_outline_rounded),
  category('分类', Icons.circle),
  search('搜索结果', Icons.search_rounded);

  const Section(this.title, this.icon);
  final String title;
  final IconData icon;
}

enum Ordering {
  schedule('提醒时间'),
  newest('创建时间'),
  title('事项名称');

  const Ordering(this.label);
  final String label;
}

String dayLabel(DateTime date) =>
    '${date.year}年${date.month}月${date.day}日   星期${'一二三四五六日'[date.weekday - 1]}';
String timeLabel(DateTime time, DateTime now) {
  final prefix = switch (time) {
    _ when DateUtils.isSameDay(time, now) => '今天',
    _
        when DateUtils.isSameDay(
          time,
          DateTime(now.year, now.month, now.day + 1),
        ) =>
      '明天',
    _ when time.year == now.year => '${time.month}月${time.day}日',
    _ => '${time.year}年${time.month}月${time.day}日',
  };
  return '$prefix ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}

class Agenda {
  Agenda(this.book, this.now) {
    for (final note in book.notes) {
      if (note.done) {
        done++;
        continue;
      }
      if (_today(note)) today++;
      if (_upcoming(note)) upcoming++;
      categoryCount.update(note.categoryId, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final NoteBook book;
  final DateTime now;
  int done = 0;
  int today = 0;
  int upcoming = 0;
  int get pending => book.notes.length - done;
  final categoryCount = <String?, int>{};
  late final categories = {for (final c in book.categories) c.id: c};
  late final _limit = now.add(const Duration(days: 7));

  bool _today(Note note) => DateUtils.isSameDay(note.dueAt, now);
  bool _upcoming(Note note) =>
      note.dueAt != null &&
      !note.dueAt!.isBefore(now) &&
      !note.dueAt!.isAfter(_limit);

  List<Note> select(
    Section section, {
    String query = '',
    String? categoryId,
    Ordering order = Ordering.schedule,
  }) {
    final term = query.trim().toLowerCase();
    final items = book.notes.where((n) {
      return switch (section) {
        Section.search => [
          n.title,
          n.body,
          categories[n.categoryId]?.name ?? '',
        ].any((s) => s.toLowerCase().contains(term)),
        Section.done => n.done,
        Section.category => !n.done && n.categoryId == categoryId,
        Section.today => !n.done && _today(n),
        Section.upcoming => !n.done && _upcoming(n),
        Section.all => !n.done,
      };
    }).toList();
    items.sort((a, b) {
      if (a.done != b.done) return a.done ? 1 : -1;
      if (!a.done && a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (order == Ordering.schedule) {
        if (a.done) return b.completedAt!.compareTo(a.completedAt!);
        final x = a.dueAt, y = b.dueAt;
        if (x != y) {
          return x == null
              ? 1
              : y == null
              ? -1
              : x.compareTo(y);
        }
      }
      if (order == Ordering.title) {
        final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (byTitle != 0) return byTitle;
      }
      return b.createdAt.compareTo(a.createdAt);
    });
    return items;
  }
}

/// A reminder can fire while the editor for this item is still open.
/// Keep the user's response unless they explicitly changed the schedule.
Note mergeEdit(Note? original, Note edit, Note? current) {
  if (original == null ||
      current == null ||
      identical(original, current) ||
      edit.reminder != original.reminder ||
      edit.repeat != original.repeat) {
    return edit;
  }
  return Note(
    id: edit.id,
    title: edit.title,
    body: edit.body,
    createdAt: edit.createdAt,
    categoryId: edit.categoryId,
    pinned: edit.pinned,
    completedAt: current.completedAt,
    reminder: current.reminder,
    repeat: current.repeat,
    snoozedUntil: current.snoozedUntil,
  );
}
