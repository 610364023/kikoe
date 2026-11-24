import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../app_services.dart';
import '../../core/utils/lyric_key.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../work/work_track_cache.dart';
import 'asr_client.dart';
import 'asr_filetrans_models.dart';
import 'asr_job.dart';
import 'asr_line_splitter.dart';
import 'asr_service.dart';
import 'asr_upload_source.dart';
import 'dashscope_filetrans_client.dart';
import 'wav_mp3_encoder.dart';

/// 百炼非实时文件转写运行配置。
class AsrFiletransConfig {
  const AsrFiletransConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.modelId,
    this.languageHint = AsrLanguageOptions.defaultCode,
    this.pollInterval = DashScopeFileTranscriptionClient.pollInterval,
    this.maxPollDuration = const Duration(hours: 6),
    this.maxConsecutivePollErrors = 5,
    this.autoSave = true,
    this.splitLongLines = true,
    this.maxLineUnits = 48,
    this.compressWavToMp3 = true,
  });

  final String baseUrl;
  final String apiKey;

  /// 百炼文件转写模型 ID。
  final String modelId;

  /// 识别语言（`language_hints`）；`auto` 不传。
  final String languageHint;

  /// 轮询间隔（默认 2 秒）。
  final Duration pollInterval;

  /// 轮询总超时；超时后任务失败，避免无限占用单任务队列。
  final Duration maxPollDuration;

  /// 连续网络/服务端错误的最大重试次数（超过才判定失败）。
  final int maxConsecutivePollErrors;

  /// 是否自动把识别结果写入歌词缓存（关闭时只返回文本，由调用方决定落盘）。
  final bool autoSave;

  /// 是否按标点/字级时间戳/间隔/最大行长自动拆分长句。
  final bool splitLongLines;

  /// 单行最大长度（加权字符单位）。
  final int maxLineUnits;

  /// WAV 音频上传前是否本地压缩为 MP3。
  final bool compressWavToMp3;

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty && apiKey.trim().isNotEmpty;

  AsrFiletransConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? modelId,
    String? languageHint,
    Duration? pollInterval,
    Duration? maxPollDuration,
    int? maxConsecutivePollErrors,
    bool? autoSave,
    bool? splitLongLines,
    int? maxLineUnits,
    bool? compressWavToMp3,
  }) => AsrFiletransConfig(
    baseUrl: baseUrl ?? this.baseUrl,
    apiKey: apiKey ?? this.apiKey,
    modelId: modelId ?? this.modelId,
    languageHint: languageHint ?? this.languageHint,
    pollInterval: pollInterval ?? this.pollInterval,
    maxPollDuration: maxPollDuration ?? this.maxPollDuration,
    maxConsecutivePollErrors:
        maxConsecutivePollErrors ?? this.maxConsecutivePollErrors,
    autoSave: autoSave ?? this.autoSave,
    splitLongLines: splitLongLines ?? this.splitLongLines,
    maxLineUnits: maxLineUnits ?? this.maxLineUnits,
    compressWavToMp3: compressWavToMp3 ?? this.compressWavToMp3,
  );
}

/// 阶段进度回调（AsrService → AsrState）。
class AsrProgressUpdate {
  const AsrProgressUpdate({
    required this.status,
    required this.progress,
    required this.message,
    this.taskId,
    this.sentenceCount = 0,
  });

  final AsrJobStatus status;

  /// 0.0 ~ 1.0。
  final double progress;
  final String message;
  final String? taskId;
  final int sentenceCount;
}

/// 文件转写完成结果。
class AsrFiletransResult {
  const AsrFiletransResult({
    required this.document,
    required this.sentenceCount,
    this.lrcPath,
    this.srtPath,
    this.sourceLanguageCode = '',
    this.sourceLanguageLabel = '',
    this.taskId,
    this.elapsed,
    this.audioDurationMs = 0,
    this.rawSaved = false,
  });

  final SubtitleDocument document;
  final int sentenceCount;

  /// `.asr.lrc` 绝对路径（写入失败时为 null）。
  final String? lrcPath;

