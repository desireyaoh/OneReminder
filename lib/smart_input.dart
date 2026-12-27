import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'ai_settings.dart';
import 'art.dart';
import 'recognition.dart';
import 'speech.dart';

enum _TypingMode { standard, localOnly, localDraft }

// Keep unfinished text and follow-ups when the list temporarily hides the field.
class SmartDraft {
  final text = TextEditingController();
  final inputs = <String>[];
  bool _audioConsent = false;
  String? question;
  _TypingMode _typing = _TypingMode.standard;

  bool get hasDraft => inputs.isNotEmpty || text.text.trim().isNotEmpty;

  void changeTypingDefault(bool enabled) {
    resetConversation();
    // Turning on AI must not send a draft written in local mode.
    _typing = enabled && hasDraft
        ? _TypingMode.localDraft
        : _TypingMode.standard;
  }

  void resetConversation() {
    if (inputs.isNotEmpty) {
      text.text = [...inputs, if (text.text.isNotEmpty) text.text].join(' ');
    }
    inputs.clear();
    question = null;
  }
}

class SmartInput extends StatefulWidget {
  const SmartInput({
    super.key,
    required this.draft,
    required this.settings,
    required this.recognizer,
    required this.speech,
    required this.configure,
    required this.save,
    required this.message,
  });

  final SmartDraft draft;
  final AiSettings settings;
  final ReminderRecognizer recognizer;
  final SpeechInput speech;
  final VoidCallback configure;
  final bool Function(Recognition) save;
  final ValueChanged<String> message;

  @override
  State<SmartInput> createState() => SmartInputState();
}

enum _Phase { idle, preparing, recording, stopping, recognizing, retry }

class SmartInputState extends State<SmartInput> {
  final _focus = FocusNode();
  Timer? _timer;
  int _seconds = 0;
  int _generation = 0;
  Uint8List? _retryAudio;
  _Phase _phase = _Phase.idle;
  SmartDraft get _draft => widget.draft;
  bool get _available => widget.settings.validationError == null;
  bool get _smart =>
      _available &&
      widget.settings.enabled &&
      _draft._typing == _TypingMode.standard;
  bool get _sendText => _smart || _draft.question != null;
  bool get busy => _phase != _Phase.idle;

  bool _active(int id) => mounted && id == _generation;

  void _cancel() {
    _generation++;
    _timer?.cancel();
    _retryAudio = null;
    if (_phase == _Phase.recognizing) {
      widget.recognizer.cancel();
    } else if (busy && _phase != _Phase.retry) {
      unawaited(widget.speech.cancel());
    }
    _phase = _Phase.idle;
  }

  void cancelWork() {
    if (busy) setState(_cancel);
  }

  @override
  void dispose() {
    _cancel();
    _focus.dispose();
    super.dispose();
  }

  void _switchMode() {
    if (!_available || !widget.settings.enabled) {
      widget.configure();
      return;
    }
    setState(() {
      _draft.resetConversation();
      _draft._typing = _smart ? _TypingMode.localOnly : _TypingMode.standard;
    });
    _focus.requestFocus();
  }

  void _finishLocalDraft() {
    if (_draft._typing == _TypingMode.localDraft) {
      setState(() => _draft._typing = _TypingMode.standard);
    }
  }

  Future<void> _submit([Uint8List? audio]) async {
    final value = _draft.text.text.trim();
    if (audio == null) {
      if (busy || value.isEmpty) return;
      if (!_sendText) {
        if (widget.save(Recognition(title: value))) {
          _draft.text.clear();
          _finishLocalDraft();
        }
        return;
      }
    }
    if (!_available) {
      widget.configure();
      return;
    }

    final id = ++_generation;
    final inputs = [..._draft.inputs, if (value.isNotEmpty) value];
    setState(() {
      _retryAudio = null;
      _phase = _Phase.recognizing;
    });
    try {
      final result = audio == null
          ? await widget.recognizer.recognize(
              // An explicit voice follow-up can include a typed answer.
              widget.settings.withEnabled(true),
              inputs,
              DateTime.now(),
            )
          : await widget.recognizer.recognizeAudio(
              widget.settings,
              inputs,
              audio,
              DateTime.now(),
            );
      if (!_active(id)) return;
      final transcript = result.transcript.trim();
      if (result.question != null) {
        if (value.isNotEmpty) _draft.inputs.add(value);
        if (audio != null) _draft.inputs.add(transcript);
        _draft.question = result.question;
        _draft.text.clear();
        _focus.requestFocus();
      } else if (widget.save(result)) {
        _draft.inputs.clear();
        _draft.question = null;
        _draft.text.clear();
      } else if (audio != null) {
        _draft.text.text = value.isEmpty ? transcript : '$value $transcript';
        if (!_smart) _draft.question ??= '尚未保存，请检查原文后重新提交给 AI。';
        _focus.requestFocus();
      }
    } on RecognitionException catch (error) {
      if (!_active(id)) return;
      _retryAudio = audio;
      widget.message(error.message);
    } finally {
      if (_active(id)) {
        setState(
          () => _phase = _retryAudio == null ? _Phase.idle : _Phase.retry,
        );
      }
    }
  }

