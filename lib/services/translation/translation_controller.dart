import 'dart:async';

import 'package:flutter/foundation.dart';

import 'translation_cache.dart';
import 'translation_client.dart';
import 'translation_models.dart';
import 'translation_settings.dart';

/// 多场景 AI 翻译控制器。
///
/// 职责：
/// - 持有翻译设置（[TranslationSettings]）、本地缓存（[TranslationCache]）与
///   DeepSeek 客户端（[TranslationClient]）；
/// - 对 UI 暴露稳定 API：标题 / 文件名 / 台本 / 歌词四类场景的翻译与缓存；
/// - 所有失败（未配置、网络异常、模型拒答）统一返回 `null` / 原文，绝不抛错；
/// - 通过 [ChangeNotifier] 通知设置变化，供设置页与 `AutoTranslatedText` 重建。
///
/// 接入方式（Lead 在 `app.dart` 中）：
/// ```dart
/// late final TranslationController _translation;
/// initState: _translation = TranslationController(); _translation.initialize();
/// dispose:   _translation.dispose();
/// MultiProvider: ChangeNotifierProvider<TranslationController>.value(value: _translation)
/// ```
class TranslationController extends ChangeNotifier {
  TranslationController({
    TranslationSettings? settings,
    TranslationCache? cache,
    TranslationApi? api,
  }) : _settings = settings,
       _cache = cache,
       _apiOverride = api,
       _ownsSettings = settings == null,
       _ownsCache = cache == null;

  TranslationSettings? _settings;
  TranslationCache? _cache;
  final TranslationApi? _apiOverride;

  bool _ownsSettings;
  final bool _ownsCache;

  TranslationClient? _cachedClient;
  String? _clientSignature;

  String? _apiKey;

  bool _initialized = false;
  bool _ready = false;
  bool _disposed = false;
  bool _loadStarted = false;
  bool _settingsLoaded = false;
  Future<void>? _initializing;

  bool _testing = false;
  bool _testOk = false;
  String? _testMessage;

  /// 进行中的翻译请求（同一 key 去重，避免列表里重复文本重复请求）。
  final Map<String, Future<String?>> _inflight = <String, Future<String?>>{};

  // ---------------------------------------------------------------------------
  // 状态
  // ---------------------------------------------------------------------------

  /// 是否已完成初始化（设置、缓存与 Key 已加载）。
  bool get ready => _ready;

  /// 总开关。
  bool get enabled => _s.enabled;

  /// 是否已配置 API Key（翻译能力是否可用）。
  bool get configured => (_apiKey?.trim().isNotEmpty ?? false);

  /// 是否具备实际翻译能力（已初始化 + 已启用 + 已配置 Key）。
  bool get canTranslate => _ready && enabled && configured;

  /// 目标语言。
  TranslationLanguage get targetLanguage => _s.targetLanguage;

  /// 思考等级（映射 `reasoning_effort`）。
  TranslationThinking get thinking => _s.thinking;

  /// 服务 Base URL。
  String get baseUrl => _s.baseUrl;

  /// 模型名。
  String get model => _s.model;

  /// 场景开关。
  bool isSceneEnabled(TranslationScene scene) => _s.isSceneEnabled(scene);

  /// 缓存条数（设置页展示）。
  int get cacheCount => _cache?.count ?? 0;

  /// 缓存占用字节数（估算）。
  int get cacheBytes => _cache?.byteSize ?? 0;

  /// 掩码后的 API Key，用于设置页展示。
  String get maskedApiKey {
    final key = _apiKey?.trim() ?? '';
    if (key.isEmpty) return '未设置';
    if (key.length <= 8) return '••••••';
    return '${key.substring(0, 4)}••••${key.substring(key.length - 4)}';
  }

  /// 最近一次「测试连接」结果文案。
  String? get testMessage => _testMessage;

  /// 最近一次「测试连接」是否成功。
  bool get testOk => _testOk;