  /// `.asr.<source>.srt` 绝对路径（写入失败时为 null）。
  final String? srtPath;

  /// 源语言代码（ja/zh/en/ko...）。
  final String sourceLanguageCode;

  /// 源语言展示名。
  final String sourceLanguageLabel;
  final String? taskId;
  final Duration? elapsed;
  final int audioDurationMs;

  /// 是否保存了 ASR 原始返回数据。
  final bool rawSaved;

  bool get saved => lrcPath != null || srtPath != null;
}

/// 文件转写能力抽象：便于 AsrState 单元测试注入假实现（不联网）。
abstract class AsrFiletransApi {
  /// 上传音频并提交异步任务，轮询到完成后下载结果、生成 LRC/SRT。
  Future<AsrFiletransResult> transcribeFiletrans({
    required Work work,
    required PlayableTrack track,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
    void Function(String taskId)? onTaskSubmitted,
  });

  /// 应用重启后恢复已提交任务：继续轮询、下载结果并落盘字幕。
  Future<AsrFiletransResult> resumeFiletrans({
    required int workId,
    required String trackKey,
    required String trackTitle,
    required String modelId,
    required String taskId,
    required int audioDurationMs,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
  });

  /// 取消 PENDING 远程任务（失败忽略）。
  Future<bool> cancelRemoteTask({
    required String baseUrl,
    required String apiKey,
    required String modelId,
    required String taskId,
  });
}

/// 百炼文件转写客户端工厂（便于单测注入假客户端，不联网）。
typedef AsrFiletransClientFactory =
    DashScopeFileTranscriptionClient Function(
      String baseUrl,
      String apiKey,
      String modelId,
    );

/// 百炼非实时文件转写执行器。
///
/// 音频获取策略（优先省流量、省时间）：
/// 1. 服务端返回公开直链（绝对 http(s)、非 localhost/私有 IP、且 host 与
///    当前服务器 origin 不同）时，直接把直链交给百炼 `file_urls`，跳过
///    下载、WAV 压缩与 OSS 上传；
/// 2. 否则优先用同作品、同主文件名的 MP3 作为上传来源（避免下载/压缩
///    WAV），没有时退回用户点选的原始曲目；
/// 3. 都没有公开直链时按原流程下载 →（WAV 压缩）→ 上传。
///
/// 直链假设：CDN 允许阿里云服务端无鉴权拉取（同源媒体需要 Bearer，绝不
/// 直传）。若 CDN 屏蔽阿里云，任务会在提交成功后的轮询阶段失败——此时不做
/// 自动回退（重新上传会额外产生一次远端任务），用户重试即可；提交接口立即
/// 报错时会在本次任务内回退到常规下载上传路径。
///
/// 进度约定（契约 3.4）：
/// - 0.00–0.04 准备音频；
/// - 0.04–0.45 上传（真实字节进度；直链模式跳过该阶段）；
/// - 0.45–0.47 提交任务；
/// - 0.47–0.92（封顶 0.90）识别轮询；
/// - 0.92–0.96 下载结果 JSON；
/// - 0.96–1.00 生成/保存字幕。
class AsrFiletransService implements AsrFiletransApi {
  AsrFiletransService(
    this.services, {
    AsrService? audioService,
    WorkTrackCache? trackCache,
    AsrUploadSourceResolver? uploadSourceResolver,
    AsrFiletransClientFactory? clientFactory,
  }) : _audio = audioService ?? AsrService(services),
       _trackCache = trackCache,
       _uploadSourceResolver = uploadSourceResolver,
       _clientFactory = clientFactory;

  final AppServices services;
  final AsrService _audio;
  final WorkTrackCache? _trackCache;
  AsrUploadSourceResolver? _uploadSourceResolver;
  final AsrFiletransClientFactory? _clientFactory;

  /// 上传来源解析器（懒加载：默认读缓存 + 网络文件树 + 公开直链规则）。
  AsrUploadSourceResolver get _resolver =>
      _uploadSourceResolver ??= AsrUploadSourceResolver(
        apiOrigin: () => services.api.origin,
        fetchTracks: (workId) => services.api.fetchTracks(workId),
        trackCache: _trackCache ?? WorkTrackCache(),
      );

