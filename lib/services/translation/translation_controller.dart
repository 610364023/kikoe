import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'translation_bilibili_client.dart';
import 'translation_bing_client.dart';
import 'translation_cache.dart';
import 'translation_client.dart';
import 'translation_image.dart';
import 'translation_language_detector.dart';
import 'translation_models.dart';
import 'translation_settings.dart';

/// 多场景 AI 翻译控制器。
///
/// 职责：
/// - 持有翻译设置（[TranslationSettings]）、本地缓存（[TranslationCache]）与
///   各渠道客户端（LLM / Bing 免费）；
/// - 每个场景（标题 / 文件名 / 台本 / 歌词）独立配置「启用开关 + 使用渠道」；
/// - 翻译前本地检测「已是目标语言」→ 直接返回 null（不发起请求）；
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
    TranslationApi? deepseekApi,
    TranslationApi? bingApi,
    TranslationApi? bilibiliApi,
  }) : _settings = settings,
       _cache = cache,
       _deepseekApiOverride = deepseekApi,
       _bingApiOverride = bingApi,
       _bilibiliApiOverride = bilibiliApi,
       _ownsSettings = settings == null,
       _ownsCache = cache == null;

  TranslationSettings? _settings;
  TranslationCache? _cache;
  final TranslationApi? _deepseekApiOverride;
  final TranslationApi? _bingApiOverride;
  final TranslationApi? _bilibiliApiOverride;

  bool _ownsSettings;
  final bool _ownsCache;

  TranslationClient? _cachedDeepseekClient;
  String? _deepseekClientSignature;
  BingTranslationClient? _cachedBingClient;
  String? _bingClientSignature;
  BilibiliTranslationClient? _cachedBilibiliClient;
  String? _bilibiliClientSignature;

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

  /// LLM API Key 是否已配置（Bing 免费渠道不需要 Key）。
  bool get configured => (_apiKey?.trim().isNotEmpty ?? false);

  /// 是否至少有一个启用场景具备可用的翻译渠道。
  bool get hasAvailableChannel {
    if (!_ready || !enabled) return false;
    for (final scene in TranslationScene.values) {
      if (isSceneAvailable(scene)) return true;
    }
    return false;
  }

  /// 是否具备实际翻译能力（已初始化 + 已启用 + 至少一个场景渠道可用）。
  bool get canTranslate => _ready && enabled && hasAvailableChannel;

  /// 目标语言。
  TranslationLanguage get targetLanguage => _s.targetLanguage;

  /// 思考等级（自由文本，映射请求体 `reasoning_effort`，仅 LLM 渠道使用）。
  String get thinking => _s.thinking;

  /// LLM 服务 Base URL（Bing 使用内置地址）。
  String get baseUrl => _s.baseUrl;

  /// LLM 模型名。
  String get model => _s.model;

  /// 哔哩哔哩 Index-Translate 模型尺寸（2B / 9B / 35B-A3B）。
  BilibiliModelSize get bilibiliModel => _s.bilibiliModel;

  /// 图片翻译场景是否可用（默认哔哩哔哩免费渠道，无需 Key）。
  bool get imageTranslationAvailable =>
      isSceneAvailable(TranslationScene.image);

  /// 场景开关。
  bool isSceneEnabled(TranslationScene scene) => _s.isSceneEnabled(scene);

  /// 场景使用的翻译渠道。
  TranslationProvider providerFor(TranslationScene scene) =>
      _s.providerFor(scene);

  /// 所有文本场景（除图片外）是否统一使用同一个翻译渠道；不一致时返回 null。
  TranslationProvider? get uniformTextProvider {
    TranslationProvider? first;
    for (final scene in TranslationScene.values) {
      if (scene.isImage) continue;
      final provider = providerFor(scene);
      if (first == null) {
        first = provider;
      } else if (first != provider) {
        return null;
      }
    }
    return first;
  }

  /// 场景当前是否可翻译：总开关开启、场景开启，且渠道可用
  /// （Bing 恒定可用；LLM 需要已配置 API Key）。
  bool isSceneAvailable(TranslationScene scene) {
    if (!_ready || !enabled || !isSceneEnabled(scene)) return false;
    final provider = providerFor(scene);
    if (!provider.requiresApiKey) return true;
    return configured;
  }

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

  /// 最近一次「测试连接」结果文案（可能多行，覆盖 LLM 与 Bing）。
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
  /// 返回 null 表示不需要 / 不可用（已是目标语言、未启用、渠道未配置、
  /// 网络失败、模型拒答），调用方应显示原文。
  Future<String?> translate(
    String text,
    TranslationScene scene, {
    bool forceRefresh = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    await initialize();
    if (_disposed || !isSceneAvailable(scene)) return null;
    // 本地检测：已经是目标语言则跳过网络请求。
    if (TranslationLanguageDetector.isTargetLanguage(trimmed, targetLanguage)) {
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
      final translated = await _clientForScene(scene)
          .translateText(text, scene: scene);
      if (_disposed) return null;
      final cleaned = translated?.trim() ?? '';
      if (cleaned.isEmpty || cleaned == text) return null;
      _cache?.put(key, cleaned);
      _notify();
      return cleaned;
    } catch (_) {
      return null;
    }
  }

  /// 批量翻译歌词/字幕行，返回与 [lines] 等长的列表；失败项回退原文。
  ///
  /// 注意：这是**分批（20 行一批）+ 先查缓存**的通用行为；ASR 字幕翻译请走
  /// [translateLyricLines]，它会整段一次性发送以保证人名 / 称谓一致。
  Future<List<String>> translateLines(List<String> lines) async {
    final result = List<String>.from(lines);
    if (lines.isEmpty) return result;
    await initialize();
    if (_disposed || !isSceneAvailable(TranslationScene.lyrics)) {
      return result;
    }
    final indices = <int>[];
    final texts = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      // 已经是目标语言的行直接保留原文，不进入请求。
      if (TranslationLanguageDetector.isTargetLanguage(
        trimmed,
        targetLanguage,
      )) {
        continue;
      }
      indices.add(i);
      texts.add(trimmed);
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
        final translated = await _clientForScene(TranslationScene.lyrics)
            .translateLines(pendingTexts);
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

  /// 翻译作品图片中的文字（视觉场景，默认使用哔哩哔哩免费渠道）。
  ///
  /// 返回 null 表示不需要 / 不可用（场景关闭、渠道不支持、网络失败），
  /// 调用方应提示失败；成功结果按「图片内容哈希 + 语言 + 模型尺寸」缓存。
  Future<String?> translateImage(
    TranslationImage image, {
    bool forceRefresh = false,
  }) async {
    if (image.bytes.isEmpty) return null;
    await initialize();
    if (_disposed || !isSceneAvailable(TranslationScene.image)) return null;
    final key = _imageCacheKey(image);
    if (!forceRefresh) {
      final hit = _cache?.get(key);
      if (hit != null && hit.isNotEmpty) return hit;
    }
    final existing = _inflight[key];
    if (existing != null) return existing;
    final future = _translateImageAndCache(key, image);
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(key);
    }
  }

  Future<String?> _translateImageAndCache(
    String key,
    TranslationImage image,
  ) async {
    try {
      final client = _clientForScene(TranslationScene.image);
      if (client is! ImageTranslationApi) return null;
      final translated = await (client as ImageTranslationApi).translateImage(
        image,
      );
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

  /// 图片缓存 key：`sha256(图片字节)` 作为文本参与统一缓存 key 生成，
  /// 避免同一张图重复请求；切换模型尺寸 / 目标语言后自动重新翻译。
  String _imageCacheKey(TranslationImage image) {
    final digest = sha256.convert(image.bytes).toString();
    return TranslationCache.buildKey(
      scene: TranslationScene.image,
      language: targetLanguage.code,
      model: _modelKey(TranslationScene.image),
      text: 'image:${image.mimeType}:$digest',
    );
  }

  /// 整段翻译 ASR 歌词 / 字幕行（手动翻译与生成后预热共用）。
  ///
  /// 与 [translateLines] 的区别：**不按 20 行一批、也不先查缓存过滤**，
  /// 所有需要翻译的行一次性交给渠道的 [WholeSegmentTranslationApi]，让模型在
  /// 整段上下文内保持人名 / 称谓 / 术语一致。
  ///
  /// - 已是目标语言 / 空行保持原文，不进入请求；
  /// - 渠道未实现整段接口（或整段调用异常）时回退现有 [translateLines] 行为；
  /// - 结果按原始下标回填，真正发生变化的译文写入逐行缓存，供其它路径复用；
  /// - 返回与入参等长的列表，失败项回退原文。
  Future<List<String>> translateLyricLines(List<String> lines) async {
    final result = List<String>.from(lines);
    if (lines.isEmpty) return result;
    await initialize();
    if (_disposed || !isSceneAvailable(TranslationScene.lyrics)) {
      return result;
    }
    final indices = <int>[];
    final texts = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      // 已经是目标语言的行直接保留原文，不进入整段请求。
      if (TranslationLanguageDetector.isTargetLanguage(
        trimmed,
        targetLanguage,
      )) {
        continue;
      }
      indices.add(i);
      texts.add(trimmed);
    }
    if (texts.isEmpty) return result;

    final client = _clientForScene(TranslationScene.lyrics);
    // 渠道不支持整段翻译：保持原有批量（20 行一批）行为。
    if (client is! WholeSegmentTranslationApi) {
      return translateLines(lines);
    }
    try {
      // 整段一次性请求（含所有待译行，保证上下文与译名一致）。
      final translated = await (client as WholeSegmentTranslationApi)
          .translateWholeLines(texts);
      if (_disposed) return result;
      if (translated.length != texts.length) {
        // 结果长度异常：回退原有批量行为，避免错位。
        return await translateLines(lines);
      }
      for (var i = 0; i < texts.length; i++) {
        final raw = translated[i].trim();
        final original = lines[indices[i]];
        // 失败 / 未变化（含逐行回退的原文）保留原始行；否则采用译文。
        final value = raw.isEmpty || raw == texts[i] ? original : raw;
        result[indices[i]] = value;
        // 只缓存真正发生变化的译文，避免把“失败回退的原文”永久缓存。
        if (value != original) {
          _cache?.put(_cacheKey(TranslationScene.lyrics, texts[i]), value);
        }
      }
      _notify();
      return result;
    } catch (_) {
      // 整段调用异常：回退原有批量行为。
      return translateLines(lines);
    }
  }

  /// 翻译专辑模式播放列表中的曲目名（只保留主名称，独立缓存）。
  ///
  /// 与 `translate(name, TranslationScene.playlistTrack)` 等价，便于
  /// work-detail 专辑模式调用；失败返回 null（调用方显示原文）。
  Future<String?> translatePlaylistTrack(String name) =>
      translate(name, TranslationScene.playlistTrack);

  /// 测试连接：LLM（若已配置 Key）与 Bing 免费通道都会各自探测一次。
  ///
  /// 返回是否所有「已配置 / 可测」渠道都成功；详细结果见 [testMessage]。
  Future<bool> testConnection() async {
    await initialize();
    if (_disposed) return false;
    if (_testing) return _testOk;
    _testing = true;
    _testMessage = null;
    _notify();
    final messages = <String>[];
    var ok = true;
    if (configured) {
      final watch = Stopwatch()..start();
      var llmOk = false;
      try {
        llmOk = await _deepseekClient().ping();
      } catch (_) {
        llmOk = false;
      }
      watch.stop();
      messages.add(
        llmOk
            ? 'LLM 连接成功 · ${watch.elapsedMilliseconds} ms'
            : 'LLM 连接失败（检查 Endpoint / Key / 模型 / 网络）',
      );
      if (!llmOk) ok = false;
    } else {
      messages.add('LLM 未配置 API Key');
    }
    final bingWatch = Stopwatch()..start();
    var bingOk = false;
    try {
      bingOk = await _bingClient().ping();
    } catch (_) {
      bingOk = false;
    }
    bingWatch.stop();
    messages.add(
      bingOk
          ? 'Bing 免费通道正常 · ${bingWatch.elapsedMilliseconds} ms'
          : 'Bing 免费通道连接失败（检查网络）',
    );
    if (!bingOk) ok = false;
    final bilibiliWatch = Stopwatch()..start();
    var bilibiliOk = false;
    try {
      bilibiliOk = await _bilibiliClient().ping();
    } catch (_) {
      bilibiliOk = false;
    }
    bilibiliWatch.stop();
    messages.add(
      bilibiliOk
          ? 'Index 免费通道正常 · ${bilibiliWatch.elapsedMilliseconds} ms'
          : 'Index 免费通道连接失败（检查网络）',
    );
    if (!bilibiliOk) ok = false;
    if (_disposed) return ok;
    _testing = false;
    _testOk = ok;
    _testMessage = messages.join('\n');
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

  /// 设置场景渠道（LLM / Bing / Index）。
  void setSceneProvider(TranslationScene scene, TranslationProvider provider) {
    _s.setSceneProvider(scene, provider);
    _notify();
  }

  /// 统一设置全部文本场景（除图片外）的翻译渠道，仅触发一次通知。
  void setTextScenesProvider(TranslationProvider provider) {
    var changed = false;
    for (final scene in TranslationScene.values) {
      if (scene.isImage) continue;
      if (_s.providerFor(scene) != provider) {
        _s.setSceneProvider(scene, provider);
        changed = true;
      }
    }
    if (changed) _notify();
  }

  /// 立即把翻译设置与缓存写入本地存储。
  Future<void> flush() async {
    await _settings?.flush();
    await _cache?.flush();
  }

  void setTargetLanguage(TranslationLanguage value) {
    _s.targetLanguage = value;
    _invalidateClient();
    _notify();
  }

  void setThinking(String value) {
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

  /// 切换哔哩哔哩 Index-Translate 模型尺寸（2B / 9B / 35B-A3B）。
  void setBilibiliModel(BilibiliModelSize value) {
    if (_s.bilibiliModel == value) return;
    _s.bilibiliModel = value;
    _invalidateClient();
    _notify();
  }

  /// 保存 LLM API Key（写入系统安全存储）。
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

  /// 清除 LLM API Key。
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

  TranslationApi _clientForScene(TranslationScene scene) {
    final provider = providerFor(scene);
    if (provider == TranslationProvider.bing) {
      return _bingClient();
    }
    if (provider == TranslationProvider.bilibili) {
      return _bilibiliClient();
    }
    return _deepseekClient();
  }

  TranslationApi _deepseekClient() {
    final override = _deepseekApiOverride;
    if (override != null) return override;
    final signature =
        '$baseUrl|${_apiKey ?? ''}|$model|$thinking|${targetLanguage.code}';
    final existing = _cachedDeepseekClient;
    if (existing != null && _deepseekClientSignature == signature) {
      return existing;
    }
    existing?.dispose();
    final created = TranslationClient(
      baseUrl: baseUrl,
      apiKey: _apiKey ?? '',
      model: model,
      thinking: thinking,
      targetLanguage: targetLanguage,
    );
    _cachedDeepseekClient = created;
    _deepseekClientSignature = signature;
    return created;
  }

  TranslationApi _bingClient() {
    final override = _bingApiOverride;
    if (override != null) return override;
    final signature = targetLanguage.code;
    final existing = _cachedBingClient;
    if (existing != null && _bingClientSignature == signature) return existing;
    existing?.dispose();
    final created = BingTranslationClient(targetLanguage: targetLanguage);
    _cachedBingClient = created;
    _bingClientSignature = signature;
    return created;
  }

  TranslationApi _bilibiliClient() {
    final override = _bilibiliApiOverride;
    if (override != null) return override;
    final signature = '${bilibiliModel.id}|${targetLanguage.code}';
    final existing = _cachedBilibiliClient;
    if (existing != null && _bilibiliClientSignature == signature) {
      return existing;
    }
    existing?.dispose();
    final created = BilibiliTranslationClient(
      modelSize: bilibiliModel,
      targetLanguage: targetLanguage,
    );
    _cachedBilibiliClient = created;
    _bilibiliClientSignature = signature;
    return created;
  }

  void _invalidateClient() {
    _deepseekClientSignature = null;
    _bingClientSignature = null;
    _bilibiliClientSignature = null;
  }

  /// 缓存 key 中使用的模型标识：哔哩哔哩渠道使用其模型尺寸（台本正文使用
  /// 长文档模型 `Index-Nailong-2B`），其它渠道沿用 LLM 模型名，
  /// 保证切换模型 / 渠道后缓存互不覆盖。
  String _modelKey(TranslationScene scene) {
    if (providerFor(scene) == TranslationProvider.bilibili) {
      // 台本正文走 Index-Nailong-2B 长文档模型，与短文本的 Index-Translate-*
      // 分开缓存，避免切换模型尺寸后命中不兼容的旧译文。
      if (scene == TranslationScene.document) {
        return BilibiliTranslationClient.nailongModelId;
      }
      return bilibiliModel.id;
    }
    return model;
  }

  String _cacheKey(TranslationScene scene, String text) =>
      TranslationCache.buildKey(
        scene: scene,
        language: targetLanguage.code,
        model: _modelKey(scene),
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
    _cachedDeepseekClient?.dispose();
    _cachedDeepseekClient = null;
    _cachedBingClient?.dispose();
    _cachedBingClient = null;
    _cachedBilibiliClient?.dispose();
    _cachedBilibiliClient = null;
    final settings = _settings;
    if (settings != null) unawaited(settings.flush());
    final cache = _cache;
    if (cache != null) unawaited(cache.flush());
    super.dispose();
  }
}
