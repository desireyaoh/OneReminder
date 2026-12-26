import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shike/main.dart';
import 'package:shike/notes.dart';
import 'package:shike/recognition.dart';
import 'package:shike/reminders.dart';
import 'package:shike/speech.dart';

Future<NoteStore> openApp(
  WidgetTester tester, {
  bool compact = false,
  NoteBook? book,
  ReminderRecognizer? recognizer,
  SpeechInput? speech,
  Future<Object?> Function(MethodCall)? host,
  Future<Object?> Function(MethodCall)? popup,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = compact
      ? const Size(744, 490)
      : const Size(1124, 721);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final folder = Directory.systemTemp.createTempSync('shike-test-');
  addTearDown(() => folder.deleteSync(recursive: true));
  final store = NoteStore(folder);
  if (book != null) store.save(book);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    reminderWindow,
    popup ?? (_) async => throw MissingPluginException(),
  );
  addTearDown(() => messenger.setMockMethodCallHandler(reminderWindow, null));
  messenger.setMockMethodCallHandler(
    desktop,
    host ??
        (call) async => switch (call.method) {
          'trayReady' || 'syncReminders' => true,
          'version' => '2.3.4+56',
          _ => null,
        },
  );
  addTearDown(() => messenger.setMockMethodCallHandler(desktop, null));
  await tester.pumpWidget(
    ShikeApp(store: store, recognizer: recognizer, speech: speech),
  );
  await tester.pumpAndSettle();
  return store;
}

Future<Object?> fromDesktop(
  WidgetTester tester,
  String method, [
  Object? args,
]) async {
  const codec = StandardMethodCodec();
  final result = await tester.binding.defaultBinaryMessenger
      .handlePlatformMessage(
        desktop.name,
        codec.encodeMethodCall(MethodCall(method, args)),
        null,
      );
  return codec.decodeEnvelope(result!);
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target.last);
  await tester.pumpAndSettle();
  await tester.tap(target.last);
  await tester.pumpAndSettle();
}

