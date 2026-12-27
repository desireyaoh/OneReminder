import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shike/notes.dart';

void main() {
  final scheduled = DateTime(2026, 12, 25, 9, 15);
  Note task([RepeatRule repeat = RepeatRule.once]) => Note(
    id: 'abc',
    title: '提交日报',
    body: '第一行\n第二行 📌',
    categoryId: 'work',
    createdAt: DateTime(2026, 12, 24, 22, 30),
    reminder: scheduled,
    repeat: repeat,
  );

  group('提醒与完成', () {
    test('单次提醒从指定时刻生效，完成后保留时间，撤销后再次生效', () {
      final original = task();
      expect(
        original.isDue(scheduled.subtract(const Duration(milliseconds: 1))),
        isFalse,
      );
      expect(original.isDue(scheduled), isTrue);
      final done = original.toggleDone(scheduled);
      expect(done.done, isTrue);
      expect(done.dueAt, scheduled);
      expect(done.isDue(scheduled), isFalse);
      expect(done.toggleDone(scheduled).isDue(scheduled), isTrue);
      expect(original.done, isFalse);
    });

    test('无提醒的记事可以单独完成', () {
      final note = Note(id: 'x', title: '随笔', createdAt: scheduled);
      expect(note.isDue(scheduled), isFalse);
      expect(note.toggleDone(scheduled).done, isTrue);
    });

    test('稍后提醒覆盖本次时间，置顶与移出分类均不会改变提醒时间', () {
      final until = scheduled.add(const Duration(minutes: 10));
      final later = task().snooze(until).withPin(true).withCategory(null);
      expect(later.pinned, isTrue);
      expect(later.categoryId, isNull);
      expect(later.reminder, scheduled);
      expect(later.dueAt, until);
      expect(later.isDue(scheduled), isFalse);
      expect(later.isDue(until), isTrue);
    });

    test('稍后再完成每日任务，下次仍按原来时间提醒', () {
      final until = scheduled.add(const Duration(minutes: 10));
      final next = task(RepeatRule.daily).snooze(until).toggleDone(until);
      expect(next.done, isFalse);
      expect(next.snoozedUntil, isNull);
      expect(next.dueAt, DateTime(2026, 12, 26, 9, 15));
    });

    test('每天提醒跨年补办后取最近一个未来时刻', () {
      final note = task(RepeatRule.daily);
      final morning = DateTime(2027, 1, 1, 8);
      expect(note.toggleDone(morning).dueAt, DateTime(2027, 1, 1, 9, 15));
      final atDueTime = DateTime(2027, 1, 1, 9, 15);
      expect(note.toggleDone(atDueTime).dueAt, DateTime(2027, 1, 2, 9, 15));
    });

    test('每周任务提前完成、错过数周或延后处理仍按原星期和时刻提醒', () {
      final note = task(RepeatRule.weekly);
      expect(
        note.toggleDone(DateTime(2026, 12, 1)).dueAt,
        DateTime(2027, 1, 1, 9, 15),
      );
      expect(
        note.toggleDone(DateTime(2027, 1, 13)).dueAt,
        DateTime(2027, 1, 15, 9, 15),
      );
      final until = DateTime(2027, 1, 15, 11, 20);
      expect(
        note.snooze(until).toggleDone(until).dueAt,
        DateTime(2027, 1, 22, 9, 15),
      );
    });
  });

  group('本地数据', () {
    late Directory temp;
    late NoteStore store;
    late NoteBook book;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('shike_notes_test_');
      store = NoteStore(temp);
      book = NoteBook.empty().copyWith(
        notes: [
          task(RepeatRule.weekly)
              .withPin(true)
              .snooze(DateTime(2026, 12, 25, 10)),
        ],
        sound: false,
        snoozeMinutes: 15,
      );
    });

    tearDown(() => temp.deleteSync(recursive: true));

    test('首次启动仅创建默认分类，未修改时不写文件', () {
      final blank = store.load();
      expect(blank.notes, isEmpty);
      expect(blank.aiTypingEnabled, isFalse);
      expect(blank.categories.map((c) => c.name), ['工作', '生活', '学习']);
      expect(blank.sound, isTrue);
      expect(blank.snoozeMinutes, 10);
      expect(store.file.existsSync(), isFalse);
      expect(() => blank.categories.clear(), throwsUnsupportedError);
    });

    test('仅明确开启后启用打字识别，旧数据或恢复备份时保持关闭', () {
      final legacy = book.toJson()..remove('aiTypingEnabled');
      expect(NoteBook.fromJson(legacy).aiTypingEnabled, isFalse);
      legacy['aiTypingEnabled'] = 'true';
      expect(NoteBook.fromJson(legacy).aiTypingEnabled, isFalse);
      store.save(book.copyWith(aiTypingEnabled: true));
      final enabled = store.load();
      expect(enabled.aiTypingEnabled, isTrue);
      expect(enabled.copyWith(sound: true).aiTypingEnabled, isTrue);
      store.save(enabled.copyWith(aiTypingEnabled: false));
      store.file.writeAsStringSync('损坏');
      expect(store.load().aiTypingEnabled, isFalse);
      expect(store.recoveredFromBackup, isTrue);
    });

    test('重启后完整还原分类、置顶、正文、设置与稍后提醒，错过的提醒立即生效', () {
      store.save(book);
      final restored = NoteStore(temp).load();
      expect(jsonEncode(restored), jsonEncode(book));
      expect(restored.notes.single.isDue(scheduled), isFalse);
      expect(restored.notes.single.isDue(DateTime(2026, 12, 26)), isTrue);
      final completed = task().toggleDone(scheduled);
      store.save(restored.copyWith(notes: [completed]));
      expect(NoteStore(temp).load().notes.single.completedAt, scheduled);
    });

    test('主文件损坏后加载上个有效版本，恢复后再保存也保留备份和损坏原件', () {
      store.save(book);
      store.save(book.copyWith(sound: true));
      store.file.writeAsStringSync('损坏');
      final reopened = NoteStore(temp);
      final restored = reopened.load();
      expect(reopened.recoveredFromBackup, isTrue);
      expect(jsonEncode(restored), jsonEncode(book));
      reopened.save(restored.copyWith(snoozeMinutes: 30));
      expect(reopened.recoveredFromBackup, isFalse);
      expect(reopened.load().snoozeMinutes, 30);
      expect(
        File('${store.file.path}.bak').readAsStringSync(),
        jsonEncode(book),
      );
      final damaged = temp.listSync().whereType<File>().singleWhere(
        (entry) => entry.path.contains('.corrupt-'),
      );
      expect(damaged.readAsStringSync(), '损坏');
    });

    test('主文件意外丢失后仍然可以加载备份', () {
      store.save(book);
      store.save(book.copyWith(sound: true));
      store.file.deleteSync();
      expect(store.load().sound, isFalse);
      expect(store.recoveredFromBackup, isTrue);
    });

    test('没有可用备份时不会覆盖损坏的主文件', () {
      store.file.writeAsStringSync('{"version":1,"notes":null}');
      expect(store.load, throwsFormatException);
      expect(() => store.save(book), throwsFormatException);
      expect(store.file.readAsStringSync(), '{"version":1,"notes":null}');
    });

    test('遇到新版数据避免回退及覆盖', () {
      store.save(book);
      store.save(book.copyWith(sound: true));
      store.file.writeAsStringSync('{"version":2}');
      expect(store.load, throwsUnsupportedError);
      expect(() => store.save(book), throwsUnsupportedError);
      expect(store.file.readAsStringSync(), '{"version":2}');
    });

    test('拒绝写入重复标识，保留上次保存的数据', () {
      store.save(book);
      final duplicate = book.copyWith(notes: [task(), task()]);
      expect(() => store.save(duplicate), throwsFormatException);
      expect(store.load().toJson(), book.toJson());
    });

    test('写临时文件失败时上次保存的数据仍然可用', () {
      store.save(book);
      Directory('${store.file.path}.tmp').createSync();
      expect(
        () => store.save(book.copyWith(notes: [])),
        throwsA(isA<FileSystemException>()),
      );
      expect(jsonEncode(store.load()), jsonEncode(book));
    });
  });
}
