import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../app_services.dart';
import '../core/constants.dart';
import '../core/storage/local_store.dart';
import '../data/models/download.dart';
import '../data/models/track.dart';
import '../data/models/work.dart';
import '../services/cache/cache_manager.dart';
import '../services/download/download_manifest.dart';
import '../services/download/download_service.dart';
import '../services/download/download_utils.dart';

export '../services/cache/cache_manager.dart' show StorageStats;
export '../services/download/download_manifest.dart' show DownloadManifestStore;

/// 下载 / 缓存中心状态。
///
/// 职责：
/// - 维护下载任务列表（委托 [DownloadEngine] 执行）；
/// - 维护“已完成作品”清单（`downloads/<workId>/manifest.json`）；
/// - 队列持久化（[LocalJsonStore] + [StorageKeys.downloadsIndex]）；
/// - 存储统计与缓存清理；
/// - 为离线播放导出 `PlayableTrack` 列表。
class DownloadsState extends ChangeNotifier {
  DownloadsState(this.services) {
    _engine = DownloadEngine(
      services,
      onTaskChanged: _onTaskChanged,
      onTaskFinished: _onTaskFinished,
    );
    _cacheManager = CacheManager(services);
    // 并发数等设置变化后立即重新调度排队任务。
    services.settings.addListener(_onSettingsChanged);
  }

  final AppServices services;
  late final DownloadEngine _engine;
  late final CacheManager _cacheManager;

  final LocalJsonStore _indexStore = LocalJsonStore(StorageKeys.downloadsIndex);
  final Map<int, DownloadedWork> _manifests = <int, DownloadedWork>{};
  final Map<String, DownloadExtras> _extras = <String, DownloadExtras>{};
  final Map<String, DownloadStatus> _lastStatuses = <String, DownloadStatus>{};

  StorageStats _stats = StorageStats.empty;
  bool _initialized = false;
  bool _disposed = false;
  bool _restoring = false;
  Timer? _persistTimer;
  StreamSubscription<List<ConnectivityResult>>? _networkSub;
  int _taskSeq = 0;

  bool get isInitialized => _initialized;

  // ---------------------------------------------------------------------------
  // 任务
  // ---------------------------------------------------------------------------

  List<DownloadTask> get tasks => _engine.tasks;

  /// 排队中 / 下载中的任务（不含暂停、失败、已完成）。
  List<DownloadTask> get activeTasks =>
      _engine.tasks.where((task) => task.status.isActive).toList();

  /// 正在传输的任务。
  List<DownloadTask> get runningTasks => _engine.tasks
      .where((task) => task.status == DownloadStatus.downloading)
      .toList();

  /// “进行中”面板需要展示的任务：排队/下载/暂停/失败。
  List<DownloadTask> get ongoingTasks => _engine.tasks
      .where(
        (task) =>
            task.status == DownloadStatus.queued ||
            task.status == DownloadStatus.downloading ||
            task.status == DownloadStatus.paused ||
            task.status == DownloadStatus.failed,
      )
      .toList();

  int get activeCount => _engine.activeCount;

  bool get hasActiveDownloads => _engine.hasActive;

  bool get hasOngoingTasks => ongoingTasks.isNotEmpty;

  /// 失败任务数（UI 顶部「一键重试」提示用）。
  int get failedCount =>
      tasks.where((task) => task.status == DownloadStatus.failed).length;

  bool get hasFailedTasks => failedCount > 0;

  /// 是否有暂停的任务（UI「全部继续」按钮）。
  bool get hasPausedTasks =>
      tasks.any((task) => task.status == DownloadStatus.paused);

  /// 是否有排队/下载中的任务（UI「全部暂停」按钮）。
  bool get hasRunningTasks => tasks.any(
    (task) =>
        task.status == DownloadStatus.queued ||
        task.status == DownloadStatus.downloading,
  );

  /// 已完成的单曲任务记录数（UI「清除已完成」按钮）。
  int get completedTaskCount =>
      tasks.where((task) => task.status == DownloadStatus.completed).length;

  /// 当前所有下载任务的总速度（字节/秒）。
  double get totalSpeed => _engine.totalSpeed;

  DownloadTask? taskById(String id) => _engine.taskById(id);

  DownloadTask? taskFor(String trackKey) => _engine.taskForTrack(trackKey);

  bool isTrackDownloading(String trackKey) {
    final task = _engine.taskForTrack(trackKey);
    return task != null && task.status.isActive;
  }

