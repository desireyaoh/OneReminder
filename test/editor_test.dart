import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shike/editor.dart';
import 'package:shike/notes.dart';

Future<Note? Function()> _openEditor(
  WidgetTester tester, {
  Note? note,
  DateTime? initialReminder,
  String? initialCategoryId,
  Size size = const Size(1140, 760),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  Note? result;
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'CN')],
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await showNoteEditor(
                context,
                categories: const [
                  NoteCategory(id: 'work', name: '工作', color: 0xFF4775EF),
                  NoteCategory(id: 'home', name: '生活', color: 0xFF10AC91),
                ],
                note: note,
                initialReminder: initialReminder,
                initialCategoryId: initialCategoryId,
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
  return () => result;
}

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Esc 关闭编辑器，不提交修改', (tester) async {
    final saved = await _openEditor(tester);
    await tester.enterText(find.byType(TextField).first, '暂时取消');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(saved(), isNull);
  });

  testWidgets('为已完成事项重设提醒时恢复为待办', (tester) async {
    final completed = Note(
      id: 'done',
      title: '寄件',
      createdAt: DateTime(2022),
      completedAt: DateTime(2022, 1, 2),
    );
    final saved = await _openEditor(tester, note: completed);
    await _tap(tester, '10 分钟后');
    expect(find.text('保存新提醒后，此事项将恢复为待办。'), findsOneWidget);
    await _tap(tester, '保存');
    expect(saved()?.done, isFalse);
    expect(saved()?.reminder, isNotNull);
  });

  testWidgets('新建事项，验证标题并用 Ctrl+Enter 保存', (tester) async {
    final saved = await _openEditor(tester, initialCategoryId: 'work');
    expect(find.text('工作'), findsOneWidget);
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.first).focusNode!.hasFocus, isTrue);
    await tester.enterText(fields.first, '  ');
    await _tap(tester, '保存');
    expect(find.text('请输入事项标题'), findsOneWidget);
    await tester.enterText(fields.first, ' 整理照片 ');
    await _tap(tester, '工作');
    await _tap(tester, '生活');
    await _tap(tester, '置顶');
    await tester.enterText(fields.at(1), '整理相册\n备份');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(saved()?.title, '整理照片');
    expect(saved()?.body, '整理相册\n备份');
    expect(saved()?.categoryId, 'home');
    expect(saved()?.pinned, true);
    expect(saved()?.reminder, isNull);
  });

  testWidgets('快捷设置明天、验证 24 小时制并设为每周', (tester) async {
    final saved = await _openEditor(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '周会');
    await _tap(tester, '明天 09:00');
    await _tap(tester, '单次');
    await _tap(tester, '每周');
    await tester.enterText(fields.at(2), '24');
    await _tap(tester, '保存');
    expect(find.text('请填写有效的时、分'), findsOneWidget);
    await tester.enterText(fields.at(2), '14');
    await tester.enterText(fields.at(3), '30');
    await _tap(tester, '保存');
    final now = DateTime.now();
    expect(
      saved()?.reminder,
      DateTime(now.year, now.month, now.day + 1, 14, 30),
    );
    expect(saved()?.repeat, RepeatRule.weekly);
  });

  testWidgets('小窗口可打开日期选择，拦截过期新提醒', (tester) async {
    final past = DateTime.now().subtract(const Duration(days: 1));
    final saved = await _openEditor(
      tester,
      initialReminder: past,
      size: const Size(760, 490),
    );
    await tester.enterText(find.byType(TextField).first, '散步');
    await _tap(tester, '保存');
    expect(find.text('请选择未来的提醒时间'), findsOneWidget);
    await _tap(tester, '${past.year}年${past.month}月${past.day}日');
    expect(find.text('选择提醒日期'), findsOneWidget);
    await _tap(tester, '确定');
    await _tap(tester, '1 小时后');
    await _tap(tester, '单次');
    await _tap(tester, '每天');
    await _tap(tester, '保存');
    expect(saved()?.repeat, RepeatRule.daily);
    expect(saved()!.reminder!.isAfter(DateTime.now()), isTrue);
    expect(tester.takeException(), isNull);
  });

  final old = Note(
    id: 'existing',
    title: '取快递',
    createdAt: DateTime(2020),
    reminder: DateTime(2020, 5, 2, 13, 10, 15),
    repeat: RepeatRule.daily,
    snoozedUntil: DateTime(2090),
  );

  testWidgets('修改文字不改变原定时间及延后状态', (tester) async {
    final saved = await _openEditor(tester, note: old);
    await tester.enterText(find.byType(TextField).first, '去取快递');
    await _tap(tester, '保存');
    expect(saved()?.id, old.id);
    expect(saved()?.createdAt, old.createdAt);
    expect(saved()?.reminder, old.reminder);
    expect(saved()?.snoozedUntil, old.snoozedUntil);
  });

  testWidgets('移除提醒时清除重复和延后', (tester) async {
    final saved = await _openEditor(tester, note: old);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await _tap(tester, '保存');
    expect(saved()?.title, old.title);
    expect(saved()?.reminder, isNull);
    expect(saved()?.snoozedUntil, isNull);
    expect(saved()?.repeat, RepeatRule.once);
  });
}