void main() {
  test('旧版本数据和未知外观值默认跟随系统', () {
    final data = NoteBook.empty().toJson()..remove('appearance');
    expect(NoteBook.fromJson(data).appearance, Appearance.system);
    data['appearance'] = 'future';
    expect(NoteBook.fromJson(data).appearance, Appearance.system);
  });

  testWidgets('设置显示构建版本，保存外观后重启仍生效，取消不更改', (tester) async {
    final store = await openApp(tester, compact: true);
    Brightness brightness() =>
        Theme.of(tester.element(find.text('ONE提醒'))).brightness;
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'ONE提醒');
    await tap(tester, find.text('设置'));
    expect(find.text('ONE提醒  2.3.4+56'), findsOneWidget);
    await tap(tester, find.text('深色'));
    await tap(tester, find.text('保存'));
    expect(store.load().appearance, Appearance.dark);
    expect(brightness(), Brightness.dark);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(ShikeApp(store: store));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('浅色'));
    await tap(tester, find.byTooltip('关闭'));
    expect(store.load().appearance, Appearance.dark);
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('浅色'));
    await tap(tester, find.text('保存'));
    expect(brightness(), Brightness.light);
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('跟随系统'));
    await tap(tester, find.text('保存'));
    expect(store.load().appearance, Appearance.system);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
  });

  testWidgets('高缩放初始窗口反复切换清单后统计仍跟随完成状态', (tester) async {
    final store = await openApp(tester);
    tester.view.physicalSize = const Size(947, 625);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '切换视图测试');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      for (final label in ['今天', '即将到期', '已完成', '全部事项']) {
        await tap(tester, find.text(label).first);
        expect(tester.takeException(), isNull);
      }
    }
    expect(find.text('切换视图测试'), findsOneWidget);
    await tap(tester, find.byTooltip('标为完成'));
    expect(store.load().notes.single.done, isTrue);
    await tap(tester, find.text('已完成').first);
    expect(find.text('切换视图测试'), findsOneWidget);
    expect(find.text('已完成  ·  1 项'), findsOneWidget);
  });

  testWidgets('应用启动时支持 Ctrl+N，切换视图后仍可用 Ctrl+K 搜索', (tester) async {
    await openApp(tester);
    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await ctrl(LogicalKeyboardKey.keyN);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, find.text('今天'));
    await ctrl(LogicalKeyboardKey.keyK);
    expect(
      tester
          .widget<TextField>(find.byType(TextField).first)
          .focusNode!
          .hasFocus,
      isTrue,
    );
  });

  testWidgets('写入失败不会丢掉编辑草稿，恢复后可再次保存', (tester) async {
    final store = await openApp(tester);
    final obstruction = Directory('${store.file.path}.tmp')..createSync();
    await tap(tester, find.text('新建事项'));
    final title = find
        .descendant(of: find.byType(Dialog), matching: find.byType(TextField))
        .first;
    await tester.enterText(title, '保留我的笔记');
    await tap(tester, find.text('保存'));
    expect(find.textContaining('写入失败'), findsOneWidget);
    expect(find.text('保留我的笔记'), findsOneWidget);
    expect(store.load().notes, isEmpty);
    obstruction.deleteSync();
    await tap(tester, find.text('保存'));
    expect(store.load().notes.single.title, '保留我的笔记');
  });

  testWidgets('最小窗口中使用分类、快速添加、搜索、完成与恢复', (tester) async {
    final store = await openApp(tester, compact: true);
    await tap(tester, find.text('工作'));
    await tester.enterText(find.byType(TextField).last, '整理合同');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(store.load().notes.single.categoryId, 'work');
    await tap(tester, find.byTooltip('置顶'));
    expect(store.load().notes.single.pinned, true);
    await tap(tester, find.byTooltip('标为完成'));
    expect(store.load().notes.single.done, true);
    await tester.enterText(find.byType(TextField).first, '合同');
    await tester.pumpAndSettle();
    expect(find.text('整理合同'), findsOneWidget);
    await tap(tester, find.byTooltip('恢复待办'));
    expect(store.load().notes.single.done, false);
    await tap(tester, find.byTooltip('清除搜索'));
    await tap(tester, find.byTooltip('更多操作'));
    await tap(tester, find.text('删除事项'));
    await tap(tester, find.text('删除'));
    expect(store.load().notes, isEmpty);
  });

  testWidgets('新建、编辑、查看即将到期，重启后保留事项', (tester) async {
    final store = await openApp(tester);
    await tap(tester, find.text('新建事项'));
    await tester.enterText(find.byType(TextField).at(2), '取快递');
    await tap(tester, find.text('明天 09:00'));
    await tap(tester, find.text('保存'));
    await tap(tester, find.text('即将到期'));
    await tap(tester, find.text('取快递'));
    await tester.enterText(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(TextField))
          .first,
      '寄快递',
    );
    await tap(tester, find.text('保存'));
    expect(store.load().notes.single.title, '寄快递');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(ShikeApp(store: store));
    await tester.pumpAndSettle();
    expect(find.text('寄快递'), findsOneWidget);
  });

  testWidgets('新分类可改名和删除，删除后保留事项；声音设置持久化', (tester) async {
    final store = await openApp(tester, compact: true);
    await tap(tester, find.byTooltip('新建分类'));
    await tester.enterText(find.byType(TextField).last, '旅行');
    await tap(tester, find.text('保存'));
    await tester.enterText(find.byType(TextField).last, '收拾行李');
    await tap(tester, find.byTooltip('添加到清单'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -270));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('管理旅行'));
    await tap(tester, find.text('编辑分类'));
    await tester.enterText(find.byType(TextField).last, '出差');
    await tap(tester, find.text('保存'));
    await tap(tester, find.byTooltip('管理出差'));
    await tap(tester, find.text('删除分类'));
    await tap(tester, find.text('删除'));
    expect(store.load().notes.single.categoryId, isNull);
    await tap(tester, find.text('设置'));
    await tap(tester, find.byType(Switch));
    await tap(tester, find.text('10 分钟'));
    await tap(tester, find.text('15 分钟'));
    await tap(tester, find.text('保存'));
    expect(store.load().sound, false);
    expect(store.load().snoozeMinutes, 15);
  });

  testWidgets('独立提醒到点和处理时不遮盖编辑器、不改变焦点或草稿', (tester) async {
    final when = DateTime.now().subtract(const Duration(minutes: 1));
    final note = Note(id: '1', title: '交材料', createdAt: when, reminder: when);
    final choice = Completer<String>();
    final calls = <MethodCall>[];
    final store = await openApp(
      tester,
      book: NoteBook.empty().copyWith(
        notes: [note],
        appearance: Appearance.dark,
        snoozeMinutes: 15,
      ),
      popup: (call) async {
        calls.add(call);
        if (call.method == 'show') return choice.future;
        return null;
      },
    );
    await tap(tester, find.text('新建事项'));
    await tester.enterText(find.byType(TextField).at(2), '还没写完的草稿');
    final focus = FocusManager.instance.primaryFocus;
    expect(focus, isNotNull);
    final due = [
      [note.id, when.millisecondsSinceEpoch],
    ];
    await fromDesktop(tester, 'remindersDue', due);
    await fromDesktop(tester, 'remindersDue', due);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'show');
    expect(calls.single.arguments, {
      'serial': 1,
      'note': note.toJson(),
      'minutes': 15,
      'appearance': 'dark',
      'failed': false,
    });
    expect(find.byType(ReminderCard), findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(focus));
    choice.complete('done');
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), ['show', 'idle']);
    expect(store.load().notes.single.done, isTrue);
    expect(find.text('还没写完的草稿'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(focus));
    await tap(tester, find.text('保存'));
    expect(store.load().notes.first.title, '还没写完的草稿');
    expect(store.load().notes.last.done, isTrue);
  });

  testWidgets('独立窗口只显示当前事项，长内容滚动时操作按钮保持可见', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 520);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(reminderWindow, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(reminderWindow, null);
      reminderWindow.setMethodCallHandler(null);
    });
    reminderMain();
    await tester.pump();
    expect(calls.single.method, 'ready');
    Future<void> present(int serial, String title, String body) async {
      final now = DateTime.now();
      const codec = StandardMethodCodec();
      await messenger.handlePlatformMessage(
        reminderWindow.name,
        codec.encodeMethodCall(
          MethodCall('present', {
            'serial': serial,
            'note': Note(
              id: '$serial',
              title: title,
              body: body,
              createdAt: now,
              reminder: now,
            ).toJson(),
            'appearance': 'dark',
            'minutes': 15,
            'failed': false,
          }),
        ),
        null,
      );
      await tester.pumpAndSettle();
      expect(find.text('全部事项'), findsNothing);
      expect(find.text(title), findsOneWidget);
      expect(calls.last.method, 'fit');
      expect(calls.last.arguments, [
        serial,
        tester.getSize(find.byType(ReminderCard)).height,
      ]);
    }

    await present(1, '出发', '');
    expect(tester.getSize(find.byType(ReminderCard)).height, lessThan(520));
    await tester.tap(find.text('15 分钟后提醒'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, [1, 'snooze']);
    await present(2, '工作清单' * 180, '正文' * 400);
    expect(find.text('出发'), findsNothing);
    final done = find.text('完成');
    final position = tester.getCenter(done);
    expect(done.hitTestable(), findsOneWidget);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(done), position);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(calls.last.arguments, [2, 'done']);
    tester.view.physicalSize = const Size(300, 240);
    await present(3, '小屏幕', '正文' * 180);
    await tester.tap(find.byTooltip('关闭本次提醒，保留待办'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, [3, 'dismiss']);
  });

  testWidgets('启动补提醒、稍后提醒后保留原计划', (tester) async {
    final time = DateTime.now().subtract(const Duration(days: 1));
    final store = await openApp(
      tester,
      compact: true,
      book: NoteBook.empty().copyWith(
        notes: [
          Note(
            id: '1',
            title: '提交材料',
            createdAt: time,
            reminder: time,
            repeat: RepeatRule.weekly,
          ),
        ],
      ),
    );
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('到点提醒'), findsNothing);
    final due = [
      ['1', time.millisecondsSinceEpoch],
    ];
    expect(await fromDesktop(tester, 'remindersDue', due), true);
    await tester.pumpAndSettle();
    expect(find.text('到点提醒'), findsOneWidget);
    expect(await fromDesktop(tester, 'prepareForTray'), true);
    await tap(tester, find.text('10 分钟后提醒'));
    expect(find.text('到点提醒'), findsNothing);
    final note = store.load().notes.single;
    expect(note.reminder, time);
    expect(note.dueAt!.isAfter(DateTime.now()), true);
    expect(await fromDesktop(tester, 'remindersDue', due), true);
    await tester.pumpAndSettle();
    expect(find.text('到点提醒'), findsNothing);
  });

  testWidgets('首次同步、延后、时区重载和完成均发送最新计划，已处理的回调不会重复响铃', (tester) async {
    final now = DateTime.now().subtract(const Duration(days: 1));
    final epoch = now.millisecondsSinceEpoch;
    final note = Note(id: 'n', title: '领快递', createdAt: now, reminder: now);
    final schedules = <Object?>[];
    final alerts = <Object?>[];
    final store = await openApp(
      tester,
      book: NoteBook.empty().copyWith(notes: [note], sound: false),
      host: (call) async {
        if (call.method == 'readAiSettings') return '';
        if (call.method == 'syncReminders') schedules.add(call.arguments);
        if (call.method == 'alert') alerts.add(call.arguments);
        return true;
      },
    );
    expect(schedules, [
      [
        ['n', epoch, epoch, 0],
      ],
    ]);
    final due = [
      ['n', epoch],
    ];
    await fromDesktop(tester, 'remindersDue', due);
    await tester.pumpAndSettle();
    await tap(tester, find.text('10 分钟后提醒'));
    final snooze = store.load().notes.single.dueAt!.millisecondsSinceEpoch;
    expect(schedules.last, [
      ['n', snooze, epoch, 0],
    ]);
    store.save(NoteBook.empty().copyWith(notes: [note]));
    expect(await fromDesktop(tester, 'refreshReminders'), true);
    await tester.pumpAndSettle();
    expect(schedules.last, [
      ['n', epoch, epoch, 0],
    ]);
    await fromDesktop(tester, 'remindersDue', due);
    await tester.pumpAndSettle();
    await tap(tester, find.text('完成'));
    expect(schedules, hasLength(4));
    expect(schedules.last, isEmpty);
    expect(await fromDesktop(tester, 'remindersDue', due), true);
    await tester.pumpAndSettle();
    expect(find.text('到点提醒'), findsNothing);
    expect(alerts, [false, true]);
  });

  testWidgets('关闭等待全部连续保存的原生确认', (tester) async {
    final responses = <Completer<bool>>[];
    final now = DateTime.now();
    final note = Note(id: '1', title: '取书', createdAt: now, reminder: now);
    await openApp(
      tester,
      book: NoteBook.empty().copyWith(notes: [note]),
      host: (call) {
        if (call.method == 'readAiSettings') return Future.value('');
        expect(call.method, 'syncReminders');
        final response = Completer<bool>();
        responses.add(response);
        return response.future;
      },
    );
    expect(responses, hasLength(1));
    await tap(tester, find.byTooltip('置顶'));
    Object? result;
    final closed = fromDesktop(
      tester,
      'prepareForTray',
    ).then((value) => result = value);
    await tap(tester, find.byTooltip('标为完成'));
    expect(responses, hasLength(1));
    expect(result, isNull);
    for (var i = 0; i < 2; i++) {
      responses[i].complete(true);
      await tester.pump();
      expect(responses, hasLength(i + 2));
      expect(result, isNull);
    }
    responses.last.complete(true);
    await tester.pumpAndSettle();
    expect(await closed, true);
  });

  testWidgets('前台降级时保护提醒，重试成功后才允许收起', (tester) async {
    var available = false;
    final past = DateTime.now().subtract(const Duration(hours: 1));
    final note = Note(id: '1', title: '归还钥匙', createdAt: past, reminder: past);
    await openApp(
      tester,
      book: NoteBook.empty().copyWith(notes: [note]),
      host: (call) async => call.method == 'readAiSettings'
          ? ''
          : call.method == 'syncReminders' && available,
    );
    expect(find.text('到点提醒'), findsOneWidget);
    await tap(tester, find.byTooltip('关闭本次提醒，保留待办'));
    expect(await fromDesktop(tester, 'prepareForTray'), false);
    await tester.pumpAndSettle();
    expect(find.textContaining('无法收起到托盘'), findsOneWidget);
    expect(await fromDesktop(tester, 'prepareForTray', true), true);
    available = true;
    expect(await fromDesktop(tester, 'prepareForTray'), true);
  });

  testWidgets('加载失败时不会清除原生计划，允许完全退出', (tester) async {
    final schedules = <Object?>[];
    final store = await openApp(
      tester,
      host: (call) async {
        if (call.method == 'readAiSettings') return '';
        if (call.method == 'syncReminders') schedules.add(call.arguments);
        return true;
      },
    );
    store.file.parent.createSync(recursive: true);
    store.file.writeAsStringSync('broken');
    expect(await fromDesktop(tester, 'refreshReminders'), false);
    await tester.pumpAndSettle();
    expect(find.text('重新加载'), findsOneWidget);
    expect(schedules, hasLength(1));
    expect(await fromDesktop(tester, 'prepareForTray'), false);
    expect(await fromDesktop(tester, 'prepareForTray', true), true);
  });

  testWidgets('排队提醒尚未展示时收起窗口需要确认，取消后仍可处理', (tester) async {
    final now = DateTime.now().subtract(const Duration(minutes: 1));
    final notes = [
      for (final name in ['甲', '乙'])
        Note(id: name, title: name, createdAt: now, reminder: now),
    ];
    await openApp(tester, book: NoteBook.empty().copyWith(notes: notes));
    await fromDesktop(tester, 'remindersDue', [
      for (final n in notes) [n.id, now.millisecondsSinceEpoch],
    ]);
    await tester.pumpAndSettle();
    final close = fromDesktop(tester, 'prepareForTray');
    await tester.pumpAndSettle();
    expect(find.text('还有未查看的提醒'), findsOneWidget);
    await tap(tester, find.text('取消'));
    expect(await close, false);
    await tap(tester, find.byTooltip('关闭本次提醒，保留待办'));
    expect(find.text('到点提醒'), findsOneWidget);
    await tap(tester, find.byTooltip('关闭本次提醒，保留待办'));
    expect(find.text('到点提醒'), findsNothing);
    expect(await fromDesktop(tester, 'prepareForTray'), true);
  });

  testWidgets('关闭前检查快速输入和新建编辑器，取消后保留草稿', (tester) async {
    final store = await openApp(tester, compact: true);
    await tester.enterText(find.byType(TextField).last, '草稿');
    final quick = fromDesktop(tester, 'prepareForTray');
    await tester.pumpAndSettle();
    await tap(tester, find.text('取消'));
    expect(await quick, false);
    expect(find.text('草稿'), findsOneWidget);
    final exit = fromDesktop(tester, 'prepareForTray', true);
    await tester.pumpAndSettle();
    expect(find.text('放弃并退出'), findsOneWidget);
    await tap(tester, find.text('取消'));
    expect(await exit, false);
    await tester.enterText(find.byType(TextField).last, '');
    await fromDesktop(tester, 'newNote');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(2), '新事项');
    final editor = fromDesktop(tester, 'prepareForTray');
    await tester.pumpAndSettle();
    await tap(tester, find.text('放弃并收起'));
    expect(await editor, true);
    expect(store.load().notes, isEmpty);
  });
}