  DashScopeFileTranscriptionClient _createClient({
    required String baseUrl,
    required String apiKey,
    required String modelId,
  }) {
    final factory = _clientFactory;
    if (factory != null) return factory(baseUrl, apiKey, modelId);
    return DashScopeFileTranscriptionClient(
      baseUrl: baseUrl,
      apiKey: apiKey,
      modelId: modelId,
    );
  }

  // 阶段进度边界。
  static const double prepareProgress = 0.02;
  static const double uploadStart = 0.04;
  static const double uploadEnd = 0.45;
  static const double submitProgress = 0.46;
  static const double recognizeStart = 0.47;
  static const double recognizeMax = 0.90;
  static const double downloadProgress = 0.93;
  static const double finalizeProgress = 0.96;

  /// 单文件体积上限（2GB）。
  static const int maxAudioBytes = 2 * 1024 * 1024 * 1024;

  @override
  Future<AsrFiletransResult> transcribeFiletrans({
    required Work work,
    required PlayableTrack track,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
    void Function(String taskId)? onTaskSubmitted,
  }) async {
    if (!config.isConfigured) {
      throw const AsrException(
        '尚未配置百炼服务地址或 API Key',
        kind: AsrErrorKind.notConfigured,
      );
    }
    final token = cancelToken ?? AsrCancelToken();
    final stopwatch = Stopwatch()..start();
    final model = AsrFiletransModel.byId(config.modelId);
    // 歌词归属 key：主文件名（同主文件名不同后缀共享歌词元数据）。
    final lyricKey = LyricKey.normalize(track.title);
    final client = _createClient(
      baseUrl: config.baseUrl,
      apiKey: config.apiKey,
      modelId: model.id,
    );

    void report(
      AsrJobStatus status,
      double progress,
      String message, {
      String? taskId,
    }) {
      onProgress?.call(
        AsrProgressUpdate(
          status: status,
          progress: progress.clamp(0.0, 1.0),
          message: message,
          taskId: taskId,
        ),
      );
    }

    report(AsrJobStatus.preparing, prepareProgress, '正在准备音频…');

    // 上传来源：同主文件名 MP3 优先（避免下载/压缩整段 WAV）；若服务端
    // 提供了公开直链，则百炼服务端可直接抓取，完全跳过下载与上传。
    final source = await _resolveUploadSource(track);
    token.throwIfCanceled();

    final durationMs = track.duration.inMilliseconds;
    if (durationMs > model.maxAudioHours * 3600 * 1000) {
      throw AsrException(
        '音频超过 ${model.maxAudioHours} 小时，请选择支持更长音频的模型',
        kind: AsrErrorKind.payloadTooLarge,
      );
    }

    AsrSubmitResult? submitResult;
    var audioLength = 0;

    // 1) 公开直链：由百炼服务端拉取音频，跳过下载、WAV 压缩与 OSS 上传。
    final directUrl = source.directUrl;
    if (directUrl.isNotEmpty) {
      report(AsrJobStatus.preparing, uploadStart, '使用服务端直链，跳过下载与上传');
      token.throwIfCanceled();
      report(AsrJobStatus.submitting, submitProgress, '正在提交识别任务…');
      try {
        submitResult = await client.submitTask(
          directUrl,
          languageHints: <String>[config.languageHint],
          // 百炼内置敏感词表固定关闭：设置页已移除该开关，保留原始识别歌词。
          systemReservedFilter: false,
          cancelToken: _register(token),
        );
      } on AsrException catch (error) {
        // 直链被服务端立即拒绝（如不可访问/格式不支持）时回退常规上传路径。
        // 注意：任务提交成功后才发现的抓取失败无法自动回退，见类文档。
        if (token.isCanceled || !_canFallbackFromDirectUrl(error)) rethrow;
        debugPrint('[asr] 直链提交失败，回退下载上传: $error');
        report(
          AsrJobStatus.preparing,
          uploadStart,
          '直链提交失败，改为下载并上传音频（${error.message}）',
        );
      }
      token.throwIfCanceled();
    }

    // 2) 常规路径：下载（可取消）→ 必要时本地压缩 → 上传百炼临时存储。
    if (submitResult == null) {
      if (source.usedSiblingMp3) {
        report(
          AsrJobStatus.preparing,
          prepareProgress,
          '已找到同主文件名 MP3，优先使用该音频上传',
        );
      }
      var audio = await _audio.resolveAudioFile(
        source.track,
        cancelToken: token,
        onDownloadProgress: (received, total) {
          final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          report(
            AsrJobStatus.preparing,
            prepareProgress + 0.02 * ratio,
            total > 0 ? '正在下载音频 ${(ratio * 100).round()}%' : '正在下载音频…',
          );
        },
      );
      token.throwIfCanceled();

      // WAV 体积大：上传前在本地压缩成 MP3，减少上传时间与流量。
      if (config.compressWavToMp3 &&
          LyricKey.extensionOf(audio.path) == 'wav') {
        report(
          AsrJobStatus.preparing,
          prepareProgress + 0.01,
          '正在本地压缩 WAV 为 MP3…',
        );
        try {
          final compressed = await _audio.compressWavToMp3(
            audio,
            lyricKey: lyricKey,
            cancelToken: token,
            onProgress: (value) {
              final ratio = value.clamp(0.0, 1.0);
              report(
                AsrJobStatus.preparing,
                prepareProgress + 0.01 + 0.01 * ratio,
                '正在压缩音频 ${(ratio * 100).round()}%',
              );
            },
          );
          audio = compressed;
          report(
            AsrJobStatus.preparing,
            prepareProgress + 0.02,
            '音频压缩完成，准备上传…',
          );
        } on AsrCanceledException {
          rethrow;
        } on WavMp3Exception catch (error) {
          report(
            AsrJobStatus.preparing,
            prepareProgress + 0.02,
            '压缩失败，改为直接上传原音频（${error.message}）',
          );
        } catch (error) {
          debugPrint('[asr] WAV 压缩失败，回退原文件: $error');
          report(
            AsrJobStatus.preparing,
            prepareProgress + 0.02,
            '压缩失败，改为直接上传原音频',
          );
        }
        token.throwIfCanceled();
      }

      audioLength = await _safeLength(audio);
      if (audioLength <= 0) {
        throw const AsrException(
          '音频文件为空，无法生成歌词',
          kind: AsrErrorKind.badResponse,
        );
      }
      if (audioLength > maxAudioBytes) {
        throw const AsrException(
          '音频文件超过 2GB，百炼非实时转写不支持该文件',
          kind: AsrErrorKind.payloadTooLarge,
        );
      }

      report(AsrJobStatus.uploading, uploadStart, '正在上传音频到百炼临时存储…');
      final ossUrl = await client.uploadAudio(
        audio,
        workId: '${work.id}',
        trackKey: lyricKey,
        cancelToken: _register(token),
        onSendProgress: (sent, total) {
          final ratio = total > 0 ? (sent / total).clamp(0.0, 1.0) : 0.0;
          report(
            AsrJobStatus.uploading,
            uploadStart + (uploadEnd - uploadStart) * ratio,
            '正在上传音频 ${(ratio * 100).round()}%',
          );
        },
      );
      token.throwIfCanceled();

      report(AsrJobStatus.submitting, submitProgress, '正在提交识别任务…');
      submitResult = await client.submitTask(
        ossUrl,
        languageHints: <String>[config.languageHint],
        systemReservedFilter: false,
        cancelToken: _register(token),
      );
      token.throwIfCanceled();
    }

    final submit = submitResult;
    onTaskSubmitted?.call(submit.taskId);

    final transcriptionUrl = await _pollForResult(
      client: client,
      taskId: submit.taskId,
      config: config,
      durationMs: durationMs > 0 ? durationMs : audioLength,
      token: token,
      onProgress: onProgress,
    );

    final result = await _downloadAndSave(
      client: client,
      transcriptionUrl: transcriptionUrl,
      workId: work.id,
      trackKey: lyricKey,
      trackTitle: track.title,
      taskId: submit.taskId,
      languageHint: config.languageHint,
      autoSave: config.autoSave,
      splitLongLines: config.splitLongLines,
      maxLineUnits: config.maxLineUnits,
      token: token,
      onProgress: onProgress,
    );
    stopwatch.stop();
    return AsrFiletransResult(
      document: result.document,
      sentenceCount: result.sentenceCount,
      lrcPath: result.lrcPath,
      srtPath: result.srtPath,
      sourceLanguageCode: result.sourceLanguageCode,
      sourceLanguageLabel: result.sourceLanguageLabel,
      taskId: submit.taskId,
      elapsed: stopwatch.elapsed,
      audioDurationMs: durationMs,
      rawSaved: result.rawSaved,
    );
  }