  // ---------------------------------------------------------------------------
  // 已完成作品
  // ---------------------------------------------------------------------------

  /// 已下载作品（至少包含一首曲目），按下载时间倒序。
  List<DownloadedWork> get downloadedWorks {
    final works = _manifests.values
        .where((work) => work.tracks.isNotEmpty)
        .toList();
    works.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return works;
  }

  /// 全部清单（含只写了作品快照、还没有曲目完成的作品）。
  List<DownloadedWork> get allManifests {
    final works = _manifests.values.toList();
    works.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return works;
  }

  int get totalBytes =>
      downloadedWorks.fold(0, (sum, work) => sum + work.totalBytes);

  int get downloadedTrackCount =>
      downloadedWorks.fold(0, (sum, work) => sum + work.tracks.length);

  StorageStats get storageStats => _stats;

  /// 任务卡片需要展示封面时的作品快照。
  Work? workSnapshot(int workId) => _manifests[workId]?.work;

  DownloadedWork? downloadedWork(int workId) => _manifests[workId];

  bool isTrackDownloaded(String trackKey) {
    for (final work in _manifests.values) {
      for (final track in work.tracks) {
        if (track.key == trackKey && track.localPath.isNotEmpty) return true;
      }
    }
    return false;
  }

  bool isWorkDownloaded(int workId) {
    final work = _manifests[workId];
    return work != null && work.tracks.isNotEmpty;
  }

  bool isWorkDownloading(int workId) => _engine.tasks.any(
    (task) => task.workId == workId && task.status.isActive,
  );

