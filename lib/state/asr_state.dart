import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_services.dart';
import '../core/storage/secure_store.dart';
import '../core/utils/lyric_key.dart';
import '../core/utils/subtitle_parser.dart';
import '../data/models/track.dart';
import '../data/models/work.dart';
import '../services/asr/asr_client.dart';
import '../services/asr/asr_filetrans_models.dart';
import '../services/asr/asr_filetrans_service.dart';
import '../services/asr/asr_job.dart';
import '../services/asr/asr_line_splitter.dart';
import '../services/asr/asr_provider.dart';
import '../services/asr/asr_service.dart';
import '../services/asr/asr_subtitle_entry.dart';
import '../services/asr/asr_task_store.dart';
import '../services/asr/dashscope_filetrans_client.dart';
import '../services/subtitle/lyric_cache.dart';
import '../services/work/work_track_cache.dart';

export '../services/asr/asr_job.dart';
export '../services/asr/asr_subtitle_entry.dart';

/// ASR 歌词生成状态。
///
/// - 百炼（DashScope）走「非实时文件转写」异步任务：上传 → 提交 → 轮询 →
///   下载结果 → 长句拆分 → 生成 LRC/SRT 并保留原始 JSON；
/// - OpenAI 兼容保留旧的分段转写路径；
/// - 歌词以**主文件名**为 key 存放：同主文件名、不同后缀（mp3/wav/flac…）
///   的音频共用同一份歌词元数据；
/// - 任务元数据持久化到 [AsrTaskStore]，应用重启后恢复轮询（有 taskId 的）或
///   标记中断（无 taskId 的），并把旧版 hash key 缓存迁移到主文件名 key；
/// - 所有失败统一转换为可读中文文案，通过 [jobs] 暴露给 UI。
class AsrState extends ChangeNotifier {
  AsrState(
    this.services, {
    this.lyricsTranslationWarmer,
    AsrTaskStore? taskStore,
    AsrFiletransApi? filetransApi,
    AsrService? legacyService,
    WorkTrackCache? trackCache,
  }) : _store = taskStore ?? AsrTaskStore(),
       _legacy = legacyService ?? AsrService(services),
       _filetrans = filetransApi,
       _trackCache = trackCache ?? WorkTrackCache();

  /// 安全存储中的 OpenAI 兼容 ASR API Key 键名。
  static const String secureApiKey = AsrProviderDefaults.openaiSecureKey;

  /// 安全存储中的阿里云百炼 API Key 键名。
  static const String secureDashscopeApiKey =
      AsrProviderDefaults.dashscopeSecureKey;

  /// 设置中保存提供方的键名（AppSettings.extra）。
  static const String providerSettingKey = 'asrProvider';
  static const String dashscopeBaseUrlSettingKey = 'asrDashscopeBaseUrl';

  /// ASR 成功后预热歌词翻译的回调（由 app.dart 注入
  /// `TranslationController.translateLines`；失败忽略）。
  Future<void> Function(List<String> lines)? lyricsTranslationWarmer;

  /// ASR 字幕手动翻译回调（歌词字幕场景；由 app.dart 注入）。
  ///
  /// 返回与入参等长的译文；不可用/失败返回 null。
  Future<List<String>?> Function(List<String> lines)? lyricsTranslator;

  /// 当前翻译目标语言代码（如 zh）；由 app.dart 注入（读 TranslationController）。
  String Function()? translationTargetCode;

  /// 当前翻译目标语言展示名（如 中文）；由 app.dart 注入。
  String Function()? translationTargetLabel;

  final AppServices services;
  final AsrTaskStore _store;
  final AsrService _legacy;
  final WorkTrackCache _trackCache;
  AsrFiletransApi? _filetrans;

  /// key = 主文件名归一化 key（[LyricKey.normalize]）。
  final Map<String, AsrJob> _jobs = <String, AsrJob>{};
  final Map<String, AsrCancelToken> _cancelTokens = <String, AsrCancelToken>{};
  final Map<String, Completer<AsrJob>> _completers =
      <String, Completer<AsrJob>>{};

  /// 新任务所需的 Work / PlayableTrack（重启恢复不需要）。
  final Map<String, ({Work work, PlayableTrack track})> _pendingInputs =
      <String, ({Work work, PlayableTrack track})>{};

  /// 本次运行中每个 key 对应的源音频 trackKey（生效范围自动追加用）。
  final Map<String, String> _sourceTrackKeys = <String, String>{};

  /// 已生成字幕列表缓存（字幕管理页使用）。
  List<AsrSubtitleEntry> _entries = const <AsrSubtitleEntry>[];
  Future<List<AsrSubtitleEntry>>? _entriesFuture;
  bool _entriesLoaded = false;
  bool _loadingEntries = false;
  bool _entriesDirty = false;

  String? _activeTrackKey;

  String? _apiKey;
  String? _dashscopeApiKey;
  bool _dashscopeKeyFromDebug = false;

  bool _initialized = false;
  bool _disposed = false;
  Timer? _notifyTimer;
  Timer? _persistTimer;

  bool get isInitialized => _initialized;

  AsrFiletransApi get _filetransRunner =>
      _filetrans ??= AsrFiletransService(
        services,
        audioService: _legacy,
        trackCache: _trackCache,
      );

  // ---------------------------------------------------------------------------
  // 主文件名 key
  // ---------------------------------------------------------------------------

  /// 由曲目标题（可含扩展名）计算歌词 key。
  static String keyForTitle(String title) => LyricKey.normalize(title);

  /// 由可播放曲目计算歌词 key；标题为空时回退服务端 hash。
  static String keyForTrack(PlayableTrack track) {
    final key = LyricKey.normalize(track.title);
    return key.isEmpty ? track.key : key;
  }

  static AsrLyricOrigin _lyricOriginOf(AsrJobOrigin? origin) =>
      origin == AsrJobOrigin.imported
      ? AsrLyricOrigin.imported
      : AsrLyricOrigin.generated;

  static AsrJobOrigin _jobOriginOf(AsrLyricOrigin origin) =>
      origin == AsrLyricOrigin.imported
      ? AsrJobOrigin.imported
      : AsrJobOrigin.generated;

  // ---------------------------------------------------------------------------
  // 提供方
  // ---------------------------------------------------------------------------

  /// 当前 ASR 提供方；未保存过时默认阿里云百炼。
  AsrProvider get provider {
    final raw = services.settings.extra<String?>(providerSettingKey, null);
    if (raw == null || raw.trim().isEmpty) return AsrProvider.dashscope;
    return AsrProvider.fromId(raw);
  }

  bool get isDashscope => provider.isDashscope;

  /// 切换提供方（各自配置与 Key 独立保存，切换不会互相覆盖）。
  void setProvider(AsrProvider value) {
    services.settings.setExtra(providerSettingKey, value.id);
    _notify(immediate: true);
  }

  /// 当前提供方是否已配置（服务地址 + API Key 均非空）。
  bool get configured =>
      (apiKey?.trim().isNotEmpty ?? false) && baseUrl.trim().isNotEmpty;

  /// 当前提供方的 API Key（可能为 null）。
  String? get apiKey => isDashscope ? _dashscopeApiKey : _apiKey;

  /// 当前 Key 是否来自 debug 的 dart-define 兜底。
  bool get usingDebugApiKey => isDashscope && _dashscopeKeyFromDebug;

  /// 掩码后的 API Key，用于设置页展示。
  String get maskedApiKey {
    final key = apiKey?.trim() ?? '';
    if (key.isEmpty) return '未设置';
    if (key.length <= 8) return '••••••';
    return '${key.substring(0, 4)}••••${key.substring(key.length - 4)}';
  }

  // ---------------------------------------------------------------------------
  // 配置项（读写 AppSettings / extra）
  // ---------------------------------------------------------------------------

  /// 当前提供方的服务地址（百炼默认 `https://dashscope.aliyuncs.com`）。
  String get baseUrl => isDashscope
      ? services.settings.extra<String>(
          dashscopeBaseUrlSettingKey,
          AsrProviderDefaults.dashscopeBaseUrl,
        )
      : services.settings.asrBaseUrl;

  /// 当前提供方的模型名；百炼下返回文件转写模型 ID。
  String get model => isDashscope ? filetransModel : services.settings.asrModel;

  /// 百炼非实时文件转写模型 ID（默认 qwen-audio-3.1-asr-flash-filetrans）。
  String get filetransModel => services.settings.asrFiletransModel;

  void setFiletransModel(String id) {
    services.settings.asrFiletransModel = AsrFiletransModel.byId(id).id;
    _notify(immediate: true);
  }

  /// 识别语言（OpenAI 兼容旧配置）：ja / zh / en / auto ...
  String get language =>
      isDashscope ? languageHint : services.settings.asrLanguage;

  /// 百炼识别语言提示（`language_hints`），默认日语；`auto` 表示不传。
  String get languageHint => services.settings.asrLanguageHint;

  void setLanguageHint(String code) {
    final value = code.trim().toLowerCase();
    services.settings.asrLanguageHint = value.isEmpty
        ? AsrLanguageOptions.defaultCode
        : value;
    _notify(immediate: true);
  }

  int get chunkSeconds => services.settings.asrChunkSeconds;

  int get concurrency => services.settings.asrConcurrency;

  bool get autoSave => services.settings.asrAutoSave;

  /// 是否自动拆分 ASR 长句。
  bool get splitLongLines => services.settings.asrSplitLongLines;

  /// 单行最大长度（加权字符单位）。
  int get maxLineChars => services.settings.asrMaxLineChars;

