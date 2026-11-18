import 'package:flutter/foundation.dart';

import '../../core/storage/local_store.dart';
import '../../core/storage/secure_store.dart';
import 'translation_models.dart';

/// AI 翻译设置的持久化。
///
/// - 非敏感配置（总开关、场景开关、目标语言、Base URL、模型、思考等级）保存在
///   `LocalJsonStore('translation_settings')`，键名与 [TranslationScene.value] /
///   [TranslationLanguage.code] 保持一致；思考等级保存用户填写的原始字符串；
/// - API Key 只保存在系统安全存储（[secureApiKeyKey]），并支持编译期
///   `--dart-define=DEEPSEEK_API_KEY=...` 作为 debug 环境的兜底默认值；
/// - [TranslationSettings.memory] 提供纯内存实例，供单元测试与异常降级使用。
class TranslationSettings {
  TranslationSettings._({
    LocalJsonStore? store,
    Map<String, dynamic>? values,
    bool memory = false,
    String? apiKey,
  }) : _store = store,
       _values = Map<String, dynamic>.from(values ?? const <String, dynamic>{}),
       _memory = memory,
       _memoryApiKey = apiKey;

  /// 非敏感配置的本地存储文件名（不含扩展名）。
  static const String storeName = 'translation_settings';

  /// 安全存储中的 API Key 键名。
  static const String secureApiKeyKey = 'translation_api_key';

  /// 编译期注入的 Key（`--dart-define=DEEPSEEK_API_KEY=sk-...`），仅 debug 生效。
  static const String envApiKey = String.fromEnvironment('DEEPSEEK_API_KEY');

  /// 默认 Base URL（DeepSeek 官方端点，OpenAI 兼容）。
  ///
  /// 实际请求地址由客户端拼接为 `https://api.deepseek.com/chat/completions`；
  /// 用户可改成任意 OpenAI Chat Completions 兼容服务的 Base URL（可带 `/v1`）。
  static const String defaultBaseUrl = 'https://api.deepseek.com';

  /// 默认模型：V4.1-Flash，上下文 1M（DeepSeek 官方模型名）。
  static const String defaultModel = 'deepseek-flash';

  /// 默认思考等级：`none`（不产生思考过程，速度最快）。
  static const String defaultThinking = defaultThinkingLevel;

  /// 可选模型（设置页下拉展示，仍允许自定义）。
  static const List<String> presetModels = [
    'deepseek-flash',
    'deepseek-v4-pro',
  ];

  /// 哔哩哔哩 Index-Translate 的模型尺寸（默认 9B 均衡）。
  BilibiliModelSize get bilibiliModel =>
      BilibiliModelSize.fromId(_values['bilibiliModel']?.toString());

  set bilibiliModel(BilibiliModelSize value) {
    _values['bilibiliModel'] = value.id;
    _save();
  }

  final LocalJsonStore? _store;
  final Map<String, dynamic> _values;
  final bool _memory;
  String? _memoryApiKey;

  /// 纯内存实例（测试 / 存储不可用时使用）。
  factory TranslationSettings.memory({
    bool? enabled,
    Map<TranslationScene, bool>? scenes,
    Map<TranslationScene, TranslationProvider>? sceneProviders,
    TranslationLanguage? targetLanguage,
    String? baseUrl,
    String? model,
    String? thinking,
    String? apiKey,
    BilibiliModelSize? bilibiliModel,
  }) {
    final values = <String, dynamic>{};
    if (enabled != null) values['enabled'] = enabled;
    if (scenes != null) {
      values['scenes'] = {
        for (final entry in scenes.entries) entry.key.value: entry.value,
      };
    }
    if (sceneProviders != null) {
      values['sceneProviders'] = {
        for (final entry in sceneProviders.entries)
          entry.key.value: entry.value.value,
      };
    }
    if (targetLanguage != null) {
      values['targetLanguage'] = targetLanguage.code;
    }
    if (baseUrl != null) values['baseUrl'] = normalizeBaseUrl(baseUrl);
    if (model != null) values['model'] = model;
    if (thinking != null) values['thinking'] = normalizeThinking(thinking);
    if (bilibiliModel != null) values['bilibiliModel'] = bilibiliModel.id;
    return TranslationSettings._(values: values, memory: true, apiKey: apiKey);
  }

  /// 从本地存储加载（存储不可用时自动降级为空配置）。
  static Future<TranslationSettings> load() async {
    final store = LocalJsonStore(storeName);
    Map<String, dynamic> values;
    try {
      values = await store.read();
    } catch (_) {
      values = <String, dynamic>{};
    }
    return TranslationSettings._(store: store, values: values);
  }

  /// 是否为纯内存实现（不会写入磁盘 / 安全存储）。
  bool get isMemory => _memory;

  /// 原始配置（调试用）。
  Map<String, dynamic> get raw => Map.unmodifiable(_values);

  // ---------------------------------------------------------------------------
  // 非敏感配置
  // ---------------------------------------------------------------------------

  /// 总开关，默认开启。
  bool get enabled => _values['enabled'] != false;

  set enabled(bool value) {
    _values['enabled'] = value;
    _save();
  }

  /// 场景开关，默认全部开启。
  bool isSceneEnabled(TranslationScene scene) {
    final scenes = _values['scenes'];
    if (scenes is Map) {
      for (final entry in scenes.entries) {
        if (entry.key == scene.value) return entry.value != false;
      }
    }
    return true;
  }

  void setSceneEnabled(TranslationScene scene, bool value) {
    final scenes = _values['scenes'];
    final map = scenes is Map
        ? Map<String, dynamic>.from(scenes)
        : <String, dynamic>{};
    map[scene.value] = value;
    _values['scenes'] = map;
    _save();
  }

