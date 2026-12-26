import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_settings.dart';
import 'art.dart';
import 'notes.dart';
import 'reminders.dart';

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

Future<({bool sound, int minutes, Appearance appearance})?> showPreferences(
  BuildContext context,
  NoteBook book, {
  required String path,
  required bool trayReady,
  required String? version,
  required VoidCallback onExit,
  required VoidCallback onConfigureAi,
}) {
  var appearance = book.appearance;
  var sound = book.sound;
  var minutes = book.snoozeMinutes;
  final intervals = {1, 5, 10, 15, 30, 60, minutes};
  String? copyStatus;
  return showDialog<({bool sound, int minutes, Appearance appearance})>(
    context: context,
    barrierDismissible: false,
    builder: (_) => StatefulBuilder(
      builder: (context, setState) {
        Future<void> copyPath() async {
          try {
            await Clipboard.setData(ClipboardData(text: path));
            if (context.mounted) setState(() => copyStatus = '已复制');
          } on PlatformException {
            if (context.mounted) setState(() => copyStatus = '请手动选中并复制');
          }
        }

        return _FormDialog(
          title: '设置',
          onSave: () => Navigator.pop(context, (
            sound: sound,
            minutes: minutes,
            appearance: appearance,
          )),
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
            const SizedBox(height: 16),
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
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 17, color: context.blue),
                const SizedBox(width: 7),
                const Expanded(child: Text('AI 智能提醒', style: _label)),
                TextButton(
                  onPressed: onConfigureAi,
                  child: const Text('配置 AI 服务'),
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
      },
    ),
  );
}

Future<AiSettings?> showAiPreferences(
  BuildContext context,
  AiSettings current,
) => showDialog<AiSettings>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _AiPreferences(current),
);

class _AiPreferences extends StatefulWidget {
  const _AiPreferences(this.current);
  final AiSettings current;

  @override
  State<_AiPreferences> createState() => _AiPreferencesState();
}

class _AiPreferencesState extends State<_AiPreferences> {
  late var _address = widget.current.baseUrl;
  late var _model = widget.current.model;
  late var _audioModel = widget.current.audioModel;
  late var _enabled = widget.current.enabled || widget.current.apiKey.isEmpty;
  late var _allowHttp = widget.current.allowInsecureHttp;
  final _key = TextEditingController();
  bool _saving = false;
  bool _clear = false;
  String? _error;

  bool get _sameAddress =>
      AiSettings.normalizeUrl(_address) == widget.current.baseUrl;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save({bool clear = false}) async {
    if (_saving) return;
    final key = _key.text.trim();
    final settings = clear
        ? AiSettings.empty
        : AiSettings(
            baseUrl: AiSettings.normalizeUrl(_address),
            model: _model.trim(),
            audioModel: _audioModel.trim(),
            apiKey: key.isEmpty && _sameAddress ? widget.current.apiKey : key,
            enabled: _enabled,
            allowInsecureHttp: AiSettings.needsConsent(_address) && _allowHttp,
          );
    if (!clear && settings.validationError != null) {
      setState(() => _error = settings.validationError);
      return;
    }
    setState(() => _saving = true);
    try {
      await desktop.invokeMethod<void>(
        'writeAiSettings',
        clear ? '' : settings.encode(),
      );
      if (mounted) Navigator.pop(context, settings);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '无法更新 Windows 凭据，请检查凭据管理器后重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = widget.current.apiKey.isNotEmpty;
    final detail = TextStyle(fontSize: 13, color: context.muted, height: 1.5);
    InputDecoration decoration(String label, String hint) => InputDecoration(
      labelText: label,
      hintText: hint,
      hintStyle: detail,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      filled: true,
      fillColor: context.field,
    );
    return PopScope(
      canPop: !_saving,
      child: _FormDialog(
        title: 'AI 智能提醒',
        onSave: _save,
        saving: _saving,
        error: _error,
        leadingAction: hasKey
            ? TextButton(
                style: TextButton.styleFrom(foregroundColor: context.warning),
                onPressed: _saving
                    ? null
                    : () => _clear
                          ? _save(clear: true)
                          : setState(() => _clear = true),
                child: Text(_clear ? '确认清除' : '清除配置'),
              )
            : null,
        children: [
          Row(
            children: [
              const Expanded(child: Text('打字时默认启用 AI', style: _label)),
              Switch(
                value: _enabled,
                activeTrackColor: context.blue,
                onChanged: (value) => setState(() => _enabled = value),
              ),
            ],
          ),
          Text(
            '麦克风始终使用 Gemini。结束录音后，音频会发到下方服务及其上游。AI 识别会附带本次对话和当前时间。时间明确时自动保存，可撤销。',
            style: detail,
          ),
          const SizedBox(height: 21),
          TextFormField(
            initialValue: _address,
            decoration: decoration('中转服务地址', 'https://example.com/v1'),
            onChanged: (value) => setState(() {
              _address = value;
              _allowHttp = false;
              _error = null;
              _key.clear();
            }),
          ),
          if (AiSettings.needsConsent(_address))
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _allowHttp,
              onChanged: (value) => setState(() => _allowHttp = value == true),
              title: Text(
                '我了解 HTTP 会明文传输密钥、音频和提醒内容，仍允许此地址',
                style: detail.copyWith(color: context.warning),
              ),
            ),
          const SizedBox(height: 18),
          TextFormField(
            initialValue: _model,
            decoration: decoration('文字模型（OpenAI 兼容）', AiSettings.empty.model),
            onChanged: (value) => _model = value,
          ),
          const SizedBox(height: 18),
          TextFormField(
            initialValue: _audioModel,
            decoration: decoration(
              '语音模型（Gemini 原生接口）',
              AiSettings.defaultAudioModel,
            ),
            onChanged: (value) => _audioModel = value,
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _key,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: decoration(
              'API Key',
              hasKey && _sameAddress ? '已保存，留空沿用原密钥' : '请输入该服务的密钥',
            ),
          ),
          const SizedBox(height: 10),
          Text('配置单独保存在本机 Windows 凭据管理器中。', style: detail),
        ],
      ),
    );
  }
}

class _FormDialog extends StatelessWidget {
  const _FormDialog({
    required this.title,
    required this.children,
    required this.onSave,
    this.leadingAction,
    this.saving = false,
    this.error,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final Widget? leadingAction;
  final bool saving;
  final String? error;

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
                    onPressed: saving ? null : close,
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
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    error!,
                    style: TextStyle(fontSize: 13, color: context.warning),
                  ),
                ),
              const SizedBox(height: 18),
              Row(
                children: [
                  ?leadingAction,
                  const Spacer(),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: context.muted),
                    onPressed: saving ? null : close,
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: saving ? null : onSave,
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
