import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_services.dart';
import '../core/storage/secure_store.dart';
import '../core/utils/subtitle_parser.dart';
import '../data/models/track.dart';
import '../data/models/work.dart';
import '../services/asr/asr_client.dart';
import '../services/asr/asr_service.dart';

/// ASR 任务状态。
enum AsrJobStatus {
  idle,
  preparing,
  transcribing,
  done,
  failed,
  canceled;

  String get label => switch (this) {
    AsrJobStatus.idle => '待生成',
    AsrJobStatus.preparing => '准备中',
    AsrJobStatus.transcribing => '转写中',
    AsrJobStatus.done => '已完成',
    AsrJobStatus.failed => '失败',
    AsrJobStatus.canceled => '已取消',
  };
}

/// 单个曲目的 ASR 任务。
class AsrJob {
  AsrJob({
    required this.workId,
    required this.workTitle,
    required this.trackKey,
    required this.trackTitle,
    this.status = AsrJobStatus.idle,
    this.progress = 0,
    this.message = '',
    this.error,
    this.document,
    this.chunkIndex = 0,
    this.chunkCount = 0,
    this.saved = false,
    this.elapsed,
  });

  final int workId;
  final String workTitle;
  final String trackKey;
  final String trackTitle;
  AsrJobStatus status;
  double progress;
  String message;
  String? error;
  SubtitleDocument? document;
  int chunkIndex;
  int chunkCount;

  /// 结果是否已写入本地歌词缓存。
  bool saved;

  /// 转写耗时。
  Duration? elapsed;

  bool get isRunning =>
      status == AsrJobStatus.preparing || status == AsrJobStatus.transcribing;

  bool get isDone => status == AsrJobStatus.done;

  bool get hasDocument =>
      document != null && (document?.cues.isNotEmpty ?? false);

  AsrJob copy() => AsrJob(
    workId: workId,
    workTitle: workTitle,
    trackKey: trackKey,
    trackTitle: trackTitle,
    status: status,
    progress: progress,
    message: message,
    error: error,
    document: document,
    chunkIndex: chunkIndex,
    chunkCount: chunkCount,
    saved: saved,
    elapsed: elapsed,
  );
}

/// ASR 歌词生成状态。
///
/// - API Key 存放在 [SecureStore]（键名 [secureApiKey]），并同步
///   `settings.hasAsrApiKey`；
/// - 服务地址 / 模型 / 语言 / 分段 / 并发读写 [services.settings]；
/// - 每个曲目一个 [AsrJob]，UI 可轮询 [jobFor] 或 `await generate(...)`。
class AsrState extends ChangeNotifier {
  AsrState(this.services) : _service = AsrService(services);

  /// 安全存储中的 ASR API Key 键名。
  static const String secureApiKey = 'asr_api_key';

  final AppServices services;
  final AsrService _service;

  final Map<String, AsrJob> _jobs = <String, AsrJob>{};
  final Map<String, AsrCancelToken> _cancelTokens = <String, AsrCancelToken>{};
  final Map<String, Completer<AsrJob>> _completers =
      <String, Completer<AsrJob>>{};

  String? _apiKey;
  bool _initialized = false;
  bool _disposed = false;
  Timer? _notifyTimer;

  bool get isInitialized => _initialized;

  /// 已读取的 API Key（可能为 null）。
  String? get apiKey => _apiKey;

  /// 是否已完成配置（服务地址 + API Key 均非空）。
  bool get configured =>
      (_apiKey?.trim().isNotEmpty ?? false) && baseUrl.trim().isNotEmpty;

  /// 掩码后的 API Key，用于设置页展示。
  String get maskedApiKey {
    final key = _apiKey?.trim() ?? '';
    if (key.isEmpty) return '未设置';
    if (key.length <= 8) return '••••••';
    return '${key.substring(0, 4)}••••${key.substring(key.length - 4)}';
  }

  // ---------------------------------------------------------------------------
  // 配置项（读写 AppSettings）
  // ---------------------------------------------------------------------------

  String get baseUrl => services.settings.asrBaseUrl;

  String get model => services.settings.asrModel;

  /// 识别语言：ja / zh / en / auto ...
  String get language => services.settings.asrLanguage;