  @override
  Future<AsrFiletransResult> resumeFiletrans({
    required int workId,
    required String trackKey,
    required String trackTitle,
    required String modelId,
    required String taskId,
    required int audioDurationMs,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
  }) async {
    if (!config.isConfigured) {
      throw const AsrException(
        '尚未配置百炼服务地址或 API Key，无法恢复识别任务',
        kind: AsrErrorKind.notConfigured,
      );
    }
    final token = cancelToken ?? AsrCancelToken();
    final stopwatch = Stopwatch()..start();
    final lyricKey = LyricKey.normalize(trackTitle);
    final client = _createClient(
      baseUrl: config.baseUrl,
      apiKey: config.apiKey,
      modelId: AsrFiletransModel.byId(modelId).id,
    );
    onProgress?.call(
      AsrProgressUpdate(
        status: AsrJobStatus.recognizing,
        progress: recognizeStart,
        message: '正在恢复识别任务，继续查询进度…',
        taskId: taskId,
      ),
    );
    final transcriptionUrl = await _pollForResult(
      client: client,
      taskId: taskId,
      config: config,
      durationMs: audioDurationMs,
      token: token,
      onProgress: onProgress,
    );
    final result = await _downloadAndSave(
      client: client,
      transcriptionUrl: transcriptionUrl,
      workId: workId,
      trackKey: lyricKey,
      trackTitle: trackTitle,
      taskId: taskId,
      languageHint: config.languageHint,
      autoSave: config.autoSave,
      splitLongLines: config.splitLongLines,
      maxLineUnits: config.maxLineUnits,
      token: token,
      onProgress: onProgress,
    );
    stopwatch.stop();
    return AsrFiletransResult(
      document: result.document,
      sentenceCount: result.sentenceCount,
      lrcPath: result.lrcPath,
      srtPath: result.srtPath,
      sourceLanguageCode: result.sourceLanguageCode,
      sourceLanguageLabel: result.sourceLanguageLabel,
      taskId: taskId,
      elapsed: stopwatch.elapsed,
      audioDurationMs: audioDurationMs,
      rawSaved: result.rawSaved,
    );
  }