  /// WAV 上传前是否本地压缩为 MP3。
  bool get compressWavToMp3 => services.settings.asrCompressWavToMp3;

  /// 当前长句拆分参数。
  AsrSplitOptions get splitOptions =>
      AsrSplitOptions(maxLineUnits: maxLineChars);

  void setBaseUrl(String value) {
    final trimmed = value.trim();
    if (isDashscope) {
      services.settings.setExtra(
        dashscopeBaseUrlSettingKey,
        trimmed.isEmpty ? AsrProviderDefaults.dashscopeBaseUrl : trimmed,
      );
    } else {
      services.settings.asrBaseUrl = trimmed;
    }
    _notify(immediate: true);
  }

  void setModel(String value) {
    final trimmed = value.trim();
    if (isDashscope) {
      setFiletransModel(
        trimmed.isEmpty ? AsrFiletransModel.defaultId : trimmed,
      );
    } else {
      services.settings.asrModel = trimmed.isEmpty
          ? AsrProviderDefaults.openaiModel
          : trimmed;
      _notify(immediate: true);
    }
  }

  void setLanguage(String value) {
    if (isDashscope) {
      setLanguageHint(value);
      return;
    }
    services.settings.asrLanguage = value;
    _notify(immediate: true);
  }

  void setChunkSeconds(int value) {
    services.settings.asrChunkSeconds = value < 30
        ? 30
        : (value > 1800 ? 1800 : value);
    _notify(immediate: true);
  }

  void setConcurrency(int value) {
    services.settings.asrConcurrency = value < 1 ? 1 : (value > 4 ? 4 : value);
    _notify(immediate: true);
  }

  void setAutoSave(bool value) {
    services.settings.asrAutoSave = value;
    _notify(immediate: true);
  }

  void setSplitLongLines(bool value) {
    services.settings.asrSplitLongLines = value;
    _notify(immediate: true);
  }

  void setMaxLineChars(int value) {
    services.settings.asrMaxLineChars = value;
    _notify(immediate: true);
  }

  void setCompressWavToMp3(bool value) {
    services.settings.asrCompressWavToMp3 = value;
    _notify(immediate: true);
  }

  /// 百炼文件转写运行配置。
  AsrFiletransConfig get filetransConfig => AsrFiletransConfig(
    baseUrl: baseUrl,
    apiKey: _dashscopeApiKey?.trim() ?? '',
    modelId: filetransModel,
    languageHint: languageHint,
    autoSave: services.settings.asrAutoSave,
    splitLongLines: services.settings.asrSplitLongLines,
    maxLineUnits: services.settings.asrMaxLineChars,
    compressWavToMp3: services.settings.asrCompressWavToMp3,
  );

  /// OpenAI 兼容旧分段路径配置。
  AsrConfig get config => AsrConfig(
    provider: AsrProvider.openai,
    baseUrl: services.settings.asrBaseUrl,
    apiKey: _apiKey?.trim() ?? '',
    model: services.settings.asrModel,
    language: services.settings.asrLanguage,
    chunkSeconds: chunkSeconds,
    concurrency: concurrency,
  );

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  /// 读取 Key + 持久化任务 + 恢复轮询。
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    String? key;
    try {
      key = await SecureStore.instance.read(secureApiKey);
    } catch (_) {
      key = null;
    }
    _apiKey = key;
    final hasKey = key != null && key.trim().isNotEmpty;
    if (services.settings.hasAsrApiKey != hasKey) {
      services.settings.hasAsrApiKey = hasKey;
    }

    String? dashscopeKey;
    try {
      dashscopeKey = await SecureStore.instance.read(secureDashscopeApiKey);
    } catch (_) {
      dashscopeKey = null;
    }
    _dashscopeKeyFromDebug = false;
    if (dashscopeKey == null || dashscopeKey.trim().isEmpty) {
      final fromDefine = AsrProviderDefaults.dashscopeDartDefineKey.trim();
      if (kDebugMode && fromDefine.isNotEmpty) {
        dashscopeKey = fromDefine;
        _dashscopeKeyFromDebug = true;
      }
    }
    _dashscopeApiKey = dashscopeKey;
    if (_disposed) return;

