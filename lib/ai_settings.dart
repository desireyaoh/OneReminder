import 'dart:io';

class AiSettings {
  const AiSettings._(
    this._environmentKey,
    this.enabled,
    this._testPort,
    this._savedKey, {
    this.readFailed = false,
  });

  // Never take the destination from a notebook or an old relay setting.
  factory AiSettings.fromEnvironment({bool enabled = false}) => AiSettings._(
    Platform.environment['OPENAI_API_KEY']?.trim() ?? '',
    enabled,
    null,
    '',
  );

  const AiSettings.forTesting({
    required String apiKey,
    bool enabled = false,
    int? port,
  }) : this._(apiKey, enabled, port, '');

  final String _environmentKey;
  final String _savedKey;
  final bool readFailed;
  bool get hasSavedKey => _savedKey.isNotEmpty;
  String get apiKey => hasSavedKey ? _savedKey : _environmentKey;
  final int? _testPort;
  // This switch only affects keyboard input. The microphone always uses AI.
  final bool enabled;

  String get model => 'gpt-6.3-astra';
  String get baseUrl => _testPort == null
      ? 'https://api.openai.com/v1'
      : 'http://127.0.0.1:$_testPort/v1';

  AiSettings withEnabled(bool value) => value == enabled
      ? this
      : AiSettings._(
          _environmentKey,
          value,
          _testPort,
          _savedKey,
          readFailed: readFailed,
        );

  AiSettings withSavedKey(String key, {bool readFailed = false}) =>
      AiSettings._(
        _environmentKey,
        enabled,
        _testPort,
        key.trim(),
        readFailed: readFailed,
      );

  String? get validationError {
    if (readFailed) return '无法读取 Windows 凭据，请重新启动或重新保存密钥。';
    if (apiKey.isEmpty) return '请填写 OpenAI API 密钥，也可配置环境变量 OPENAI_API_KEY。';
    if (apiKey.length > 2560 || !RegExp(r'^[!-~]+$').hasMatch(apiKey)) {
      return '密钥格式无效，请检查长度、空格和换行。';
    }
    return null;
  }
}
