import 'dart:convert';

class AiSettings {
  const AiSettings({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.audioModel = defaultAudioModel,
    this.enabled = true,
    this.allowInsecureHttp = false,
  });

  static const defaultAudioModel = 'DM Gemini-3.6-flash';
  static const empty = AiSettings(
    baseUrl: '',
    model: 'deepseek-v4.1-flash',
    apiKey: '',
    enabled: false,
  );

  final String baseUrl;
  final String model;
  final String audioModel;
  final String apiKey;
  // This switch only affects keyboard input. The microphone always uses AI.
  final bool enabled;
  final bool allowInsecureHttp;

  static String normalizeUrl(String input) {
    var value = input.trim().replaceFirst(RegExp(r'/+$'), '');
    if (value.endsWith('/chat/completions')) {
      value = value.substring(0, value.length - '/chat/completions'.length);
    }
    final url = Uri.tryParse(value);
    if (url != null && url.hasAuthority && url.path.isEmpty) return '$value/v1';
    return value;
  }

  static bool needsConsent(String value) {
    final url = Uri.tryParse(value);
    return url != null &&
        url.scheme == 'http' &&
        !const {'127.0.0.1', 'localhost', '::1'}.contains(url.host);
  }

  // Keep a relay's path prefix and origin. Model aliases often contain spaces.
  Uri get audioUri {
    final base = Uri.parse(baseUrl);
    final path = [...base.pathSegments];
    if (path.isNotEmpty && path.last.isEmpty) path.removeLast();
    if (path.isNotEmpty && const {'v1', 'v1beta'}.contains(path.last)) {
      path.removeLast();
    }
    return base.replace(
      pathSegments: [
        ...path,
        'v1beta',
        'models',
        '$audioModel:streamGenerateContent',
      ],
      queryParameters: const {'alt': 'sse'},
    );
  }

  String? get validationError {
    final url = Uri.tryParse(baseUrl);
    if (url == null ||
        !{'https', 'http'}.contains(url.scheme) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        url.port < 1 ||
        url.port > 65535 ||
        RegExp(r'[\s\\]').hasMatch(baseUrl)) {
      return '请填写完整服务地址，不含账号、参数或片段。';
    }
    if (needsConsent(baseUrl) && !allowInsecureHttp) {
      return '请使用 HTTPS，或确认明文传输风险。';
    }
    if (model.trim().isEmpty) return '请填写中转服务使用的模型名称。';
    if (audioModel.trim().isEmpty ||
        RegExp(r'[\\/:?#\x00-\x1f]').hasMatch(audioModel)) {
      return '请填写语音模型名称，不要包含地址或路径。';
    }
    if (!RegExp(r'^[!-~]+$').hasMatch(apiKey)) return '请填写有效的 API Key。';
    if (utf8.encode(encode()).length > 2560) return '配置过长，无法存入 Windows 凭据管理器。';
    return null;
  }

  // The endpoint and its key are replaced together in one Windows credential.
  String encode() => jsonEncode({
    'baseUrl': baseUrl,
    'model': model,
    if (audioModel != defaultAudioModel) 'audioModel': audioModel,
    'apiKey': apiKey,
    'enabled': enabled,
    'allowInsecureHttp': allowInsecureHttp,
  });

  static AiSettings decode(String? raw) {
    if (raw == null || raw.isEmpty) return empty;
    final data = jsonDecode(raw);
    if (data case {
      'baseUrl': String url,
      'model': String model,
      'apiKey': String key,
      'enabled': bool enabled,
      'allowInsecureHttp': bool allow,
    }) {
      final audioModel = data['audioModel'] ?? defaultAudioModel;
      if (audioModel is! String) throw const FormatException('语音模型无效');
      final settings = AiSettings(
        baseUrl: url,
        model: model,
        audioModel: audioModel,
        apiKey: key,
        enabled: enabled,
        allowInsecureHttp: allow,
      );
      if (settings.validationError == null) return settings;
    }
    throw const FormatException('AI 配置无效');
  }
}