  /// 场景使用的翻译渠道，默认 LLM（内部持久化值 `deepseek`）。
  ///
  /// 图片翻译场景默认使用哔哩哔哩 Index-Translate（唯一支持视觉的免费渠道）。
  TranslationProvider providerFor(TranslationScene scene) {
    final providers = _values['sceneProviders'];
    if (providers is Map) {
      for (final entry in providers.entries) {
        if (entry.key == scene.value) {
          return TranslationProvider.fromValue(entry.value?.toString());
        }
      }
    }
    if (scene == TranslationScene.image) {
      return TranslationProvider.bilibili;
    }
    return TranslationProvider.deepseek;
  }

  /// 设置场景渠道。
  void setSceneProvider(TranslationScene scene, TranslationProvider provider) {
    final providers = _values['sceneProviders'];
    final map = providers is Map
        ? Map<String, dynamic>.from(providers)
        : <String, dynamic>{};
    map[scene.value] = provider.value;
    _values['sceneProviders'] = map;
    _save();
  }

  /// 目标语言，默认简体中文。
  TranslationLanguage get targetLanguage =>
      TranslationLanguage.fromCode(_values['targetLanguage']?.toString());

  set targetLanguage(TranslationLanguage value) {
    _values['targetLanguage'] = value.code;
    _save();
  }

  /// 服务 Base URL（自动补协议、去末尾斜杠；若填了完整
  /// `/chat/completions` 端点会自动回退为 Base URL）。
  String get baseUrl {
    final raw = _values['baseUrl']?.toString() ?? '';
    return normalizeBaseUrl(raw.isEmpty ? defaultBaseUrl : raw);
  }

  set baseUrl(String value) {
    _values['baseUrl'] = normalizeBaseUrl(value);
    _save();
  }

  /// 模型名（默认 `deepseek-flash`）。
  String get model {
    final raw = _values['model']?.toString().trim() ?? '';
    return raw.isEmpty ? defaultModel : raw;
  }

  set model(String value) {
    final trimmed = value.trim();
    _values['model'] = trimmed.isEmpty ? defaultModel : trimmed;
    _save();
  }

  /// 思考等级（自由文本，对应请求体 `reasoning_effort`）。
  ///
  /// 默认 `none`（关闭思考）；DeepSeek 支持 none / low / high / max，
  /// 其他 OpenAI 兼容服务可填写其自定义取值。旧版本保存的字符串原样兼容。
  String get thinking {
    final raw = _values['thinking']?.toString() ?? '';
    return normalizeThinking(raw);
  }

  set thinking(String value) {
    _values['thinking'] = normalizeThinking(value);
    _save();
  }

  // ---------------------------------------------------------------------------
  // API Key（安全存储）
  // ---------------------------------------------------------------------------

  /// 读取 API Key：安全存储优先，其次 debug 下的 dart-define 兜底。
  ///
  /// 返回 null 表示未配置。
  Future<String?> loadApiKey() async {
    if (_memory) return _memoryApiKey?.trim();
    String? stored;
    try {
      stored = await SecureStore.instance.read(secureApiKeyKey);
    } catch (_) {
      stored = null;
    }
    final trimmed = stored?.trim() ?? '';
    if (trimmed.isNotEmpty) return trimmed;
    // 仅 debug 构建使用编译期注入的 Key，避免 release 包意外内置凭据。
    if (kDebugMode) {
      final injected = envApiKey.trim();
      if (injected.isNotEmpty) return injected;
    }
    return null;
  }

  /// 保存 API Key；传空字符串等价于清除。
  Future<void> saveApiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await clearApiKey();
      return;
    }
    if (_memory) {
      _memoryApiKey = trimmed;
      return;
    }
    try {
      await SecureStore.instance.write(secureApiKeyKey, trimmed);
    } catch (_) {
      // 安全存储不可用时仅保留在内存，避免崩溃。
      _memoryApiKey = trimmed;
    }
  }

  /// 清除 API Key。
  Future<void> clearApiKey() async {
    _memoryApiKey = null;
    if (_memory) return;
    try {
      await SecureStore.instance.delete(secureApiKeyKey);
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 工具
  // ---------------------------------------------------------------------------

  /// 归一化 Base URL：补全协议、去掉末尾斜杠与空白；
  /// 若用户填写的是完整 `/chat/completions` 端点，则回退为 Base URL，
  /// 避免客户端拼接 chat 端点时重复。
  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return defaultBaseUrl;
    if (!value.contains('://')) value = 'https://$value';
    value = _stripTrailingSlashes(value);
    final lower = value.toLowerCase();
    const completionsSuffix = '/chat/completions';
    if (lower.endsWith(completionsSuffix)) {
      final base = _stripTrailingSlashes(
        value.substring(0, value.length - completionsSuffix.length),
      );
      final uri = Uri.tryParse(base);
      if (uri != null && uri.host.isNotEmpty) value = base;
    }
    return value.isEmpty ? defaultBaseUrl : value;
  }

  /// 归一化思考等级：去空白，空字符串回退默认值 `none`。
  static String normalizeThinking(String? input) {
    final value = (input ?? '').trim();
    return value.isEmpty ? defaultThinking : value;
  }

  static String _stripTrailingSlashes(String value) {
    var result = value;
    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  void _save() {
    _store?.write(_values);
  }

  /// 立即写入磁盘（退出前调用）。
  Future<void> flush() async {
    try {
      await _store?.flush();
    } catch (_) {}
  }
}