  @override
  Future<bool> cancelRemoteTask({
    required String baseUrl,
    required String apiKey,
    required String modelId,
    required String taskId,
  }) async {
    if (baseUrl.trim().isEmpty || apiKey.trim().isEmpty) return false;
    final client = _createClient(
      baseUrl: baseUrl,
      apiKey: apiKey,
      modelId: AsrFiletransModel.byId(modelId).id,
    );
    return client.cancelTask(taskId);
  }

  // ---------------------------------------------------------------------------
  // 轮询
  // ---------------------------------------------------------------------------

  Future<String> _pollForResult({
    required DashScopeFileTranscriptionClient client,
    required String taskId,
    required AsrFiletransConfig config,
    required int durationMs,
    required AsrCancelToken token,
    void Function(AsrProgressUpdate update)? onProgress,
  }) async {
    final model = AsrFiletransModel.byId(config.modelId);
    final expected = durationMs > 0
        ? Duration(milliseconds: (durationMs / model.speedFactor).round())
        : const Duration(seconds: 60);
    final stopwatch = Stopwatch()..start();
    var consecutiveErrors = 0;
    while (true) {
      token.throwIfCanceled();
      if (stopwatch.elapsed > config.maxPollDuration) {
        throw AsrException(
          '识别超时（已等待 ${AsrJob.formatDuration(stopwatch.elapsed)}），'
          '请稍后重试或改用更短的音频',
          kind: AsrErrorKind.timeout,
        );
      }
      final dioCancel = _register(token);
      AsrTaskSnapshot? snapshot;
      try {
        snapshot = await client.queryTask(taskId, cancelToken: dioCancel);
        consecutiveErrors = 0;
      } on DioException catch (error) {
        if (token.isCanceled) throw const AsrCanceledException();
        final mapped = DashScopeFileTranscriptionClient.mapDioError(error);
        if (!isRetryablePollError(mapped) ||
            consecutiveErrors >= config.maxConsecutivePollErrors) {
          throw mapped;
        }
        consecutiveErrors += 1;
        final delay = pollBackoff(config.pollInterval, consecutiveErrors);
        onProgress?.call(
          AsrProgressUpdate(
            status: AsrJobStatus.recognizing,
            progress: recognizeStart,
            message:
                '网络波动，${delay.inSeconds} 秒后重试'
                '（$consecutiveErrors/${config.maxConsecutivePollErrors}）',
            taskId: taskId,
          ),
        );
        await _sleep(delay, token);
        continue;
      } on AsrException catch (error) {
        if (token.isCanceled) throw const AsrCanceledException();
        if (!isRetryablePollError(error) ||
            consecutiveErrors >= config.maxConsecutivePollErrors) {
          rethrow;
        }
        consecutiveErrors += 1;
        final delay = pollBackoff(config.pollInterval, consecutiveErrors);
        onProgress?.call(
          AsrProgressUpdate(
            status: AsrJobStatus.recognizing,
            progress: recognizeStart,
            message:
                '服务暂时不可用，${delay.inSeconds} 秒后重试'
                '（$consecutiveErrors/${config.maxConsecutivePollErrors}）',
            taskId: taskId,
          ),
        );
        await _sleep(delay, token);
        continue;
      } finally {
        token.unregister(dioCancel);
      }
      token.throwIfCanceled();
      final current = snapshot;
      if (current.isFailed) {
        throw AsrException(current.failureMessage, kind: AsrErrorKind.server);
      }
      if (current.isCanceled) {
        throw const AsrCanceledException();
      }
      if (current.isSucceeded) {
        final url = current.transcriptionUrl;
        if (url == null || url.isEmpty) {
          throw const AsrException(
            '识别任务已完成，但没有返回结果下载地址',
            kind: AsrErrorKind.badResponse,
          );
        }
        return url;
      }
      final elapsed = stopwatch.elapsed;
      final progress = recognizeProgress(elapsed, expected);
      String message;
      if (current.isPending) {
        message = '已提交，排队中…';
      } else {
        final remaining = expected - elapsed;
        message =
            '识别中 · 已用时 ${AsrJob.formatDuration(elapsed)}'
            '${remaining > Duration.zero ? ' · 预计剩余 ${AsrJob.formatDuration(remaining)}' : ''}';
      }
      onProgress?.call(
        AsrProgressUpdate(
          status: AsrJobStatus.recognizing,
          progress: progress.clamp(recognizeStart, recognizeMax),
          message: message,
          taskId: taskId,
        ),
      );
      await _sleep(config.pollInterval, token);
    }
  }

