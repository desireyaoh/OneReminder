import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shike/agenda.dart';
import 'package:shike/notes.dart';
import 'package:shike/reminders.dart';

Note _note(
  String name, {
  DateTime? due,
  RepeatRule repeat = RepeatRule.once,
  DateTime? created,
  String body = '',
}) => Note(
  id: name,
  title: name,
  body: body,
  createdAt: created ?? DateTime(2025),
  reminder: due,
  repeat: repeat,
);

class _QueueTest {
  _QueueTest(this.tester, this.book);
  final WidgetTester tester;
  NoteBook book;
  bool writable = true;
  final alerts = <bool>[];
  late ReminderQueue queue;

  Future<void> open() async {
    const channel = MethodChannel('shike/desktop');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      reminderWindow,
      (_) async => throw MissingPluginException(),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(reminderWindow, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'alert');
      alerts.add(call.arguments as bool);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    restart();
  }

  void restart() {
    queue = ReminderQueue(tester.element(find.byType(Scaffold)), () => book, (
      saved,
    ) {
      if (!writable) return false;
      book = book.copyWith(
        notes: [
          for (final note in book.notes) note.id == saved.id ? saved : note,
        ],
      );
      return true;
    });
  }

  Future<void> check(DateTime time) async {
    queue.check(time);
    await tester.pumpAndSettle();
  }

