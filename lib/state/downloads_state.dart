import 'package:flutter/foundation.dart';

import '../app_services.dart';
import '../data/models/download.dart';
import '../data/models/track.dart';
import '../data/models/work.dart';

/// 下载 / 缓存管理占位实现。
///
/// 下载模块会替换本文件，实现完整下载队列、缓存与离线播放。
class DownloadsState extends ChangeNotifier {
  DownloadsState(this.services);

  final AppServices services;

  final List<DownloadTask> _tasks = [];
  final Map<int, DownloadedWork> _downloadedWorks = {};

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  List<DownloadedWork> get downloadedWorks =>
      List.unmodifiable(_downloadedWorks.values);

  List<DownloadTask> get activeTasks =>
      _tasks.where((t) => t.status.isActive).toList();

  int get totalBytes =>
      _downloadedWorks.values.fold(0, (sum, e) => sum + e.totalBytes);

  Future<void> initialize() async {}

  DownloadTask? taskFor(String trackKey) {
    for (final task in _tasks) {
      if (task.trackKey == trackKey) return task;
    }
    return null;
  }

  bool isTrackDownloaded(String trackKey) =>
      _downloadedWorks.values.any((w) => w.tracks.any((t) => t.key == trackKey));

  bool isWorkDownloaded(int workId) {
    final work = _downloadedWorks[workId];
    return work != null && work.tracks.isNotEmpty;
  }

  bool isWorkDownloading(int workId) =>
      _tasks.any((t) => t.workId == workId && t.status.isActive);

  double workProgress(int workId) => 0;

  DownloadedWork? downloadedWork(int workId) => _downloadedWorks[workId];

  Future<void> downloadWork(
    Work work,
    List<PlayableTrack> tracks, {
    bool includeSubtitle = true,
  }) async {}

  Future<void> downloadTrack(
    Work work,
    PlayableTrack track, {
    bool includeSubtitle = true,
  }) async {}

  Future<void> pauseTask(String id) async {}

  Future<void> resumeTask(String id) async {}

  Future<void> cancelTask(String id) async {}

  Future<void> retryTask(String id) async {}

  Future<void> deleteWork(int workId) async {}

  Future<void> deleteTrack(String trackKey) async {}

  Future<void> pauseAll() async {}

  Future<void> resumeAll() async {}

  Future<void> clearCompleted() async {}

  Future<int> audioCacheSize() async => 0;

  Future<void> clearAudioCache() async {}

  Future<void> refresh() async {}
}
