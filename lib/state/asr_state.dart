import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_services.dart';
import '../core/storage/secure_store.dart';
import '../core/utils/subtitle_parser.dart';
import '../data/models/track.dart';
import '../data/models/work.dart';
import '../services/asr/asr_client.dart';
import '../services/asr/asr_filetrans_models.dart';
import '../services/asr/asr_filetrans_service.dart';
import '../services/asr/asr_job.dart';
import '../services/asr/asr_provider.dart';
import '../services/asr/asr_service.dart';
import '../services/asr/asr_task_store.dart';
import '../services/subtitle/lyric_cache.dart';

export '../services/asr/asr_job.dart';

/// ASR 歌词生成状态。
///
/// - 百炼（DashScope）走「非实时文件转写」异步任务：上传 → 提交 → 轮询 →
///   下载结果 → 生成 LRC/SRT；同一时刻只跑一个任务，其余排队；
/// - OpenAI 兼容保留旧的分段转写路径；
/// - 任务元数据持久化到 [AsrTaskStore]，应用重启后恢复轮询（有 taskId 的）或
///   标记中断（无 taskId 的）；
/// - 所有失败统一转换为可读中文文案，通过 [jobs] 暴露给 UI。
class AsrState extends ChangeNotifier {
  AsrState(
    this.services, {
    this.lyricsTranslationWarmer,
    AsrTaskStore? taskStore,
    AsrFiletransApi? filetransApi,
    AsrService? legacyService,
  }) : _store = taskStore ?? AsrTaskStore(),
       _legacy = legacyService ?? AsrService(services),
       _filetrans = filetransApi;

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
  AsrFiletransApi? _filetrans;

  final Map<String, AsrJob> _jobs = <String, AsrJob>{};
  final Map<String, AsrCancelToken> _cancelTokens = <String, AsrCancelToken>{};
  final Map<String, Completer<AsrJob>> _completers =
      <String, Completer<AsrJob>>{};

  /// 新任务所需的 Work / PlayableTrack（重启恢复不需要）。
  final Map<String, ({Work work, PlayableTrack track})> _pendingInputs =
      <String, ({Work work, PlayableTrack track})>{};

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
      _filetrans ??= AsrFiletransService(services, audioService: _legacy);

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

  /// 是否启用百炼内置敏感词表（默认关闭）。
  bool get useSystemSensitiveWordFilter =>
      services.settings.asrUseSystemSensitiveWordFilter;

  Future<void> setUseSystemSensitiveWordFilter(bool value) async {
    services.settings.asrUseSystemSensitiveWordFilter = value;
    _notify(immediate: true);
  }

  int get chunkSeconds => services.settings.asrChunkSeconds;

  int get concurrency => services.settings.asrConcurrency;

  bool get autoSave => services.settings.asrAutoSave;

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