  Future<void> tap(String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> dismiss() async {
    await tester.tap(find.byTooltip('关闭本次提醒，保留待办'));
    await tester.pumpAndSettle();
  }
}

void main() {
  final now = DateTime(2026, 12, 31, 13);
  final earlier = now.subtract(const Duration(hours: 2));
  final tomorrow = DateTime(2027, 1, 1, 9);
  final limit = now.add(const Duration(days: 7));

  group('清单', () {
    test('今天含当天已错过时间，即将到期包含现在到七天边界，延后按新时间计数', () {
      final past = _note('逾期', due: earlier).withCategory('work');
      final due = _note('刚好到点', due: now);
      final later = _note('推迟', due: earlier).snooze(tomorrow);
      final edge = _note('第七天', due: limit);
      final beyond = _note('超过七天', due: limit.add(const Duration(seconds: 1)));
      final finished = _note(
        '结束',
        due: now,
      ).withCategory('work').toggleDone(now);
      final plain = _note('随笔').withCategory('life');
      final notes = [beyond, edge, finished, later, due, past, plain];
      final agenda = Agenda(NoteBook.empty().copyWith(notes: notes), now);

      expect(agenda.pending, 6);
      expect(agenda.done, 1);
      expect(agenda.today, 2);
      expect(agenda.upcoming, 3);
      expect(agenda.categoryCount, {'work': 1, 'life': 1, null: 4});
      expect(agenda.select(Section.all), [
        past,
        due,
        later,
        edge,
        beyond,
        plain,
      ]);
      expect(agenda.select(Section.today), [past, due]);
      expect(agenda.select(Section.upcoming), [due, later, edge]);
      expect(agenda.select(Section.done), [finished]);
      expect(agenda.select(Section.category, categoryId: 'work'), [past]);
      expect(agenda.select(Section.category), [due, later, edge, beyond]);
      expect(timeLabel(tomorrow, now), '明天 09:00');
      expect(timeLabel(limit, now), '2027年1月7日 13:00');
    });

    test('置顶优先，同一提醒时间按创建时间倒序，名称忽略大小写', () {
      final pinned = _note('Z').withPin(true);
      final older = _note('Apple', due: tomorrow, created: earlier);
      final newer = _note('carrot', due: tomorrow, created: now);
      final first = _note('Banana', due: earlier);
      final book = NoteBook.empty().copyWith(
        notes: [older, pinned, newer, first],
      );
      final agenda = Agenda(book, now);
      expect(agenda.select(Section.all), [pinned, first, newer, older]);
      expect(agenda.select(Section.all, order: Ordering.newest), [
        pinned,
        newer,
        older,
        first,
      ]);
      expect(agenda.select(Section.all, order: Ordering.title), [
        pinned,
        older,
        first,
        newer,
      ]);
      expect(book.notes, [older, pinned, newer, first]);
    });

    test('搜索匹配标题、正文、分类名，已完成事项置后且按完成时间倒序', () {
      final past = _note(
        '回顾',
        body: 'Project 1',
      ).withPin(true).toggleDone(earlier);
      final done = _note(
        '项目',
        body: 'PROJECT 2',
      ).withCategory('work').toggleDone(now);
      final pending = _note('Project 3').withCategory('work');
      final agenda = Agenda(
        NoteBook.empty().copyWith(notes: [past, pending, done]),
        now,
      );
      expect(agenda.select(Section.search, query: ' pRoJeCt '), [
        pending,
        done,
        past,
      ]);
      expect(agenda.select(Section.search, query: '工作'), [pending, done]);
      expect(agenda.select(Section.done), [done, past]);
    });
  });

  group('编辑期间到点', () {
    final original = _note('原事项', due: earlier);
    final edit = Note(
      id: original.id,
      createdAt: original.createdAt,
      title: '更新后的标题',
      body: '更新后的备注',
      categoryId: 'work',
      pinned: true,
      reminder: earlier,
    );

    test('仅编辑文本、置顶、分类时合并弹窗中的延后与完成操作', () {
      final snooze = mergeEdit(original, edit, original.snooze(tomorrow));
      expect(snooze.title, edit.title);
      expect(snooze.body, edit.body);
      expect(snooze.categoryId, 'work');
      expect(snooze.pinned, isTrue);
      expect(snooze.reminder, earlier);
      expect(snooze.snoozedUntil, tomorrow);
      expect(
        mergeEdit(original, edit, original.toggleDone(now)).completedAt,
        now,
      );
    });

    test('周期事项完成后保留下一次时间，主动更改或取消计划则采用编辑值', () {
      final daily = _note('每天', due: earlier, repeat: RepeatRule.daily);
      final next = daily.toggleDone(now);
      final merged = mergeEdit(daily, daily.withPin(true), next);
      expect(merged.reminder, next.reminder);
      expect(merged.pinned, isTrue);
      expect(merged.done, isFalse);
      for (final changed in [
        _note('每天'),
        _note('每天', due: tomorrow, repeat: RepeatRule.daily),
        _note('每天', due: earlier, repeat: RepeatRule.weekly),
      ]) {
        expect(mergeEdit(daily, changed, next).toJson(), changed.toJson());
      }
    });
  });

  test('仅发送有效提醒的时间和重复规则，已延后的事项保留原始周期', () {
    final book = NoteBook.empty().copyWith(
      notes: [
        _note('普通'),
        _note('完成', due: earlier).toggleDone(now),
        _note('单次', due: now),
        _note('每日', due: earlier, repeat: RepeatRule.daily).snooze(tomorrow),
        _note('每周', due: tomorrow, repeat: RepeatRule.weekly),
      ],
    );
    final next = tomorrow.millisecondsSinceEpoch;
    final current = now.millisecondsSinceEpoch;
    expect(reminderSchedule(book), [
      ['单次', current, current, 0],
      ['每日', next, earlier.millisecondsSinceEpoch, 1],
      ['每周', next, next, 7],
    ]);
  });

  group('到点弹窗', () {
    testWidgets('只展示原生派发且仍匹配的事项，重复派发合并，同批按时间排序', (tester) async {
      final app = _QueueTest(
        tester,
        NoteBook.empty().copyWith(
          notes: [
            _note('未通知', due: earlier),
            _note('已改期', due: earlier),
            _note('已取消'),
            _note('已完成', due: earlier).toggleDone(now),
            _note('尚早', due: tomorrow),
            _note('第二项', due: now),
            _note('第一项', due: earlier),
          ],
        ),
      );
      await app.open();
      final due = [
        ['第二项', now.millisecondsSinceEpoch],
        ['已改期', now.millisecondsSinceEpoch],
        ['已取消', earlier.millisecondsSinceEpoch],
        ['已完成', earlier.millisecondsSinceEpoch],
        ['尚早', tomorrow.millisecondsSinceEpoch],
        ['第一项', earlier.millisecondsSinceEpoch],
      ];
      app.queue.deliver(due, now);
      app.queue.deliver(due, now);
      await tester.pumpAndSettle();
      expect(find.text('第一项'), findsOneWidget);
      await app.dismiss();
      expect(find.text('第二项'), findsOneWidget);
      await app.dismiss();
      expect(find.byType(Dialog), findsNothing);
      expect(app.alerts, [true]);
    });

    testWidgets('打开弹窗后重新读档，过期操作不能覆盖更新的计划', (tester) async {
      final first = _note('第一项', due: earlier);
      final next = _note('下一项', due: now);
      final app = _QueueTest(
        tester,
        NoteBook.empty().copyWith(notes: [first, next]),
      );
      await app.open();
      await app.check(now);
      app.book = app.book.copyWith(
        notes: [first.snooze(tomorrow), next.toggleDone(now)],
      );
      app.queue.forgetChanged();
      await app.tap('完成');
      expect(app.book.notes.first.dueAt, tomorrow);
      expect(app.book.notes.first.done, false);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('仅更改周期后，旧单次提醒的关闭状态不影响新周期', (tester) async {
      final app = _QueueTest(
        tester,
        NoteBook.empty().copyWith(notes: [_note('报表', due: now)]),
      );
      await app.open();
      final due = [
        ['报表', now.millisecondsSinceEpoch],
      ];
      app.queue.deliver(due, now);
      await tester.pumpAndSettle();
      await app.dismiss();
      app.book = app.book.copyWith(
        notes: [_note('报表', due: now, repeat: RepeatRule.daily)],
      );
      app.queue.forgetChanged();
      app.queue.deliver(due, now.add(const Duration(days: 1)));
      await tester.pumpAndSettle();
      expect(find.text('完成本次'), findsOneWidget);
      await app.dismiss();
    });

    testWidgets('时间完全相同的提醒各弹一次，无需等待下轮检查', (tester) async {
      final notes = [_note('甲', due: now), _note('乙', due: now)];
      final app = _QueueTest(tester, NoteBook.empty().copyWith(notes: notes));
      await app.open();
      await app.check(now);
      final seen = <String>[];
      for (var i = 0; i < notes.length; i++) {
        expect(find.byType(Dialog), findsOneWidget);
        seen.add(
          notes.singleWhere((n) => find.text(n.title).evaluate().isNotEmpty).id,
        );
        await app.dismiss();
      }
      expect(seen, unorderedEquals(['甲', '乙']));
      await app.check(now);
      expect(app.alerts, [true]);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('多项同时到期依次弹出，关闭保留待办，本次不重复，重启仅补未处理项', (tester) async {
      final older = _note('第一项', due: earlier);
      final second = _note('第二项', due: now);
      final later = _note('第三项', due: tomorrow);
      final app = _QueueTest(
        tester,
        NoteBook.empty().copyWith(notes: [second, later, older], sound: false),
      );
      await app.open();
      await app.check(now);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('第一项'), findsOneWidget);
      expect(find.text('第二项'), findsNothing);
      await app.check(now);
      expect(app.alerts, [false]);
      await app.dismiss();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('第二项'), findsOneWidget);
      await app.tap('完成');
      expect(app.book.notes.first.done, isTrue);
      expect(app.book.notes.last.done, isFalse);
      await app.check(now.add(const Duration(minutes: 20)));
      expect(find.byType(Dialog), findsNothing);
      expect(app.alerts, [false]);

      app.restart();
      await app.check(now.add(const Duration(hours: 1)));
      expect(find.text('第一项'), findsOneWidget);
      expect(app.alerts, [false, false]);
      await app.dismiss();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('延后采用设置时长，准确到新时间后再次提醒，完成后重启不会再弹', (tester) async {
      final start = DateTime.now();
      final note = _note('休息一下', due: start);
      final app = _QueueTest(
        tester,
        NoteBook.empty().copyWith(notes: [note], snoozeMinutes: 15),
      );
      await app.open();
      await app.check(start);
      final before = DateTime.now();
      await app.tap('15 分钟后提醒');
      final after = DateTime.now();
      final saved = app.book.notes.single;
      final until = saved.snoozedUntil!;
      expect(saved.reminder, start);
      expect(until.isBefore(before.add(const Duration(minutes: 15))), isFalse);
      expect(until.isAfter(after.add(const Duration(minutes: 15))), isFalse);
      await app.check(until.subtract(const Duration(milliseconds: 1)));
      expect(find.byType(Dialog), findsNothing);
      await app.check(until);
      expect(find.text('休息一下'), findsOneWidget);
      expect(app.alerts, [true, true]);
      await app.tap('完成');
      app.restart();
      await app.check(until.add(const Duration(days: 1)));
      expect(app.book.notes.single.done, isTrue);
      expect(find.byType(Dialog), findsNothing);
    });

    for (final repeat in [RepeatRule.daily, RepeatRule.weekly]) {
      testWidgets('${repeat.name} 仅关闭弹窗后下一周期仍会提醒', (tester) async {
        final note = _note('定期', due: now, repeat: repeat);
        final app = _QueueTest(
          tester,
          NoteBook.empty().copyWith(notes: [note]),
        );
        await app.open();
        await app.check(now);
        await app.dismiss();
        final next = now.add(
          Duration(days: repeat == RepeatRule.daily ? 1 : 7),
        );
        await app.check(next.subtract(const Duration(seconds: 1)));
        expect(find.byType(Dialog), findsNothing);
        await app.check(next);
        expect(find.text('定期'), findsOneWidget);
        await app.check(next.add(const Duration(days: 7)));
        expect(app.alerts, [true, true, true]);
        await app.dismiss();
        expect(find.byType(Dialog), findsNothing);
      });
      testWidgets('${repeat.name} 完成本次保留下一轮，下一轮到点再次弹出', (tester) async {
        final start = DateTime.now();
        final due = start.subtract(const Duration(minutes: 5));
        final note = _note('周期', due: due, repeat: repeat);
        final app = _QueueTest(
          tester,
          NoteBook.empty().copyWith(notes: [note]),
        );
        await app.open();
        await app.check(start);
        await app.tap('完成本次');
        final next = app.book.notes.single;
        expect(next.done, isFalse);
        expect(next.repeat, repeat);
        expect(next.reminder, note.toggleDone(start).reminder);
        expect(next.reminder!.isAfter(start), isTrue);
        await app.check(start);
        expect(find.byType(Dialog), findsNothing);
        await app.check(next.reminder!);
        expect(find.text('周期'), findsOneWidget);
        expect(app.alerts, [true, true]);
        await app.dismiss();
      });
    }

    testWidgets('主窗口修改内容时更新独立提醒，改期后丢弃旧操作并继续队列', (tester) async {
      final first = _note('先到', due: earlier);
      final next = _note('后到', due: now);
      final app = _QueueTest(
        tester,
        NoteBook.empty().copyWith(notes: [first, next]),
      );
      await app.open();
      final cards = <Map>[];
      final refresh = <int>[];
      final choices = <Completer<String>>[];
      var idle = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        reminderWindow,
        (call) async {
          switch (call.method) {
            case 'show':
              cards.add(call.arguments as Map);
              choices.add(Completer<String>());
              return choices.last.future;
            case 'refresh':
              refresh.add(call.arguments as int);
            case 'idle':
              idle++;
          }
          return null;
        },
      );
      await app.check(now);
      expect(cards.single['note']['id'], first.id);
      expect(app.queue.hasWaiting, isFalse);
      app.book = app.book.copyWith(
        notes: [
          _note('先到', due: earlier, body: '有变化'),
          next,
        ],
      );
      app.queue.forgetChanged();
      await tester.pumpAndSettle();
      expect(refresh, [1]);
      choices.single.complete('refresh');
      await tester.pumpAndSettle();
      expect(cards.last['note']['body'], '有变化');
      app.book = app.book.copyWith(notes: [first.snooze(tomorrow), next]);
      app.queue.forgetChanged();
      await tester.pumpAndSettle();
      expect(refresh, [1, 2]);
      // A click can arrive while the request to retire the old card is in flight.
      choices.last.complete('done');
      await tester.pumpAndSettle();
      expect(app.book.notes.first.dueAt, tomorrow);
      expect(app.book.notes.first.done, isFalse);
      expect(cards.last['note']['id'], next.id);
      expect(idle, 0);
      app.writable = false;
      choices.last.complete('done');
      await tester.pumpAndSettle();
      expect(cards.last['failed'], isTrue);
      expect(cards.last['note']['id'], next.id);
      expect(cards.map((card) => card['serial']), [1, 2, 3, 4]);
      app.writable = true;
      choices.last.complete('snooze');
      await tester.pumpAndSettle();
      expect(app.book.notes.last.snoozedUntil, isNotNull);
      expect(idle, 1);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('前一个弹窗保存失败时可重试，期间新到期的提醒排队显示', (tester) async {
      final app = _QueueTest(
        tester,
        NoteBook.empty().copyWith(
          notes: [
            _note('先到', due: earlier),
            _note('后到', due: now),
          ],
        ),
      );
      await app.open();
      app.writable = false;
      await app.check(earlier);
      await app.tap('完成');
      expect(find.textContaining('无法保存'), findsOneWidget);
      expect(app.book.notes.first.done, isFalse);
      await app.check(now);
      expect(find.text('先到'), findsOneWidget);
      expect(find.text('后到'), findsNothing);
      app.writable = true;
      await app.tap('完成');
      expect(app.book.notes.first.done, isTrue);
      expect(find.text('后到'), findsOneWidget);
      expect(app.alerts, [true, true]);
      await app.dismiss();
      await app.check(now);
      expect(find.byType(Dialog), findsNothing);
    });
  });
}