  Future<bool> _confirmUpload(AiSettings settings) async {
    final url = Uri.parse(settings.baseUrl);
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('使用 AI 语音提醒'),
            content: SizedBox(
              width: 380,
              child: SingleChildScrollView(
                child: Text(
                  '结束录音或录满 30 秒后，录音和本轮对话文字将发送至 OpenAI（${url.authority}），'
                  '由 ${settings.model} 识别提醒。取消录音不会上传。',
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('继续录音'),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<void> _listen() async {
    if (busy) return;
    final settings = widget.settings;
    if (!_available) {
      widget.configure();
      return;
    }
    if (!_smart && _draft.text.text.trim().isNotEmpty) {
      widget.message('请先提交或清空当前文字，再使用语音提醒。');
      return;
    }
    final id = ++_generation;
    if (!_draft._audioConsent) {
      if (!await _confirmUpload(settings) || !_active(id)) return;
      _draft._audioConsent = true;
    }
    setState(() => _phase = _Phase.preparing);
    try {
      await widget.speech.start();
      if (!_active(id)) return;
      setState(() {
        _phase = _Phase.recording;
        _seconds = 0;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (timer.tick >= 30) {
          unawaited(_stop());
        } else {
          setState(() => _seconds = timer.tick);
        }
      });
    } on SpeechException catch (error) {
      if (!_active(id)) return;
      setState(() => _phase = _Phase.idle);
      widget.message(error.message);
    }
  }

  Future<void> _stop() async {
    if (_phase != _Phase.recording) return;
    _timer?.cancel();
    final id = _generation;
    setState(() => _phase = _Phase.stopping);
    try {
      final audio = await widget.speech.stop();
      if (!_active(id)) return;
      if (audio.isEmpty) throw const SpeechException('没有听清，请再说一次。');
      await _submit(audio);
    } on SpeechException catch (error) {
      if (!_active(id)) return;
      setState(() => _phase = _Phase.idle);
      widget.message(error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final question = _draft.question;
    final recording = _phase == _Phase.recording;
    final retry = _phase == _Phase.retry;
    final status = switch (_phase) {
      _Phase.idle => '',
      _Phase.preparing => '正在准备麦克风…',
      _Phase.recording =>
        '正在聆听   00:${_seconds.toString().padLeft(2, '0')} / 00:30',
      _Phase.stopping => '正在结束录音…',
      _Phase.recognizing => '正在识别提醒…',
      _Phase.retry => '点击重试才会重发本次录音',
    };
    final mode = switch ((
      question,
      _available && widget.settings.enabled,
      _smart,
    )) {
      (String _, _, _) => '本次回答将发送给 AI',
      (_, false, _) => 'AI 智能提醒设置',
      (_, true, true) => '文字输入切换为普通待办',
      (_, true, false) => '文字输入切换为 AI 智能提醒',
    };
    final hint = switch ((question, _available, _smart)) {
      (String _, _, _) => '回答将发送给 AI，支持语音或文字',
      (_, false, _) => '本地待办，点 AI 查看密钥设置',
      (_, true, true) => '试试「明天下午三点提醒我开会」',
      (_, true, false) => '快速添加事项，按 Enter 保存',
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: context.field,
        border: Border.all(
          color: _sendText || busy ? context.blue : context.line,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Column(
          children: [
            if (question != null)
              Padding(
                padding: const EdgeInsets.only(left: 10, top: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_draft.inputs.isNotEmpty) ...[
                            Text(
                              _draft.inputs.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.muted,
                              ),
                            ),
                            const SizedBox(height: 3),
                          ],
                          Text(
                            question,
                            style: TextStyle(fontSize: 14, color: context.ink),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              setState(_draft.resetConversation);
                              _focus.requestFocus();
                            },
                      child: const Text('返回原文'),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                if (busy) ...[
                  const SizedBox(width: 12),
                  if (recording)
                    Icon(Icons.mic_rounded, color: context.warning, size: 20)
                  else if (retry)
                    Icon(
                      Icons.error_outline_rounded,
                      color: context.warning,
                      size: 20,
                    )
                  else
                    const SizedBox.square(
                      dimension: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: context.ink),
                    ),
                  ),
                  if (recording)
                    FilledButton.icon(
                      onPressed: _stop,
                      icon: const Icon(Icons.stop_rounded, size: 17),
                      label: const Text('结束录音'),
                    ),
                  if (retry)
                    FilledButton(
                      onPressed: () => _submit(_retryAudio),
                      child: const Text('重试'),
                    ),
                  IconButton(
                    tooltip: retry ? '放弃本次录音' : '取消本次操作',
                    onPressed: cancelWork,
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
                ] else ...[
                  Tooltip(
                    message: mode,
                    child: TextButton.icon(
                      onPressed: question == null ? _switchMode : null,
                      style: TextButton.styleFrom(
                        foregroundColor: _sendText
                            ? context.blue
                            : context.muted,
                        backgroundColor: _sendText ? context.selection : null,
                        minimumSize: const Size(52, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                      label: const Text('AI'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      focusNode: _focus,
                      controller: _draft.text,
                      onChanged: (value) {
                        if (value.trim().isEmpty) _finishLocalDraft();
                      },
                      onSubmitted: (_) => _submit(),
                      style: TextStyle(fontSize: 15, color: context.ink),
                      decoration: InputDecoration(
                        hintText: hint,
                        hintStyle: TextStyle(
                          fontSize: 14,
                          color: context.muted,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '语音创建提醒',
                    onPressed: _listen,
                    icon: Icon(
                      Icons.mic_none_rounded,
                      size: 22,
                      color: context.blue,
                    ),
                  ),
                  IconButton(
                    tooltip: question != null
                        ? '发送 AI 回答'
                        : _smart
                        ? '识别并添加'
                        : '添加到清单',
                    onPressed: _submit,
                    icon: Icon(
                      Icons.keyboard_return_rounded,
                      size: 19,
                      color: context.muted,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