  /// 轮询期间的错误是否值得重试（鉴权/参数错误不重试）。
  @visibleForTesting
  static bool isRetryablePollError(AsrException error) {
    switch (error.kind) {
      case AsrErrorKind.timeout:
      case AsrErrorKind.network:
      case AsrErrorKind.server:
      case AsrErrorKind.rateLimited:
        return true;
      case AsrErrorKind.notConfigured:
      case AsrErrorKind.unauthorized:
      case AsrErrorKind.notFound:
      case AsrErrorKind.payloadTooLarge:
      case AsrErrorKind.badResponse:
      case AsrErrorKind.canceled:
        return false;
    }
  }

  /// 指数退避：2s → 4s → 8s … 最多 60s。
  @visibleForTesting
  static Duration pollBackoff(Duration base, int attempt) {
    final baseSeconds = base.inSeconds <= 0 ? 2 : base.inSeconds;
    var seconds = baseSeconds;
    for (var i = 1; i < attempt && seconds < 60; i++) {
      seconds *= 2;
    }
    if (seconds > 60) seconds = 60;
    return Duration(seconds: seconds);
  }

  /// 识别阶段进度：随已用时间线性推进，封顶 [recognizeMax]（0.90）。
  static double recognizeProgress(Duration elapsed, Duration expected) {
    if (expected <= Duration.zero) return recognizeStart;
    final ratio = elapsed.inMilliseconds / expected.inMilliseconds;
    final value =
        recognizeStart +
        (recognizeMax - recognizeStart) * ratio.clamp(0.0, 1.0);
    return value.clamp(recognizeStart, recognizeMax);
  }

