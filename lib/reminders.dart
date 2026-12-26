import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'agenda.dart';
import 'art.dart';
import 'notes.dart';

const desktop = MethodChannel('shike/desktop');
const reminderWindow = MethodChannel('shike/reminder');

// Only scheduling metadata crosses the process boundary. Snoozing changes
// the next deadline without moving the calendar time of a recurring note.
List<List<Object>> reminderSchedule(NoteBook book) => [
  for (final note in book.notes)
    if (!note.done && note.dueAt != null)
      [
        note.id,
        note.dueAt!.millisecondsSinceEpoch,
        (note.reminder ?? note.dueAt!).millisecondsSinceEpoch,
        switch (note.repeat) {
          RepeatRule.once => 0,
          RepeatRule.daily => 1,
          RepeatRule.weekly => 7,
        },
      ],
];

typedef _Plan = (DateTime?, DateTime?, RepeatRule);

_Plan _plan(Note note) => (note.dueAt, note.reminder, note.repeat);

class ReminderQueue {
  ReminderQueue(this.context, this.read, this.save);

  final BuildContext context;
  final NoteBook Function() read;
  final bool Function(Note) save;
  final _notified = <String, ({_Plan plan, DateTime? next})>{};
  final _pending = <Note>[];
  bool _active = false;
  int _serial = 0;
  Note? _showing;
  bool get hasWaiting => _showing == null && _pending.length > 1;

  // A notification can cross an edit, a completion or a snooze in flight.
  void deliver(Object? payload, DateTime now) {
    if (payload is! List) return;
    final targets = <(String, int)>{
      for (final row in payload)
        if (row case [String id, int dueMs]) (id, dueMs),
    };
    if (targets.isNotEmpty) check(now, targets: targets);
  }

  // Cancelling and then restoring the same deadline re-arms the reminder.
  void forgetChanged() {
    if (_notified.isEmpty) return;
    final active = {
      for (final n in read().notes)
        if (!n.done && _notified.containsKey(n.id)) n.id: _plan(n),
    };
    _notified.removeWhere((id, time) => active[id] != time.plan);
    final showing = _showing;
    if (showing != null) {
      final current = _current(showing);
      if (current == null ||
          current.title != showing.title ||
          current.body != showing.body) {
        unawaited(reminderWindow.invokeMethod<void>('refresh', _serial));
      }
    }
  }

  // The foreground fallback and the host both feed the same queue.
  void check(DateTime now, {Set<(String, int)>? targets}) {
    final book = read();
    final nowMs = now.millisecondsSinceEpoch;
    final due = {
      for (final n in book.notes)
        if (!n.done &&
            n.dueAt != null &&
            n.dueAt!.millisecondsSinceEpoch <= nowMs)
          n.id: n,
    };
    // Dismissing a repeating reminder does not silence the next day/week.
    _notified.removeWhere(
      (id, time) =>
          due[id] == null ||
          _plan(due[id]!) != time.plan ||
          (time.next != null && time.next!.millisecondsSinceEpoch <= nowMs),
    );
    final fresh = due.values
        .where(
          (n) =>
              !_notified.containsKey(n.id) &&
              (targets == null ||
                  targets.contains((n.id, n.dueAt!.millisecondsSinceEpoch))),
        )
        .toList();
    if (fresh.isEmpty) return;
    fresh.sort((a, b) => a.dueAt!.compareTo(b.dueAt!));
    for (final note in fresh) {
      final plan = _plan(note);
      _notified[note.id] = (plan: plan, next: note.nextOccurrence(now));
      if (!_pending.any((n) => n.id == note.id && _plan(n) == plan)) {
        _pending.add(note);
      }
    }
    unawaited(_alert(book.sound));
    if (!_active) unawaited(_present());
  }

  Future<void> _alert(bool sound) async {
    try {
      await desktop.invokeMethod<void>('alert', sound);
    } on PlatformException catch (e) {
      debugPrint('提醒声音播放失败：$e');
    } on MissingPluginException {
      // The in-app dialog is also usable without a Windows host.
    }
  }

