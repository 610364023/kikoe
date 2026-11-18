import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../../app_services.dart';
import '../../core/storage/local_store.dart';
import '../../core/utils/lyric_key.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../download/download_manifest.dart';
import '../download/download_utils.dart';
import 'asr_chunker.dart';
import 'asr_client.dart';
import 'asr_provider.dart';
import 'dashscope_client.dart';
import 'wav_mp3_encoder.dart';

/// ASR 运行配置（由 `AsrState` 从设置中读取）。
class AsrConfig {
  const AsrConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required this.language,
    required this.chunkSeconds,
    required this.concurrency,
    this.provider = AsrProvider.openai,
  });

  /// 服务提供方（OpenAI 兼容 / 阿里云百炼）。
  final AsrProvider provider;

  final String baseUrl;
  final String apiKey;
  final String model;

  /// 识别语言，`auto` 表示不传（自动检测）；百炼不使用该参数。
  final String language;

  /// 单段目标时长（秒）。
  final int chunkSeconds;

  /// 并发转写分段数。
  final int concurrency;

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty && apiKey.trim().isNotEmpty;

  AsrConfig copyWith({
    AsrProvider? provider,
    String? baseUrl,
    String? apiKey,
    String? model,
    String? language,
    int? chunkSeconds,
    int? concurrency,
  }) => AsrConfig(
    provider: provider ?? this.provider,
    baseUrl: baseUrl ?? this.baseUrl,
    apiKey: apiKey ?? this.apiKey,
    model: model ?? this.model,
    language: language ?? this.language,
    chunkSeconds: chunkSeconds ?? this.chunkSeconds,
    concurrency: concurrency ?? this.concurrency,
  );
}

/// 转写进度。
class AsrProgress {
  const AsrProgress({
    required this.value,
    required this.message,
    this.chunkIndex = 0,
    this.chunkCount = 0,
  });

  /// 0.0 ~ 1.0。
  final double value;
  final String message;
  final int chunkIndex;
  final int chunkCount;
}

/// 用户取消 ASR 任务。
class AsrCanceledException implements Exception {
  const AsrCanceledException();

  @override
  String toString() => '已取消';
}

/// 取消令牌：同时取消本次任务发起的全部 HTTP 请求。
class AsrCancelToken {
  bool _canceled = false;
  final List<CancelToken> _dioTokens = <CancelToken>[];

  bool get isCanceled => _canceled;

  void register(CancelToken token) {
    if (_canceled) {
      token.cancel('canceled');
      return;
    }
    _dioTokens.add(token);
  }

  void unregister(CancelToken token) {
    _dioTokens.remove(token);
  }

  void cancel() {
    if (_canceled) return;
    _canceled = true;
    for (final token in List<CancelToken>.from(_dioTokens)) {
      token.cancel('canceled');
    }
    _dioTokens.clear();
  }

  void throwIfCanceled() {
    if (_canceled) throw const AsrCanceledException();
  }
}

/// 单个分段的转写结果（时间轴仍相对分段起点）。
class AsrChunkTranscript {
  const AsrChunkTranscript({required this.chunk, required this.transcript});

  final AsrChunk chunk;
  final AsrTranscript transcript;
}

/// ASR 转写结果。
class AsrResult {
  const AsrResult({
    required this.document,
    required this.chunkCount,
    this.saved = false,
    this.audioPath,
    this.elapsed,
  });

  final SubtitleDocument document;
  final int chunkCount;

  /// 是否已写入歌词缓存（受“自动保存”设置影响）。
  final bool saved;
  final String? audioPath;
  final Duration? elapsed;
}

/// ASR 歌词生成服务：取音频 → 分段 → 并发转写 → 时间轴平移合并 → 保存。
class AsrService {
  AsrService(this.services);

  final AppServices services;

  /// 单段上传字节上限（超过会继续切分）。
  static const int maxChunkBytes = 24 * 1024 * 1024;

  /// 单次转写最多并发数（避免触发服务端限流）。
  static const int maxConcurrency = 4;