  /// 是否正在测试连接。
  bool get testing => _testing;

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  /// 加载设置 / 缓存 / API Key；幂等，可重复调用。
  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    if (!_loadStarted) {
      _loadStarted = true;
      _initializing = _doInitialize();
    }
    return _initializing ?? Future<void>.value();
  }

  Future<void> _doInitialize() async {
    // 注意：UI 可能在 initialize 完成前就读取 getter（会惰性创建内存设置），
    // 因此用 _settingsLoaded 标记是否真正从磁盘加载过，避免漏加载持久化配置。
    if (_ownsSettings && !_settingsLoaded) {
      try {
        _settings = await TranslationSettings.load();
      } catch (_) {
        _settings ??= TranslationSettings.memory();
      }
      _settingsLoaded = true;
    }
    if (_ownsCache && _cache == null) {
      try {
        _cache = await TranslationCache.load();
      } catch (_) {
        _cache = TranslationCache.memory();
      }
    }
    try {
      _apiKey = await _s.loadApiKey();
    } catch (_) {
      _apiKey = null;
    }
    if (_disposed) return;
    _initialized = true;
    _ready = true;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // 缓存读取（同步）
  // ---------------------------------------------------------------------------

  /// 同步读取缓存；未命中返回 null。
  String? cached(String text, TranslationScene scene) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final cache = _cache;
    if (cache == null) return null;
    final value = cache.get(_cacheKey(scene, trimmed));
    if (value == null || value.isEmpty) return null;
    return value;
  }

  // ---------------------------------------------------------------------------
  // 翻译
  // ---------------------------------------------------------------------------

  /// 翻译单段文本。
  ///
  /// 返回 null 表示不可用（未启用 / 未配置 / 失败 / 拒答），调用方应显示原文。
  Future<String?> translate(
    String text,
    TranslationScene scene, {
    bool forceRefresh = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    await initialize();
    if (_disposed || !enabled || !isSceneEnabled(scene) || !configured) {
      return null;
    }
    final key = _cacheKey(scene, trimmed);
    if (!forceRefresh) {
      final hit = _cache?.get(key);
      if (hit != null && hit.isNotEmpty) return hit;
    }
    final existing = _inflight[key];
    if (existing != null) return existing;
    final future = _translateAndCache(key, trimmed, scene);
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(key);
    }
  }

  Future<String?> _translateAndCache(
    String key,
    String text,
    TranslationScene scene,
  ) async {
    try {
      final translated = await _clientApi().translateText(text, scene: scene);
      if (_disposed) return null;
      final cleaned = translated?.trim() ?? '';
      if (cleaned.isEmpty) return null;
      _cache?.put(key, cleaned);
      _notify();
      return cleaned;
    } catch (_) {
      return null;
    }
  }

  /// 批量翻译歌词/字幕行，返回与 [lines] 等长的列表；失败项回退原文。
  Future<List<String>> translateLines(List<String> lines) async {
    final result = List<String>.from(lines);
    if (lines.isEmpty) return result;
    await initialize();
    if (_disposed ||
        !enabled ||
        !isSceneEnabled(TranslationScene.lyrics) ||
        !configured) {
      return result;
    }
    final indices = <int>[];
    final texts = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isNotEmpty) {
        indices.add(i);
        texts.add(trimmed);
      }
    }
    if (texts.isEmpty) return result;

    // 先取缓存，再批量请求缺失的行。
    final resolved = List<String?>.filled(texts.length, null);
    final pendingIndices = <int>[];
    final pendingTexts = <String>[];
    for (var i = 0; i < texts.length; i++) {
      final hit = _cache?.get(_cacheKey(TranslationScene.lyrics, texts[i]));
      if (hit != null && hit.isNotEmpty) {
        resolved[i] = hit;
      } else {
        pendingIndices.add(i);
        pendingTexts.add(texts[i]);
      }
    }
    if (pendingTexts.isNotEmpty) {
      try {
        final translated = await _clientApi().translateLines(pendingTexts);
        for (var j = 0; j < pendingTexts.length; j++) {
          final raw = j < translated.length ? translated[j].trim() : '';
          final value = raw.isEmpty ? pendingTexts[j] : raw;
          resolved[pendingIndices[j]] = value;
          // 只缓存真正发生变化的译文，避免把“失败回退的原文”永久缓存。
          if (value != pendingTexts[j]) {
            _cache?.put(
              _cacheKey(TranslationScene.lyrics, pendingTexts[j]),
              value,
            );
          }
        }
        _notify();
      } catch (_) {
        // 批量失败：缺失项保持原文。
      }
    }
    for (var i = 0; i < texts.length; i++) {
      final value = resolved[i];
      result[indices[i]] = (value == null || value.trim().isEmpty)
          ? texts[i]
          : value;
    }
    return result;
  }

  /// 测试连通性（`GET /models`），结果写入 [testMessage] / [testOk]。
  Future<bool> testConnection() async {
    await initialize();
    if (_disposed) return false;
    if (!configured) {
      _testing = false;
      _testOk = false;
      _testMessage = '尚未配置 API Key';
      _notify();
      return false;
    }
    if (_testing) return _testOk;
    _testing = true;
    _testMessage = null;
    _notify();
    final stopwatch = Stopwatch()..start();
    var ok = false;
    try {
      ok = await _clientApi().ping();
    } catch (_) {
      ok = false;
    }
    stopwatch.stop();
    if (_disposed) return ok;
    _testing = false;
    _testOk = ok;
    _testMessage = ok
        ? '连接成功 · ${stopwatch.elapsedMilliseconds} ms · 模型 $model'
        : '连接失败，请检查 Base URL、模型与 API Key';
    _notify();
    return ok;
  }

  /// 清空翻译缓存。
  Future<void> clearCache() async {
    try {
      await _cache?.clear();
    } catch (_) {}
    _notify();
  }

  // ---------------------------------------------------------------------------
  // 设置项（供设置页调用）
  // ---------------------------------------------------------------------------

  void setEnabled(bool value) {
    _s.enabled = value;
    _notify();
  }

  void setSceneEnabled(TranslationScene scene, bool value) {
    _s.setSceneEnabled(scene, value);
    _notify();
  }

  void setTargetLanguage(TranslationLanguage value) {
    _s.targetLanguage = value;
    _notify();
  }

  void setThinking(TranslationThinking value) {
    _s.thinking = value;
    _invalidateClient();
    _notify();
  }

  void setBaseUrl(String value) {
    _s.baseUrl = value;
    _invalidateClient();
    _notify();
  }

  void setModel(String value) {
    _s.model = value;
    _invalidateClient();
    _notify();
  }

  /// 保存 API Key（写入系统安全存储）。
  Future<void> setApiKey(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      await clearApiKey();
      return;
    }
    await _s.saveApiKey(trimmed);
    _apiKey = trimmed;
    _invalidateClient();
    _notify();
  }

  /// 清除 API Key。
  Future<void> clearApiKey() async {
    await _s.clearApiKey();
    _apiKey = null;
    _invalidateClient();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // 内部
  // ---------------------------------------------------------------------------

  TranslationSettings get _s {
    final existing = _settings;
    if (existing != null) return existing;
    _ownsSettings = true;
    final created = TranslationSettings.memory();
    _settings = created;
    return created;
  }

  TranslationApi _clientApi() {
    final override = _apiOverride;
    if (override != null) return override;
    final signature =
        '$baseUrl|${_apiKey ?? ''}|$model|${thinking.apiValue}|${targetLanguage.code}';
    final existing = _cachedClient;
    if (existing != null && _clientSignature == signature) return existing;
    existing?.dispose();
    final created = TranslationClient(
      baseUrl: baseUrl,
      apiKey: _apiKey ?? '',
      model: model,
      thinking: thinking,
      targetLanguage: targetLanguage,
    );
    _cachedClient = created;
    _clientSignature = signature;
    return created;
  }

  void _invalidateClient() {
    _clientSignature = null;
  }

  String _cacheKey(TranslationScene scene, String text) =>
      TranslationCache.buildKey(
        scene: scene,
        language: targetLanguage.code,
        model: model,
        text: text,
      );

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cachedClient?.dispose();
    _cachedClient = null;
    final settings = _settings;
    if (settings != null) unawaited(settings.flush());
    final cache = _cache;
    if (cache != null) unawaited(cache.flush());
    super.dispose();
  }
}