  /// 可取消的 sleep（100ms 粒度检查取消）。
  static Future<void> _sleep(Duration duration, AsrCancelToken token) async {
    var remaining = duration;
    const step = Duration(milliseconds: 100);
    while (remaining > Duration.zero) {
      token.throwIfCanceled();
      final slice = remaining < step ? remaining : step;
      await Future<void>.delayed(slice);
      remaining -= slice;
    }
  }

  // ---------------------------------------------------------------------------
  // 下载与落盘
  // ---------------------------------------------------------------------------

  Future<AsrFiletransResult> _downloadAndSave({
    required DashScopeFileTranscriptionClient client,
    required String transcriptionUrl,
    required int workId,
    required String trackKey,
    required String trackTitle,
    required String taskId,
    required String languageHint,
    required bool autoSave,
    required bool splitLongLines,
    required int maxLineUnits,
    required AsrCancelToken token,
    void Function(AsrProgressUpdate update)? onProgress,
  }) async {
    onProgress?.call(
      AsrProgressUpdate(
        status: AsrJobStatus.downloading,
        progress: downloadProgress,
        message: '正在下载识别结果…',
        taskId: taskId,
      ),
    );
    Map<String, dynamic> json;
    try {
      json = await client.downloadTranscription(
        transcriptionUrl,
        cancelToken: _register(token),
      );
    } on AsrException {
      // 结果 URL 24h 有效；失败时重新查询任务拿新 URL 后再试一次。
      if (token.isCanceled) rethrow;
      final snapshot = await client.queryTask(
        taskId,
        cancelToken: _register(token),
      );
      final refreshed = snapshot.transcriptionUrl;
      if (!snapshot.isSucceeded || refreshed == null || refreshed.isEmpty) {
        rethrow;
      }
      json = await client.downloadTranscription(
        refreshed,
        cancelToken: _register(token),
      );
    }
    token.throwIfCanceled();

    onProgress?.call(
      AsrProgressUpdate(
        status: AsrJobStatus.finalizing,
        progress: finalizeProgress,
        message: splitLongLines
            ? '正在生成并拆分 LRC / SRT 字幕…'
            : '正在生成 LRC / SRT 字幕…',
        taskId: taskId,
      ),
    );
    final parsed = DashScopeFileTranscriptionClient.parseTranscriptionResult(
      json,
    );
    // 后处理：结合字级时间戳/标点/词间间隔/最大行长自动拆分长句。
    final document = DashScopeFileTranscriptionClient.buildSplitDocument(
      parsed,
      title: trackTitle,
      split: splitLongLines,
      options: AsrSplitOptions(maxLineUnits: maxLineUnits),
    );
    if (document.cues.isEmpty) {
      throw const AsrException(
        '未识别到语音内容，请确认音轨包含人声',
        kind: AsrErrorKind.badResponse,
      );
    }
    final merged = SubtitleDocument(
      cues: List<SubtitleCue>.from(document.cues),
      format: SubtitleFormat.lrc,
      title: trackTitle,
      sourceLabel: 'ASR 生成',
    );
    // 语言标注：按 language_hints 或文本启发式判断源语言。
    final sourceCode = AsrLanguageOptions.resolveSourceCode(
      languageHint,
      merged.cues.map((cue) => cue.text).join(' '),
    );
    final sourceLabel = AsrLanguageOptions.labelFor(sourceCode);
    String? lrcPath;
    String? srtPath;
    var rawSaved = false;
    if (autoSave) {
      // 保留原始返回数据（gzip JSON），方便用户之后手动微调/重新拆分。
      try {
        await services.lyricCache.writeAsrRaw(workId, trackKey, json);
        rawSaved = true;
      } catch (error) {
        debugPrint('[asr] 写入原始数据失败: $error');
      }
      try {
        await services.lyricCache.writeAsr(
          workId,
          trackKey,
          merged,
          language: sourceCode,
        );
        final lrcFile = await services.lyricCache.fileForAsr(workId, trackKey);
        if (await lrcFile.exists()) lrcPath = lrcFile.path;
      } catch (error) {
        debugPrint('[asr] 写入 LRC 失败: $error');
      }
      try {
        final srtFile = await services.lyricCache.writeAsrSrt(
          workId,
          trackKey,
          merged,
          sourceCode,
        );
        if (srtFile != null && await srtFile.exists()) {
          srtPath = srtFile.path;
        }
      } catch (error) {
        debugPrint('[asr] 写入 SRT 失败: $error');
      }
    }
    onProgress?.call(
      AsrProgressUpdate(
        status: AsrJobStatus.finalizing,
        progress: 0.99,
        message: '正在保存字幕文件…',
        taskId: taskId,
        sentenceCount: merged.cues.length,
      ),
    );
    return AsrFiletransResult(
      document: merged,
      sentenceCount: merged.cues.length,
      lrcPath: lrcPath,
      srtPath: srtPath,
      sourceLanguageCode: sourceCode,
      sourceLanguageLabel: sourceLabel,
      taskId: taskId,
      rawSaved: rawSaved,
    );
  }

