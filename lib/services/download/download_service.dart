import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../app_services.dart';
import '../../core/storage/local_store.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/download.dart';
import 'disk_space.dart';
import 'download_utils.dart';
import 'network_status.dart';

/// 下载任务的附加信息。
///
/// `DownloadTask` 模型只包含传输所需字段；原始文件名、字幕地址等信息由
/// 状态层连同任务一起持久化（见 `DownloadsState`）。
class DownloadExtras {
  const DownloadExtras({
    this.rawTitle = '',
    this.subtitleUrl,
    this.subtitlePath,
    this.includeSubtitle = true,
    this.index = 0,
    this.groupPath = '',
  });

  /// 原始文件名（含扩展名），用于离线重建曲目树。
  final String rawTitle;
  final String? subtitleUrl;
  final String? subtitlePath;
  final bool includeSubtitle;
  final int index;
  final String groupPath;

  DownloadExtras copyWith({
    String? rawTitle,
    String? subtitleUrl,
    String? subtitlePath,
    bool? includeSubtitle,
    int? index,
    String? groupPath,
  }) => DownloadExtras(
    rawTitle: rawTitle ?? this.rawTitle,
    subtitleUrl: subtitleUrl ?? this.subtitleUrl,
    subtitlePath: subtitlePath ?? this.subtitlePath,
    includeSubtitle: includeSubtitle ?? this.includeSubtitle,
    index: index ?? this.index,
    groupPath: groupPath ?? this.groupPath,
  );

  Map<String, dynamic> toJson() => {
    'rawTitle': rawTitle,
    if (subtitleUrl != null) 'subtitleUrl': subtitleUrl,
    if (subtitlePath != null) 'subtitlePath': subtitlePath,
    'includeSubtitle': includeSubtitle,
    'index': index,
    'groupPath': groupPath,
  };

  factory DownloadExtras.fromJson(Map<String, dynamic> json) => DownloadExtras(
    rawTitle: (json['rawTitle'] ?? '').toString(),
    subtitleUrl: json['subtitleUrl']?.toString(),
    subtitlePath: json['subtitlePath']?.toString(),
    includeSubtitle: json['includeSubtitle'] != false,
    index: int.tryParse('${json['index']}') ?? 0,
    groupPath: (json['groupPath'] ?? '').toString(),
  );
}

typedef DownloadTaskCallback = void Function(DownloadTask task);

/// 流式下载引擎：队列调度、并发限制、Range 断点续传、暂停/恢复/取消/重试、
/// 进度节流回调、速度统计与字幕随音频下载。
///
/// 引擎只负责“把文件下到 localPath”，队列持久化、manifest 维护与 UI 通知
/// 由 `DownloadsState` 完成。
class DownloadEngine {
  DownloadEngine(
    this.services, {
    required this.onTaskChanged,
    required this.onTaskFinished,
  });

  final AppServices services;
  final DownloadTaskCallback onTaskChanged;
  final DownloadTaskCallback onTaskFinished;

  /// 进度回调间隔（节流），毫秒。
  static const int progressIntervalMs = 250;

  /// 单任务自动重试次数上限（首次尝试之外的次数）。
  static const int maxRetries = 3;

