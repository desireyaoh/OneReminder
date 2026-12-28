import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodCall, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shike/ai_settings.dart';
import 'package:shike/main.dart';
import 'package:shike/notes.dart';
import 'package:shike/recognition.dart';
import 'package:shike/speech.dart';

import 'home_test.dart' show fromDesktop, openApp, tap;

const _settings = AiSettings.forTesting(apiKey: 'test-placeholder');

class _Host {
  final schedules = <List>[];
  String storedKey = '';
  bool refuse = false;
  int writes = 0;

  Future<Object?> call(MethodCall call) async {
    switch (call.method) {
      case 'readOpenAiKey':
        if (refuse) throw PlatformException(code: 'read');
        return storedKey;
      case 'writeOpenAiKey':
        if (refuse) throw PlatformException(code: 'write');
        writes++;
        storedKey = call.arguments as String;
        return null;
      case 'syncReminders':
        schedules.add(call.arguments as List);
        return true;
      case 'trayReady':
        return true;
      case 'version':
        return '1.2.3+23';
      default:
        return null;
    }
  }
}

class _Speech implements SpeechInput {
  int starts = 0;
  int cancels = 0;
  final wav = Uint8List.fromList('RIFF'.codeUnits);

  @override
  Future<void> start() async => starts++;
  @override
  Future<Uint8List> stop() async => wav;
  @override
  Future<void> cancel() async => cancels++;
}

class _Recognizer implements ReminderRecognizer {
  final requests = <List<String>>[];
  final recordings = <Uint8List>[];
  final replies = <FutureOr<Recognition> Function()>[];
  int cancels = 0;

  @override
  void cancel() => cancels++;

  @override
  Future<Recognition> recognize(
    AiSettings settings,
    List<String> inputs,
    DateTime now,
  ) async {
    expect(settings.enabled, isTrue);
    requests.add(inputs);
    return replies.removeAt(0)();
  }

  @override
  Future<Recognition> recognizeAudio(
    AiSettings settings,
    List<String> inputs,
    Uint8List wav,
    DateTime now,
  ) async {
    expect(settings.validationError, isNull);
    requests.add(inputs);
    recordings.add(wav);
    return replies.removeAt(0)();
  }
}

Future<NoteStore> _open(
  WidgetTester tester, {
  required _Recognizer recognizer,
  _Host? host,
  _Speech? speech,
  AiSettings aiSettings = _settings,
  bool typingEnabled = true,
  bool compact = false,
}) => openApp(
  tester,
  book: NoteBook.empty().copyWith(aiTypingEnabled: typingEnabled),
  aiSettings: aiSettings,
  host: (host ?? _Host()).call,
  recognizer: recognizer,
  speech: speech ?? _Speech(),
  compact: compact,
);

