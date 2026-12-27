import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_settings.dart';
import 'art.dart';
import 'notes.dart';
import 'recognition.dart';
import 'reminders.dart' show desktop;

const _palette = {
  0xFF4775EF: '蓝色',
  0xFF10AC91: '青绿',
  0xFFF3A444: '橙色',
  0xFF9663E8: '紫色',
  0xFFEC678D: '粉色',
  0xFFDA564A: '红色',
  0xFF31A6DA: '天蓝',
  0xFF73915B: '草绿',
};

const _label = TextStyle(fontWeight: FontWeight.w600);

Future<NoteCategory?> showCategoryEditor(
  BuildContext context,
  List<NoteCategory> categories, {
  NoteCategory? category,
}) {
  var name = category?.name ?? '';
  var color =
      category?.color ??
      _palette.keys.firstWhere(
        (value) => !categories.any((item) => item.color == value),
        orElse: () => _palette.keys.first,
      );
  String? error;

  return showDialog<NoteCategory>(
    context: context,
    barrierDismissible: false,
    builder: (_) => StatefulBuilder(
      builder: (context, setState) {
        void save() {
          final trimmed = name.trim();
          if (trimmed.isEmpty) {
            setState(() => error = '请输入分类名称');
            return;
          }
          if (trimmed.characters.length > 12) {
            setState(() => error = '分类名称最多 12 个字');
            return;
          }
          final duplicate = categories.any(
            (item) =>
                item.id != category?.id &&
                item.name.trim().toLowerCase() == trimmed.toLowerCase(),
          );
          if (duplicate) {
            setState(() => error = '已有同名分类，请换个名称');
            return;
          }
          Navigator.pop(
            context,
            NoteCategory(
              id:
                  category?.id ??
                  DateTime.now().microsecondsSinceEpoch.toString(),
              name: trimmed,
              color: color,
            ),
          );
        }

        OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: color),
        );
        return _FormDialog(
          title: category == null ? '新建分类' : '编辑分类',
          onSave: save,
          children: [
            TextFormField(
              initialValue: name,
              autofocus: true,
              maxLength: 12,
              maxLengthEnforcement:
                  MaxLengthEnforcement.truncateAfterCompositionEnds,
              style: TextStyle(color: context.ink, fontSize: 15),
              decoration: InputDecoration(
                hintText: '分类名称',
                hintStyle: TextStyle(color: context.muted, fontSize: 14),
                filled: true,
                fillColor: context.field,
                isDense: true,
                contentPadding: const EdgeInsets.all(13),
                enabledBorder: border(context.line),
                focusedBorder: border(context.blue),
                errorBorder: border(context.warning),
                focusedErrorBorder: border(context.warning),
                errorText: error,
              ),
              onChanged: (value) {
                name = value;
                if (error != null) setState(() => error = null);
              },
              onFieldSubmitted: (_) => save(),
            ),
            const SizedBox(height: 10),
            const Text('分类颜色', style: _label),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final entry in _palette.entries)
                  Expanded(
                    child: Semantics(
                      selected: color == entry.key,
                      child: IconButton(
                        tooltip: entry.value,
                        padding: EdgeInsets.zero,
                        onPressed: () => setState(() => color = entry.key),
                        icon: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(entry.key),
                          ),
                          child: color == entry.key
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 20,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

typedef Preferences = ({
  bool sound,
  int minutes,
  Appearance appearance,
  bool aiTypingEnabled,
  AiSettings aiSettings,
});

Future<Preferences?> showPreferences(
  BuildContext context,
  NoteBook book, {
  required String path,
  required bool trayReady,
  required String? version,
  required VoidCallback onExit,
  required AiSettings aiSettings,
  required ReminderRecognizer recognizer,
}) {
  var appearance = book.appearance;
  var sound = book.sound;
  var minutes = book.snoozeMinutes;
  var aiTypingEnabled = book.aiTypingEnabled;
  String? keyChange;
  String? saveError;
  bool saving = false;
  final intervals = {1, 5, 10, 15, 30, 60, minutes};
  String? copyStatus;
  return showDialog<Preferences>(
    context: context,
    barrierDismissible: false,
    builder: (_) => StatefulBuilder(
      builder: (context, setState) {
        final change = keyChange;
        final candidate = change == null
            ? aiSettings
            : aiSettings.withSavedKey(change);
        final aiError = candidate.validationError;
        final removing = change == '';
        final source = removing
            ? '保存后移除手动密钥。'
            : change != null
            ? '保存到本机 Windows 凭据管理器。'
            : aiSettings.hasSavedKey
            ? '使用已保存的密钥。'
            : aiError == null
            ? '已检测到 OPENAI_API_KEY。'
            : '';
        Future<void> save() async {
          if (saving) return;
          if (change != null) {
            if (!removing && aiError != null) {
              setState(() => saveError = aiError);
              return;
            }
            setState(() => saving = true);
            try {
              await desktop.invokeMethod<void>('writeOpenAiKey', change);
            } on Exception {
              if (!context.mounted) return;
              setState(() {
                saving = false;
                saveError = '无法更新 Windows 凭据，请重试。';
              });
              return;
            }
          }
          if (!context.mounted) return;
          Navigator.pop(context, (
            sound: sound,
            minutes: minutes,
            appearance: appearance,
            aiTypingEnabled: removing && aiError != null
                ? false
                : aiTypingEnabled,
            aiSettings: candidate,
          ));
        }

        Future<void> copyPath() async {
          try {
            await Clipboard.setData(ClipboardData(text: path));
            if (context.mounted) setState(() => copyStatus = '已复制');
          } on PlatformException {
            if (context.mounted) setState(() => copyStatus = '请手动选中并复制');
          }
        }

        final dialog = _FormDialog(
          title: '设置',
          onSave: save,
          leadingAction: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: context.warning),
            icon: const Icon(Icons.power_settings_new_rounded, size: 18),
            label: const Text('退出应用'),
            onPressed: () {
              Navigator.pop(context);
              onExit();
            },
          ),
          children: [
            Row(
              children: [
                const Text('应用版本', style: _label),
                const Spacer(),
                SelectableText(
                  'ONE提醒  ${version ?? "未知"}',
                  style: TextStyle(color: context.muted),
                ),
              ],
            ),
            Divider(height: 24, color: context.line),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 17, color: context.blue),
                const SizedBox(width: 7),
                const Expanded(child: Text('打字时默认启用 AI', style: _label)),
                Switch(
                  key: const ValueKey('aiTypingEnabled'),
                  value: aiError == null && aiTypingEnabled,
                  activeTrackColor: context.blue,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: aiError == null
                      ? (value) => setState(() => aiTypingEnabled = value)
                      : null,
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'OpenAI 官方 API · ${aiSettings.model}',
                    style: TextStyle(fontSize: 13, color: context.muted),
                  ),
                ),
                if (aiError == null && change == null)
                  TextButton(
                    onPressed: () =>
                        _testRecognition(context, aiSettings, recognizer),
                    child: const Text('测试识别'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('openAiKey'),
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    autofillHints: null,
                    enabled: !removing && !saving,
                    style: TextStyle(color: context.ink, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: aiSettings.hasSavedKey
                          ? '已设置，留空保留原密钥'
                          : '输入 OpenAI API 密钥',
                      prefixIcon: const Icon(Icons.key_rounded, size: 18),
                      isDense: true,
                      filled: true,
                      fillColor: context.field,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onChanged: (value) => setState(() {
                      keyChange = value.trim().isEmpty ? null : value.trim();
                      saveError = null;
                    }),
                  ),
                ),
                if (aiSettings.hasSavedKey && (change == null || removing))
                  TextButton(
                    onPressed: () => setState(() {
                      keyChange = removing ? null : '';
                      saveError = null;
                    }),
                    child: Text(removing ? '撤回移除' : '移除'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              saveError ??
                  (aiError == null
                      ? '$source${removing ? '将使用 OPENAI_API_KEY。' : ''}打字 AI 和录音会向 OpenAI 发送本轮输入和对话。'
                      : '$source$aiError'),
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: aiError == null && saveError == null
                    ? context.muted
                    : context.warning,
              ),
            ),
            Divider(height: 24, color: context.line),
            Row(
              children: [
                const Expanded(child: Text('外观', style: _label)),
                SegmentedButton<Appearance>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: Appearance.system,
                      label: Text('跟随系统'),
                    ),
                    ButtonSegment(value: Appearance.light, label: Text('浅色')),
                    ButtonSegment(value: Appearance.dark, label: Text('深色')),
                  ],
                  selected: {appearance},
                  onSelectionChanged: (values) =>
                      setState(() => appearance = values.single),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(child: Text('提醒声音', style: _label)),
                Switch(
                  value: sound,
                  activeTrackColor: context.blue,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (value) => setState(() => sound = value),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(child: Text('稍后提醒间隔', style: _label)),
                Container(
                  width: 118,
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: context.line),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: DropdownButton<int>(
                    isExpanded: true,
                    value: minutes,
                    underline: const SizedBox.shrink(),
                    dropdownColor: context.scheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    icon: Icon(
                      Icons.expand_more_rounded,
                      size: 19,
                      color: context.muted,
                    ),
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: context.ink),
                    items: [
                      for (final value in intervals)
                        DropdownMenuItem(
                          value: value,
                          child: Text('$value 分钟'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => minutes = value);
                    },
                  ),
                ),
              ],
            ),
            Divider(height: 24, color: context.line),
            Row(
              children: [
                const Text('本地数据文件', style: _label),
                const Spacer(),
                if (copyStatus != null)
                  Text(
                    copyStatus!,
                    style: TextStyle(fontSize: 12, color: context.muted),
                  ),
                IconButton(
                  tooltip: '复制路径',
                  icon: Icon(Icons.copy_rounded, size: 17, color: context.blue),
                  onPressed: copyPath,
                ),
              ],
            ),
            SelectableText(
              path,
              style: TextStyle(fontSize: 13, height: 1.5, color: context.muted),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.field,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: context.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trayReady
                          ? '关闭窗口后，ONE提醒会留在系统托盘继续提醒。完全退出后，错过的提醒会在下次启动时补发。'
                          : '系统托盘不可用，关闭窗口将退出应用。错过的提醒会在下次启动时补发。',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: context.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        return PopScope(
          canPop: !saving,
          child: AbsorbPointer(absorbing: saving, child: dialog),
        );
      },
    ),
  );
}

// Use the same recognizer as the quick entry bar, without saving a note or
// starting the microphone. Closing the dialog cancels the next request too.
Future<void> _testRecognition(
  BuildContext context,
  AiSettings settings,
  ReminderRecognizer recognizer,
) async {
  var running = false;
  var closed = false;
  String? result;
  const sample = '明天下午三点提醒我开会';
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => StatefulBuilder(
      builder: (context, setState) {
        Future<void> run() async {
          if (running) return;
          setState(() => running = true);
          final now = DateTime.now();
          final report = <String>[];
          for (final audio in [false, true]) {
            if (closed || !context.mounted) return;
            final label = audio ? '语音' : '文字';
            try {
              final Recognition item;
              if (audio) {
                final clip = await rootBundle.load(
                  'assets/reminder_sample.wav',
                );
                if (closed || !context.mounted) return;
                item = await recognizer.recognizeAudio(
                  settings,
                  const [],
                  Uint8List.sublistView(clip),
                  now,
                );
              } else {
                item = await recognizer.recognize(
                  settings.withEnabled(true),
                  const [sample],
                  now,
                );
              }
              final expected = audio
                  ? DateTime(now.year, now.month, now.day + 2, 9, 30)
                  : DateTime(now.year, now.month, now.day + 1, 15);
              final ok =
                  item.question == null &&
                  item.title.contains(audio ? '快递' : '开会') &&
                  item.repeat == RepeatRule.once &&
                  item.reminder == expected &&
                  (!audio || item.transcript.contains('快递'));
              report.add(
                ok
                    ? (audio ? '语音通过 · 后天 09:30 取快递' : '文字通过 · 明天 15:00 开会')
                    : '$label已返回，识别结果与样例不符。',
              );
            } on RecognitionException catch (error) {
              report.add('$label失败 · ${error.message}');
              if (!audio && const {401, 403, 429}.contains(error.statusCode)) {
                report.add('语音未发送。');
                break;
              }
            } catch (_) {
              report.add('$label测试未完成，请检查安装包。');
            }
          }
          if (!closed && context.mounted) {
            setState(() {
              running = false;
              result = report.join('\n');
            });
          }
        }

        return AlertDialog(
          title: const Text('测试识别'),
          content: SizedBox(
            width: 350,
            child: Text(
              result ??
                  (running
                      ? '正在测试文字和语音识别…'
                      : '将向 OpenAI 发送两条样例，可能产生 API 费用。不会开启麦克风或保存事项。\n\n文字「$sample」\n合成录音「后天上午九点半提醒我去取快递」'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(result == null ? '取消' : '完成'),
            ),
            if (!running && result == null)
              FilledButton(onPressed: run, child: const Text('开始测试')),
          ],
        );
      },
    ),
  );
  closed = true;
  if (running) recognizer.cancel();
}

class _FormDialog extends StatelessWidget {
  const _FormDialog({
    required this.title,
    required this.children,
    required this.onSave,
    this.leadingAction,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final Widget? leadingAction;

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.pop(context);

    return Dialog(
      backgroundColor: context.scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 420,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: context.ink,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    icon: Icon(
                      Icons.close_rounded,
                      color: context.muted,
                      size: 21,
                    ),
                    onPressed: close,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: children,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  ?leadingAction,
                  const Spacer(),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: context.muted),
                    onPressed: close,
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: onSave,
                    style: FilledButton.styleFrom(
                      backgroundColor: context.blue,
                      foregroundColor: context.scheme.onPrimary,
                      minimumSize: const Size(96, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