  /// 指数退避间隔：第 1/2/3 次重试分别等待 2s / 4s / 8s。
  static const List<Duration> retryDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
  ];

  /// 测试用退避覆盖，避免单测真实阻塞数秒；生产代码不得设置。
  @visibleForTesting
  static List<Duration>? debugRetryDelays;

  /// 兼容旧命名（等于 [maxRetries]）。
  static const int maxAttempts = maxRetries;

  final List<DownloadTask> _tasks = <DownloadTask>[];
  final Map<String, _DownloadRuntime> _runtimes = <String, _DownloadRuntime>{};
  bool _disposed = false;

  bool get isDisposed => _disposed;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  /// 正在运行（含即将启动）的任务数。
  int get activeCount => _runtimes.values.where((r) => r.isRunning).length;

  bool get hasActive => activeCount > 0;

  int get downloadingCount => _runtimes.values
      .where((r) => r.task.status == DownloadStatus.downloading)
      .length;

  /// 当前所有任务的总速度（字节/秒）。
  double get totalSpeed => _runtimes.values
      .where((r) => r.task.status == DownloadStatus.downloading)
      .fold(0.0, (sum, r) => sum + r.speed);

  DownloadTask? taskById(String id) {
    for (final task in _tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  DownloadTask? taskForTrack(String trackKey) {
    for (var i = _tasks.length - 1; i >= 0; i--) {
      if (_tasks[i].trackKey == trackKey) return _tasks[i];
    }
    return null;
  }

  /// 同一曲目的“未结束”任务（排队/下载/暂停/失败），用于入队去重。
  DownloadTask? activeTaskForTrack(String trackKey) {
    for (var i = _tasks.length - 1; i >= 0; i--) {
      final task = _tasks[i];
      if (task.trackKey != trackKey) continue;
      if (!task.status.isFinished) return task;
    }
    return null;
  }

  bool hasTrack(String trackKey) => taskForTrack(trackKey) != null;

  /// 加入任务。`queued` 任务会立即排队；`paused` / `failed` / `completed`
  /// 保持原状态（用于启动时恢复队列与已完成记录）。
  ///
  /// [autoStart] 为 false 时只登记任务、不触发调度（恢复历史记录用）。
  void enqueue(
    DownloadTask task, {
    String? subtitleUrl,
    String? subtitlePath,
    bool includeSubtitle = true,
    bool autoStart = true,
  }) {
    if (_disposed) return;
    if (_runtimes.containsKey(task.id)) return;
    final keepStatus =
        task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.failed ||
        task.status == DownloadStatus.completed;
    final normalized = keepStatus
        ? task.copyWith(
            error: task.status == DownloadStatus.failed ? task.error : '',
            speedBytesPerSecond: 0,
          )
        : task.copyWith(
            status: DownloadStatus.queued,
            error: '',
            speedBytesPerSecond: 0,
          );
    final runtime = _DownloadRuntime(
      task: normalized,
      subtitleUrl: subtitleUrl,
      subtitlePath: subtitlePath,
      includeSubtitle: includeSubtitle,
    );
    _runtimes[task.id] = runtime;
    _tasks.add(runtime.task);
    onTaskChanged(runtime.task);
    if (autoStart) _pump();
  }

  /// 设置变化（如并发数调整）后重新调度排队任务。
  void pump() => _pump();

  void pause(String id) {
    final runtime = _runtimes[id];
    if (runtime == null) return;
    final status = runtime.task.status;
    if (status == DownloadStatus.downloading) {
      runtime.pauseRequested = true;
      runtime.cancelToken?.cancel('pause');
      return;
    }
    if (status == DownloadStatus.queued) {
      _setTask(
        runtime,
        runtime.task.copyWith(
          status: DownloadStatus.paused,
          error: '',
          speedBytesPerSecond: 0,
        ),
      );
    }
  }

  void resume(String id) {
    final runtime = _runtimes[id];
    if (runtime == null) return;
    if (runtime.task.status != DownloadStatus.paused) return;
    runtime.pauseRequested = false;
    runtime.cancelRequested = false;
    runtime.removeWhenFinished = false;
    runtime.attempt = 0;
    _setTask(
      runtime,
      runtime.task.copyWith(
        status: DownloadStatus.queued,
        error: '',
        speedBytesPerSecond: 0,
      ),
    );
    _pump();
  }

  void cancel(String id) {
    final runtime = _runtimes[id];
    if (runtime == null) return;
    if (runtime.task.status.isFinished) return;
    runtime.cancelRequested = true;
    runtime.cancelToken?.cancel('cancel');
    if (runtime.task.status == DownloadStatus.queued) {
      unawaited(_markCanceled(runtime));
    }
  }

  /// 取消任务并在结束后移除任务记录（同时删除 `.part` 临时文件）。
  void cancelAndRemove(String id) {
    final runtime = _runtimes[id];
    if (runtime == null) return;
    if (runtime.task.status.isFinished) {
      _removeIds(<String>[id]);
      return;
    }
    runtime.removeWhenFinished = true;
    cancel(id);
  }

  void retry(String id) {
    final runtime = _runtimes[id];
    if (runtime == null) return;
    final status = runtime.task.status;
    if (status != DownloadStatus.failed && status != DownloadStatus.canceled) {
      return;
    }
    runtime.pauseRequested = false;
    runtime.cancelRequested = false;
    runtime.attempt = 0;
    _setTask(
      runtime,
      runtime.task.copyWith(
        status: DownloadStatus.queued,
        error: '',
        speedBytesPerSecond: 0,
      ),
    );
    _pump();
  }

  void pauseAll() {
    for (final runtime in _runtimes.values.toList()) {
      final status = runtime.task.status;
      if (status == DownloadStatus.downloading ||
          status == DownloadStatus.queued) {
        pause(runtime.task.id);
      }
    }
  }

  /// 恢复全部暂停的任务（失败任务请用 [retryAllFailed]）。
  void resumeAll() {
    for (final runtime in _runtimes.values.toList()) {
      if (runtime.task.status == DownloadStatus.paused) {
        resume(runtime.task.id);
      }
    }
  }

  /// 重试全部失败的任务。
  void retryAllFailed() {
    for (final runtime in _runtimes.values.toList()) {
      if (runtime.task.status == DownloadStatus.failed) {
        retry(runtime.task.id);
      }
    }
  }

  /// 移除全部已完成/失败/取消的任务记录（不会删除已下载的文件）。
  void removeFinished({bool includeFailed = true}) {
    final ids = <String>[];
    for (final entry in _runtimes.entries) {
      final status = entry.value.task.status;
      if (status == DownloadStatus.completed ||
          (includeFailed &&
              (status == DownloadStatus.failed ||
                  status == DownloadStatus.canceled))) {
        ids.add(entry.key);
      }
    }
    _removeIds(ids);
  }

  /// 移除满足条件的任务记录（不会删除已下载的文件）。
  void removeWhere(bool Function(DownloadTask task) test) {
    final ids = <String>[];
    for (final entry in _runtimes.entries) {
      if (test(entry.value.task)) ids.add(entry.key);
    }
    _removeIds(ids);
  }

  void _removeIds(Iterable<String> ids) {
    final set = ids.toSet();
    for (final id in set) {
      final runtime = _runtimes.remove(id);
      if (runtime != null) {
        // 让仍在运行的传输循环不再回写任务（避免被移除后又“复活”）。
        runtime.abandoned = true;
        runtime.cancelToken?.cancel('remove');
        // 失败任务被用户清除记录后，`.part` 不再有入口清理，这里顺手删掉。
        if (runtime.task.status == DownloadStatus.failed) {
          unawaited(_deletePart(runtime.task.localPath));
        }
      }
    }
    _tasks.removeWhere((task) => set.contains(task.id));
  }

  /// 取消全部任务并清空列表（不删除已下载的音频文件，仅清理 `.part`）。
  void clear() {
    for (final runtime in _runtimes.values.toList()) {
      runtime.abandoned = true;
      runtime.cancelRequested = true;
      runtime.cancelToken?.cancel('clear');
      unawaited(_deletePart(runtime.task.localPath));
    }
    _runtimes.clear();
    _tasks.clear();
  }

  void dispose() {
    _disposed = true;
    for (final runtime in _runtimes.values) {
      runtime.abandoned = true;
      runtime.cancelToken?.cancel('dispose');
    }
    _runtimes.clear();
    _tasks.clear();
  }

  Future<void> _deletePart(String localPath) async {
    try {
      final part = File('$localPath.part');
      if (await part.exists()) await part.delete();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 调度与执行
  // ---------------------------------------------------------------------------

  int get _maxConcurrent {
    var value = services.settings.maxConcurrentDownloads;
    if (value < 1) value = 1;
    if (value > 6) value = 6;
    return value;
  }

  void _pump() {
    if (_disposed) return;
    final max = _maxConcurrent;
    while (activeCount < max) {
      _DownloadRuntime? next;
      for (final runtime in _runtimes.values) {
        if (runtime.starting) continue;
        if (runtime.task.status == DownloadStatus.queued) {
          next = runtime;
          break;
        }
      }
      if (next == null) break;
      next.starting = true;
      unawaited(_run(next));
    }
  }

  Future<void> _run(_DownloadRuntime runtime) async {
    if (_disposed) {
      runtime.starting = false;
      return;
    }
    runtime.starting = true;
    try {
      runtime.pauseRequested = false;
      runtime.cancelRequested = false;
      runtime.attempt = 0;
      _setTask(
        runtime,
        runtime.task.copyWith(
          status: DownloadStatus.downloading,
          error: '',
          speedBytesPerSecond: 0,
        ),
      );
      // 开始前检查磁盘剩余空间（探测不到时跳过，写入阶段还有 ENOSPC 兜底）。
      final networkError = await _checkNetwork();
      if (networkError != null) {
        _markFailed(runtime, networkError);
        return;
      }
      final spaceError = await _checkDiskSpace(runtime);
      if (spaceError != null) {
        _markFailed(runtime, spaceError);
        return;
      }
      final quotaError = await _checkDownloadQuota(runtime);
      if (quotaError != null) {
        _markFailed(runtime, quotaError);
        return;
      }
      while (true) {
        if (_disposed) return;
        if (runtime.abandoned) return;
        if (runtime.cancelRequested) {
          await _markCanceled(runtime);
          return;
        }
        if (runtime.pauseRequested) {
          _markPaused(runtime);
          return;
        }
        // 进入新的尝试前清掉上一次的「N 秒后自动重试」提示。
        if ((runtime.task.error ?? '').isNotEmpty) {
          runtime.task = runtime.task.copyWith(error: '');
          _emit(runtime, force: true);
        }
        try {
          await _transfer(runtime);
          await _finalize(runtime);
          return;
        } on _PauseSignal {
          _markPaused(runtime);
          return;
        } on _CancelSignal {
          await _markCanceled(runtime);
          return;
        } on _TransferError catch (error) {
          if (runtime.abandoned) return;
          if (runtime.cancelRequested) {
            await _markCanceled(runtime);
            return;
          }
          if (runtime.pauseRequested) {
            _markPaused(runtime);
            return;
          }
          runtime.attempt += 1;
          if (!error.retryable || runtime.attempt > maxRetries) {
            _markFailed(runtime, error.message);
            return;
          }
          final delays = debugRetryDelays ?? retryDelays;
          final delay = delays[runtime.attempt - 1];
          _setTask(
            runtime,
            runtime.task.copyWith(
              error:
                  '${error.message}，${delay.inSeconds} 秒后自动重试'
                  '（第 ${runtime.attempt}/$maxRetries 次）',
              speedBytesPerSecond: 0,
            ),
          );
          await Future<void>.delayed(delay);
        } catch (error) {
          if (runtime.abandoned) return;
          _markFailed(runtime, '下载失败：${_describeError(error)}');
          return;
        }
      }
    } finally {
      runtime.starting = false;
      if (!_disposed) _pump();
    }
  }

  /// 下载前空间预检；返回错误文案或 null（空间充足/无法探测）。
  Future<String?> _checkDiskSpace(_DownloadRuntime runtime) async {
    final total = runtime.task.totalBytes;
    if (total <= 0) return null;
    var received = runtime.task.receivedBytes;
    try {
      final part = File('${runtime.task.localPath}.part');
      if (await part.exists()) received = await part.length();
    } catch (_) {}
    final remaining = total - received;
    if (remaining <= 0) return null;
    // 预留 8MB 余量，避免刚好写满磁盘。
    final required = remaining + 8 * 1024 * 1024;
    final free = await DiskSpaceProbe.freeBytes(runtime.task.localPath);
    return DiskSpaceProbe.insufficientMessage(
      requiredBytes: required,
      freeBytes: free,
    );
  }

  /// 「仅 Wi-Fi 下载」预检；未开启时直接通过。
  Future<String?> _checkNetwork() async {
    if (!services.settings.wifiOnlyDownloads) return null;
    final wifi = await NetworkStatusProbe.isWifi();
    if (wifi) return null;
    return '仅 Wi-Fi 下载已开启：当前不是 Wi-Fi / 以太网，下载已停止。'
        '连接 Wi-Fi 后点“重试”继续。';
  }

  /// 下载配额预检：0 表示不限制；超出配额时给用户可操作的中文提示。
  Future<String?> _checkDownloadQuota(_DownloadRuntime runtime) async {
    final limitMb = services.settings.downloadLimitMb;
    if (limitMb <= 0) return null;
    final total = runtime.task.totalBytes;
    if (total <= 0) return null;
    var received = runtime.task.receivedBytes;
    try {
      final part = File('${runtime.task.localPath}.part');
      if (await part.exists()) received = await part.length();
    } catch (_) {}
    final remaining = total - received;
    if (remaining <= 0) return null;
    int used;
    try {
      used = await AppPaths.directorySize(AppPaths.downloads);
    } catch (_) {
      return null;
    }
    final limitBytes = limitMb * 1024 * 1024;
    if (used + remaining <= limitBytes) return null;
    return '已达到下载配额（$limitMb MB）：当前已用 '
        '${FormatUtils.bytes(used)}，本次还需要 '
        '${FormatUtils.bytes(remaining)}。可在下载设置中调整配额或清理旧下载。';
  }

  /// 执行一次传输（支持断点续传）；成功时 .part 文件已完整落盘。
  Future<void> _transfer(_DownloadRuntime runtime) async {
    if (runtime.pauseRequested) throw const _PauseSignal();
    if (runtime.cancelRequested) throw const _CancelSignal();

    final target = File(runtime.task.localPath);
    final part = File('${runtime.task.localPath}.part');
    try {
      await target.parent.create(recursive: true);
    } catch (error) {
      if (isNoSpaceError(error)) {
        throw const _TransferError(
          '磁盘空间不足，无法创建下载文件。请清理空间后重试。',
          retryable: false,
        );
      }
      throw _TransferError(
        '创建下载目录失败：${_describeError(error)}',
        retryable: false,
      );
    }

    // 已存在完整文件：直接视为完成（常用于重启后的恢复）。
    if (await target.exists()) {
      final length = await target.length();
      if (length > 0 &&
          (runtime.task.totalBytes <= 0 || length >= runtime.task.totalBytes)) {
        runtime.task = runtime.task.copyWith(
          totalBytes: length,
          receivedBytes: length,
        );
        return;
      }
      try {
        await target.delete();
      } catch (_) {}
    }

    var received = 0;
    try {
      if (await part.exists()) received = await part.length();
    } catch (_) {}
    // `.part` 已达到/超过声明长度：直接收尾（避免无意义的 Range 416）。
    if (runtime.task.totalBytes > 0 && received >= runtime.task.totalBytes) {
      try {
        if (await target.exists()) await target.delete();
        await part.rename(target.path);
        final length = await target.length();
        runtime.task = runtime.task.copyWith(
          totalBytes: length,
          receivedBytes: length,
        );
        return;
      } catch (_) {
        // 收尾失败则删除异常 .part，从头下载。
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
        received = 0;
      }
    }

    final url = services.api.resolveMediaUrl(runtime.task.url);
    if (url.isEmpty) {
      throw const _TransferError('下载地址为空', retryable: false);
    }
    final headers = <String, String>{...services.api.authHeadersFor(url)};
    if (received > 0) {
      headers['Range'] = 'bytes=$received-';
    }
    final cancelToken = CancelToken();
    runtime.cancelToken = cancelToken;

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
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      runtime.cancelToken = null;
      if (error.type == DioExceptionType.cancel &&
          (runtime.pauseRequested || runtime.cancelRequested)) {
        if (runtime.cancelRequested) throw const _CancelSignal();
        throw const _PauseSignal();
      }
      throw _TransferError(
        _describeDioError(error),
        retryable: _isRetryableDioError(error),
      );
    }

    final status = response.statusCode ?? 0;
    if (status == 416) {
      runtime.cancelToken = null;
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      throw const _TransferError('断点数据已失效，将重新下载', retryable: true);
    }
    final body = response.data;
    if (body == null) {
      runtime.cancelToken = null;
      throw const _TransferError('下载响应为空', retryable: true);
    }

    // 续传一致性校验：206 必须返回我们从 `received` 开始的数据，否则
    // 直接 append 会静默损坏文件。服务端不返回 Content-Range 时同样不可信。
    if (status == 206 && received > 0) {
      final contentRange = parseContentRange(
        response.headers.value('content-range'),
      );
      if (!isResumeRangeValid(received, contentRange)) {
        runtime.cancelToken = null;
        if (contentRange?.start == 0) {
          // 服务端忽略了 Range 但返回 206：丢弃本地偏移，按全量重新写入。
          received = 0;
        } else {
          try {
            if (await part.exists()) await part.delete();
          } catch (_) {}
          throw const _TransferError('断点位置不一致，已清理缓存并重新下载', retryable: true);
        }
      }
    }

    final partial = status == 206 && received > 0;
    if (!partial) received = 0;
    final startOffset = received;
    final responseLength = int.tryParse(
      response.headers.value(Headers.contentLengthHeader) ?? '',
    );
    final total = _resolveTotalBytes(
      runtime.task.totalBytes,
      response.headers,
      received,
    );
    runtime.task = runtime.task.copyWith(
      totalBytes: total,
      receivedBytes: received,
    );
    _emit(runtime, force: true);

    final sink = part.openWrite(
      mode: partial && received > 0 ? FileMode.append : FileMode.write,
    );
    var bytes = received;
    var lastEmitMs = 0;
    try {
      await for (final chunk in body.stream) {
        if (runtime.cancelRequested || runtime.pauseRequested) break;
        sink.add(chunk);
        bytes += chunk.length;
        runtime.task = runtime.task.copyWith(receivedBytes: bytes);
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastEmitMs >= progressIntervalMs) {
          lastEmitMs = now;
          _emit(runtime);
        }
      }
    } on DioException catch (error) {
      if (runtime.cancelRequested) throw const _CancelSignal();
      if (runtime.pauseRequested) throw const _PauseSignal();
      throw _TransferError(
        _describeDioError(error),
        retryable: _isRetryableDioError(error),
      );
    } catch (error) {
      if (runtime.cancelRequested) throw const _CancelSignal();
      if (runtime.pauseRequested) throw const _PauseSignal();
      if (isNoSpaceError(error)) {
        throw const _TransferError('磁盘空间不足，下载已停止。请清理空间后重试。', retryable: false);
      }
      throw _TransferError('写入文件失败：${_describeError(error)}', retryable: true);
    } finally {
      try {
        await sink.flush();
      } catch (_) {}
      try {
        await sink.close();
      } catch (_) {}
    }

    runtime.cancelToken = null;
    if (runtime.cancelRequested) throw const _CancelSignal();
    if (runtime.pauseRequested) throw const _PauseSignal();

    // 响应长度校验：声明了 Content-Length 时，本次实际接收字节必须一致。
    if (responseLength != null &&
        responseLength > 0 &&
        bytes - startOffset != responseLength) {
      throw _TransferError(
        '接收数据不完整（${bytes - startOffset}/$responseLength 字节）',
        retryable: true,
      );
    }

    var partLength = bytes;
    try {
      partLength = await part.length();
    } catch (_) {}
    if (partLength < bytes) {
      throw const _TransferError('数据写入不完整', retryable: true);
    }
    if (runtime.task.totalBytes > 0 && partLength < runtime.task.totalBytes) {
      throw _TransferError(
        '连接中断（已下载 ${FormatUtils.bytes(partLength)}）',
        retryable: true,
      );
    }
    runtime.task = runtime.task.copyWith(
      receivedBytes: partLength,
      totalBytes: runtime.task.totalBytes > 0
          ? runtime.task.totalBytes
          : partLength,
    );
    _emit(runtime, force: true);
  }

  /// 落盘完成：重命名 .part、下载字幕、标记完成。
  Future<void> _finalize(_DownloadRuntime runtime) async {
    final target = File(runtime.task.localPath);
    final part = File('${runtime.task.localPath}.part');
    // 先校验 .part 长度不小于声明总长度，再改名（异常时保留 .part 供下次续传）。
    if (await part.exists()) {
      var partLength = 0;
      try {
        partLength = await part.length();
      } catch (_) {}
      final expected = runtime.task.totalBytes;
      if (expected > 0 && partLength < expected) {
        throw _TransferError(
          '文件大小校验失败（期望 ${FormatUtils.bytes(expected)}，'
          '实际 ${FormatUtils.bytes(partLength)}）',
          retryable: true,
        );
      }
      if (partLength <= 0) {
        try {
          await part.delete();
        } catch (_) {}
        throw const _TransferError('下载到的文件为空', retryable: false);
      }
      // 服务端实际大小与提示大小可能不同（例如换用了低码率地址），以落盘为准。
      runtime.task = runtime.task.copyWith(
        totalBytes: partLength,
        receivedBytes: partLength,
      );
    }
    try {
      if (await part.exists()) {
        if (await target.exists()) {
          try {
            await target.delete();
          } catch (_) {}
        }
        await part.rename(target.path);
      }
    } catch (error) {
      if (isNoSpaceError(error)) {
        throw const _TransferError('磁盘空间不足，保存文件失败。请清理空间后重试。', retryable: false);
      }
      throw _TransferError('保存文件失败：${_describeError(error)}', retryable: true);
    }
    if (!await target.exists()) {
      throw const _TransferError('下载完成但文件不存在', retryable: false);
    }
    final size = await target.length();
    if (size <= 0) {
      try {
        await target.delete();
      } catch (_) {}
      throw const _TransferError('下载到的文件为空', retryable: false);
    }
    if (runtime.task.totalBytes > 0 && size != runtime.task.totalBytes) {
      // 落盘后再次校验，异常时标记失败（目标文件保留，便于用户排查）。
      throw _TransferError(
        '文件大小校验失败（期望 ${FormatUtils.bytes(runtime.task.totalBytes)}，'
        '实际 ${FormatUtils.bytes(size)}）',
        retryable: false,
      );
    }
    if (runtime.includeSubtitle &&
        (runtime.subtitleUrl?.isNotEmpty ?? false) &&
        (runtime.subtitlePath?.isNotEmpty ?? false)) {
      await _downloadSubtitle(runtime);
    }
    _setTask(
      runtime,
      runtime.task.copyWith(
        status: DownloadStatus.completed,
        totalBytes: size,
        receivedBytes: size,
        error: '',
        speedBytesPerSecond: 0,
      ),
      finished: true,
    );
  }

  /// 下载字幕到与音频相同的目录（失败不影响音频下载）。
  Future<void> _downloadSubtitle(_DownloadRuntime runtime) async {
    final path = runtime.subtitlePath;
    final url = runtime.subtitleUrl;
    if (path == null || path.isEmpty || url == null || url.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists() && await file.length() > 0) return;
      final text = await services.api.fetchText(url);
      if (text.trim().isEmpty) return;
      await file.parent.create(recursive: true);
      await file.writeAsString(text, flush: true);
    } catch (_) {
      // 忽略字幕错误
    }
  }

  int _resolveTotalBytes(int hint, Headers headers, int receivedOffset) {
    final range = parseContentRange(headers.value('content-range'));
    if (range?.hasTotal ?? false) return range!.total!;
    final length = int.tryParse(
      headers.value(Headers.contentLengthHeader) ?? '',
    );
    if (length != null && length > 0) return receivedOffset + length;
    return hint > 0 ? hint : 0;
  }

  // ---------------------------------------------------------------------------
  // 状态更新
  // ---------------------------------------------------------------------------

  void _setTask(
    _DownloadRuntime runtime,
    DownloadTask task, {
    bool finished = false,
  }) {
    if (runtime.abandoned) return;
    runtime.task = task;
    final index = _tasks.indexWhere((item) => item.id == task.id);
    if (index >= 0) {
      _tasks[index] = task;
    } else {
      _tasks.add(task);
    }
    runtime.lastEmitMs = 0;
    runtime.lastSpeedBytes = task.receivedBytes;
    runtime.lastSpeedMs = DateTime.now().millisecondsSinceEpoch;
    onTaskChanged(task);
    if (finished) onTaskFinished(task);
  }

  void _emit(
    _DownloadRuntime runtime, {
    bool force = false,
    bool finished = false,
  }) {
    if (runtime.abandoned) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - runtime.lastEmitMs < progressIntervalMs) return;
    final elapsed = now - runtime.lastSpeedMs;
    if (elapsed >= 200) {
      final delta = runtime.task.receivedBytes - runtime.lastSpeedBytes;
      final instant = delta <= 0 ? 0.0 : delta * 1000 / elapsed;
      runtime.speed = smoothSpeed(runtime.speed, instant);
      runtime.lastSpeedBytes = runtime.task.receivedBytes;
      runtime.lastSpeedMs = now;
    }
    final task = runtime.task.copyWith(
      speedBytesPerSecond: runtime.speed <= 0 ? 0 : runtime.speed,
    );
    runtime.task = task;
    runtime.lastEmitMs = now;
    final index = _tasks.indexWhere((item) => item.id == task.id);
    if (index >= 0) {
      _tasks[index] = task;
    }
    onTaskChanged(task);
    if (finished) onTaskFinished(task);
  }

  void _markPaused(_DownloadRuntime runtime) {
    runtime.cancelToken = null;
    runtime.pauseRequested = false;
    _setTask(
      runtime,
      runtime.task.copyWith(
        status: DownloadStatus.paused,
        error: '',
        speedBytesPerSecond: 0,
      ),
    );
  }

  Future<void> _markCanceled(_DownloadRuntime runtime) async {
    runtime.cancelToken = null;
    runtime.cancelRequested = false;
    runtime.pauseRequested = false;
    // 取消时清理临时文件。
    await _deletePart(runtime.task.localPath);
    _setTask(
      runtime,
      runtime.task.copyWith(
        status: DownloadStatus.canceled,
        error: '',
        speedBytesPerSecond: 0,
      ),
      finished: true,
    );
    if (runtime.removeWhenFinished) {
      _removeIds(<String>[runtime.task.id]);
    }
  }

  void _markFailed(_DownloadRuntime runtime, String message) {
    runtime.cancelToken = null;
    _setTask(
      runtime,
      runtime.task.copyWith(
        status: DownloadStatus.failed,
        error: message,
        speedBytesPerSecond: 0,
      ),
      finished: true,
    );
  }
}