  /// 百炼整段识别的音频大小上限（data URI base64 会膨胀约 1/3）。
  ///
  /// 现有 chunker 是裸字节切片（无容器头），百炼对不完整容器容错较差，
  /// 因此百炼走“整段音频一次发送”；超过该上限时给出明确错误。
  static const int dashscopeMaxWholeAudioBytes = 10 * 1024 * 1024;

  // ---------------------------------------------------------------------------
  // 音频来源
  // ---------------------------------------------------------------------------

  /// 获取音频本地文件：优先已下载文件，否则下载到 `AppPaths.tmp/asr`。
  ///
  /// 同一曲目第二次生成时会复用临时文件。
  Future<File> resolveAudioFile(
    PlayableTrack track, {
    AsrCancelToken? cancelToken,
    void Function(int received, int total)? onDownloadProgress,
  }) async {
    // 1) 已下载文件（离线/省流量）
    try {
      final local = await DownloadManifestStore.instance.localFile(
        track.work.id,
        track.key,
      );
      if (local != null) return local;
    } catch (_) {}

    // 2) 临时目录缓存
    final dir = await _asrTempDir();
    final extension = _audioExtension(track);
    final fileName = '${sanitizeFileName(track.key)}$extension';
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    try {
      if (await file.exists() && await file.length() > 0) return file;
    } catch (_) {}

    final url = _audioUrl(track);
    if (url.isEmpty) {
      throw const AsrException(
        '该曲目没有可用的音频地址，无法生成歌词',
        kind: AsrErrorKind.badResponse,
      );
    }
    final part = File('${file.path}.part');
    var received = 0;
    try {
      if (await part.exists()) received = await part.length();
    } catch (_) {}
    final dioCancel = CancelToken();
    cancelToken?.register(dioCancel);
    try {
      final headers = <String, String>{
        ...services.api.authHeadersFor(url),
      };
      if (received > 0) headers['Range'] = 'bytes=$received-';
      Response<ResponseBody> response;
      try {
        response = await services.api.dio.get<ResponseBody>(
          url,
          options: Options(
            responseType: ResponseType.stream,
            headers: headers,
            receiveTimeout: const Duration(minutes: 15),
            sendTimeout: const Duration(seconds: 60),
            validateStatus: (status) =>
                status != null && (status < 400 || status == 416),
          ),
          cancelToken: dioCancel,
        );
      } on DioException catch (error) {
        if (error.type == DioExceptionType.cancel) {
          throw const AsrCanceledException();
        }
        throw AsrException(
          '下载音频失败：${_dioMessage(error)}',
          kind: AsrErrorKind.network,
        );
      }
      if ((response.statusCode ?? 0) == 416) {
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
        throw const AsrException('音频断点数据已失效，请重试', kind: AsrErrorKind.network);
      }
      final body = response.data;
      if (body == null) {
        throw const AsrException('下载音频失败：响应为空', kind: AsrErrorKind.network);
      }
      final partial = response.statusCode == 206 && received > 0;
      if (!partial) received = 0;
      final contentLength =
          int.tryParse(
            response.headers.value(Headers.contentLengthHeader) ?? '',
          ) ??
          0;
      final total = contentLength > 0 ? contentLength + received : 0;
      final sink = part.openWrite(
        mode: partial && received > 0 ? FileMode.append : FileMode.write,
      );
      var bytes = received;
      var lastReported = 0;
      try {
        await for (final chunk in body.stream) {
          cancelToken?.throwIfCanceled();
          sink.add(chunk);
          bytes += chunk.length;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (onDownloadProgress != null && now - lastReported >= 300) {
            lastReported = now;
            onDownloadProgress(bytes, total);
          }
        }
      } finally {
        try {
          await sink.flush();
        } catch (_) {}
        try {
          await sink.close();
        } catch (_) {}
      }
      cancelToken?.throwIfCanceled();
      if (bytes <= 0) {
        throw const AsrException('下载音频失败：内容为空', kind: AsrErrorKind.network);
      }
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      await part.rename(file.path);
      return file;
    } finally {
      cancelToken?.unregister(dioCancel);
    }
  }