  // A time-zone refresh can replace the book while a reminder is open.
  Note? _current(Note queued) {
    final item = read().notes.where((n) => n.id == queued.id).firstOrNull;
    if (item == null || item.done || _plan(item) != _plan(queued)) return null;
    return item;
  }

  Future<void> _present() async {
    _active = true;
    var native = false;
    var failed = false;
    try {
      while (context.mounted && _pending.isNotEmpty) {
        final note = _current(_pending.first);
        if (note == null) {
          _pending.removeAt(0);
          failed = false;
          continue;
        }
        final book = read();
        final minutes = book.snoozeMinutes;
        String? action;
        try {
          _showing = note;
          action = await reminderWindow.invokeMethod<String>('show', {
            'serial': ++_serial,
            'note': note.toJson(),
            'minutes': minutes,
            'appearance': book.appearance.name,
            'failed': failed,
          });
          native = true;
        } on MissingPluginException {
          // Widget tests and hosts without a desktop window use the same card.
        } on PlatformException catch (error) {
          debugPrint('独立提醒窗口不可用：$error');
        } finally {
          _showing = null;
        }
        if (!context.mounted) return;
        action ??= await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Dialog(
            child: ReminderCard(
              note: note,
              minutes: minutes,
              failed: failed,
              onAction: (value) => Navigator.pop(ctx, value),
            ),
          ),
        );
        if (!context.mounted) return;
        if (action == 'refresh') continue;
        // The user can change the schedule while the separate window is open.
        final current = _current(note);
        final update = switch (action) {
          'done' => current?.toggleDone(DateTime.now()),
          'snooze' => current?.snooze(
            DateTime.now().add(Duration(minutes: minutes)),
          ),
          _ => null,
        };
        failed = update != null && !save(update);
        if (!failed) _pending.removeAt(0);
      }
    } finally {
      _active = false;
      if (native && context.mounted) {
        await reminderWindow.invokeMethod<void>('idle');
      }
    }
  }
}

class ReminderCard extends StatelessWidget {
  const ReminderCard({
    super.key,
    required this.note,
    required this.minutes,
    required this.failed,
    required this.onAction,
  });

  final Note note;
  final int minutes;
  final bool failed;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final card = Padding(
      padding: const EdgeInsets.all(26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: context.selection,
                child: Icon(
                  Icons.notifications_active_outlined,
                  color: context.blue,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '到点提醒',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: context.ink,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭本次提醒，保留待办',
                onPressed: () => onAction('dismiss'),
                icon: Icon(Icons.close_rounded, color: context.muted, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    note.title,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: context.ink,
                    ),
                  ),
                  if (note.body.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        note.body,
                        style: TextStyle(color: context.muted, height: 1.6),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${timeLabel(note.dueAt!, DateTime.now())}${switch (note.repeat) {
              RepeatRule.once => '',
              RepeatRule.daily => '  ·  每天',
              RepeatRule.weekly => '  ·  每周',
            }}',
            style: TextStyle(color: context.blue, fontWeight: FontWeight.w600),
          ),
          if (failed)
            Text(
              '无法保存，请检查数据目录的写入权限。',
              style: TextStyle(color: context.warning),
            ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.snooze_rounded, size: 18),
                onPressed: () => onAction('snooze'),
                label: Text('$minutes 分钟后提醒'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.done_rounded, size: 18),
                onPressed: () => onAction('done'),
                label: Text(note.repeat == RepeatRule.once ? '完成' : '完成本次'),
              ),
            ],
          ),
        ],
      ),
    );
    return SizedBox(
      width: 420,
      child: LayoutBuilder(
        builder: (context, bounds) {
          // Keep the actions visible unless the screen cannot fit them.
          if (bounds.maxHeight < 360 ||
              bounds.maxWidth < 340 ||
              MediaQuery.textScalerOf(context).scale(14) > 21) {
            return SingleChildScrollView(child: card);
          }
          return card;
        },
      ),
    );
  }
}