  /// 作品下载进度（0.0 ~ 1.0）：已入队任务的加权进度。
  double workProgress(int workId) {
    final workTasks = _engine.tasks
        .where((task) => task.workId == workId)
        .toList();
    if (workTasks.isEmpty) return isWorkDownloaded(workId) ? 1 : 0;
    var sum = 0.0;
    for (final task in workTasks) {
      if (task.status == DownloadStatus.completed) {
        sum += 1;
      } else if (task.status != DownloadStatus.canceled) {
        sum += task.progress;
      }
    }
    return (sum / workTasks.length).clamp(0.0, 1.0);
  }

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  /// 启动恢复：校验文件、恢复队列与已完成作品、刷新存储统计。
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    _restoring = true;
    try {
      await _restoreQueue();
      await _scanManifests();
      await _sweepOrphanTempFiles();
      _listenNetwork();
    } finally {
      _restoring = false;
    }
    await _refreshStats();
    _notify();
  }

  /// 重新扫描磁盘（校验文件存在）并刷新存储统计。
  Future<void> refresh() async {
    await _scanManifests();
    await _refreshStats();
    _notify();
  }

  /// 启动时清理没有任务引用的 `.part` 与过期的 manifest `.tmp`。
  ///
  /// 只清理“陈旧”文件（断点 10 分钟、临时清单 30 分钟），避免误删刚写入的传输。
  Future<void> _sweepOrphanTempFiles() async {
    final root = DownloadManifestStore.tryDownloadsRoot();
    if (root == null || !await root.exists()) return;
    final knownParts = <String>{
      for (final task in _engine.tasks) '${task.localPath}.part',
    };
    final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final name = entity.path.split(Platform.pathSeparator).last;
        if (name.endsWith('.part')) {
          if (knownParts.contains(entity.path)) continue;
          try {
            final modified = (await entity.stat()).modified;
            if (modified.isAfter(cutoff)) continue;
          } catch (_) {
            continue;
          }
          try {
            await entity.delete();
            debugPrint('[downloads] 已清理孤立断点: ${entity.path}');
          } catch (_) {}
        } else if (name == '${DownloadManifestStore.manifestFileName}.tmp') {
          // 没有正式清单/备份时保留，避免删掉唯一可用副本。
          final dir = entity.parent.path;
          final separator = Platform.pathSeparator;
          final hasManifest = await File(
            '$dir$separator${DownloadManifestStore.manifestFileName}',
          ).exists();
          final hasBackup = await File(
            '$dir$separator${DownloadManifestStore.manifestFileName}.bak',
          ).exists();
          if (!hasManifest && !hasBackup) continue;
          try {
            final modified = (await entity.stat()).modified;
            if (DateTime.now().difference(modified) <
                const Duration(minutes: 30)) {
              continue;
            }
            await entity.delete();
            debugPrint('[downloads] 已清理过期清单临时文件: ${entity.path}');
          } catch (_) {}
        }
      }
    } catch (error) {
      debugPrint('[downloads] 清理临时文件失败: $error');
    }
  }

  /// 监听网络恢复：仅自动重试“因仅 Wi-Fi 限制而失败”的任务。
  void _listenNetwork() {
    if (_disposed) return;
    try {
      _networkSub = Connectivity().onConnectivityChanged.listen(
        (results) {
          final wifi = results.any(
            (result) =>
                result == ConnectivityResult.wifi ||
                result == ConnectivityResult.ethernet,
          );
          if (wifi) unawaited(retryWifiBlocked());
        },
        onError: (Object error) {
          debugPrint('[downloads] 网络状态监听失败: $error');
        },
      );
    } catch (error) {
      debugPrint('[downloads] 无法监听网络状态: $error');
    }
  }

  /// 重试所有因「仅 Wi-Fi」被停止的任务（网络恢复时自动调用）。
  Future<void> retryWifiBlocked() async {
    if (_disposed) return;
    for (final task in _engine.tasks.toList()) {
      if (task.status != DownloadStatus.failed) continue;
      if (!(task.error?.contains('仅 Wi-Fi') ?? false)) continue;
      _engine.retry(task.id);
    }
  }

  Future<void> _restoreQueue() async {    Map<String, dynamic> data;
    try {
      data = await _indexStore.read();
    } catch (_) {
      return;
    }
    final rawTasks = data['tasks'];
    if (rawTasks is! List) return;
    for (final item in rawTasks) {
      if (_disposed) return;
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final taskJson = map['task'];
      if (taskJson is! Map) continue;
      DownloadTask task;
      try {
        task = DownloadTask.fromJson(Map<String, dynamic>.from(taskJson));
      } catch (_) {
        continue;
      }
      if (task.localPath.isEmpty || task.trackKey.isEmpty || task.workId <= 0) {
        continue;
      }
      final extras = DownloadExtras.fromJson(map);

      // 已完成记录：目标文件仍在且长度匹配才恢复（内容由 manifest 校验）。
      if (task.status == DownloadStatus.completed) {
        var exists = false;
        var length = 0;
        try {
          final target = File(task.localPath);
          exists = await target.exists();
          if (exists) length = await target.length();
        } catch (_) {}
        final expected = task.totalBytes;
        if (exists && length > 0 && (expected <= 0 || length >= expected)) {
          _extras[task.id] = extras;
          _lastStatuses[task.id] = DownloadStatus.completed;
          _engine.enqueue(
            task.copyWith(status: DownloadStatus.completed, error: ''),
            subtitleUrl: extras.subtitleUrl,
            subtitlePath: extras.subtitlePath,
            includeSubtitle: extras.includeSubtitle,
            autoStart: false,
          );
          continue;
        }
        // 文件缺失/不完整：隔离残留文件后按未完成任务重新下载，避免误删。
        if (exists) {
          await _quarantine(File(task.localPath), '已完成记录长度不匹配');
        }
      } else if (task.status == DownloadStatus.canceled) {
        continue;
      }

      final target = File(task.localPath);
      final part = File('${task.localPath}.part');

      // 校验目标文件：完整则交给 manifest 扫描恢复；不完整则隔离重下。
      var targetExists = false;
      var targetLength = 0;
      try {
        targetExists = await target.exists();
        if (targetExists) targetLength = await target.length();
      } catch (_) {}
      if (targetExists) {
        final expected = task.totalBytes;
        if (targetLength > 0 && (expected <= 0 || targetLength >= expected)) {
          continue;
        }
        await _quarantine(target, '目标文件不完整');
      }

      // 校验 .part：达到总长度则收尾；远超总长度则隔离丢弃。
      var received = 0;
      try {
        if (await part.exists()) received = await part.length();
      } catch (_) {}
      final expected = task.totalBytes;
      if (received > 0 && expected > 0 && received >= expected) {
        try {
          if (await target.exists()) {
            await _quarantine(target, '断点收尾前目标文件已存在');
          }
          await part.rename(target.path);
          final completed = task.copyWith(
            status: DownloadStatus.completed,
            receivedBytes: expected,
            totalBytes: expected,
            error: '',
          );
          _extras[completed.id] = extras;
          _lastStatuses[completed.id] = DownloadStatus.completed;
          _engine.enqueue(
            completed,
            subtitleUrl: extras.subtitleUrl,
            subtitlePath: extras.subtitlePath,
            includeSubtitle: extras.includeSubtitle,
            autoStart: false,
          );
          // 重启时补齐 manifest，避免文件成为孤儿。
          unawaited(_handleCompleted(completed));
          continue;
        } catch (error) {
          debugPrint('[downloads] 断点收尾失败，重新下载: $error');
          await _quarantine(part, '断点收尾失败');
          received = 0;
        }
      } else if (received > 0 &&
          expected > 0 &&
          received > expected + 1024 * 1024) {
        await _quarantine(part, '断点文件超出预期大小');
        received = 0;
      }

      var status = DownloadStatus.queued;
      if (task.status == DownloadStatus.paused) {
        status = DownloadStatus.paused;
      } else if (task.status == DownloadStatus.failed) {
        status = DownloadStatus.failed;
      }
      final restored = DownloadTask(
        id: task.id.isEmpty ? _nextTaskId() : task.id,
        workId: task.workId,
        workTitle: task.workTitle,
        workNo: task.workNo,
        trackKey: task.trackKey,
        trackTitle: task.trackTitle,
        url: task.url,
        localPath: task.localPath,
        kind: task.kind,
        totalBytes: task.totalBytes,
        receivedBytes: received,
        status: status,
        error: status == DownloadStatus.failed ? task.error : '',
        durationSeconds: task.durationSeconds,
        createdAt: task.createdAt ?? DateTime.now(),
      );
      _extras[restored.id] = extras;
      _lastStatuses[restored.id] = status;
      _engine.enqueue(
        restored,
        subtitleUrl: extras.subtitleUrl,
        subtitlePath: extras.subtitlePath,
        includeSubtitle: extras.includeSubtitle,
      );
    }
  }

  Future<void> _scanManifests() async {
    try {
      final works = await DownloadManifestStore.instance.scan();
      final map = <int, DownloadedWork>{};
      for (final work in works) {
        map[work.work.id] = work;
      }
      _manifests
        ..clear()
        ..addAll(map);
      // 兼容旧版本下载：把清单里已有字幕补写进歌词缓存（离线可显示歌词）。
      for (final work in works) {
        for (final track in work.tracks) {
          final subtitlePath = track.subtitlePath;
          if (subtitlePath == null || subtitlePath.isEmpty) continue;
          try {
            if (await services.lyricCache.exists(work.work.id, track.key)) {
              continue;
            }
          } catch (_) {}
          await _cacheSubtitleForLyrics(work.work.id, track.key, subtitlePath);
        }
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 下载操作
  // ---------------------------------------------------------------------------

  /// 下载整个作品（只把未下载/未在队列中的曲目加入队列）。
  ///
  /// 返回时任务已入队，实际进度通过 [tasks] / [activeTasks] 观察。
  Future<void> downloadWork(
    Work work,
    List<PlayableTrack> tracks, {
    bool includeSubtitle = true,
  }) async {
    if (_disposed) return;
    if (!_initialized) await initialize();
    final effectiveSubtitle =
        includeSubtitle && services.settings.downloadSubtitles;
    await _ensureManifestSnapshot(work, tracks);
    final downloaded =
        _manifests[work.id]?.tracks.map((track) => track.key).toSet() ??
        <String>{};
    for (final track in tracks) {
      if (_disposed) return;
      if (downloaded.contains(track.key)) continue;
      final current = _engine.taskForTrack(track.key);
      if (current != null && !current.status.isFinished) continue;
      await _enqueueTrack(work, track, includeSubtitle: effectiveSubtitle);
    }
    _persistNow();
    _notify();
  }

  /// 下载单曲。
  Future<void> downloadTrack(
    Work work,
    PlayableTrack track, {
    bool includeSubtitle = true,
  }) async {
    if (_disposed) return;
    if (!_initialized) await initialize();
    final effectiveSubtitle =
        includeSubtitle && services.settings.downloadSubtitles;
    await _ensureManifestSnapshot(work, [track]);
    if (isTrackDownloaded(track.key)) return;
    final current = _engine.taskForTrack(track.key);
    if (current != null && !current.status.isFinished) return;
    await _enqueueTrack(work, track, includeSubtitle: effectiveSubtitle);
    _persistNow();
    _notify();
  }

  Future<void> _ensureManifestSnapshot(
    Work work,
    List<PlayableTrack> tracks,
  ) async {
    try {
      final updated = await DownloadManifestStore.instance.update(
        work.id,
        (existing) async {
          final pending = <String>{...?existing?.pendingTrackKeys};
          for (final track in tracks) {
            pending.add(track.key);
          }
          return DownloadedWork(
            work: work,
            tracks: existing?.tracks ?? const <DownloadedTrack>[],
            downloadedAt: existing?.downloadedAt ?? DateTime.now(),
            totalBytes: existing?.totalBytes ?? 0,
            pendingTrackKeys: pending,
          );
        },
      );
      _manifests[work.id] = updated;
    } catch (error) {
      debugPrint('[downloads] 写入待下载清单失败: $error');
    }
  }

  Future<void> _enqueueTrack(
    Work work,
    PlayableTrack track, {
    required bool includeSubtitle,
  }) async {
    if (track.key.isEmpty) return;
    // 并发去重：同一曲目只允许一个未结束任务；失败/取消的任务直接复用重试。
    final existing = _engine.taskForTrack(track.key);
    if (existing != null) {
      if (!existing.status.isFinished) return;
      if (existing.status == DownloadStatus.failed ||
          existing.status == DownloadStatus.canceled) {
        _engine.retry(existing.id);
        _schedulePersist();
        _notify();
        return;
      }
      // 已完成但文件已丢失：移除旧记录后重新下载。
      _engine.removeWhere((task) => task.id == existing.id);
      _extras.remove(existing.id);
      _lastStatuses.remove(existing.id);
    }
    final rawUrl = _downloadUrlFor(track);
    if (rawUrl.isEmpty) return; // 没有可用地址（例如离线合成的曲目）
    Directory dir;
    try {
      dir = await DownloadManifestStore.instance.workDir(work.id);
    } catch (_) {
      return;
    }
    final rawTitle = track.rawTitle;
    final fileName = audioFileNameForTrack(
      trackKey: track.key,
      rawTitle: rawTitle,
      url: rawUrl,
    );
    final localPath = '${dir.path}${Platform.pathSeparator}$fileName';

    final subtitleUrl = track.subtitleUrl;
    String? subtitlePath;
    if (includeSubtitle && subtitleUrl != null && subtitleUrl.isNotEmpty) {
      final subtitleName = subtitleFileNameForTrack(
        trackKey: track.key,
        subtitleTitle: track.subtitle?.title,
        subtitleUrl: subtitleUrl,
      );
      subtitlePath = '${dir.path}${Platform.pathSeparator}$subtitleName';
    }

    final task = DownloadTask(
      id: _nextTaskId(),
      workId: work.id,
      workTitle: work.title,
      workNo: work.workNo,
      trackKey: track.key,
      trackTitle: track.title,
      url: rawUrl,
      localPath: localPath,
      kind: DownloadKind.audio,
      totalBytes: track.audio.sizeBytes ?? 0,
      status: DownloadStatus.queued,
      durationSeconds: track.durationSeconds > 0 ? track.durationSeconds : null,
      createdAt: DateTime.now(),
    );
    final extras = DownloadExtras(
      rawTitle: rawTitle,
      subtitleUrl: subtitleUrl,
      subtitlePath: subtitlePath,
      includeSubtitle: includeSubtitle && subtitlePath != null,
      index: track.index,
      groupPath: track.groupLabel,
    );
    _extras[task.id] = extras;
    _lastStatuses[task.id] = DownloadStatus.queued;
    _engine.enqueue(
      task,
      subtitleUrl: subtitleUrl,
      subtitlePath: subtitlePath,
      includeSubtitle: extras.includeSubtitle,
    );
  }

  String _downloadUrlFor(PlayableTrack track) {
    final candidates = <String?>[
      track.audio.mediaDownloadUrl,
      track.url,
      track.lowQualityUrl,
    ];
    for (final candidate in candidates) {
      if (candidate != null && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
    }
    final hash = track.audio.hash;
    if (hash != null && hash.contains('/')) {
      return '${services.api.origin}/api/media/download/$hash';
    }
    return '';
  }

  String _nextTaskId() =>
      'dl_${DateTime.now().microsecondsSinceEpoch}_${_taskSeq++}';

  // ---------------------------------------------------------------------------
  // 任务控制
  // ---------------------------------------------------------------------------

  Future<void> pauseTask(String id) async {
    _engine.pause(id);
    _schedulePersist();
    _notify();
  }

  Future<void> resumeTask(String id) async {
    _engine.resume(id);
    _schedulePersist();
    _notify();
  }

  Future<void> cancelTask(String id) async {
    // 取消并移除任务记录，同时由引擎清理 .part 临时文件。
    _engine.cancelAndRemove(id);
    _schedulePersist();
    _notify();
  }

  Future<void> retryTask(String id) async {
    _engine.retry(id);
    _schedulePersist();
    _notify();
  }

  Future<void> pauseAll() async {
    _engine.pauseAll();
    _schedulePersist();
    _notify();
  }

  Future<void> resumeAll() async {
    _engine.resumeAll();
    _schedulePersist();
    _notify();
  }

  /// 重试全部失败的任务。
  Future<void> retryFailed() async {
    final failed = _engine.tasks
        .where((task) => task.status == DownloadStatus.failed)
        .map((task) => task.id)
        .toList();
    for (final id in failed) {
      _engine.retry(id);
    }
    _schedulePersist();
    _notify();
  }

  /// 清空已完成任务记录（不删除已下载文件）。
  Future<void> clearCompleted() async {
    final removed = _engine.tasks
        .where((task) => task.status == DownloadStatus.completed)
        .toList();
    _engine.removeFinished(includeFailed: false);
    for (final task in removed) {
      _extras.remove(task.id);
      _lastStatuses.remove(task.id);
    }
    _persistNow();
    _notify();
  }

  /// 清空全部已结束任务记录（完成/失败/取消）。
  Future<void> clearFinished() async {
    _engine.removeFinished();
    final ids = _engine.tasks.map((task) => task.id).toSet();
    _extras.removeWhere((id, _) => !ids.contains(id));
    _lastStatuses.removeWhere((id, _) => !ids.contains(id));
    _persistNow();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // 删除
  // ---------------------------------------------------------------------------

  /// 删除整个作品的下载（含任务、音频、字幕与清单）。
  Future<void> deleteWork(int workId) async {
    final ids = _engine.tasks
        .where((task) => task.workId == workId)
        .map((task) => task.id)
        .toList();
    // removeWhere 会取消运行中的传输并清理 .part，避免删除后又被回写。
    _engine.removeWhere((task) => task.workId == workId);
    for (final id in ids) {
      _extras.remove(id);
      _lastStatuses.remove(id);
    }
    await DownloadManifestStore.instance.deleteWork(workId);
    _manifests.remove(workId);
    await _refreshStats();
    _persistNow();
    _notify();
  }

  /// 删除单曲下载（音频 + 字幕 + 清单条目）。
  Future<void> deleteTrack(String trackKey) async {
    final ids = _engine.tasks
        .where((task) => task.trackKey == trackKey)
        .map((task) => task.id)
        .toList();
    _engine.removeWhere((task) => task.trackKey == trackKey);
    for (final id in ids) {
      _extras.remove(id);
      _lastStatuses.remove(id);
    }
    for (final entry in _manifests.entries.toList()) {
      final work = entry.value;
      final updated = await DownloadManifestStore.instance.updateOrDelete(
        work.work.id,
        (current) async {
          if (current == null) return null;
          final index =
              current.tracks.indexWhere((track) => track.key == trackKey);
          if (index < 0) return current;
          final track = current.tracks[index];
          await _deleteFile(track.localPath);
          if (track.subtitlePath != null) {
            await _deleteFile(track.subtitlePath!);
          }
          final tracks = List<DownloadedTrack>.from(current.tracks)
            ..removeAt(index);
          if (tracks.isEmpty) return null;
          final pending = <String>{...current.pendingTrackKeys}
            ..remove(trackKey);
          return current.copyWith(
            tracks: tracks,
            totalBytes:
                tracks.fold<int>(0, (sum, item) => sum + item.sizeBytes),
            pendingTrackKeys: pending,
          );
        },
      );
      if (updated == null) {
        _manifests.remove(work.work.id);
      } else {
        _manifests[work.work.id] = updated;
      }
    }
    await _refreshStats();
    _persistNow();
    _notify();
  }

  /// 清空全部下载。
  ///
  /// [deleteFiles] 为 false 时只清空任务记录，保留磁盘文件与清单；
  /// [keepPaths] 内的文件/目录不会被删除（例如正在播放的本地文件）。
  Future<void> clearAllDownloads({
    bool deleteFiles = true,
    Set<String> keepPaths = const {},
  }) async {
    // clear() 会取消全部传输、清理 .part，并阻止运行中的任务回写状态。
    _engine.clear();
    _extras.clear();
    _lastStatuses.clear();
    if (deleteFiles) {
      final root = DownloadManifestStore.tryDownloadsRoot();
      for (final workId in _manifests.keys.toList()) {
        if (root != null) {
          final dirPath = '${root.path}${Platform.pathSeparator}$workId';
          if (CacheManager.isProtectedPath(dirPath, keepPaths)) continue;
        }
        await DownloadManifestStore.instance.deleteWork(workId);
        _manifests.remove(workId);
      }
      if (root != null) {
        try {
          await for (final entity in root.list(followLinks: false)) {
            if (CacheManager.isProtectedPath(entity.path, keepPaths)) {
              continue;
            }
            try {
              await entity.delete(recursive: true);
            } catch (_) {}
          }
        } catch (_) {}
      }
    }
    await _refreshStats();
    _persistNow();
    _notify();
  }

  Future<void> _deleteFile(String path) async {
    if (path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 缓存统计 / 清理
  // ---------------------------------------------------------------------------

  Future<int> audioCacheSize() => _cacheManager.audioCacheSize();

  Future<int> downloadsSize() => _cacheManager.downloadsSize();

  Future<int> lyricCacheSize() => _cacheManager.lyricsSize();

  /// 清空音频流缓存（audioCache 目录）。
  Future<void> clearAudioCache({Set<String> protectedPaths = const {}}) async {
    await _cacheManager.clearAudioCache(protectedPaths: protectedPaths);
    await _refreshStats();
    _notify();
  }

  /// 清空歌词 / 字幕缓存（含 ASR 生成的歌词）。
  Future<void> clearLyricsCache() async {
    await _cacheManager.clearLyrics();
    await _refreshStats();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // 离线播放
  // ---------------------------------------------------------------------------

  /// 从下载清单构建可播放曲目（离线播放用）。
  ///
  /// 音频节点不携带网络地址，本地路径由 `MediaResolver` 通过清单解析。
  List<PlayableTrack> buildOfflineTracks(DownloadedWork downloaded) {
    final tracks = List<DownloadedTrack>.from(downloaded.tracks)
      ..sort((a, b) => a.index.compareTo(b.index));
    final result = <PlayableTrack>[];
    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      final audio = TrackNode(
        type: 'audio',
        hash: track.key,
        title: track.title.isEmpty ? track.key : track.title,
        workId: downloaded.work.id,
        workNo: downloaded.work.workNo,
        workTitle: downloaded.work.title,
        durationSeconds: track.durationSeconds,
        sizeBytes: track.sizeBytes,
      );
      result.add(
        PlayableTrack(
          work: downloaded.work,
          audio: audio,
          groupPath: track.groupPath.isEmpty
              ? const <String>[]
              : track.groupPath.split(' / '),
          index: i,
        ),
      );
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // 内部
  // ---------------------------------------------------------------------------

  void _onTaskChanged(DownloadTask task) {
    if (_disposed) return;
    final previous = _lastStatuses[task.id];
    if (previous != task.status) {
      _lastStatuses[task.id] = task.status;
      if (!_restoring) _schedulePersist();
    }
    _notify();
  }

  void _onTaskFinished(DownloadTask task) {
    if (_disposed) return;
    if (task.status == DownloadStatus.completed) {
      unawaited(_handleCompleted(task));
      return;
    }
    if (task.status == DownloadStatus.canceled) {
      // 取消后任务记录由引擎移除，这里同步清理附加信息。
      _extras.remove(task.id);
      _lastStatuses.remove(task.id);
    }
    _schedulePersist();
    _notify();
  }

  Future<void> _handleCompleted(DownloadTask task) async {
    if (_disposed) return;
    try {
      final extras = _extras[task.id] ?? const DownloadExtras();
      final size = await _fileSize(task.localPath, task.totalBytes);
      var subtitlePath = extras.subtitlePath;
      if (subtitlePath != null && subtitlePath.isNotEmpty) {
        try {
          if (!await File(subtitlePath).exists()) subtitlePath = null;
        } catch (_) {
          subtitlePath = null;
        }
      }
      final updated = await DownloadManifestStore.instance.update(
        task.workId,
        (manifest) async {
          final work = manifest?.work ?? _fallbackWork(task);
          final existingTracks =
              manifest?.tracks ?? const <DownloadedTrack>[];
          final downloadedTrack = DownloadedTrack(
            key: task.trackKey,
            title:
                extras.rawTitle.isEmpty ? task.trackTitle : extras.rawTitle,
            localPath: task.localPath,
            sizeBytes: size,
            durationSeconds: task.durationSeconds,
            subtitlePath: subtitlePath,
            subtitleUrl: extras.subtitleUrl,
            index: extras.index,
            groupPath: extras.groupPath,
          );
          final tracks =
              existingTracks.where((track) => track.key != task.trackKey).toList()
                ..add(downloadedTrack);
          tracks.sort((a, b) => a.index.compareTo(b.index));
          final pending = <String>{...?manifest?.pendingTrackKeys}
            ..remove(task.trackKey);
          final total =
              tracks.fold<int>(0, (sum, track) => sum + track.sizeBytes);
          return DownloadedWork(
            work: work,
            tracks: tracks,
            downloadedAt: DateTime.now(),
            totalBytes: total,
            pendingTrackKeys: pending,
          );
        },
      );
      if (_disposed) return;
      _manifests[task.workId] = updated;
      _extras.remove(task.id);
      // 离线播放也能显示歌词：随音频一起下载的字幕同步写入歌词缓存。
      await _cacheSubtitleForLyrics(task.workId, task.trackKey, subtitlePath);
      await _refreshStats();
    } catch (error) {
      debugPrint('[downloads] 写入清单失败: $error');
    }
    _persistNow();
    _notify();
  }

  /// 把随音频下载的字幕写入歌词缓存，供离线播放读取。
  Future<void> _cacheSubtitleForLyrics(
    int workId,
    String trackKey,
    String? subtitlePath,
  ) async {
    if (subtitlePath == null || subtitlePath.isEmpty) return;
    try {
      final raw = await File(subtitlePath).readAsString();
      if (raw.trim().isEmpty) return;
      await services.subtitles.parseAndCache(workId, trackKey, raw);
    } catch (_) {}
  }

  Work _fallbackWork(DownloadTask task) =>
      Work(id: task.workId, title: task.workTitle, sourceId: task.workNo);

  Future<int> _fileSize(String path, int fallback) async {
    try {
      final file = File(path);
      if (await file.exists()) return await file.length();
    } catch (_) {}
    return fallback;
  }

  /// 把可疑文件改名隔离，而不是直接删除，便于用户/日志追溯。
  Future<void> _quarantine(File file, String reason) async {
    try {
      if (!await file.exists()) return;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final target = '${file.path}.corrupt-$stamp';
      await file.rename(target);
      debugPrint('[downloads] 隔离文件（$reason）: ${file.path} -> $target');
    } catch (error) {
      debugPrint('[downloads] 隔离文件失败（$reason）: $error');
    }
  }

  Future<void> _refreshStats() async {
    try {
      _stats = await _cacheManager.stats();
    } catch (_) {
      _stats = StorageStats.empty;
    }
  }

  void _schedulePersist() {
    if (_disposed || _restoring) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 500), _persistNow);
  }

  void _persistNow() {
    _persistTimer?.cancel();
    // dispose 之后不再落盘，避免关闭/测试结束时用旧队列覆盖磁盘索引。
    if (_disposed) return;
    try {
      final entries = <Map<String, dynamic>>[];
      for (final task in _engine.tasks) {
        // 已取消的任务不持久化；已完成任务作为历史记录保留（重启后可“清除已完成”）。
        if (task.status == DownloadStatus.canceled) continue;
        final extras = _extras[task.id];
        entries.add(<String, dynamic>{
          'task': task.toJson(),
          if (extras != null) ...extras.toJson(),
        });
      }
      _indexStore.write(<String, dynamic>{
        'version': 2,
        'updatedAt': DateTime.now().toIso8601String(),
        'tasks': entries,
      });
    } catch (_) {}
  }

  void _onSettingsChanged() {
    if (_disposed) return;
    _engine.pump();
  }

  /// 立即把队列索引写入数据库（生命周期进入后台时调用）。
  Future<void> flush() async {
    if (_disposed) return;
    _persistNow();
    await _indexStore.flush();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    services.settings.removeListener(_onSettingsChanged);
    _networkSub?.cancel();
    _persistTimer?.cancel();
    _persistNow();
    // 取消 LocalJsonStore 的延迟落盘定时器，避免测试/退出时残留 Timer。
    unawaited(_indexStore.dispose());
    _disposed = true;
    _engine.dispose();
    super.dispose();
  }
}