  /// WAV 上传前本地压缩为 MP3（流式、可取消），返回可上传的文件。
  ///
  /// - 非 wav 直接返回原文件；
  /// - 同一主文件名已压缩过且比源文件新时直接复用；
  /// - 用户取消抛 [AsrCanceledException]；压缩失败返回原文件（由调用方提示）。
  Future<File> compressWavToMp3(
    File source, {
    required String lyricKey,
    AsrCancelToken? cancelToken,
    void Function(double progress)? onProgress,
  }) async {
    if (LyricKey.extensionOf(source.path) != 'wav') return source;
    final dir = await _asrTempDir();
    final output = File(
      '${dir.path}${Platform.pathSeparator}'
      '${LyricKey.storageToken(lyricKey)}.compressed.mp3',
    );
    try {
      if (await output.exists() && await output.length() > 0) {
        final outputTime = await output.lastModified();
        final sourceTime = await source.lastModified();
        if (!outputTime.isBefore(sourceTime)) {
          onProgress?.call(1);
          return output;
        }
      }
    } catch (_) {}
    try {
      final result = await WavMp3Encoder.encodeInBackground(
        source,
        output,
        onProgress: onProgress,
        isCanceled: () => cancelToken?.isCanceled ?? false,
      );
      cancelToken?.throwIfCanceled();
      // 极小/低采样率 WAV 压成 MP3 可能反而更大：不划算就删掉并上传原文件。
      try {
        final sourceLength = await source.length();
        if (result.outputBytes <= 0 ||
            result.outputBytes >= sourceLength) {
          try {
            await output.delete();
          } catch (_) {}
          onProgress?.call(1);
          return source;
        }
      } catch (_) {}
      return output;
    } on WavMp3CanceledException {
      throw const AsrCanceledException();
    }
  }

