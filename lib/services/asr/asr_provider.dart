/// ASR 服务提供方与默认参数。
///
/// - [AsrProvider.openai]：OpenAI 兼容的 `/audio/transcriptions`（whisper 等）；
/// - [AsrProvider.dashscope]：阿里云百炼 qwen-audio ASR（DashScope
///   multimodal-generation 接口）。
library;

/// ASR 服务提供方。
enum AsrProvider {
  openai('openai', 'OpenAI 兼容'),
  dashscope('dashscope', '阿里云百炼');

  const AsrProvider(this.id, this.label);

  /// 持久化用的稳定 id（写入 AppSettings.extra）。
  final String id;

  /// 展示名称。
  final String label;

  bool get isDashscope => this == AsrProvider.dashscope;

  static AsrProvider fromId(String? id) {
    final value = id?.trim().toLowerCase() ?? '';
    for (final provider in values) {
      if (provider.id == value) return provider;
    }
    return AsrProvider.openai;
  }
}

/// 各提供方的默认值与安全存储键名。
class AsrProviderDefaults {
  AsrProviderDefaults._();

  // ---- OpenAI 兼容 ----
  static const String openaiBaseUrl = 'https://api.openai.com/v1';
  static const String openaiModel = 'whisper-1';

  /// 现有 OpenAI 兼容 Key 的安全存储键（保持向后兼容）。
  static const String openaiSecureKey = 'asr_api_key';

  // ---- 阿里云百炼 ----
  static const String dashscopeBaseUrl = 'https://dashscope.aliyuncs.com';

  /// DashScope multimodal-generation 端点路径。
  static const String dashscopeEndpointPath =
      '/api/v1/services/aigc/multimodal-generation/generation';

  /// 百炼默认语音识别模型。
  static const String dashscopeModel = 'qwen-audio-3.1-asr-flash';

  /// 百炼 Key 单独存放，避免与 OpenAI 兼容 Key 互相覆盖。
  static const String dashscopeSecureKey = 'asr_dashscope_api_key';

  /// 调试构建兜底 Key：`--dart-define=DASHSCOPE_API_KEY=...`。
  ///
  /// 仅在 debug 构建、且安全存储中没有已保存 Key 时使用；不会写入仓库或落盘。
  static const String dashscopeDartDefineKey = String.fromEnvironment(
    'DASHSCOPE_API_KEY',
  );

  static String defaultBaseUrlFor(AsrProvider provider) =>
      provider.isDashscope ? dashscopeBaseUrl : openaiBaseUrl;

  static String defaultModelFor(AsrProvider provider) =>
      provider.isDashscope ? dashscopeModel : openaiModel;

  static String secureKeyFor(AsrProvider provider) =>
      provider.isDashscope ? dashscopeSecureKey : openaiSecureKey;
}

/// 音频扩展名 → DashScope `format` / data URI MIME。
class AsrAudioFormat {
  AsrAudioFormat._();

  static const Map<String, String> _mimeByFormat = <String, String>{
    'mp3': 'audio/mp3',
    'm4a': 'audio/mp4',
    'mp4': 'audio/mp4',
    'wav': 'audio/wav',
    'flac': 'audio/flac',
    'aac': 'audio/aac',
    'ogg': 'audio/ogg',
    'opus': 'audio/ogg',
    'amr': 'audio/amr',
    'webm': 'audio/webm',
  };

  /// 从文件路径/文件名提取 DashScope `format`（小写、无点），默认 `mp3`。
  static String formatForPath(String? path, {String fallback = 'mp3'}) {
    if (path == null || path.isEmpty) return fallback;
    var value = path.split('?').first.split('#').first;
    final slash = value.lastIndexOf('/');
    final backslash = value.lastIndexOf(r'\');
    final separator = slash > backslash ? slash : backslash;
    if (separator >= 0) value = value.substring(separator + 1);
    final dot = value.lastIndexOf('.');
    if (dot <= 0 || dot == value.length - 1) return fallback;
    final format = value.substring(dot + 1).toLowerCase();
    if (!RegExp(r'^[a-z0-9]{1,5}$').hasMatch(format)) return fallback;
    return _mimeByFormat.containsKey(format) ? format : fallback;
  }

  /// `format` → data URI MIME，未知格式回退 `audio/mp3`。
  static String mimeForFormat(String format) =>
      _mimeByFormat[format.toLowerCase()] ?? 'audio/mp3';

  static String mimeForPath(String? path) => mimeForFormat(formatForPath(path));
}