  // ---------------------------------------------------------------------------
  // 工具
  // ---------------------------------------------------------------------------

  /// 解析上传来源；任何异常都回退到「原始曲目 + 原始节点的公开直链」，
  /// 保证「找 MP3 / 找直链」的失败不会让 ASR 直接失败。
  Future<AsrUploadSource> _resolveUploadSource(PlayableTrack track) async {
    try {
      return await _resolver.resolve(track);
    } catch (error) {
      if (error is AsrCanceledException) rethrow;
      debugPrint('[asr] 上传来源选择失败，回退原曲目: $error');
      return AsrUploadSource(
        track: track,
        directUrl: AsrDirectUrlRules.resolveFor(
          track.audio,
          apiOrigin: services.api.origin,
        ),
      );
    }
  }

  /// 直链提交失败时是否值得回退到「下载 + 上传」。
  ///
  /// 鉴权/配置/取消等错误回退也不会成功；网络超时、5xx、参数错误则可能是
  /// 直链不可用，回退常规上传路径有机会成功。
  static bool _canFallbackFromDirectUrl(AsrException error) {
    switch (error.kind) {
      case AsrErrorKind.server:
      case AsrErrorKind.badResponse:
      case AsrErrorKind.timeout:
      case AsrErrorKind.network:
        return true;
      case AsrErrorKind.notConfigured:
      case AsrErrorKind.unauthorized:
      case AsrErrorKind.notFound:
      case AsrErrorKind.payloadTooLarge:
      case AsrErrorKind.rateLimited:
      case AsrErrorKind.canceled:
        return false;
    }
  }

  /// 注册到 [AsrCancelToken] 的 dio CancelToken。
  static CancelToken _register(AsrCancelToken token) {
    final dioCancel = CancelToken();
    token.register(dioCancel);
    return dioCancel;
  }

  static Future<int> _safeLength(dynamic file) async {
    try {
      final value = await file.length();
      return value is int ? value : 0;
    } catch (_) {
      return 0;
    }
  }
}
