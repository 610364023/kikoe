import 'package:kikoe/data/models/download.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/state/downloads_state.dart';

/// 只读的下载状态假实现：直接返回给定任务 / 已下载作品 / 存储统计，
/// 用于 DownloadsPage、SettingsPage 等页面的 widget 测试与截图。
class FakeDownloadsState extends DownloadsState {
  FakeDownloadsState(
    super.services, {
    this.fakeTasks = const [],
    this.fakeDownloadedWorks = const [],
    this.fakeStats = StorageStats.empty,
  });

  List<DownloadTask> fakeTasks;
  List<DownloadedWork> fakeDownloadedWorks;
  StorageStats fakeStats;

  @override
  bool get isInitialized => true;

  @override
  List<DownloadTask> get tasks => List.unmodifiable(fakeTasks);

  @override
  List<DownloadTask> get activeTasks =>
      fakeTasks.where((t) => t.status.isActive).toList();

  @override
  List<DownloadTask> get runningTasks =>
      fakeTasks.where((t) => t.status == DownloadStatus.downloading).toList();

  @override
  List<DownloadTask> get ongoingTasks => fakeTasks
      .where(
        (t) =>
            t.status == DownloadStatus.queued ||
            t.status == DownloadStatus.downloading ||
            t.status == DownloadStatus.paused ||
            t.status == DownloadStatus.failed,
      )
      .toList();

  @override
  int get activeCount => activeTasks.length;

  @override
  bool get hasActiveDownloads => activeTasks.isNotEmpty;

  @override
  bool get hasOngoingTasks => ongoingTasks.isNotEmpty;

  @override
  double get totalSpeed => fakeTasks
      .where((t) => t.status == DownloadStatus.downloading)
      .fold(0.0, (sum, t) => sum + t.speedBytesPerSecond);

  @override
  List<DownloadedWork> get downloadedWorks =>
      List.unmodifiable(fakeDownloadedWorks);

  @override
  List<DownloadedWork> get allManifests =>
      List.unmodifiable(fakeDownloadedWorks);

  @override
  int get totalBytes =>
      fakeDownloadedWorks.fold(0, (sum, w) => sum + w.totalBytes);

  @override
  int get downloadedTrackCount =>
      fakeDownloadedWorks.fold(0, (sum, w) => sum + w.tracks.length);

  @override
  StorageStats get storageStats => fakeStats;

  @override
  bool isTrackDownloading(String trackKey) =>
      fakeTasks.any((t) => t.trackKey == trackKey && t.status.isActive);

  @override
  bool isTrackDownloaded(String trackKey) =>
      fakeDownloadedWorks.any((w) => w.tracks.any((t) => t.key == trackKey));

  @override
  bool isWorkDownloaded(int workId) =>
      fakeDownloadedWorks.any((w) => w.work.id == workId);

  @override
  bool isWorkDownloading(int workId) =>
      fakeTasks.any((t) => t.workId == workId && t.status.isActive);

  @override
  double workProgress(int workId) {
    final task = fakeTasks.where((t) => t.workId == workId);
    if (task.isEmpty) return 0;
    final total = task.fold(0.0, (sum, t) => sum + t.progress);
    return total / task.length;
  }

  @override
  Work? workSnapshot(int workId) {
    for (final work in fakeDownloadedWorks) {
      if (work.work.id == workId) return work.work;
    }
    return null;
  }

  @override
  List<PlayableTrack> buildOfflineTracks(DownloadedWork downloaded) {
    return [
      for (final track in downloaded.tracks)
        PlayableTrack(
          work: downloaded.work,
          audio: TrackNode(
            type: 'audio',
            hash: track.key,
            title: track.title,
            workId: downloaded.work.id,
            durationSeconds: track.durationSeconds,
            sizeBytes: track.sizeBytes,
          ),
          groupPath: track.groupPath.isEmpty
              ? const []
              : track.groupPath.split(' / '),
          index: track.index,
        ),
    ];
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<void> downloadWork(
    Work work,
    List<PlayableTrack> tracks, {
    bool includeSubtitle = true,
  }) async {}

  @override
  Future<void> downloadTrack(
    Work work,
    PlayableTrack track, {
    bool includeSubtitle = true,
  }) async {}

  @override
  Future<void> pauseTask(String id) async {}

  @override
  Future<void> resumeTask(String id) async {}

  @override
  Future<void> cancelTask(String id) async {}

  @override
  Future<void> retryTask(String id) async {}

  @override
  Future<void> pauseAll() async {}

  @override
  Future<void> resumeAll() async {}

  @override
  Future<void> retryFailed() async {}

  @override
  Future<void> clearCompleted() async {}

  @override
  Future<void> clearFinished() async {}

  @override
  Future<void> deleteWork(int workId) async {}

  @override
  Future<void> deleteTrack(String trackKey) async {}

  @override
  Future<void> clearAllDownloads({
    bool deleteFiles = true,
    Set<String> keepPaths = const {},
  }) async {}

  @override
  Future<int> audioCacheSize() async => fakeStats.audioCacheBytes;

  @override
  Future<int> downloadsSize() async => fakeStats.downloadsBytes;

  @override
  Future<int> lyricCacheSize() async => fakeStats.lyricsBytes;

  @override
  Future<void> clearAudioCache({Set<String> protectedPaths = const {}}) async {}

  @override
  Future<void> clearLyricsCache() async {}
}