  /// 清理 ASR 临时音频/分段文件。
  Future<void> clearTempFiles() async {    try {
      final dir = await _asrTempDir();
      await AppPaths.clearDirectory(dir);
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 转写
  // ---------------------------------------------------------------------------

  /// 对一首曲目生成 ASR 歌词。
  ///
  /// 失败时抛出 [AsrException]（中文提示）；用户取消抛出
  /// [AsrCanceledException]。
  Future<AsrResult> transcribe({
    required Work work,
    required PlayableTrack track,
    required AsrConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgress progress)? onProgress,
  }) async {
    if (!config.isConfigured) {
      throw const AsrException(
        '尚未配置 ASR 服务地址或 API Key',
        kind: AsrErrorKind.notConfigured,
      );
    }
    final token = cancelToken ?? AsrCancelToken();
    final stopwatch = Stopwatch()..start();

    void report(
      double value,
      String message, {
      int chunkIndex = 0,
      int chunkCount = 0,
    }) {
      onProgress?.call(
        AsrProgress(
          value: value.clamp(0.0, 1.0),
          message: message,
          chunkIndex: chunkIndex,
          chunkCount: chunkCount,
        ),
      );
    }

    report(0.05, '正在准备音频…');
    var audio = await resolveAudioFile(
      track,
      cancelToken: token,
      onDownloadProgress: (received, total) {
        final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
        report(
          0.05 + 0.05 * ratio,
          total > 0 ? '正在下载音频 ${(ratio * 100).round()}%' : '正在下载音频…',
        );
      },
    );
    token.throwIfCanceled();

    // WAV 体积大：上传前在本地压缩成 MP3，减少上传时间与流量。
    if (services.settings.asrCompressWavToMp3 &&
        LyricKey.extensionOf(audio.path) == 'wav') {
      report(0.08, '正在本地压缩 WAV 为 MP3…');
      try {
        audio = await compressWavToMp3(
          audio,
          lyricKey: LyricKey.normalize(track.title),
          cancelToken: token,
          onProgress: (value) {
            report(
              0.08 + 0.02 * value.clamp(0.0, 1.0),
              '正在压缩音频 ${(value * 100).round()}%',
            );
          },
        );
        report(0.10, '音频压缩完成，准备上传…');
      } on AsrCanceledException {
        rethrow;
      } on WavMp3Exception catch (error) {
        report(0.10, '压缩失败，改为直接上传原音频（${error.message}）');
      } catch (error) {
        report(0.10, '压缩失败，改为直接上传原音频');
      }
    }

    int totalBytes = 0;
    try {
      totalBytes = await audio.length();
    } catch (_) {}
    if (totalBytes <= 0) {
      throw const AsrException('音频文件为空，无法生成歌词', kind: AsrErrorKind.badResponse);
    }

    final isDashScope = config.provider.isDashscope;
    if (isDashScope && totalBytes > dashscopeMaxWholeAudioBytes) {
      throw AsrException(
        '音频文件较大（${(totalBytes / 1024 / 1024).toStringAsFixed(1)} MB），'
        '百炼整段识别单次请求可能超限；请换用 OpenAI 兼容服务，'
        '或截取较短音轨后重试。',
        kind: AsrErrorKind.payloadTooLarge,
      );
    }
    final chunks = isDashScope
        ? <AsrChunk>[
            AsrChunk(
              index: 0,
              byteStart: 0,
              byteEnd: totalBytes,
              timeOffset: Duration.zero,
              timeSpan: track.duration,
            ),
          ]
        : planAsrChunks(
            totalBytes: totalBytes,
            totalDuration: track.duration,
            chunkSeconds: config.chunkSeconds,
            maxChunkBytes: maxChunkBytes,
          );
    if (chunks.isEmpty) {
      throw const AsrException('音频为空，无法生成歌词', kind: AsrErrorKind.badResponse);
    }
    final chunkCount = chunks.length;
    if (isDashScope) {
      report(0.10, '音频已就绪，正在上传到阿里云百炼…', chunkCount: chunkCount);
    } else {
      report(0.10, '音频已就绪，共 $chunkCount 个分段', chunkCount: chunkCount);
    }

    // 按 provider 创建对应客户端。
    final AsrClient? openaiClient = isDashScope
        ? null
        : AsrClient(
            baseUrl: config.baseUrl,
            apiKey: config.apiKey,
            model: config.model,
          );
    final DashScopeClient? dashscopeClient = isDashScope
        ? DashScopeClient(
            baseUrl: config.baseUrl,
            apiKey: config.apiKey,
            model: config.model,
          )
        : null;
    final dashscopeFormat = AsrAudioFormat.formatForPath(audio.path);
    final tempDir = await _createChunkTempDir(work.id, track.key);
    final results = <AsrChunkTranscript>[];
    final concurrency = isDashScope
        ? 1
        : (config.concurrency <= 0
              ? 1
              : math.min(config.concurrency, maxConcurrency));
    var nextIndex = 0;
    var completed = 0;
    Object? fatalError;

    void recordFatal(Object error) {
      fatalError ??= error;
      token.cancel();
    }

    Future<void> worker() async {
      while (true) {
        if (token.isCanceled || fatalError != null) return;
        if (nextIndex >= chunks.length) return;
        final chunk = chunks[nextIndex++];
        final chunkFile = File(
          '${tempDir.path}${Platform.pathSeparator}'
          'chunk_${chunk.index.toString().padLeft(3, '0')}'
          '${fileExtension(audio.path, fallback: '.mp3')}',
        );
        final dioCancel = CancelToken();
        token.register(dioCancel);
        try {
          final AsrTranscript transcript;
          if (dashscopeClient != null) {
            // 百炼：整段音频以 base64 data URI 一次发送（裸字节切片易解码失败）。
            final bytes = await audio.readAsBytes();
            token.throwIfCanceled();
            transcript = await dashscopeClient.transcribeBytes(
              bytes,
              format: dashscopeFormat,
              cancelToken: dioCancel,
              filename: audio.uri.pathSegments.last,
            );
          } else {
            await _extractChunk(audio, chunk, chunkFile);
            token.throwIfCanceled();
            transcript = await openaiClient!.transcribeFile(
              chunkFile,
              language: config.language,
              cancelToken: dioCancel,
              filename: chunkFile.uri.pathSegments.last,
            );
          }
          if (token.isCanceled) return;
          if (!transcript.isEmpty) {
            results.add(
              AsrChunkTranscript(chunk: chunk, transcript: transcript),
            );
          }
          completed += 1;
          final ratio = completed / chunkCount;
          report(
            0.10 + 0.85 * ratio,
            isDashScope ? '百炼识别完成，正在整理时间轴…' : '正在转写第 $completed/$chunkCount 段…',
            chunkIndex: completed,
            chunkCount: chunkCount,
          );
        } on AsrCanceledException {
          return;
        } on DioException catch (error) {
          if (token.isCanceled) return;
          if (error.type == DioExceptionType.cancel) return;
          recordFatal(
            AsrException(
              '第 ${chunk.index + 1} 段上传失败：${_dioMessage(error)}',
              kind: AsrErrorKind.network,
            ),
          );
          return;
        } on AsrException catch (error) {
          if (token.isCanceled) return;
          recordFatal(error);
          return;
        } catch (error) {
          if (token.isCanceled) return;
          recordFatal(
            AsrException(
              '第 ${chunk.index + 1} 段转写失败：$error',
              kind: AsrErrorKind.badResponse,
            ),
          );
          return;
        } finally {
          token.unregister(dioCancel);
          try {
            if (await chunkFile.exists()) await chunkFile.delete();
          } catch (_) {}
        }
      }
    }

    try {
      await Future.wait(<Future<void>>[
        for (var i = 0; i < concurrency; i++) _guardWorker(worker),
      ]);
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }

    if (fatalError != null) {
      final error = fatalError;
      if (error is AsrException) throw error;
      throw AsrException('转写失败：$error', kind: AsrErrorKind.server);
    }
    token.throwIfCanceled();
    if (results.isEmpty) {
      throw const AsrException(
        '未识别到语音内容，请确认音轨包含人声',
        kind: AsrErrorKind.badResponse,
      );
    }
    final cues = buildCues(results);
    if (cues.isEmpty) {
      throw const AsrException(
        '未识别到语音内容，请确认音轨包含人声',
        kind: AsrErrorKind.badResponse,
      );
    }
    final document = SubtitleDocument(
      cues: SubtitleAssembler.merge(cues),
      format: SubtitleFormat.lrc,
      title: track.title,
      sourceLabel: 'ASR 生成',
    );
    var saved = false;
    if (services.settings.asrAutoSave) {
      try {
        await services.lyricCache.write(
          work.id,
          track.key,
          document,
          asr: true,
        );
        saved = true;
      } catch (_) {}
    }
    stopwatch.stop();
    report(
      1,
      saved ? '转写完成，已保存歌词' : '转写完成',
      chunkIndex: chunkCount,
      chunkCount: chunkCount,
    );
    return AsrResult(
      document: document,
      chunkCount: chunkCount,
      saved: saved,
      audioPath: audio.path,
      elapsed: stopwatch.elapsed,
    );
  }

  /// 把各分段结果平移回全局时间轴（未合并、未排序）。
  static List<SubtitleCue> buildCues(List<AsrChunkTranscript> parts) {
    final cues = <SubtitleCue>[];
    for (final part in parts) {
      final offsetMs = part.chunk.timeOffset.inMilliseconds;
      final segments = part.transcript.segments;
      if (segments.isEmpty) {
        final text = part.transcript.text.trim().replaceAll(
          RegExp(r'\s+'),
          ' ',
        );
        if (text.isEmpty) continue;
        final spanMs = part.chunk.timeSpan.inMilliseconds > 0
            ? part.chunk.timeSpan.inMilliseconds
            : math.max(4000, math.min(60000, text.length * 120));
        cues.add(
          SubtitleCue(
            start: Duration(milliseconds: offsetMs),
            end: Duration(milliseconds: offsetMs + spanMs),
            text: text,
          ),
        );
        continue;
      }
      for (final segment in segments) {
        final text = segment.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.isEmpty) continue;
        final startMs = offsetMs + (segment.start * 1000).round();
        var endMs = offsetMs + (segment.end * 1000).round();
        if (endMs <= startMs) endMs = startMs + 500;
        cues.add(
          SubtitleCue(
            start: Duration(milliseconds: math.max(0, startMs)),
            end: Duration(milliseconds: math.max(0, endMs)),
            text: text,
          ),
        );
      }
    }
    cues.sort();
    return cues;
  }