  /// 百炼文件转写运行配置。
  AsrFiletransConfig get filetransConfig => AsrFiletransConfig(
    baseUrl: baseUrl,
    apiKey: _dashscopeApiKey?.trim() ?? '',
    modelId: filetransModel,
    languageHint: languageHint,
    useSystemSensitiveWordFilter: useSystemSensitiveWordFilter,
    autoSave: services.settings.asrAutoSave,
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
    final now = DateTime.now();
    for (final job in stored) {
      if (_disposed) return;
      if (job.status == AsrJobStatus.done) {
        // 完成的任务重新读取字幕，任务页/弹窗可直接预览。
        try {
          final document = await loadCachedAsr(job.workId, job.trackKey);
          if (document != null && document.cues.isNotEmpty) {
            job.document = document;
            if (job.sentenceCount <= 0) {
              job.sentenceCount = document.cues.length;
            }
          }
        } catch (_) {}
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
      _jobs[job.trackKey] = job;
    }
    _schedulePersist();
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

  AsrJob? jobFor(String trackKey) => _jobs[trackKey];

  bool isRunning(String trackKey) => _jobs[trackKey]?.isRunning ?? false;

  /// 生成 ASR 歌词。
  ///
  /// 返回的 Future 在任务结束（完成/失败/取消/排队被取消）时完成；
  /// 同一曲目已有进行中任务时直接返回该任务。
  Future<AsrJob> generate({
    required Work work,
    required PlayableTrack track,
    bool force = false,
  }) async {
    if (_disposed) {
      return AsrJob(
        workId: work.id,
        workTitle: work.title,
        trackKey: track.key,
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
    final existing = _jobs[track.key];
    if (existing != null && existing.isRunning) return existing;

    if (!force) {
      final cached = await loadCachedAsr(work.id, track.key);
      if (cached != null && cached.cues.isNotEmpty) {
        final lrcFile = await _safeAsrFile(work.id, track.key);
        final srtFile = await _safeSrtFile(work.id, track.key);
        final job = AsrJob(
          workId: work.id,
          workTitle: work.title,
          trackKey: track.key,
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
          lrcPath: lrcFile,
          srtPath: srtFile,
        );
        _jobs[track.key] = job;
        _schedulePersist();
        _notify(immediate: true);
        return job;
      }
    }

    if (!configured) {
      final job = AsrJob(
        workId: work.id,
        workTitle: work.title,
        trackKey: track.key,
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
      _jobs[track.key] = job;
      _schedulePersist();
      _notify(immediate: true);
      return job;
    }

    // 失败/取消但远端任务仍在：复用 taskId 继续轮询，而不是重新上传整段音频。
    final resumable = _jobs[track.key];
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
      _pendingInputs[track.key] = (work: work, track: track);
      final completer = Completer<AsrJob>();
      _completers[track.key] = completer;
      _schedulePersist();
      _notify(immediate: true);
      _pumpQueue();
      return completer.future;
    }

    final job = AsrJob(
      workId: work.id,
      workTitle: work.title,
      trackKey: track.key,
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
    _jobs[track.key] = job;
    _pendingInputs[track.key] = (work: work, track: track);
    final completer = Completer<AsrJob>();
    _completers[track.key] = completer;
    _schedulePersist();
    _notify(immediate: true);
    _pumpQueue();
    return completer.future;
  }

  /// 取消某个曲目的生成任务（排队中也会取消；PENDING 远程任务尝试调用取消接口）。
  void cancel(String trackKey) {
    final job = _jobs[trackKey];
    if (job == null || !job.isRunning) return;
    final token = _cancelTokens[trackKey];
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
      _pendingInputs.remove(trackKey);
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
  Future<void> removeJob(String trackKey) async {
    final job = _jobs[trackKey];
    if (job == null) return;
    if (job.isRunning) {
      _cancelTokens[trackKey]?.cancel();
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
    _jobs.remove(trackKey);
    _pendingInputs.remove(trackKey);
    final completer = _completers.remove(trackKey);
    if (completer != null && !completer.isCompleted) {
      completer.complete(job);
    }
    if (_activeTrackKey == trackKey) _activeTrackKey = null;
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
            await services.lyricCache.write(
              job.workId,
              job.trackKey,
              result.document,
              asr: true,
              language: sourceCode,
            );
          } catch (_) {}
          lrcPath = await _safeAsrFile(job.workId, job.trackKey);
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

  /// 写 sidecar 元数据（源语言 + 空译文列表；重新生成会重置译文列表）。
  Future<void> _writeSourceMeta(AsrJob job) async {
    try {
      await services.lyricCache.writeAsrMeta(
        job.workId,
        job.trackKey,
        AsrLyricMeta(
          sourceCode: job.sourceLanguageCode,
          sourceLabel: job.sourceLanguageLabel,
          model: job.model,
          generatedAt: DateTime.now(),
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
      await services.lyricCache.write(
        job.workId,
        job.trackKey,
        document,
        asr: true,
        language: code,
      );
      final lrc = await services.lyricCache.fileFor(
        job.workId,
        job.trackKey,
        asr: true,
      );
      if (await lrc.exists()) job.lrcPath = lrc.path;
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
          translations: translations,
        ),
      );
      _schedulePersist();
    } catch (_) {}
  }

  /// 手动把指定任务的歌词翻译成当前用户语言，并生成语言标注的译文 LRC/SRT。
  ///
  /// 返回是否翻译成功；失败原因写入 `job.translationError`。
  Future<bool> translateLyrics(String trackKey) async {
    final job = _jobs[trackKey];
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
          .map((cue) => cue.text.trim())
          .toList(growable: false);
      final translated = await translator(lines);
      if (_disposed) return false;
      if (translated == null || translated.length != document.cues.length) {
        return fail('翻译不可用或返回为空，请检查翻译设置');
      }
      var changed = 0;
      final cues = <SubtitleCue>[];
      for (var i = 0; i < document.cues.length; i++) {
        final original = document.cues[i].text.trim();
        final value = translated[i].trim();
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
        await services.lyricCache.writeAsrMeta(job.workId, job.trackKey, meta);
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
  Future<SubtitleDocument?> loadCachedAsr(int workId, String trackKey) async {
    try {
      final asr = await services.lyricCache.readAsr(workId, trackKey);
      if (asr != null) return asr;
      return await services.lyricCache.readSrt(workId, trackKey);
    } catch (_) {
      return null;
    }
  }

  /// 是否已存在 ASR 歌词缓存。
  Future<bool> hasCachedAsr(int workId, String trackKey) async {
    try {
      if (await services.lyricCache.exists(workId, trackKey, asr: true)) {
        return true;
      }
      final srt = await services.lyricCache.fileForSrt(workId, trackKey);
      return srt.exists();
    } catch (_) {
      return false;
    }
  }

  /// 删除某个曲目的 ASR 歌词缓存（LRC+SRT）与任务记录。
  Future<void> deleteAsr(int workId, String trackKey) async {
    cancel(trackKey);
    try {
      await services.lyricCache.delete(workId, trackKey);
    } catch (_) {}
    _jobs.remove(trackKey);
    _pendingInputs.remove(trackKey);
    final completer = _completers.remove(trackKey);
    if (completer != null && !completer.isCompleted) {
      completer.complete(
        AsrJob(
          workId: workId,
          workTitle: '',
          trackKey: trackKey,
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

  Future<String?> _safeAsrFile(int workId, String trackKey) async {
    try {
      final file = await services.lyricCache.fileFor(
        workId,
        trackKey,
        asr: true,
      );
      return await file.exists() ? file.path : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _safeSrtFile(int workId, String trackKey) async {
    try {
      final file = await services.lyricCache.fileForSrt(workId, trackKey);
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
    // store 在写入完成后释放。
    unawaited(_flushAndDisposeStore());
    super.dispose();
  }
}
