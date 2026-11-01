import 'package:flutter/foundation.dart';

import '../../core/storage/local_store.dart';
import '../../core/storage/secure_store.dart';
import 'translation_models.dart';

/// AI 翻译设置的持久化。
///
/// - 非敏感配置（总开关、场景开关、目标语言、Base URL、模型、思考等级）保存在
///   `LocalJsonStore('translation_settings')`，键名与 [TranslationScene.value] /
///   [TranslationLanguage.code] / [TranslationThinking.apiValue] 保持一致；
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
  static const String defaultBaseUrl = 'https://api.deepseek.com';

  /// 默认模型：V4.1-Flash，上下文 1M。
  static const String defaultModel = 'deepseek-flash';

  /// 可选模型（设置页下拉展示，仍允许自定义）。
  static const List<String> presetModels = [
    'deepseek-flash',
    'deepseek-v4-pro',
  ];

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
    TranslationThinking? thinking,
    String? apiKey,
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
    if (thinking != null) values['thinking'] = thinking.apiValue;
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

  /// 场景使用的翻译渠道，默认 DeepSeek。
  TranslationProvider providerFor(TranslationScene scene) {
    final providers = _values['sceneProviders'];
    if (providers is Map) {
      for (final entry in providers.entries) {
        if (entry.key == scene.value) {
          return TranslationProvider.fromValue(entry.value?.toString());
        }
      }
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

  /// 服务 Base URL（自动补协议、去末尾斜杠）。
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

  /// 思考等级（对应 `reasoning_effort`），默认关闭（`none`）。
  TranslationThinking get thinking =>
      TranslationThinking.fromValue(_values['thinking']?.toString());

  set thinking(TranslationThinking value) {
    _values['thinking'] = value.apiValue;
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

  /// 归一化 Base URL：补全协议、去掉末尾斜杠与空白。
  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return defaultBaseUrl;
    if (!value.contains('://')) value = 'https://$value';
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value.isEmpty ? defaultBaseUrl : value;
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