  // ---------------------------------------------------------------------------
  // 内部工具
  // ---------------------------------------------------------------------------

  static Future<void> _guardWorker(Future<void> Function() worker) async {
    try {
      await worker();
    } catch (_) {
      // 单个 worker 的异常已在内部处理，这里兜底避免 Future.wait 抛错。
    }
  }

  /// 从源文件截取一段到临时文件。
  static Future<void> _extractChunk(
    File source,
    AsrChunk chunk,
    File target,
  ) async {
    await target.parent.create(recursive: true);
    RandomAccessFile? reader;
    IOSink? sink;
    try {
      reader = await source.open();
      sink = target.openWrite();
      await reader.setPosition(chunk.byteStart);
      var remaining = chunk.byteLength;
      const bufferSize = 1024 * 1024;
      while (remaining > 0) {
        final size = math.min(bufferSize, remaining);
        final bytes = await reader.read(size);
        if (bytes.isEmpty) break;
        sink.add(bytes);
        remaining -= bytes.length;
      }
      await sink.flush();
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        await reader?.close();
      } catch (_) {}
    }
  }

  Future<Directory> _asrTempDir() async {
    Directory base;
    try {
      base = Directory('${AppPaths.tmp.path}${Platform.pathSeparator}asr');
    } catch (_) {
      throw const AsrException(
        '本地目录尚未初始化，无法缓存音频',
        kind: AsrErrorKind.notConfigured,
      );
    }
    if (!await base.exists()) {
      await base.create(recursive: true);
    }
    return base;
  }

  Future<Directory> _createChunkTempDir(int workId, String trackKey) async {
    final base = await _asrTempDir();
    final dir = Directory(
      '${base.path}${Platform.pathSeparator}'
      'task_${workId}_${sanitizeFileName(trackKey)}_'
      '${DateTime.now().millisecondsSinceEpoch}',
    );
    await dir.create(recursive: true);
    return dir;
  }

  String _audioUrl(PlayableTrack track) {
    final candidates = <String?>[
      track.url,
      track.lowQualityUrl,
      track.audio.mediaDownloadUrl,
    ];
    for (final candidate in candidates) {
      if (candidate != null && candidate.trim().isNotEmpty) {
        return services.api.resolveMediaUrl(candidate.trim());
      }
    }
    final hash = track.audio.hash;
    if (hash != null && hash.contains('/')) {
      return services.api.resolveMediaUrl(
        '${services.api.origin}/api/media/stream/$hash',
      );
    }
    return '';
  }

  String _audioExtension(PlayableTrack track) {
    final extension = fileExtension(
      track.rawTitle,
      fallback: fileExtension(track.url, fallback: '.mp3'),
    );
    return extension.isEmpty ? '.mp3' : extension;
  }

  static String _dioMessage(DioException error) {
    final message = error.message?.trim() ?? '';
    if (message.isNotEmpty) return message;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return '连接超时';
      case DioExceptionType.sendTimeout:
        return '上传超时';
      case DioExceptionType.receiveTimeout:
        return '接收超时';
      case DioExceptionType.transformTimeout:
        return '处理超时';
      case DioExceptionType.badCertificate:
        return '证书校验失败';
      case DioExceptionType.cancel:
        return '已取消';
      case DioExceptionType.connectionError:
        return '网络连接失败';
      case DioExceptionType.badResponse:
        return '服务器返回 ${error.response?.statusCode ?? 0}';
      case DioExceptionType.unknown:
        return '未知网络错误';
    }
  }
}