  int get chunkSeconds => services.settings.asrChunkSeconds;

  int get concurrency => services.settings.asrConcurrency;

  bool get autoSave => services.settings.asrAutoSave;

  void setBaseUrl(String value) {
    services.settings.asrBaseUrl = value.trim();
    _notify(immediate: true);
  }

  void setModel(String value) {
    services.settings.asrModel = value.trim().isEmpty
        ? 'whisper-1'
        : value.trim();
    _notify(immediate: true);
  }

  void setLanguage(String value) {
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

  /// 构造成 ASR 服务配置。
  AsrConfig get config => AsrConfig(
    baseUrl: baseUrl,
    apiKey: _apiKey?.trim() ?? '',
    model: model,
    language: language,
    chunkSeconds: chunkSeconds,
    concurrency: concurrency,
  );

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  /// 读取安全存储中的 API Key，并同步 `settings.hasAsrApiKey`。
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
    _notify(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // API Key
  // ---------------------------------------------------------------------------

  /// 保存 API Key（写入安全存储）。
  Future<void> setAsrApiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await clearAsrApiKey();
      return;
    }
    _apiKey = trimmed;
    try {
      await SecureStore.instance.write(secureApiKey, trimmed);
    } catch (_) {}
    services.settings.hasAsrApiKey = true;
    _notify(immediate: true);
  }

  /// 兼容旧命名。
  Future<void> setApiKey(String key) => setAsrApiKey(key);

  /// 清除 API Key。
  Future<void> clearAsrApiKey() async {
    _apiKey = null;
    try {
      await SecureStore.instance.delete(secureApiKey);
    } catch (_) {}
    services.settings.hasAsrApiKey = false;
    _notify(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // 任务
  // ---------------------------------------------------------------------------

  List<AsrJob> get jobs => List.unmodifiable(_jobs.values);

  List<AsrJob> get runningJobs =>
      _jobs.values.where((job) => job.isRunning).toList();

  AsrJob? jobFor(String trackKey) => _jobs[trackKey];

  bool isRunning(String trackKey) => _jobs[trackKey]?.isRunning ?? false;

  /// 生成 ASR 歌词。
  ///
  /// 返回的 Future 在任务结束（完成/失败/取消）时完成；同时任务状态会在
  /// [jobs] 中实时更新，UI 也可以轮询 [jobFor]。
  ///
  /// [force] 为 false 时若已存在 ASR 缓存则直接返回完成状态的任务。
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
        status: AsrJobStatus.failed,
        error: '状态已释放',
      );
    }
    if (!_initialized) await initialize();
    final running = _cancelTokens[track.key];
    if (running != null) {
      final job = _jobs[track.key];
      if (job != null) return job;
    }

    if (!configured) {
      final job = AsrJob(
        workId: work.id,
        workTitle: work.title,
        trackKey: track.key,
        trackTitle: track.title,
        status: AsrJobStatus.failed,
        progress: 0,
        message: '未配置',
        error: '尚未配置 ASR 服务：请先在设置中填写服务地址与 API Key',
      );
      _jobs[track.key] = job;
      _notify(immediate: true);
      return job;
    }

    if (!force) {
      final cached = await loadCachedAsr(work.id, track.key);
      if (cached != null) {
        final job = AsrJob(
          workId: work.id,
          workTitle: work.title,
          trackKey: track.key,
          trackTitle: track.title,
          status: AsrJobStatus.done,
          progress: 1,
          message: '已存在 ASR 歌词缓存',
          document: cached,
          chunkCount: cached.cues.length,
          saved: true,
        );
        _jobs[track.key] = job;
        _notify(immediate: true);
        return job;
      }
    }