/// 下载异常信号。
class _TransferError implements Exception {
  const _TransferError(this.message, {this.retryable = true});

  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

class _PauseSignal implements Exception {
  const _PauseSignal();
}

class _CancelSignal implements Exception {
  const _CancelSignal();
}

class _DownloadRuntime {
  _DownloadRuntime({
    required this.task,
    this.subtitleUrl,
    this.subtitlePath,
    this.includeSubtitle = true,
  }) : lastSpeedBytes = task.receivedBytes {
    lastSpeedMs = DateTime.now().millisecondsSinceEpoch;
  }

  DownloadTask task;
  final String? subtitleUrl;
  final String? subtitlePath;
  final bool includeSubtitle;

  bool starting = false;
  bool pauseRequested = false;
  bool cancelRequested = false;

  /// 取消结束后是否移除任务记录（用户点「取消」时）。
  bool removeWhenFinished = false;

  /// 任务记录已被移除（清空/删除作品），运行循环不应再回写状态。
  bool abandoned = false;

  int attempt = 0;
  CancelToken? cancelToken;
  double speed = 0;
  int lastEmitMs = 0;
  int lastSpeedMs = 0;
  int lastSpeedBytes = 0;

  bool get isRunning => starting || task.status == DownloadStatus.downloading;
}

String _describeDioError(DioException error) {
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
      return '连接服务器超时';
    case DioExceptionType.sendTimeout:
      return '发送请求超时';
    case DioExceptionType.receiveTimeout:
      return '接收数据超时';
    case DioExceptionType.transformTimeout:
      return '数据处理超时';
    case DioExceptionType.badCertificate:
      return '服务器证书校验失败';
    case DioExceptionType.cancel:
      return '下载已取消';
    case DioExceptionType.connectionError:
      return '网络连接失败';
    case DioExceptionType.badResponse:
      final code = error.response?.statusCode ?? 0;
      if (code == 401 || code == 403) return '服务器拒绝访问（$code）';
      if (code == 404) return '文件不存在（404）';
      if (code == 408) return '服务器响应超时（408）';
      if (code == 429) return '请求过于频繁（429），请稍后重试';
      if (code >= 500) return '服务器错误（$code）';
      return '下载失败（$code）';
    case DioExceptionType.unknown:
      return error.message?.isNotEmpty == true ? error.message! : '网络错误';
  }
}

bool _isRetryableDioError(DioException error) {
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.connectionError:
    case DioExceptionType.transformTimeout:
    case DioExceptionType.unknown:
      return true;
    case DioExceptionType.badResponse:
      // 只对 5xx 重试；4xx（401/403/404/408/429…）不重试，直接展示错误。
      final code = error.response?.statusCode ?? 0;
      return code >= 500;
    case DioExceptionType.cancel:
    case DioExceptionType.badCertificate:
      return false;
  }
}

String _describeError(Object error) {
  var text = error.toString();
  text = text.replaceFirst(RegExp(r'^(Exception|Error):\s*'), '');
  if (text.length > 160) text = '${text.substring(0, 160)}…';
  return text;
}