    await _restoreTasks();
    _pumpQueue();
    _notify(immediate: true);
  }

  Future<void> _restoreTasks() async {
    List<AsrJob> stored;
    try {
      stored = await _store.load();
    } catch (_) {
      stored = <AsrJob>[];
    }
    if (_disposed) return;
    // 旧版把 `foo.bar` 这类主文件名再截成 `foo`：先按 meta 里的曲目名
    // 把磁盘歌词迁移到正确 key，再走任务 key 迁移。
    await _migrateLyricTokens();
    if (_disposed) return;
    final now = DateTime.now();
    for (final job in stored) {
      if (_disposed) return;
      // 旧版本任务以曲目 hash 为 key：迁移到主文件名 key 与新的缓存文件名。
      await _migrateJobKey(job);
      final key = job.trackKey;
      if (job.status == AsrJobStatus.done) {
        // 完成的任务重新读取字幕，任务页/弹窗可直接预览。
        try {
          final document = await loadCachedAsr(job.workId, key);
          if (document != null && document.cues.isNotEmpty) {
            job.document = document;
            if (job.sentenceCount <= 0) {
              job.sentenceCount = document.cues.length;
            }
          }
        } catch (_) {}
        await _refreshJobPaths(job);
        // 手动翻译进行中被中断 → 标记 failed 提示重试（不自动重新翻译）。
        if (job.translationStatus == AsrTranslationStatus.running) {
          job
            ..translationStatus = AsrTranslationStatus.failed
            ..translationError = '翻译中断，请重新翻译'
            ..updatedAt = now;
        }
        // 旧版本任务没有语言标注：恢复时按歌词文本推断并补写 [la:]/SRT/meta。
        if (job.sourceLanguageLabel.trim().isEmpty &&
            job.document != null &&
            job.document!.cues.isNotEmpty) {
          await _migrateLegacyLanguage(job);
        }
      } else if (job.isRunning) {
        if (job.taskId != null && job.taskId!.trim().isNotEmpty) {
          job
            ..status = AsrJobStatus.queued
            ..progress = 0.47
            ..message = '正在恢复识别任务…'
            ..updatedAt = now;
        } else {
          job
            ..status = AsrJobStatus.failed
            ..error = '应用重启，任务已中断，请重新生成'
            ..message = '生成失败'
            ..updatedAt = now;
        }
      }
      final existing = _jobs[key];
      if (existing != null) {
        // 同主文件名的旧变种任务合并：优先保留更新的一条。
        if (existing.isRunning && !job.isRunning) {
          continue;
        }
        if (job.isRunning || job.updatedAt.isAfter(existing.updatedAt)) {
          _jobs[key] = job;
        }
      } else {
        _jobs[key] = job;
      }
    }
    _schedulePersist();
  }

  /// 校正旧版按「已去扩展名的展示名」推导出的歌词 key。
  ///
  /// 旧版 [LyricKey.normalize] 会把 `foo.bar` 再截成 `foo`，于是
  /// `foo.bar.mp3` 的 ASR 歌词存成 `foo.*.asr.*`，而播放页按 `foo.bar`
  /// 查找，导致播放时找不到字幕。启动时按 meta 里的曲目名重新计算 key，
  /// 并把磁盘文件迁移到正确前缀（迁移后再次启动无操作）。
  Future<void> _migrateLyricTokens() async {
    try {
      final workIds = await services.lyricCache.listWorkIds();
      for (final workId in workIds) {
        if (_disposed) return;
        final tokens = await services.lyricCache.listAsrKeys(workId);
        for (final token in tokens) {
          try {
            final meta = await services.lyricCache.readAsrMeta(workId, token);
            final title = meta?.trackTitle?.trim() ?? '';
            if (title.isEmpty) continue;
            final canonical = LyricKey.normalize(title);
            if (canonical.isEmpty) continue;
            final newToken = LyricKey.storageToken(canonical);
            if (newToken == token) continue;
            final migrated = await services.lyricCache.migrateAsrToken(
              workId,
              token,
              newToken,
            );
            if (migrated) {
              debugPrint('[asr] 歌词 key 迁移: $workId/$token → $newToken');
            }
          } catch (error) {
            debugPrint('[asr] 歌词 key 迁移失败($workId/$token): $error');
          }
        }
      }
    } catch (error) {
      debugPrint('[asr] 扫描旧歌词 key 失败: $error');
    }
  }

  /// 把旧版（曲目 hash key）任务/缓存迁移到主文件名 key。
  Future<void> _migrateJobKey(AsrJob job) async {
    final oldKey = job.trackKey;
    final newKey = LyricKey.normalize(job.trackTitle);
    if (newKey.isEmpty || newKey == oldKey) {
      if (newKey.isNotEmpty) job.trackKey = newKey;
      return;
    }
    try {
      await services.lyricCache.migrateLegacyAsr(job.workId, oldKey, newKey);
      // 旧版 `.asr.srt` 按 meta 源语言重命名成 `.asr.<code>.srt`。
      final meta = await services.lyricCache.readAsrMeta(job.workId, newKey);
      if (meta != null && meta.sourceCode.isNotEmpty) {
        final legacySrt = await services.lyricCache.fileForLegacySrt(
          job.workId,
          newKey,
        );
        if (await legacySrt.exists()) {
          final raw = await legacySrt.readAsString();
          final document = SubtitleDocument.parse(raw);
          if (document.cues.isNotEmpty) {
            await services.lyricCache.writeAsrSrt(
              job.workId,
              newKey,
              document,
              meta.sourceCode,
            );
          }
          try {
            await legacySrt.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
    job.trackKey = newKey;
  }

  /// 重新计算任务指向的歌词文件路径（迁移后旧路径会失效）。
  Future<void> _refreshJobPaths(AsrJob job) async {
    try {
      final lrc = await services.lyricCache.fileForAsr(job.workId, job.trackKey);
      if (await lrc.exists()) job.lrcPath = lrc.path;
      final meta = await services.lyricCache.readAsrMeta(
        job.workId,
        job.trackKey,
      );
      if (meta != null && meta.sourceCode.isNotEmpty) {
        final srt = await services.lyricCache.fileForAsrSrt(
          job.workId,
          job.trackKey,
          meta.sourceCode,
        );
        if (await srt.exists()) job.srtPath = srt.path;
      }
      if (job.rawSaved != meta?.hasRaw) {
        job.rawSaved = meta?.hasRaw ?? job.rawSaved;
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // API Key
  // ---------------------------------------------------------------------------

  /// 保存当前提供方的 API Key（写入对应安全存储）。
  Future<void> setAsrApiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await clearAsrApiKey();
      return;
    }
    if (isDashscope) {
      _dashscopeApiKey = trimmed;
      _dashscopeKeyFromDebug = false;
      try {
        await SecureStore.instance.write(secureDashscopeApiKey, trimmed);
      } catch (_) {}
    } else {
      _apiKey = trimmed;
      try {
        await SecureStore.instance.write(secureApiKey, trimmed);
      } catch (_) {}
      services.settings.hasAsrApiKey = true;
    }
    _notify(immediate: true);
  }

  /// 兼容旧命名。
  Future<void> setApiKey(String key) => setAsrApiKey(key);

  /// 清除当前提供方的 API Key。
  Future<void> clearAsrApiKey() async {
    if (isDashscope) {
      _dashscopeApiKey = null;
      _dashscopeKeyFromDebug = false;
      try {
        await SecureStore.instance.delete(secureDashscopeApiKey);
      } catch (_) {}
    } else {
      _apiKey = null;
      try {
        await SecureStore.instance.delete(secureApiKey);
      } catch (_) {}
      services.settings.hasAsrApiKey = false;
    }
    _notify(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // 任务列表
  // ---------------------------------------------------------------------------

  /// 全部任务：进行中在前（createdAt 升序），其余按 updatedAt 倒序。
  List<AsrJob> get jobs {
    final list = _jobs.values.toList();
    final running = list.where((job) => job.isRunning).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final finished = list.where((job) => !job.isRunning).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return <AsrJob>[...running, ...finished];
  }

  /// 进行中（含排队）任务。
  List<AsrJob> get activeJobs =>
      jobs.where((job) => job.isRunning).toList(growable: false);

  /// 按歌词 key 查找任务。
  AsrJob? jobFor(String lyricKey) => _jobs[lyricKey];

  /// 按曲目标题查找任务。
  AsrJob? jobForTitle(String trackTitle) => _jobs[keyForTitle(trackTitle)];

  /// 按可播放曲目查找任务。
  AsrJob? jobForTrack(PlayableTrack track) => _jobs[keyForTrack(track)];

  /// 该曲目当前是否已有可用的 ASR 字幕（同步、不读磁盘）。
  ///
  /// 供详情页原始文件树的音频副行在行尾显示「已有 ASR 字幕」小图标：
  /// - ASR 字幕按**主文件名**归属（[LyricKey.normalize]），同主文件名、不同后缀
  ///   （mp3 / wav / flac…）的音频共享同一份字幕，因此默认都视为已有字幕；
  /// - [subtitleEntries] 已加载时以字幕条目为准：同作品 + 同主文件名，且未被
  ///   「生效音频范围」限制（[AsrSubtitleEntry.scopeLimited] 为 false），或限制
  ///   列表包含当前 [PlayableTrack.key]。若同 key 条目存在但当前音频被排除，
  ///   直接返回 false（条目的生效范围是最终结果，不再回退任务记录）；
  /// - 字幕列表未加载、或已加载但没有同 key 条目时，回退到已完成的 [jobs]。
  ///   这覆盖「刚生成完、字幕列表尚未重新扫描」以及字幕文件被删除 / 编辑等
  ///   边界情况；同时兼容旧版任务以曲目 hash（[PlayableTrack.key]）为 key 的
  ///   持久化数据（启动时通常已由 [_migrateJobKey] 迁移）。
  bool hasGeneratedSubtitleFor(PlayableTrack track) {
    final workId = track.work.id;
    final lyricKey = LyricKey.normalize(track.title);
    // 1) 字幕列表已加载：同 key 条目决定生效范围（含被排除的变种）。
    if (subtitleEntriesLoaded) {
      var matchedEntry = false;
      for (final entry in subtitleEntries) {
        if (entry.workId != workId) continue;
        if (lyricKey.isEmpty || entry.lyricKey != lyricKey) continue;
        matchedEntry = true;
        if (!entry.scopeLimited || entry.scopeTrackKeys.contains(track.key)) {
          return true;
        }
      }
      if (matchedEntry) return false;
    }
    // 2) 回退：已完成任务记录（列表可能尚未刷新，或字幕文件已被删除/编辑）。
    for (final job in jobs) {
      if (job.status != AsrJobStatus.done) continue;
      if (job.workId != workId) continue;
      if (lyricKey.isNotEmpty && job.trackKey == lyricKey) return true;
      if (job.trackKey == track.key) return true;
    }
    return false;
  }

  bool isRunning(String lyricKey) => _jobs[lyricKey]?.isRunning ?? false;

  /// 生成 ASR 歌词。
  ///
  /// 返回的 Future 在任务结束（完成/失败/取消/排队被取消）时完成；
  /// 同一主文件名已有进行中任务时直接返回该任务。
  Future<AsrJob> generate({
    required Work work,
    required PlayableTrack track,
    bool force = false,
  }) async {
    final lyricKey = keyForTrack(track);
    if (_disposed) {
      return AsrJob(
        workId: work.id,
        workTitle: work.title,
        trackKey: lyricKey,
        trackTitle: track.title,
        model: model,
        audioDurationMs: track.duration.inMilliseconds,
        createdAt: DateTime.now(),
        status: AsrJobStatus.failed,
        message: '生成失败',
        error: '状态已释放',
      );
    }
    if (!_initialized) await initialize();
    final existing = _jobs[lyricKey];
    if (existing != null && existing.isRunning) return existing;

    if (!force) {
      final cached = await loadCachedAsr(
        work.id,
        lyricKey,
        legacyKey: track.key,
        trackKey: track.key,
      );
      if (cached != null && cached.cues.isNotEmpty) {
        final lrcFile = await _safeAsrFile(work.id, lyricKey);
        final srtFile = await _safeSrtFile(work.id, lyricKey);
        final rawSaved = await services.lyricCache.hasAsrRaw(
          work.id,
          lyricKey,
        );
        final job = AsrJob(
          workId: work.id,
          workTitle: work.title,
          trackKey: lyricKey,
          trackTitle: track.title,
          model: model,
          audioDurationMs: track.duration.inMilliseconds,
          createdAt: DateTime.now(),
          workJson: _tryWorkJson(work),
          status: AsrJobStatus.done,
          progress: 1,
          message: '已存在 ASR 歌词缓存',
          document: cached,
          sentenceCount: cached.cues.length,
          saved: true,
          rawSaved: rawSaved,
          lrcPath: lrcFile,
          srtPath: srtFile,
        );
        _jobs[lyricKey] = job;
        _schedulePersist();
        _notify(immediate: true);
        return job;
      }
    }

    if (!configured) {
      final job = AsrJob(
        workId: work.id,
        workTitle: work.title,
        trackKey: lyricKey,
        trackTitle: track.title,
        model: model,
        audioDurationMs: track.duration.inMilliseconds,
        createdAt: DateTime.now(),
        workJson: _tryWorkJson(work),
        status: AsrJobStatus.failed,
        message: '未配置',
        error: isDashscope
            ? '尚未配置阿里云百炼：请在设置中填写 API Key'
            : '尚未配置 ASR 服务：请先在设置中填写服务地址与 API Key',
        updatedAt: DateTime.now(),
      );
      _jobs[lyricKey] = job;
      _schedulePersist();
      _notify(immediate: true);
      return job;
    }

    // 失败/取消但远端任务仍在：复用 taskId 继续轮询，而不是重新上传整段音频。
    final resumable = _jobs[lyricKey];
    final existingTaskId = resumable?.taskId;
    if (resumable != null &&
        existingTaskId != null &&
        existingTaskId.trim().isNotEmpty &&
        AsrFiletransModel.isKnown(resumable.model) &&
        (resumable.status == AsrJobStatus.failed ||
            resumable.status == AsrJobStatus.canceled)) {
      resumable
        ..status = AsrJobStatus.queued
        ..progress = 0.01
        ..message = '重新连接识别任务…'
        ..error = null
        ..updatedAt = DateTime.now();
      _pendingInputs[lyricKey] = (work: work, track: track);
      _sourceTrackKeys[lyricKey] = track.key;
      final completer = Completer<AsrJob>();
      _completers[lyricKey] = completer;
      _schedulePersist();
      _notify(immediate: true);
      _pumpQueue();
      return completer.future;
    }

    final job = AsrJob(
      workId: work.id,
      workTitle: work.title,
      trackKey: lyricKey,
      trackTitle: track.title,
      model: model,
      audioDurationMs: track.duration.inMilliseconds,
      createdAt: DateTime.now(),
      workJson: _tryWorkJson(work),
      status: AsrJobStatus.queued,
      progress: 0.01,
      message: activeJobs.isEmpty ? '准备开始…' : '排队中，等待其他任务完成…',
      updatedAt: DateTime.now(),
    );
    _jobs[lyricKey] = job;
    _pendingInputs[lyricKey] = (work: work, track: track);
    _sourceTrackKeys[lyricKey] = track.key;
    final completer = Completer<AsrJob>();
    _completers[lyricKey] = completer;
    _schedulePersist();
    _notify(immediate: true);
    _pumpQueue();
    return completer.future;
  }

  /// 取消某个曲目的生成任务（排队中也会取消；PENDING 远程任务尝试调用取消接口）。
  void cancel(String lyricKey) {
    final job = _jobs[lyricKey];
    if (job == null || !job.isRunning) return;
    final token = _cancelTokens[lyricKey];
    token?.cancel();
    final taskId = job.taskId;
    // 用任务自身模型判断服务端，而不是当前设置：中途切换 provider 后仍能取消旧任务。
    if (AsrFiletransModel.isKnown(job.model) &&
        taskId != null &&
        taskId.trim().isNotEmpty) {
      unawaited(
        _filetransRunner
            .cancelRemoteTask(
              // DashScope 文件转写固定走官方域名；用户自定义 OpenAI 地址不适用于此。
              baseUrl: AsrProviderDefaults.dashscopeBaseUrl,
              apiKey: _dashscopeApiKey ?? '',
              modelId: job.model,
              taskId: taskId,
            )
            .catchError((_) => false),
      );
    }
    if (job.status == AsrJobStatus.queued) {
      // 未开始执行：直接结束并让出队列。
      job
        ..status = AsrJobStatus.canceled
        ..message = '已取消'
        ..error = null
        ..elapsed ??= Duration.zero
        ..updatedAt = DateTime.now();
      _pendingInputs.remove(lyricKey);
      _completeCompleter(job);
      _schedulePersist();
      _notify(immediate: true);
      _pumpQueue();
      return;
    }
    job
      ..message = '正在取消…'
      ..updatedAt = DateTime.now();
    _schedulePersist();
    _notify(immediate: true);
  }

  /// 仅删除任务记录（不删除已生成的歌词缓存）。
  Future<void> removeJob(String lyricKey) async {
    final job = _jobs[lyricKey];
    if (job == null) return;
    if (job.isRunning) {
      _cancelTokens[lyricKey]?.cancel();
      final taskId = job.taskId;
      if (isDashscope && taskId != null && taskId.trim().isNotEmpty) {
        unawaited(
          _filetransRunner
              .cancelRemoteTask(
                baseUrl: baseUrl,
                apiKey: _dashscopeApiKey ?? '',
                modelId: job.model,
                taskId: taskId,
              )
              .catchError((_) => false),
        );
      }
    }
    _jobs.remove(lyricKey);
    _pendingInputs.remove(lyricKey);
    _sourceTrackKeys.remove(lyricKey);
    final completer = _completers.remove(lyricKey);
    if (completer != null && !completer.isCompleted) {
      completer.complete(job);
    }
    if (_activeTrackKey == lyricKey) _activeTrackKey = null;
    _schedulePersist();
    _notify(immediate: true);
    _pumpQueue();
  }

  /// 清空已结束（完成/失败/取消）的任务记录。
  Future<void> clearFinished() async {
    _jobs.removeWhere((_, job) => !job.isRunning);
    _schedulePersist();
    _notify(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // 任务执行
  // ---------------------------------------------------------------------------

  void _pumpQueue() {
    if (_disposed) return;
    final runningJob = _activeTrackKey == null ? null : _jobs[_activeTrackKey!];
    if (runningJob != null && runningJob.isRunning) return;
    final queued =
        _jobs.values.where((job) => job.status == AsrJobStatus.queued).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    if (queued.isEmpty) return;
    final job = queued.first;
    _activeTrackKey = job.trackKey;
    unawaited(_executeJob(job));
  }

  Future<void> _executeJob(AsrJob job) async {
    final token = AsrCancelToken();
    _cancelTokens[job.trackKey] = token;
    final stopwatch = Stopwatch()..start();
    final isFiletrans = AsrFiletransModel.isKnown(job.model);
    final input = _pendingInputs.remove(job.trackKey);

    void apply(AsrProgressUpdate update) {
      if (_disposed) return;
      job
        ..status = update.status
        ..progress = update.progress.clamp(0.0, 1.0)
        ..message = update.message
        ..elapsed = stopwatch.elapsed
        ..updatedAt = DateTime.now();
      if (update.taskId != null && update.taskId!.isNotEmpty) {
        job.taskId = update.taskId;
      }
      if (update.sentenceCount > 0) {
        job.sentenceCount = update.sentenceCount;
      }
      _schedulePersist();
      _notify();
    }

    try {
      if (isFiletrans) {
        final AsrFiletransResult result;
        if (job.taskId != null && job.taskId!.trim().isNotEmpty) {
          result = await _filetransRunner.resumeFiletrans(
            workId: job.workId,
            trackKey: job.trackKey,
            trackTitle: job.trackTitle,
            modelId: job.model,
            taskId: job.taskId!,
            audioDurationMs: job.audioDurationMs,
            config: filetransConfig,
            cancelToken: token,
            onProgress: apply,
          );
        } else {
          if (input == null) {
            throw const AsrException(
              '应用重启，任务已中断，请重新生成',
              kind: AsrErrorKind.badResponse,
            );
          }
          result = await _filetransRunner.transcribeFiletrans(
            work: input.work,
            track: input.track,
            config: filetransConfig,
            cancelToken: token,
            onProgress: apply,
            onTaskSubmitted: (taskId) {
              job
                ..taskId = taskId
                ..updatedAt = DateTime.now();
              _schedulePersist();
              _notify(immediate: true);
            },
          );
        }
        _completeJob(
          job,
          document: result.document,
          sentenceCount: result.sentenceCount,
          saved: result.saved,
          rawSaved: result.rawSaved,
          lrcPath: result.lrcPath,
          srtPath: result.srtPath,
          sourceLanguageCode: result.sourceLanguageCode,
          sourceLanguageLabel: result.sourceLanguageLabel,
        );
      } else {
        final result = await _legacy.transcribe(
          work: input!.work,
          track: input.track,
          config: config,
          cancelToken: token,
          onProgress: (progress) {
            apply(
              AsrProgressUpdate(
                status: progress.value < 0.10
                    ? AsrJobStatus.preparing
                    : (progress.value >= 0.97
                          ? AsrJobStatus.finalizing
                          : AsrJobStatus.recognizing),
                progress: progress.value,
                message: progress.message,
              ),
            );
          },
        );
        final sourceCode = AsrLanguageOptions.resolveSourceCode(
          services.settings.asrLanguage,
          result.document.cues.map((cue) => cue.text).join(' '),
        );
        final sourceLabel = AsrLanguageOptions.labelFor(sourceCode);
        String? lrcPath;
        String? srtPath;
        if (result.saved) {
          try {
            final lrc = await services.lyricCache.writeAsr(
              job.workId,
              job.trackKey,
              result.document,
              language: sourceCode,
            );
            lrcPath = lrc?.path;
          } catch (_) {}
          try {
            final srtFile = await services.lyricCache.writeAsrSrt(
              job.workId,
              job.trackKey,
              result.document,
              sourceCode,
            );
            if (srtFile != null) srtPath = srtFile.path;
          } catch (_) {}
        }
        _completeJob(
          job,
          document: result.document,
          sentenceCount: result.document.cues.length,
          saved: result.saved,
          rawSaved: false,
          lrcPath: lrcPath,
          srtPath: srtPath,
          sourceLanguageCode: sourceCode,
          sourceLanguageLabel: sourceLabel,
          elapsed: result.elapsed,
        );
      }
    } on AsrCanceledException {
      job
        ..status = AsrJobStatus.canceled
        ..message = '已取消'
        ..error = null;
    } on AsrException catch (error) {
      if (token.isCanceled || error.kind == AsrErrorKind.canceled) {
        job
          ..status = AsrJobStatus.canceled
          ..message = '已取消'
          ..error = null;
      } else {
        job
          ..status = AsrJobStatus.failed
          ..message = '生成失败'
          ..error = error.message;
      }
    } catch (error) {
      job
        ..status = AsrJobStatus.failed
        ..message = '生成失败'
        ..error = '生成失败：$error';
    } finally {
      stopwatch.stop();
      job
        ..elapsed = job.elapsed ?? stopwatch.elapsed
        ..updatedAt = DateTime.now();
      _cancelTokens.remove(job.trackKey);
      if (_activeTrackKey == job.trackKey) _activeTrackKey = null;
      _sourceTrackKeys.remove(job.trackKey);
      final current = _jobs[job.trackKey];
      if (identical(current, job)) {
        _completeCompleter(job);
      }
      _schedulePersist();
      _notify(immediate: true);
      if (_disposed) {
        unawaited(_flushAndDisposeStore());
      } else {
        _pumpQueue();
      }
    }
  }

  void _completeJob(
    AsrJob job, {
    required SubtitleDocument document,
    required int sentenceCount,
    required bool saved,
    bool rawSaved = false,
    String? lrcPath,
    String? srtPath,
    String? sourceLanguageCode,
    String? sourceLanguageLabel,
    Duration? elapsed,
  }) {
    final languageHintValue = AsrFiletransModel.isKnown(job.model)
        ? languageHint
        : services.settings.asrLanguage;
    final resolvedCode = (sourceLanguageCode?.trim().isNotEmpty ?? false)
        ? sourceLanguageCode!.trim().toLowerCase()
        : AsrLanguageOptions.resolveSourceCode(
            languageHintValue,
            document.cues.map((cue) => cue.text).join(' '),
          );
    final resolvedLabel = (sourceLanguageLabel?.trim().isNotEmpty ?? false)
        ? sourceLanguageLabel!.trim()
        : AsrLanguageOptions.labelFor(resolvedCode);
    job
      ..status = AsrJobStatus.done
      ..progress = 1
      ..message = saved ? '已生成并保存字幕' : '转写完成（未保存字幕文件）'
      ..error = null
      ..document = document
      ..sentenceCount = sentenceCount
      ..saved = saved
      ..rawSaved = rawSaved
      ..lrcPath = lrcPath
      ..srtPath = srtPath
      ..sourceLanguageCode = resolvedCode
      ..sourceLanguageLabel = resolvedLabel
      ..translationStatus = AsrTranslationStatus.none
      ..translationError = null
      ..translatedLanguageCode = null
      ..translatedLanguageLabel = null
      ..translatedLrcPath = null
      ..translatedSrtPath = null
      ..translatedCount = 0;
    if (elapsed != null) job.elapsed = elapsed;
    if (saved) {
      unawaited(warmLyricsTranslation(document));
    }
    unawaited(_writeSourceMeta(job));
  }

  /// 写 sidecar 元数据（源语言 + 原始数据标记 + 生效范围；重新生成会重置译文列表）。
  Future<void> _writeSourceMeta(AsrJob job) async {
    try {
      final existing = await services.lyricCache.readAsrMeta(
        job.workId,
        job.trackKey,
      );
      final hasRaw =
          job.rawSaved ||
          await services.lyricCache.hasAsrRaw(job.workId, job.trackKey);
      final sourceTrackKey = _sourceTrackKeys[job.trackKey];
      var scope = List<String>.from(existing?.scopeTrackKeys ?? const []);
      if (scope.isNotEmpty &&
          sourceTrackKey != null &&
          sourceTrackKey.isNotEmpty &&
          !scope.contains(sourceTrackKey)) {
        scope = <String>[...scope, sourceTrackKey];
      }
      await services.lyricCache.writeAsrMeta(
        job.workId,
        job.trackKey,
        AsrLyricMeta(
          sourceCode: job.sourceLanguageCode,
          sourceLabel: job.sourceLanguageLabel,
          model: job.model,
          generatedAt: DateTime.now(),
          workTitle: job.workTitle,
          trackTitle: job.trackTitle,
          origin: _lyricOriginOf(job.origin),
          importedFrom: job.importedFrom,
          hasRaw: hasRaw,
          maxLineUnits: maxLineChars,
          scopeTrackKeys: scope,
        ),
      );
    } catch (_) {}
  }

  /// 兼容旧版本任务：恢复时推断源语言并补写 `[la:]`、`.asr.<code>.srt` 与 meta。
  ///
  /// 仅在 [AsrJob.sourceLanguageLabel] 为空（语言标注功能上线前的旧任务）时调用。
  Future<void> _migrateLegacyLanguage(AsrJob job) async {
    final document = job.document;
    if (document == null || document.cues.isEmpty) return;
    try {
      final code = AsrLanguageOptions.resolveSourceCode(
        'auto',
        document.cues.map((cue) => cue.text).join('\n'),
      );
      final label = AsrLanguageOptions.labelFor(code);
      job
        ..sourceLanguageCode = code
        ..sourceLanguageLabel = label
        ..updatedAt = DateTime.now();
      final lrc = await services.lyricCache.writeAsr(
        job.workId,
        job.trackKey,
        document,
        language: code,
      );
      job.lrcPath = lrc?.path;
      final srt = await services.lyricCache.writeAsrSrt(
        job.workId,
        job.trackKey,
        document,
        code,
      );
      job.srtPath = srt?.path;

      final existingMeta = await services.lyricCache.readAsrMeta(
        job.workId,
        job.trackKey,
      );
      final translations = <AsrLyricTranslation>[
        ...?existingMeta?.translations,
      ];
      final translatedCode = job.translatedLanguageCode?.trim() ?? '';
      if (translatedCode.isNotEmpty &&
          !translations.any(
            (item) => item.code.toLowerCase() == translatedCode.toLowerCase(),
          )) {
        translations.add(
          AsrLyricTranslation(
            code: translatedCode,
            label: (job.translatedLanguageLabel?.trim().isNotEmpty ?? false)
                ? job.translatedLanguageLabel!.trim()
                : AsrLanguageOptions.labelFor(translatedCode),
            lrcFile: job.translatedLrcPath,
            srtFile: job.translatedSrtPath,
            createdAt: job.updatedAt,
          ),
        );
      }
      await services.lyricCache.writeAsrMeta(
        job.workId,
        job.trackKey,
        AsrLyricMeta(
          sourceCode: code,
          sourceLabel: label,
          model: job.model,
          generatedAt: job.createdAt,
          workTitle: job.workTitle,
          trackTitle: job.trackTitle,
          origin: _lyricOriginOf(job.origin),
          importedFrom: job.importedFrom,
          hasRaw: job.rawSaved,
          maxLineUnits: existingMeta?.maxLineUnits,
          scopeTrackKeys: existingMeta?.scopeTrackKeys ?? const [],
          translations: translations,
        ),
      );
      _schedulePersist();
    } catch (_) {}
  }

  /// 手动把指定任务的歌词翻译成当前用户语言，并生成语言标注的译文 LRC/SRT。
  ///
  /// 返回是否翻译成功；失败原因写入 `job.translationError`。
  Future<bool> translateLyrics(String lyricKey) async {
    final job = _jobs[lyricKey];
    if (job == null || job.status != AsrJobStatus.done) return false;
    if (job.translationStatus == AsrTranslationStatus.running) return false;
    final translator = lyricsTranslator;
    final targetCodeRaw = (translationTargetCode?.call() ?? '').trim();
    final targetCode = targetCodeRaw.toLowerCase();
    final targetLabelRaw = (translationTargetLabel?.call() ?? '').trim();
    final targetLabel = targetLabelRaw.isNotEmpty
        ? targetLabelRaw
        : AsrLanguageOptions.labelFor(targetCode);
    final sourceCode = job.sourceLanguageCode.trim().toLowerCase();

    bool fail(String message) {
      if (_disposed) return false;
      job
        ..translationStatus = AsrTranslationStatus.failed
        ..translationError = message
        ..translatedLanguageCode = null
        ..translatedLanguageLabel = null
        ..translatedLrcPath = null
        ..translatedSrtPath = null
        ..translatedCount = 0
        ..updatedAt = DateTime.now();
      _schedulePersist();
      _notify(immediate: true);
      return false;
    }

    if (translator == null) {
      return fail('翻译不可用：请先在设置 → 翻译 中启用「歌词字幕」并配置渠道');
    }
    if (targetCode.isEmpty) return fail('未配置翻译目标语言');
    if (sourceCode.isNotEmpty && sourceCode == targetCode) {
      return fail('当前歌词已是目标语言');
    }
    var document = job.document;
    document ??= await loadCachedAsr(job.workId, job.trackKey);
    if (_disposed) return false;
    if (document == null || document.cues.isEmpty) {
      return fail('找不到原始歌词，请重新生成');
    }
    job
      ..translationStatus = AsrTranslationStatus.running
      ..translationError = null
      ..updatedAt = DateTime.now();
    _schedulePersist();
    _notify(immediate: true);

    try {
      final lines = document.cues
          .map((cue) => AsrLineSplitter.trimLineEndPunctuation(cue.text.trim()))
          .toList(growable: false);
      final translated = await translator(lines);
      if (_disposed) return false;
      if (translated == null || translated.length != document.cues.length) {
        return fail('翻译不可用或返回为空，请检查翻译设置');
      }
      var changed = 0;
      final cues = <SubtitleCue>[];
      for (var i = 0; i < document.cues.length; i++) {
        final original = AsrLineSplitter.trimLineEndPunctuation(
          document.cues[i].text.trim(),
        );
        final value = AsrLineSplitter.trimLineEndPunctuation(
          translated[i].trim(),
        );
        final replaced = value.isNotEmpty && value != lines[i];
        if (replaced) changed += 1;
        final text = replaced
            ? value
            : (lines[i].isEmpty
                  ? (value.isEmpty ? original : value)
                  : original);
        if (text.isEmpty) continue;
        cues.add(
          SubtitleCue(
            start: document.cues[i].start,
            end: document.cues[i].end,
            text: text,
          ),
        );
      }
      if (changed == 0) return fail('翻译不可用或已是目标语言');

      final translatedDoc = SubtitleDocument(
        cues: cues,
        format: SubtitleFormat.lrc,
        title: document.title,
        sourceLabel: 'ASR 译文',
      );
      String? lrcPath;
      String? srtPath;
      try {
        final file = await services.lyricCache.writeAsrVariant(
          job.workId,
          job.trackKey,
          translatedDoc,
          targetCode,
        );
        lrcPath = file?.path;
      } catch (_) {}
      try {
        final file = await services.lyricCache.writeAsrSrt(
          job.workId,
          job.trackKey,
          translatedDoc,
          targetCode,
        );
        srtPath = file?.path;
      } catch (_) {}
      // 更新 sidecar 元数据 translations 列表（同语言覆盖）。
      try {
        var meta = await services.lyricCache.readAsrMeta(
          job.workId,
          job.trackKey,
        );
        if (meta == null || meta.sourceCode.isEmpty) {
          meta = AsrLyricMeta(
            sourceCode: job.sourceLanguageCode,
            sourceLabel: job.sourceLanguageLabel,
            model: job.model,
            generatedAt: DateTime.now(),
          );
        }
        meta.translations.removeWhere(
          (item) => item.code.toLowerCase() == targetCode,
        );
        meta.translations.add(
          AsrLyricTranslation(
            code: targetCode,
            label: targetLabel,
            lrcFile: lrcPath,
            srtFile: srtPath,
            createdAt: DateTime.now(),
          ),
        );
        await services.lyricCache.writeAsrMeta(
          job.workId,
          job.trackKey,
          meta,
        );
      } catch (_) {}
      if (_disposed) return false;
      job
        ..translationStatus = AsrTranslationStatus.done
        ..translatedLanguageCode = targetCode
        ..translatedLanguageLabel = targetLabel
        ..translatedLrcPath = lrcPath
        ..translatedSrtPath = srtPath
        ..translatedCount = changed
        ..translationError = null
        ..updatedAt = DateTime.now();
      _schedulePersist();
      _notify(immediate: true);
      return true;
    } catch (error) {
      return fail('翻译失败：$error');
    }
  }

  void _completeCompleter(AsrJob job) {
    final completer = _completers.remove(job.trackKey);
    if (completer != null && !completer.isCompleted) {
      completer.complete(job);
    }
  }

  // ---------------------------------------------------------------------------
  // 缓存
  // ---------------------------------------------------------------------------

  /// 读取本地 ASR 歌词缓存（`.asr.lrc`，仅存在 SRT 时也兼容）。
  ///
  /// [legacyKey] 为旧版曲目 hash key（迁移前数据）；[trackKey] 非空时检查
  /// 生效音频范围：被用户排除的音频不返回字幕。
  Future<SubtitleDocument?> loadCachedAsr(
    int workId,
    String lyricKey, {
    String? legacyKey,
    String? trackKey,
  }) async {
    try {
      final meta = await services.lyricCache.readAsrMeta(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
      if (trackKey != null &&
          trackKey.trim().isNotEmpty &&
          meta != null &&
          !meta.allowsTrack(trackKey)) {
        return null;
      }
      final asr = await services.lyricCache.readAsr(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
      if (asr != null) return asr;
      return await services.lyricCache.readAsrSrt(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
    } catch (_) {
      return null;
    }
  }

  /// 是否已存在 ASR 歌词缓存（可选检查生效音频范围）。
  Future<bool> hasCachedAsr(
    int workId,
    String lyricKey, {
    String? legacyKey,
    String? trackKey,
  }) async {
    try {
      final meta = await services.lyricCache.readAsrMeta(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
      if (trackKey != null &&
          trackKey.trim().isNotEmpty &&
          meta != null &&
          !meta.allowsTrack(trackKey)) {
        return false;
      }
      return services.lyricCache.hasAsr(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
    } catch (_) {
      return false;
    }
  }

  /// 删除某个曲目的 ASR 歌词缓存（LRC/SRT/meta/原始数据）与任务记录。
  Future<void> deleteAsr(
    int workId,
    String lyricKey, {
    String? legacyKey,
  }) async {
    cancel(lyricKey);
    try {
      await services.lyricCache.deleteAsr(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
    } catch (_) {}
    _jobs.remove(lyricKey);
    _pendingInputs.remove(lyricKey);
    _sourceTrackKeys.remove(lyricKey);
    final completer = _completers.remove(lyricKey);
    if (completer != null && !completer.isCompleted) {
      completer.complete(
        AsrJob(
          workId: workId,
          workTitle: '',
          trackKey: lyricKey,
          trackTitle: '',
          model: model,
          audioDurationMs: 0,
          createdAt: DateTime.now(),
          status: AsrJobStatus.canceled,
          message: '已取消',
        ),
      );
    }
    _schedulePersist();
    _notify(immediate: true);
    _markEntriesDirty();
  }

  /// 预热歌词翻译缓存（场景/Key 判断由 TranslationController 负责，失败忽略）。
  Future<void> warmLyricsTranslation(SubtitleDocument document) async {
    final warmer = lyricsTranslationWarmer;
    if (warmer == null) return;
    final lines = document.cues
        .map((cue) => cue.text.trim())
        .where((text) => text.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    try {
      await warmer(lines);
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 已生成字幕管理（字幕文件页 / 导入导出 / 编辑）
  // ---------------------------------------------------------------------------

  /// 已生成字幕列表（磁盘扫描 + 任务记录合并）。
  List<AsrSubtitleEntry> get subtitleEntries =>
      List<AsrSubtitleEntry>.unmodifiable(_entries);

  bool get subtitleEntriesLoaded => _entriesLoaded;

  bool get loadingSubtitleEntries => _loadingEntries;

  /// 重新扫描已生成的 ASR 字幕文件。
  /// 标记字幕列表需要重新扫描（导入/编辑/删除后由页面按需刷新）。
  void _markEntriesDirty() {
    _entriesDirty = true;
    _notify();
  }

  Future<List<AsrSubtitleEntry>> refreshSubtitleEntries() async {
    if (_disposed) return _entries;
    final running = _entriesFuture;
    if (running != null) {
      // 已有扫描在跑：等它结束；期间数据有变更则再扫一遍，避免拿到旧结果。
      await running;
      if (!_entriesDirty) return _entries;
    }
    final future = _refreshSubtitleEntries();
    _entriesFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_entriesFuture, future)) _entriesFuture = null;
    }
  }

  Future<List<AsrSubtitleEntry>> _refreshSubtitleEntries() async {
    _loadingEntries = true;
    _entriesDirty = false;
    _notify(immediate: true);
    try {
      final entries = <AsrSubtitleEntry>[];
      final jobsByKey = <String, AsrJob>{};
      for (final job in _jobs.values) {
        if (job.status == AsrJobStatus.done) {
          jobsByKey['${job.workId}|${job.trackKey}'] = job;
        }
      }
      final workIds = await services.lyricCache.listWorkIds();
      for (final workId in workIds) {
        if (_disposed) break;
        final keys = await services.lyricCache.listAsrKeys(workId);
        for (final key in keys) {
          final entry = await _buildEntry(workId, key, jobsByKey);
          if (entry != null) entries.add(entry);
        }
      }
      entries.sort((a, b) {
        final left = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final right = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return right.compareTo(left);
      });
      if (_disposed) return _entries;
      _entries = entries;
      _entriesLoaded = true;
      return entries;
    } finally {
      _loadingEntries = false;
      _notify(immediate: true);
    }
  }

  Future<AsrSubtitleEntry?> _buildEntry(
    int workId,
    String key,
    Map<String, AsrJob> jobsByKey,
  ) async {
    try {
      final meta = await services.lyricCache.readAsrMeta(workId, key);
      var document = await services.lyricCache.readAsr(workId, key);
      document ??= await services.lyricCache.readAsrSrt(workId, key);
      if (document == null || document.cues.isEmpty) return null;
      final job = jobsByKey['$workId|$key'];
      final lrc = await services.lyricCache.fileForAsr(workId, key);
      final hasLrc = await lrc.exists();
      String? srtPath;
      if (meta != null && meta.sourceCode.isNotEmpty) {
        final srt = await services.lyricCache.fileForAsrSrt(
          workId,
          key,
          meta.sourceCode,
        );
        if (await srt.exists()) srtPath = srt.path;
      }
      final hasRaw =
          meta?.hasRaw == true ||
          await services.lyricCache.hasAsrRaw(workId, key);
      final generatedAt = meta?.generatedAt ?? job?.createdAt;
      final updatedAt = meta?.editedAt ?? job?.updatedAt ?? generatedAt;
      return AsrSubtitleEntry(
        workId: workId,
        lyricKey: key,
        trackTitle: meta?.trackTitle ?? job?.trackTitle ?? key,
        workTitle: meta?.workTitle ?? job?.workTitle ?? '作品 $workId',
        sentenceCount: document.cues.length,
        origin: meta?.origin ?? _lyricOriginOf(job?.origin),
        model: meta?.model ?? job?.model,
        sourceLanguageCode:
            meta?.sourceCode ?? job?.sourceLanguageCode ?? '',
        sourceLanguageLabel:
            meta?.sourceLabel ?? job?.sourceLanguageLabel ?? '',
        importedFrom: meta?.importedFrom ?? job?.importedFrom,
        hasRaw: hasRaw,
        edited: meta?.editedAt != null,
        generatedAt: generatedAt,
        editedAt: meta?.editedAt,
        updatedAt: updatedAt,
        lrcPath: hasLrc ? lrc.path : null,
        srtPath: srtPath,
        maxLineUnits: meta?.maxLineUnits,
        scopeTrackKeys: meta?.scopeTrackKeys ?? const <String>[],
      );
    } catch (error) {
      debugPrint('[asr] 读取字幕条目失败($workId/$key): $error');
      return null;
    }
  }

  /// 读取一条字幕（按 key）。
  Future<AsrSubtitleEntry?> subtitleEntryFor(
    int workId,
    String lyricKey,
  ) async {
    return _buildEntry(workId, lyricKey, <String, AsrJob>{});
  }

  /// 读取字幕正文。
  Future<SubtitleDocument?> loadSubtitleDocument(
    int workId,
    String lyricKey,
  ) => loadCachedAsr(workId, lyricKey);

  /// 读取原始返回数据（未美化前的 Map）。
  Future<Map<String, dynamic>?> readRawData(
    int workId,
    String lyricKey,
  ) => services.lyricCache.readAsrRaw(workId, lyricKey);

  /// 读取原始返回数据的可编辑 JSON 文本。
  Future<String?> readRawDataText(int workId, String lyricKey) async {
    final raw = await readRawData(workId, lyricKey);
    if (raw == null) return null;
    return const JsonEncoder.withIndent('  ').convert(raw);
  }

  /// 直接保存原始返回数据（不做重新拆分）。
  Future<bool> saveRawData(
    int workId,
    String lyricKey,
    Map<String, dynamic> raw,
  ) async {
    try {
      await services.lyricCache.writeAsrRaw(workId, lyricKey, raw);
      final meta = await services.lyricCache.readAsrMeta(workId, lyricKey);
      if (meta != null && !meta.hasRaw) {
        await services.lyricCache.writeAsrMeta(
          workId,
          lyricKey,
          meta.copyWith(hasRaw: true),
        );
      }
      _markEntriesDirty();
      _notify(immediate: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 导出歌词为文件内容。
  Future<AsrExportData?> buildExportData({
    required int workId,
    required String lyricKey,
    required String trackTitle,
    required AsrExportFormat format,
    String? legacyKey,
  }) async {
    try {
      if (format == AsrExportFormat.raw) {
        final raw = await readRawData(workId, lyricKey);
        if (raw == null) return null;
        final ext = format.extension;
        return AsrExportData(
          fileName: LyricKey.fileNameWithExtension(trackTitle, ext),
          mimeType: format.mimeType,
          content: const JsonEncoder.withIndent('  ').convert(raw),
        );
      }
      final document = await loadCachedAsr(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
      if (document == null || document.cues.isEmpty) return null;
      final meta = await services.lyricCache.readAsrMeta(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
      final content = switch (format) {
        AsrExportFormat.lrc => document.toLrc(
          title: trackTitle,
          language: meta?.sourceCode,
        ),
        AsrExportFormat.srt => document.toSrt(),
        AsrExportFormat.raw => '',
      };
      return AsrExportData(
        fileName: LyricKey.fileNameWithExtension(trackTitle, format.extension),
        mimeType: format.mimeType,
        content: content,
      );
    } catch (_) {
      return null;
    }
  }

  /// 同作品内可导入的其它 ASR 字幕（变种复用）。
  Future<List<AsrImportCandidate>> importCandidates(
    int workId, {
    String? excludeKey,
  }) async {
    final result = <AsrImportCandidate>[];
    try {
      final keys = await services.lyricCache.listAsrKeys(workId);
      for (final key in keys) {
        if (excludeKey != null && key == excludeKey) continue;
        final meta = await services.lyricCache.readAsrMeta(workId, key);
        var document = await services.lyricCache.readAsr(workId, key);
        document ??= await services.lyricCache.readAsrSrt(workId, key);
        if (document == null || document.cues.isEmpty) continue;
        result.add(
          AsrImportCandidate(
            lyricKey: key,
            trackTitle: meta?.trackTitle ?? key,
            sentenceCount: document.cues.length,
            languageLabel:
                meta?.sourceLabel ?? AsrLanguageOptions.labelFor(
                  AsrLanguageOptions.detectLanguageCode(
                    document.cues.map((cue) => cue.text).join(''),
                  ),
                ),
            updatedAt: meta?.editedAt ?? meta?.generatedAt,
          ),
        );
      }
    } catch (_) {}
    result.sort((a, b) {
      final left = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final right = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return right.compareTo(left);
    });
    return result;
  }

  /// 读取同作品候选字幕正文。
  Future<SubtitleDocument?> loadImportCandidate(
    int workId,
    String lyricKey,
  ) async {
    final document = await services.lyricCache.readAsr(workId, lyricKey);
    if (document != null) return document;
    return services.lyricCache.readAsrSrt(workId, lyricKey);
  }

  /// 导入 / 替换歌词（来自同作品字幕、本地文件或剪贴板）。
  ///
  /// 返回更新后的任务（导入完成后会出现在任务列表与字幕管理中）。
  Future<AsrJob?> importLyrics({
    required int workId,
    required String workTitle,
    required String trackTitle,
    required SubtitleDocument document,
    String? languageCode,
    String? importedFrom,
    Map<String, dynamic>? rawJson,
    Map<String, dynamic>? workJson,
    String? sourceTrackKey,
    String? modelName,
  }) async {
    if (document.cues.isEmpty) return null;
    final lyricKey = LyricKey.normalize(trackTitle);
    if (lyricKey.isEmpty) {
      throw const AsrException(
        '无法确定歌词归属的主文件名',
        kind: AsrErrorKind.badResponse,
      );
    }
    final sourceCode = (languageCode?.trim().isNotEmpty ?? false)
        ? languageCode!.trim().toLowerCase()
        : AsrLanguageOptions.detectLanguageCode(
            document.cues.map((cue) => cue.text).join(' '),
          );
    final sourceLabel = AsrLanguageOptions.labelFor(sourceCode);
    final resolved = SubtitleDocument(
      cues: List<SubtitleCue>.from(document.cues),
      format: SubtitleFormat.lrc,
      title: trackTitle,
      sourceLabel: 'ASR 生成',
    );
    String? lrcPath;
    String? srtPath;
    var rawSaved = false;
    try {
      final lrc = await services.lyricCache.writeAsr(
        workId,
        lyricKey,
        resolved,
        language: sourceCode,
      );
      lrcPath = lrc?.path;
    } catch (_) {}
    try {
      final srt = await services.lyricCache.writeAsrSrt(
        workId,
        lyricKey,
        resolved,
        sourceCode,
      );
      srtPath = srt?.path;
    } catch (_) {}
    if (rawJson != null) {
      try {
        await services.lyricCache.writeAsrRaw(workId, lyricKey, rawJson);
        rawSaved = true;
      } catch (_) {}
    }
    final origin = AsrLyricOrigin.imported;
    await services.lyricCache.writeAsrMeta(
      workId,
      lyricKey,
      AsrLyricMeta(
        sourceCode: sourceCode,
        sourceLabel: sourceLabel,
        model: modelName ?? importedFrom ?? '导入',
        generatedAt: DateTime.now(),
        workTitle: workTitle,
        trackTitle: trackTitle,
        origin: origin,
        importedFrom: importedFrom,
        hasRaw: rawSaved,
        maxLineUnits: maxLineChars,
        // 默认对全部同主文件名音频生效；需要限制时在「字幕文件 → 生效音频范围」
        // 里手动勾选（空列表 = 不限制，后续新增的变种也共享）。
        scopeTrackKeys: const <String>[],
      ),
    );
    if (sourceTrackKey != null && sourceTrackKey.isNotEmpty) {
      _sourceTrackKeys[lyricKey] = sourceTrackKey;
    }
    final now = DateTime.now();
    final job = AsrJob(
      workId: workId,
      workTitle: workTitle,
      trackKey: lyricKey,
      trackTitle: trackTitle,
      model: modelName ?? '导入',
      audioDurationMs: 0,
      createdAt: now,
      workJson: workJson,
      status: AsrJobStatus.done,
      progress: 1,
      message: '已导入歌词',
      document: resolved,
      sentenceCount: resolved.cues.length,
      saved: true,
      rawSaved: rawSaved,
      origin: _jobOriginOf(origin),
      importedFrom: importedFrom,
      lrcPath: lrcPath,
      srtPath: srtPath,
      sourceLanguageCode: sourceCode,
      sourceLanguageLabel: sourceLabel,
      updatedAt: now,
    );
    _jobs[lyricKey] = job;
    _schedulePersist();
    _notify(immediate: true);
    _markEntriesDirty();
    unawaited(warmLyricsTranslation(resolved));
    return job;
  }

  /// 保存手动编辑后的字幕（编辑页/原始数据页使用）。
  Future<bool> saveEditedLyrics({
    required int workId,
    required String workTitle,
    required String trackTitle,
    required SubtitleDocument document,
    int? maxLineUnits,
    String? sourceCode,
  }) async {
    if (document.cues.isEmpty) return false;
    final lyricKey = LyricKey.normalize(trackTitle);
    if (lyricKey.isEmpty) return false;
    final existingMeta = await services.lyricCache.readAsrMeta(workId, lyricKey);
    final job = _jobs[lyricKey];
    final code = (sourceCode?.trim().isNotEmpty ?? false)
        ? sourceCode!.trim().toLowerCase()
        : (existingMeta?.sourceCode ?? job?.sourceLanguageCode ?? '');
    final resolvedCode = code.isEmpty
        ? AsrLanguageOptions.detectLanguageCode(
            document.cues.map((cue) => cue.text).join(' '),
          )
        : code;
    final resolvedLabel = AsrLanguageOptions.labelFor(resolvedCode);
    final now = DateTime.now();
    String? lrcPath;
    String? srtPath;
    final resolved = SubtitleDocument(
      cues: List<SubtitleCue>.from(document.cues),
      format: SubtitleFormat.lrc,
      title: trackTitle,
      sourceLabel: existingMeta?.origin == AsrLyricOrigin.imported
          ? '导入歌词'
          : 'ASR 生成',
    );
    try {
      final lrc = await services.lyricCache.writeAsr(
        workId,
        lyricKey,
        resolved,
        language: resolvedCode,
      );
      lrcPath = lrc?.path;
    } catch (_) {}
    try {
      final srt = await services.lyricCache.writeAsrSrt(
        workId,
        lyricKey,
        resolved,
        resolvedCode,
      );
      srtPath = srt?.path;
    } catch (_) {}
    final meta = existingMeta == null
        ? AsrLyricMeta(
            sourceCode: resolvedCode,
            sourceLabel: resolvedLabel,
            model: job?.model,
            generatedAt: now,
            workTitle: workTitle,
            trackTitle: trackTitle,
            origin: AsrLyricOrigin.generated,
            hasRaw: false,
            maxLineUnits: maxLineUnits ?? maxLineChars,
            editedAt: now,
          )
        : existingMeta.copyWith(
            sourceCode: resolvedCode,
            sourceLabel: resolvedLabel,
            workTitle: workTitle,
            trackTitle: trackTitle,
            maxLineUnits: maxLineUnits ?? maxLineChars,
            editedAt: now,
          );
    await services.lyricCache.writeAsrMeta(workId, lyricKey, meta);
    final updatedJob = job ??
        AsrJob(
          workId: workId,
          workTitle: workTitle,
          trackKey: lyricKey,
          trackTitle: trackTitle,
          model: meta.model ?? '编辑',
          audioDurationMs: 0,
          createdAt: now,
        );
    updatedJob
      ..status = AsrJobStatus.done
      ..progress = 1
      ..message = '字幕已更新'
      ..error = null
      ..document = resolved
      ..sentenceCount = resolved.cues.length
      ..saved = true
      ..origin = meta.origin == AsrLyricOrigin.imported
          ? AsrJobOrigin.imported
          : AsrJobOrigin.generated
      ..importedFrom = meta.importedFrom
      ..lrcPath = lrcPath
      ..srtPath = srtPath
      ..sourceLanguageCode = resolvedCode
      ..sourceLanguageLabel = resolvedLabel
      ..updatedAt = now;
    _jobs[lyricKey] = updatedJob;
    _schedulePersist();
    _notify(immediate: true);
    _markEntriesDirty();
    return true;
  }

  /// 仅按现有字幕行重新拆分（保留文本/手动修改）。
  Future<SubtitleDocument?> resplitCurrent(
    int workId,
    String lyricKey, {
    AsrSplitOptions? options,
  }) async {
    final document = await loadCachedAsr(workId, lyricKey);
    if (document == null || document.cues.isEmpty) return null;
    return SubtitleDocument(
      cues: AsrLineSplitter.splitCues(
        document.cues,
        options: options ?? splitOptions,
      ),
      format: SubtitleFormat.lrc,
      title: document.title,
      sourceLabel: document.sourceLabel,
    );
  }

  /// 从 ASR 原始返回数据重新拆分（会丢弃手动修改的文本）。
  Future<SubtitleDocument?> resplitFromRaw(
    int workId,
    String lyricKey, {
    AsrSplitOptions? options,
  }) async {
    final raw = await readRawData(workId, lyricKey);
    if (raw == null) return null;
    return buildDocumentFromRaw(
      raw,
      trackTitle: lyricKey,
      options: options,
    );
  }

  /// 把原始返回数据（API JSON）解析并拆分成字幕文档。
  ///
  /// 供「恢复原始识别结果」与「编辑原始数据后应用」使用；格式错误抛
  /// [AsrException]（中文提示）。
  SubtitleDocument buildDocumentFromRaw(
    Map<String, dynamic> raw, {
    String? trackTitle,
    AsrSplitOptions? options,
  }) {
    try {
      final parsed = DashScopeFileTranscriptionClient.parseTranscriptionResult(
        raw,
      );
      final document = DashScopeFileTranscriptionClient.buildSplitDocument(
        parsed,
        title: trackTitle,
        options: options ?? splitOptions,
      );
      if (document.cues.isEmpty) {
        throw const AsrException(
          '原始数据里没有可用的识别句子',
          kind: AsrErrorKind.badResponse,
        );
      }
      return document;
    } on AsrException {
      rethrow;
    } catch (error) {
      throw AsrException(
        '原始数据格式无法解析：$error',
        kind: AsrErrorKind.badResponse,
      );
    }
  }

  /// 恢复 ASR 原始识别结果（从原始数据重新拆分并保存）。
  Future<bool> restoreFromRaw(
    int workId,
    String lyricKey, {
    String? trackTitle,
    String? workTitle,
    AsrSplitOptions? options,
  }) async {
    final entry = await subtitleEntryFor(workId, lyricKey);
    final document = await resplitFromRaw(
      workId,
      lyricKey,
      options: options,
    );
    if (document == null) return false;
    return saveEditedLyrics(
      workId: workId,
      workTitle: workTitle ?? entry?.workTitle ?? '作品 $workId',
      trackTitle: trackTitle ?? entry?.trackTitle ?? lyricKey,
      document: document,
      maxLineUnits: (options ?? splitOptions).maxLineUnits,
      sourceCode: entry?.sourceLanguageCode,
    );
  }

  /// 生效音频范围：同作品内同主文件名的音频文件（含是否已勾选）。
  ///
  /// 文件列表优先读本地缓存，[forceRefresh] 时从服务端重新拉取。
  Future<List<AsrScopeAudio>> resolveScope(
    int workId,
    String lyricKey, {
    bool forceRefresh = false,
  }) async {
    if (workId <= 0) return const [];
    final meta = await services.lyricCache.readAsrMeta(workId, lyricKey);
    final scope = meta?.scopeTrackKeys ?? const <String>[];
    List<TrackNode>? nodes;
    if (!forceRefresh) {
      try {
        final cached = await _trackCache.read(workId);
        nodes = cached?.nodes;
      } catch (_) {}
    }
    if (nodes == null) {
      try {
        nodes = await services.api.fetchTracks(workId);
        if (nodes.isNotEmpty) {
          await _trackCache.write(workId, nodes);
        }
      } catch (_) {
        nodes = null;
      }
    }
    if (nodes == null) return const [];
    final result = <AsrScopeAudio>[];
    void visit(List<TrackNode> siblings, String folder) {
      for (final node in siblings) {
        if (node.isFolder) {
          visit(
            node.children,
            folder.isEmpty ? node.title : '$folder/${node.title}',
          );
          continue;
        }
        if (!node.isAudio) continue;
        if (LyricKey.normalize(node.title) != lyricKey) continue;
        result.add(
          AsrScopeAudio(
            trackKey: node.key,
            title: node.title,
            extension: node.extension,
            folderPath: folder,
            durationSeconds: node.durationSeconds ?? 0,
            included: scope.isEmpty || scope.contains(node.key),
          ),
        );
      }
    }

    visit(nodes, '');
    return result;
  }

  /// 保存生效音频范围（[includedTrackKeys] 为空表示全部同名音频）。
  Future<bool> updateScope({
    required int workId,
    required String lyricKey,
    required List<String> includedTrackKeys,
  }) async {
    final meta = await services.lyricCache.readAsrMeta(workId, lyricKey);
    if (meta == null) return false;
    await services.lyricCache.writeAsrMeta(
      workId,
      lyricKey,
      meta.copyWith(scopeTrackKeys: includedTrackKeys),
    );
    _markEntriesDirty();
    _notify(immediate: true);
    return true;
  }

  // ---------------------------------------------------------------------------
  // 持久化 / 通知
  // ---------------------------------------------------------------------------

  void _schedulePersist() {
    if (_disposed) return;
    _persistTimer?.cancel();
    // 700ms + LocalJsonStore 300ms 合并 ≈ 1s 内落盘。
    _persistTimer = Timer(const Duration(milliseconds: 700), _persistNow);
  }

  void _persistNow() {
    _persistTimer?.cancel();
    if (_disposed) return;
    unawaited(_store.save(jobs));
  }

  Future<void> _flushPersist() async {
    _persistNow();
    try {
      await _store.flush();
    } catch (_) {}
  }

  Future<void> _flushAndDisposeStore() async {
    try {
      await _store.flush();
      await _store.dispose();
    } catch (_) {}
  }

  void _notify({bool immediate = false}) {
    if (_disposed) return;
    if (immediate) {
      _notifyTimer?.cancel();
      _notifyTimer = null;
      notifyListeners();
      return;
    }
    _notifyTimer ??= Timer(const Duration(milliseconds: 200), () {
      _notifyTimer = null;
      if (!_disposed) notifyListeners();
    });
  }

  Future<String?> _safeAsrFile(int workId, String lyricKey) async {
    try {
      final file = await services.lyricCache.fileForAsr(workId, lyricKey);
      return await file.exists() ? file.path : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _safeSrtFile(int workId, String lyricKey) async {
    try {
      final meta = await services.lyricCache.readAsrMeta(workId, lyricKey);
      if (meta == null || meta.sourceCode.isEmpty) return null;
      final file = await services.lyricCache.fileForAsrSrt(
        workId,
        lyricKey,
        meta.sourceCode,
      );
      return await file.exists() ? file.path : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _tryWorkJson(Work work) {
    try {
      return work.toJson();
    } catch (_) {
      return null;
    }
  }

  /// 立即落盘（供测试/退出前调用）。
  @visibleForTesting
  Future<void> flushPersistence() => _flushPersist();

  @override
  void dispose() {
    if (_disposed) return;
    _notifyTimer?.cancel();
    _persistTimer?.cancel();
    // 退出前把当前任务列表写入缓存（_persistNow 在 _disposed 后会被守卫跳过，
    // 因此这里直接 save）。
    unawaited(_store.save(jobs));
    _disposed = true;
    for (final token in _cancelTokens.values.toList()) {
      token.cancel();
    }
    _cancelTokens.clear();
    for (final completer in _completers.values.toList()) {
      if (!completer.isCompleted) {
        completer.complete(
          AsrJob(
            workId: 0,
            workTitle: '',
            trackKey: '',
            trackTitle: '',
            model: '',
            audioDurationMs: 0,
            createdAt: DateTime.now(),
            status: AsrJobStatus.canceled,
            message: '已取消',
          ),
        );
      }
    }
    _completers.clear();
    unawaited(_trackCache.dispose());
    // store 在写入完成后释放。
    unawaited(_flushAndDisposeStore());
    super.dispose();
  }
}