    final job = AsrJob(
      workId: work.id,
      workTitle: work.title,
      trackKey: track.key,
      trackTitle: track.title,
      status: AsrJobStatus.preparing,
      progress: 0.02,
      message: '准备中…',
    );
    _jobs[track.key] = job;
    final completer = Completer<AsrJob>();
    _completers[track.key] = completer;
    final token = AsrCancelToken();
    _cancelTokens[track.key] = token;
    _notify(immediate: true);
    unawaited(
      _run(
        work: work,
        track: track,
        job: job,
        token: token,
        completer: completer,
      ),
    );
    return completer.future;
  }

  Future<void> _run({
    required Work work,
    required PlayableTrack track,
    required AsrJob job,
    required AsrCancelToken token,
    required Completer<AsrJob> completer,
  }) async {
    try {
      final result = await _service.transcribe(
        work: work,
        track: track,
        config: config,
        cancelToken: token,
        onProgress: (progress) {
          if (_disposed) return;
          job.status = progress.value >= 1
              ? AsrJobStatus.done
              : (progress.value < 0.10
                    ? AsrJobStatus.preparing
                    : AsrJobStatus.transcribing);
          job.progress = progress.value.clamp(0.0, 1.0);
          job.message = progress.message;
          if (progress.chunkCount > 0) {
            job.chunkCount = progress.chunkCount;
          }
          if (progress.chunkIndex > 0) {
            job.chunkIndex = progress.chunkIndex;
          }
          _notify();
        },
      );
      job
        ..status = AsrJobStatus.done
        ..progress = 1
        ..document = result.document
        ..saved = result.saved
        ..elapsed = result.elapsed
        ..error = null
        ..message = result.saved ? '已保存，可在播放器中显示' : '转写完成（未自动保存）';
    } on AsrCanceledException {
      job
        ..status = AsrJobStatus.canceled
        ..message = '已取消'
        ..error = null;
    } on AsrException catch (error) {
      job
        ..status = AsrJobStatus.failed
        ..message = '生成失败'
        ..error = error.message;
    } catch (error) {
      job
        ..status = AsrJobStatus.failed
        ..message = '生成失败'
        ..error = '生成失败：$error';
    } finally {
      _cancelTokens.remove(track.key);
      _completers.remove(track.key);
      if (!completer.isCompleted) completer.complete(job);
      _notify(immediate: true);
    }
  }

  /// 取消某个曲目的生成任务。
  void cancel(String trackKey) {
    final token = _cancelTokens.remove(trackKey);
    token?.cancel();
    final job = _jobs[trackKey];
    if (job != null && job.isRunning) {
      job.message = '正在取消…';
      _notify(immediate: true);
    }
  }

  // ---------------------------------------------------------------------------
  // 缓存
  // ---------------------------------------------------------------------------

  /// 读取本地 ASR 歌词缓存（`LyricCache` 的 `.asr.lrc`）。
  Future<SubtitleDocument?> loadCachedAsr(int workId, String trackKey) async {
    try {
      return await services.lyricCache.readAsr(workId, trackKey);
    } catch (_) {
      return null;
    }
  }

  /// 是否已存在 ASR 歌词缓存。
  Future<bool> hasCachedAsr(int workId, String trackKey) async {
    try {
      return await services.lyricCache.exists(workId, trackKey, asr: true);
    } catch (_) {
      return false;
    }
  }

  /// 删除某个曲目的 ASR 歌词缓存与任务记录。
  Future<void> deleteAsr(int workId, String trackKey) async {
    cancel(trackKey);
    try {
      final file = await services.lyricCache.fileFor(
        workId,
        trackKey,
        asr: true,
      );
      if (await file.exists()) await file.delete();
    } catch (_) {}
    _jobs.remove(trackKey);
    _notify(immediate: true);
  }

  /// 清空已结束的任务记录（不删除已保存的歌词缓存）。
  Future<void> clearFinished() async {
    _jobs.removeWhere(
      (_, job) =>
          job.status == AsrJobStatus.done ||
          job.status == AsrJobStatus.failed ||
          job.status == AsrJobStatus.canceled,
    );
    _notify(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // 通知节流
  // ---------------------------------------------------------------------------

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

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _notifyTimer?.cancel();
    for (final token in _cancelTokens.values) {
      token.cancel();
    }
    _cancelTokens.clear();
    final completers = List<Completer<AsrJob>>.from(_completers.values);
    _completers.clear();
    for (final completer in completers) {
      if (!completer.isCompleted) {
        final job = AsrJob(
          workId: 0,
          workTitle: '',
          trackKey: '',
          trackTitle: '',
          status: AsrJobStatus.canceled,
          error: '已取消',
        );
        completer.complete(job);
      }
    }
    super.dispose();
  }
}