Future<void> _enter(WidgetTester tester, String value) async {
  await tester.enterText(find.byType(TextField).last, value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

Future<void> _firstRecording(WidgetTester tester) async {
  await tap(tester, find.byTooltip('语音创建提醒'));
  await tap(tester, find.text('继续录音'));
}

void main() {
  testWidgets('设置中的联通测试只发送样例，未确认、取消或认证失败不上传录音', (tester) async {
    final now = DateTime.now();
    final speech = _Speech();
    final ai = _Recognizer()
      ..replies.addAll([
        () => throw const RecognitionException('验证失败', statusCode: 401),
        () => Recognition(
          title: '开会',
          reminder: DateTime(now.year, now.month, now.day + 1, 15),
        ),
        () => Recognition(
          title: '取快递',
          reminder: DateTime(now.year, now.month, now.day + 2, 9, 30),
          transcript: '后天上午九点半取快递',
        ),
      ]);
    final store = await _open(
      tester,
      recognizer: ai,
      speech: speech,
      typingEnabled: false,
    );
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('测试识别'));
    expect(ai.requests, isEmpty);
    await tap(tester, find.text('取消'));
    expect(ai.requests, isEmpty);
    await tap(tester, find.text('测试识别'));
    await tap(tester, find.text('开始测试'));
    expect(find.textContaining('语音未发送'), findsOneWidget);
    expect(ai.recordings, isEmpty);
    await tap(tester, find.text('完成'));
    await tap(tester, find.text('测试识别'));
    await tap(tester, find.text('开始测试'));
    expect(find.textContaining('语音通过'), findsOneWidget);
    expect(find.textContaining('文字通过'), findsOneWidget);
    expect(String.fromCharCodes(ai.recordings.single.take(4)), 'RIFF');
    expect(speech.starts, 0);
    expect(store.load().notes, isEmpty);
    await tap(tester, find.text('完成'));
    await tap(tester, find.text('取消'));
  });

  testWidgets('文字建提醒沿用分类、同步周期到托盘，撤销后清除计划', (tester) async {
    final host = _Host();
    final time = DateTime.now().add(const Duration(days: 1));
    final ai = _Recognizer()
      ..replies.add(
        () => Recognition(
          title: '开会',
          body: '带电脑',
          reminder: time,
          repeat: RepeatRule.weekly,
        ),
      );
    final store = await _open(
      tester,
      host: host,
      recognizer: ai,
      compact: true,
    );
    await tap(tester, find.text('工作'));
    await _enter(tester, '每周一下午三点开会，带电脑');
    await tester.pumpAndSettle();
    final item = store.load().notes.single;
    expect(item.categoryId, 'work');
    expect(item.title, '开会');
    expect(item.body, '带电脑');
    expect(item.reminder, time);
    expect(item.repeat, RepeatRule.weekly);
    expect(host.schedules.last.single, [
      item.id,
      time.millisecondsSinceEpoch,
      time.millisecondsSinceEpoch,
      7,
    ]);
    await tap(tester, find.text('撤销'));
    expect(store.load().notes, isEmpty);
    expect(host.schedules.last, isEmpty);
  });

  testWidgets('追问保留首句，语音回答自动保存，结束后清空上下文', (tester) async {
    final ai = _Recognizer()
      ..replies.addAll([
        () => const Recognition(question: '明天几点提醒你？'),
        () => Recognition(
          title: '开会',
          transcript: '下午三点',
          reminder: DateTime.now().add(const Duration(days: 1)),
        ),
        () => const Recognition(title: '取书'),
      ]);
    final store = await _open(
      tester,
      recognizer: ai,
      speech: _Speech(),
      compact: true,
    );
    await _enter(tester, '明天提醒我开会');
    await tester.pumpAndSettle();
    expect(find.text('明天几点提醒你？'), findsOneWidget);
    expect(store.load().notes, isEmpty);
    final closed = fromDesktop(tester, 'prepareForTray');
    await tester.pumpAndSettle();
    await tap(tester, find.text('取消'));
    expect(await closed, isFalse);
    await _firstRecording(tester);
    await tap(tester, find.text('结束录音'));
    expect(ai.requests.last, ['明天提醒我开会']);
    expect(ai.recordings, hasLength(1));
    expect(store.load().notes.single.title, '开会');
    expect(find.text('明天几点提醒你？'), findsNothing);
    await _enter(tester, '取书');
    await tester.pumpAndSettle();
    expect(ai.requests.last, ['取书']);
    expect(store.load().notes, hasLength(2));
  });

  testWidgets('录音需先告知上传去向，取消不上传，录满 30 秒提交并可撤销', (tester) async {
    final speech = _Speech();
    final ai = _Recognizer()
      ..replies.add(
        () => const Recognition(title: '买牛奶', transcript: '记一下买牛奶'),
      );
    final store = await _open(tester, speech: speech, recognizer: ai);
    final mic = find.byTooltip('语音创建提醒');
    await tap(tester, mic);
    expect(find.textContaining('api.openai.com'), findsOneWidget);
    expect(find.textContaining(_settings.model), findsOneWidget);
    await tap(tester, find.text('取消'));
    expect(speech.starts, 0);
    await _firstRecording(tester);
    await tap(tester, find.byTooltip('取消本次操作'));
    expect(speech.cancels, 1);
    expect(ai.requests, isEmpty);
    await tap(tester, mic);
    expect(speech.starts, 2);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(store.load().notes.single.title, '买牛奶');
    expect(ai.recordings.single, speech.wav);
    expect(ai.requests.single, isEmpty);
    await tap(tester, find.text('撤销'));
    expect(store.load().notes, isEmpty);
  });

  testWidgets('打字关闭 AI 时保护本地草稿，语音追问仍可用语音或文字补答', (tester) async {
    final speech = _Speech();
    final ai = _Recognizer()
      ..replies.addAll([
        () => const Recognition(transcript: '提醒我开会', question: '哪天开会？'),
        () => const Recognition(transcript: '明天', question: '明天几点？'),
        () => Recognition(
          title: '开会',
          reminder: DateTime.now().add(const Duration(days: 1)),
        ),
      ]);
    final store = await _open(
      tester,
      typingEnabled: false,
      speech: speech,
      recognizer: ai,
      compact: true,
    );
    await tester.enterText(find.byType(TextField).last, '私人草稿');
    await tap(tester, find.byTooltip('语音创建提醒'));
    expect(speech.starts, 0);
    expect(find.text('私人草稿'), findsOneWidget);
    await tap(tester, find.byTooltip('添加到清单'));
    expect(ai.requests, isEmpty);
    await _firstRecording(tester);
    await tap(tester, find.text('结束录音'));
    expect(find.text('提醒我开会'), findsOneWidget);
    expect(find.text('哪天开会？'), findsOneWidget);
    await tap(tester, find.byTooltip('语音创建提醒'));
    await tap(tester, find.text('结束录音'));
    expect(find.text('明天几点？'), findsOneWidget);
    expect(find.byTooltip('发送 AI 回答'), findsOneWidget);
    expect(store.load().notes.single.title, '私人草稿');
    await _enter(tester, '下午三点');
    await tester.pumpAndSettle();
    expect(ai.requests, [
      [],
      ['提醒我开会'],
      ['提醒我开会', '明天', '下午三点'],
    ]);
    expect(ai.recordings, hasLength(2));
    expect(store.load().notes.first.title, '开会');
    expect(store.load().notes.first.reminder, isNotNull);
    expect(store.load().aiTypingEnabled, isFalse);
    expect(find.byTooltip('添加到清单'), findsOneWidget);
  });

  testWidgets('语音上传失败保留当次录音，手动重试只重发原请求，可放弃', (tester) async {
    final speech = _Speech();
    final ai = _Recognizer()
      ..replies.addAll([
        () => throw const RecognitionException('语音服务超时'),
        () => const Recognition(title: '开会', transcript: '开会'),
        () => throw const RecognitionException('语音服务超时'),
      ]);
    final store = await _open(tester, speech: speech, recognizer: ai);
    await tester.enterText(find.byType(TextField).last, '明天下午三点');
    await _firstRecording(tester);
    await tap(tester, find.text('结束录音'));
    expect(find.text('语音服务超时'), findsOneWidget);
    expect(ai.requests.single, ['明天下午三点']);
    expect(store.load().notes, isEmpty);
    await tap(tester, find.text('重试'));
    expect(ai.requests.last, ai.requests.first);
    expect(ai.recordings.last, same(ai.recordings.first));
    expect(speech.starts, 1);
    expect(store.load().notes.single.title, '开会');
    await tap(tester, find.byTooltip('语音创建提醒'));
    await tap(tester, find.text('结束录音'));
    await tap(tester, find.byTooltip('放弃本次录音'));
    expect(ai.requests, hasLength(3));
    expect(find.text('重试'), findsNothing);
    expect(store.load().notes, hasLength(1));
  });

  testWidgets('语音结果写入失败保留转写，重新提交不降级为普通待办', (tester) async {
    final time = DateTime.now().add(const Duration(days: 1));
    final ai = _Recognizer()
      ..replies.addAll([
        () => Recognition(title: '开会', transcript: '明早九点开会', reminder: time),
        () => Recognition(title: '开会', reminder: time),
      ]);
    final store = await _open(
      tester,
      typingEnabled: false,
      speech: _Speech(),
      recognizer: ai,
    );
    final obstruction = Directory('${store.file.path}.tmp')..createSync();
    await _firstRecording(tester);
    await tap(tester, find.text('结束录音'));
    expect(store.load().notes, isEmpty);
    expect(find.text('明早九点开会'), findsOneWidget);
    obstruction.deleteSync();
    await tap(tester, find.byTooltip('发送 AI 回答'));
    expect(ai.requests.last, ['明早九点开会']);
    expect(store.load().notes.single.reminder, time);
  });

  testWidgets('切换分类后丢弃语音识别的迟到结果', (tester) async {
    final result = Completer<Recognition>();
    final ai = _Recognizer()..replies.add(() => result.future);
    final store = await _open(tester, speech: _Speech(), recognizer: ai);
    await _firstRecording(tester);
    await tester.tap(find.text('结束录音'));
    await tester.pump();
    expect(ai.recordings, hasLength(1));
    await tester.tap(find.text('工作'));
    await tester.pumpAndSettle();
    expect(ai.cancels, 1);
    result.complete(const Recognition(title: '读书', transcript: '记一下读书'));
    await tester.pumpAndSettle();
    expect(store.load().notes, isEmpty);
    expect(find.text('记一下读书'), findsNothing);
  });

  testWidgets('未检测到密钥时禁用 AI 开关和录音，打字仍只写本机', (tester) async {
    final speech = _Speech();
    final ai = _Recognizer();
    final store = await _open(
      tester,
      recognizer: ai,
      speech: speech,
      aiSettings: const AiSettings.forTesting(apiKey: ''),
      compact: true,
    );
    expect(find.textContaining('本地待办，点 AI'), findsOneWidget);
    await tap(tester, find.byTooltip('语音创建提醒'));
    expect(find.textContaining('OPENAI_API_KEY'), findsOneWidget);
    expect(find.byKey(const ValueKey('openAiKey')), findsOneWidget);
    expect(find.textContaining('gpt-6.3-astra'), findsOneWidget);
    final toggle = tester.widget<Switch>(
      find.byKey(const ValueKey('aiTypingEnabled')),
    );
    expect(toggle.onChanged, isNull);
    expect(toggle.value, isFalse);
    expect(speech.starts, 0);
    await tap(tester, find.byTooltip('关闭'));
    await _enter(tester, '明天下午三点提醒我开会');
    expect(store.load().notes.single.title, '明天下午三点提醒我开会');
    expect(store.load().notes.single.reminder, isNull);
    expect(ai.requests, isEmpty);
  });

  testWidgets('切换分类取消识别，迟到的回复不会写入，普通模式不联网', (tester) async {
    final result = Completer<Recognition>();
    final ai = _Recognizer()..replies.add(() => result.future);
    final store = await _open(tester, recognizer: ai);
    await _enter(tester, '明天开会');
    await tester.tap(find.text('工作'));
    await tester.pumpAndSettle();
    expect(ai.cancels, 1);
    result.complete(const Recognition(title: '开会'));
    await tester.pumpAndSettle();
    expect(store.load().notes, isEmpty);
    expect(find.text('明天开会'), findsOneWidget);
    await tap(tester, find.byTooltip('文字输入切换为普通待办'));
    await tap(tester, find.byTooltip('添加到清单'));
    expect(ai.requests, hasLength(1));
    expect(store.load().notes.single.title, '明天开会');
  });

  testWidgets('网络和磁盘写入失败保留输入，返回原文可编辑', (tester) async {
    final ai = _Recognizer()
      ..replies.addAll([
        () => throw const RecognitionException('无法连接 AI 服务'),
        () => const Recognition(question: '几点提醒你？'),
        () => const Recognition(title: '开会'),
      ]);
    final store = await _open(tester, recognizer: ai);
    await _enter(tester, '明天开会');
    await tester.pumpAndSettle();
    expect(find.text('无法连接 AI 服务'), findsOneWidget);
    expect(find.text('明天开会'), findsOneWidget);
    await tap(tester, find.byTooltip('识别并添加'));
    await tap(tester, find.text('返回原文'));
    expect(find.text('明天开会'), findsOneWidget);
    final obstruction = Directory('${store.file.path}.tmp')..createSync();
    await tap(tester, find.byTooltip('识别并添加'));
    expect(store.load().notes, isEmpty);
    expect(find.text('明天开会'), findsOneWidget);
    obstruction.deleteSync();
  });

  testWidgets('手动配置密钥后立即启用，重新打开不回填，取消不改动，移除后停用', (tester) async {
    final host = _Host();
    const empty = AiSettings.forTesting(apiKey: '');
    final store = await _open(
      tester,
      recognizer: _Recognizer(),
      host: host,
      aiSettings: empty,
      typingEnabled: false,
      compact: true,
    );
    final field = find.byKey(const ValueKey('openAiKey'));
    final toggle = find.byKey(const ValueKey('aiTypingEnabled'));
    await tap(tester, find.text('设置'));
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.enterText(field, '  example-credential  ');
    await tester.pumpAndSettle();
    await tap(tester, toggle);
    await tap(tester, find.text('保存'));
    expect(host.storedKey, 'example-credential');
    expect(find.byTooltip('识别并添加'), findsOneWidget);
    expect(store.file.readAsStringSync(), isNot(contains(host.storedKey)));
    expect(
      File('${store.file.path}.bak').readAsStringSync(),
      isNot(contains(host.storedKey)),
    );
    final restored = await loadAiSettings(empty);
    expect(restored.apiKey, host.storedKey);
    await tap(tester, find.text('设置'));
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .controller
          .text,
      isEmpty,
    );
    await tester.enterText(field, 'discarded');
    await tap(tester, find.text('取消'));
    expect(host.writes, 1);
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('移除'));
    await tap(tester, find.text('撤回移除'));
    await tap(tester, find.text('移除'));
    await tap(tester, find.text('保存'));
    expect(host.storedKey, isEmpty);
    expect(store.load().aiTypingEnabled, isFalse);
    expect(find.textContaining('本地待办，点 AI'), findsOneWidget);
  });

  testWidgets('凭据错误不切换账户，替换和清除后正确恢复环境变量', (tester) async {
    final host = _Host()..storedKey = 'original';
    await _open(
      tester,
      recognizer: _Recognizer(),
      host: host,
      aiSettings: _settings.withSavedKey(host.storedKey),
    );
    final field = find.byKey(const ValueKey('openAiKey'));
    await tap(tester, find.text('设置'));
    await tester.enterText(field, 'invalid key');
    await tap(tester, find.text('保存'));
    expect(host.writes, 0);
    expect(find.textContaining('密钥格式无效'), findsOneWidget);
    host.refuse = true;
    expect((await loadAiSettings(_settings)).validationError, isNotNull);
    await tester.enterText(field, 'replacement');
    await tap(tester, find.text('保存'));
    expect(host.storedKey, 'original');
    expect(find.textContaining('无法更新 Windows 凭据'), findsOneWidget);
    host.refuse = false;
    await tap(tester, find.text('保存'));
    expect((await loadAiSettings(_settings)).apiKey, 'replacement');
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('移除'));
    await tap(tester, find.text('保存'));
    expect((await loadAiSettings(_settings)).apiKey, _settings.apiKey);
    expect(find.byTooltip('识别并添加'), findsOneWidget);
  });

  testWidgets('开关保存后生效，原有草稿留在本机，重启后沿用选择且不写入密钥', (tester) async {
    final ai = _Recognizer()..replies.add(() => const Recognition(title: '取书'));
    final speech = _Speech();
    final store = await _open(
      tester,
      recognizer: ai,
      speech: speech,
      typingEnabled: false,
      compact: true,
    );
    final toggle = find.byKey(const ValueKey('aiTypingEnabled'));
    await tester.enterText(find.byType(TextField).last, '本机草稿');
    await tap(tester, find.byTooltip('AI 智能提醒设置'));
    expect(find.textContaining('已检测到 OPENAI_API_KEY'), findsOneWidget);
    expect(find.textContaining('gpt-6.3-astra'), findsOneWidget);
    expect(find.textContaining(_settings.apiKey), findsNothing);
    await tap(tester, toggle);
    await tap(tester, find.byTooltip('关闭'));
    expect(store.load().aiTypingEnabled, isFalse);
    await tap(tester, find.byTooltip('AI 智能提醒设置'));
    await tap(tester, toggle);
    await tap(tester, find.text('保存'));
    expect(store.load().aiTypingEnabled, isTrue);
    await tap(tester, find.byTooltip('语音创建提醒'));
    expect(speech.starts, 0);
    expect(find.text('继续录音'), findsNothing);
    await tap(tester, find.byTooltip('添加到清单'));
    expect(store.load().notes.single.title, '本机草稿');
    expect(ai.requests, isEmpty);
    expect(find.byTooltip('识别并添加'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ShikeApp(
        store: store,
        aiSettings: _settings,
        recognizer: ai,
        speech: speech,
      ),
    );
    await tester.pumpAndSettle();
    await _enter(tester, '记一下取书');
    await tester.pumpAndSettle();
    expect(ai.requests.single, ['记一下取书']);
    await tap(tester, find.text('设置'));
    await tap(tester, toggle);
    await tap(tester, find.text('保存'));
    expect(store.load().aiTypingEnabled, isFalse);
    expect(find.byTooltip('添加到清单'), findsOneWidget);
    expect(store.file.readAsStringSync(), isNot(contains(_settings.apiKey)));
    expect(
      File('${store.file.path}.bak').readAsStringSync(),
      isNot(contains(_settings.apiKey)),
    );
  });
}
