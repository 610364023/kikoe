import 'work.dart';

/// 下载状态。
enum DownloadStatus {
  queued,
  downloading,
  paused,
  completed,
  failed,
  canceled;

  String get label => switch (this) {
        DownloadStatus.queued => '排队中',
        DownloadStatus.downloading => '下载中',
        DownloadStatus.paused => '已暂停',
        DownloadStatus.completed => '已完成',
        DownloadStatus.failed => '失败',
        DownloadStatus.canceled => '已取消',
      };

  bool get isActive =>
      this == DownloadStatus.queued || this == DownloadStatus.downloading;

  bool get isFinished =>
      this == DownloadStatus.completed ||
      this == DownloadStatus.failed ||
      this == DownloadStatus.canceled;
}

/// 下载任务类型。
enum DownloadKind { audio, subtitle, cover, text }

/// 单个下载任务（以曲目为粒度）。
class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.workId,
    required this.workTitle,
    required this.trackKey,
    required this.trackTitle,
    required this.url,
    required this.localPath,
    this.workNo,
    this.kind = DownloadKind.audio,
    this.totalBytes = 0,
    this.receivedBytes = 0,
    this.status = DownloadStatus.queued,
    this.error,
    this.durationSeconds,
    this.createdAt,
    this.speedBytesPerSecond = 0,
  });

  final String id;
  final int workId;
  final String workTitle;
  final String? workNo;
  final String trackKey;
  final String trackTitle;
  final String url;
  final String localPath;
  final DownloadKind kind;
  final int totalBytes;
  final int receivedBytes;
  final DownloadStatus status;
  final String? error;
  final double? durationSeconds;
  final DateTime? createdAt;

  /// 传输速度（瞬时值，由管理器更新，不持久化）。
  final double speedBytesPerSecond;

  double get progress {
    if (totalBytes <= 0) return 0;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  bool get isAudio => kind == DownloadKind.audio;

  DownloadTask copyWith({
    int? totalBytes,
    int? receivedBytes,
    DownloadStatus? status,
    String? error,
    String? localPath,
    double? speedBytesPerSecond,
    double? durationSeconds,
  }) =>
      DownloadTask(
        id: id,
        workId: workId,
        workTitle: workTitle,
        workNo: workNo,
        trackKey: trackKey,
        trackTitle: trackTitle,
        url: url,
        localPath: localPath ?? this.localPath,
        kind: kind,
        totalBytes: totalBytes ?? this.totalBytes,
        receivedBytes: receivedBytes ?? this.receivedBytes,
        status: status ?? this.status,
        error: error ?? this.error,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        createdAt: createdAt,
        speedBytesPerSecond: speedBytesPerSecond ?? this.speedBytesPerSecond,
      );

  factory DownloadTask.fromJson(Map<String, dynamic> json) => DownloadTask(
        id: (json['id'] ?? '').toString(),
        workId: int.tryParse('${json['workId']}') ?? 0,
        workTitle: (json['workTitle'] ?? '').toString(),
        workNo: json['workNo']?.toString(),
        trackKey: (json['trackKey'] ?? '').toString(),
        trackTitle: (json['trackTitle'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
        localPath: (json['localPath'] ?? '').toString(),
        kind: DownloadKind.values.firstWhere(
          (e) => e.name == json['kind'],
          orElse: () => DownloadKind.audio,
        ),
        totalBytes: int.tryParse('${json['totalBytes']}') ?? 0,
        receivedBytes: int.tryParse('${json['receivedBytes']}') ?? 0,
        status: DownloadStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => DownloadStatus.queued,
        ),
        error: json['error']?.toString(),
        durationSeconds: json['durationSeconds'] == null
            ? null
            : double.tryParse('${json['durationSeconds']}'),
        createdAt: DateTime.tryParse('${json['createdAt']}'),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'workId': workId,
        'workTitle': workTitle,
        'workNo': workNo,
        'trackKey': trackKey,
        'trackTitle': trackTitle,
        'url': url,
        'localPath': localPath,
        'kind': kind.name,
        'totalBytes': totalBytes,
        'receivedBytes': receivedBytes,
        'status': status.name,
        'error': error,
        'durationSeconds': durationSeconds,
        'createdAt': createdAt?.toIso8601String(),
      };
}

/// 已下载的曲目（清单条目）。
class DownloadedTrack {
  const DownloadedTrack({
    required this.key,
    required this.title,
    required this.localPath,
    this.sizeBytes = 0,
    this.durationSeconds,
    this.subtitlePath,
    this.subtitleUrl,
    this.index = 0,
    this.groupPath = '',
  });

  final String key;
  final String title;
  final String localPath;
  final int sizeBytes;
  final double? durationSeconds;
  final String? subtitlePath;
  final String? subtitleUrl;
  final int index;
  final String groupPath;

  bool get hasLocalFile => localPath.isNotEmpty;

  Duration get duration => Duration(
      milliseconds: ((durationSeconds ?? 0) * 1000).round());

  factory DownloadedTrack.fromJson(Map<String, dynamic> json) =>
      DownloadedTrack(
        key: (json['key'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        localPath: (json['localPath'] ?? '').toString(),
        sizeBytes: int.tryParse('${json['sizeBytes']}') ?? 0,
        durationSeconds: json['durationSeconds'] == null
            ? null
            : double.tryParse('${json['durationSeconds']}'),
        subtitlePath: json['subtitlePath']?.toString(),
        subtitleUrl: json['subtitleUrl']?.toString(),
        index: int.tryParse('${json['index']}') ?? 0,
        groupPath: (json['groupPath'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'title': title,
        'localPath': localPath,
        'sizeBytes': sizeBytes,
        'durationSeconds': durationSeconds,
        'subtitlePath': subtitlePath,
        'subtitleUrl': subtitleUrl,
        'index': index,
        'groupPath': groupPath,
      };
}

/// 一个已下载的作品（含曲目清单）。
class DownloadedWork {
  const DownloadedWork({
    required this.work,
    required this.tracks,
    required this.downloadedAt,
    this.totalBytes = 0,
    this.pendingTrackKeys = const {},
  });

  final Work work;
  final List<DownloadedTrack> tracks;
  final DateTime downloadedAt;
  final int totalBytes;
  final Set<String> pendingTrackKeys;

  int get completedCount => tracks.length;

  bool get isEmpty => tracks.isEmpty;

  DownloadedWork copyWith({
    Work? work,
    List<DownloadedTrack>? tracks,
    DateTime? downloadedAt,
    int? totalBytes,
    Set<String>? pendingTrackKeys,
  }) =>
      DownloadedWork(
        work: work ?? this.work,
        tracks: tracks ?? this.tracks,
        downloadedAt: downloadedAt ?? this.downloadedAt,
        totalBytes: totalBytes ?? this.totalBytes,
        pendingTrackKeys: pendingTrackKeys ?? this.pendingTrackKeys,
      );

  factory DownloadedWork.fromJson(Map<String, dynamic> json) => DownloadedWork(
        work: Work.fromJson(
            Map<String, dynamic>.from(json['work'] as Map? ?? const {})),
        tracks: (json['tracks'] as List?)
                ?.whereType<Map>()
                .map((e) => DownloadedTrack.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        downloadedAt:
            DateTime.tryParse('${json['downloadedAt']}') ?? DateTime.now(),
        totalBytes: int.tryParse('${json['totalBytes']}') ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'work': work.toJson(),
        'tracks': tracks.map((e) => e.toJson()).toList(),
        'downloadedAt': downloadedAt.toIso8601String(),
        'totalBytes': totalBytes,
      };
}
