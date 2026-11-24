import 'playback_track.dart';

/// 专门播放列表中的单个文件条目（跨作品可混合）。
///
/// 与「播放时的临时队列」不同：这里是**持久化**的文件顺序表，
/// 只记录文件本身与最小播放信息，可独立创建/命名/排序/增删。
class PlaylistEntry {
  const PlaylistEntry({
    required this.workId,
    required this.workTitle,
    required this.workNo,
    required this.trackKey,
    required this.trackTitle,
    required this.url,
    this.lowQualityUrl,
    this.subtitleUrl,
    this.coverUrl,
    this.localPath,
    this.duration = Duration.zero,
    this.groupPath = '',
    this.quality = 'high',
    this.trackIndex = 0,
    this.trackCount = 0,
  });

  final int workId;
  final String workTitle;
  final String workNo;

  /// 文件在作品内的唯一 key（通常为相对路径）。
  final String trackKey;

  /// 原始文件名（含扩展名）。
  final String trackTitle;
  final String url;
  final String? lowQualityUrl;
  final String? subtitleUrl;
  final String? coverUrl;

  /// 本地路径（已下载时非空，可离线播放）。
  final String? localPath;
  final Duration duration;
  final String groupPath;
  final String quality;
  final int trackIndex;
  final int trackCount;

  bool get isDownloaded => localPath != null && localPath!.isNotEmpty;

  PlaylistEntry copyWith({
    String? url,
    String? lowQualityUrl,
    String? subtitleUrl,
    String? coverUrl,
    String? localPath,
    Duration? duration,
    String? quality,
    int? trackIndex,
    int? trackCount,
  }) {
    return PlaylistEntry(
      workId: workId,
      workTitle: workTitle,
      workNo: workNo,
      trackKey: trackKey,
      trackTitle: trackTitle,
      url: url ?? this.url,
      lowQualityUrl: lowQualityUrl ?? this.lowQualityUrl,
      subtitleUrl: subtitleUrl ?? this.subtitleUrl,
      coverUrl: coverUrl ?? this.coverUrl,
      localPath: localPath ?? this.localPath,
      duration: duration ?? this.duration,
      groupPath: groupPath,
      quality: quality ?? this.quality,
      trackIndex: trackIndex ?? this.trackIndex,
      trackCount: trackCount ?? this.trackCount,
    );
  }

  factory PlaylistEntry.fromPlaybackTrack(PlaybackTrack track) => PlaylistEntry(
    workId: track.workId,
    workTitle: track.workTitle,
    workNo: track.workNo,
    trackKey: track.trackKey,
    trackTitle: track.trackTitle,
    url: track.url,
    lowQualityUrl: track.lowQualityUrl,
    subtitleUrl: track.subtitleUrl,
    coverUrl: track.coverUrl,
    localPath: track.localPath,
    duration: track.duration,
    groupPath: track.groupPath,
    quality: track.quality,
    trackIndex: track.index,
    trackCount: track.trackCount,
  );

  /// 转成播放器队列条目；[index] 为列表内序号（从 0 开始）。
  PlaybackTrack toPlaybackTrack({int index = 0}) => PlaybackTrack(
    workId: workId,
    workTitle: workTitle,
    workNo: workNo,
    trackKey: trackKey,
    trackTitle: trackTitle,
    url: url,
    lowQualityUrl: lowQualityUrl,
    subtitleUrl: subtitleUrl,
    coverUrl: coverUrl,
    localPath: localPath,
    duration: duration,
    index: index,
    trackCount: trackCount,
    groupPath: groupPath,
    quality: quality,
  );

  factory PlaylistEntry.fromJson(Map<String, dynamic> json) => PlaylistEntry(
    workId: int.tryParse('${json['workId']}') ?? 0,
    workTitle: (json['workTitle'] ?? '').toString(),
    workNo: (json['workNo'] ?? '').toString(),
    trackKey: (json['trackKey'] ?? '').toString(),
    trackTitle: (json['trackTitle'] ?? '').toString(),
    url: (json['url'] ?? '').toString(),
    lowQualityUrl: json['lowQualityUrl']?.toString(),
    subtitleUrl: json['subtitleUrl']?.toString(),
    coverUrl: json['coverUrl']?.toString(),
    localPath: json['localPath']?.toString(),
    duration: Duration(
      milliseconds: int.tryParse('${json['durationMs']}') ?? 0,
    ),
    groupPath: (json['groupPath'] ?? '').toString(),
    quality: (json['quality'] ?? 'high').toString(),
    trackIndex: int.tryParse('${json['trackIndex']}') ?? 0,
    trackCount: int.tryParse('${json['trackCount']}') ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'workId': workId,
    'workTitle': workTitle,
    'workNo': workNo,
    'trackKey': trackKey,
    'trackTitle': trackTitle,
    'url': url,
    'lowQualityUrl': lowQualityUrl,
    'subtitleUrl': subtitleUrl,
    'coverUrl': coverUrl,
    'localPath': localPath,
    'durationMs': duration.inMilliseconds,
    'groupPath': groupPath,
    'quality': quality,
    'trackIndex': trackIndex,
    'trackCount': trackCount,
  };
}

/// 专门播放列表：命名的文件顺序表。
///
/// [workId] 非空表示「单作品专门播放列表」（详情页专辑模式使用）；
/// 为空表示跨作品的独立列表（资料库中创建与管理）。
class DedicatedPlaylist {
  const DedicatedPlaylist({
    required this.id,
    required this.name,
    required this.entries,
    required this.createdAt,
    required this.updatedAt,
    this.workId,
    this.workTitle = '',
  });

  final String id;
  final String name;
  final int? workId;
  final String workTitle;
  final List<PlaylistEntry> entries;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isWorkScoped => workId != null;

  int get length => entries.length;

  bool get isEmpty => entries.isEmpty;

  Duration get totalDuration {
    var total = Duration.zero;
    for (final entry in entries) {
      total += entry.duration;
    }
    return total;
  }

  /// 列表内是否已包含某文件。
  bool containsTrack(String trackKey) =>
      entries.any((entry) => entry.trackKey == trackKey);

  int indexOfTrack(String trackKey) =>
      entries.indexWhere((entry) => entry.trackKey == trackKey);

  DedicatedPlaylist copyWith({
    String? name,
    List<PlaylistEntry>? entries,
    DateTime? updatedAt,
    int? workId,
    String? workTitle,
  }) {
    return DedicatedPlaylist(
      id: id,
      name: name ?? this.name,
      workId: workId ?? this.workId,
      workTitle: workTitle ?? this.workTitle,
      entries: entries ?? this.entries,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory DedicatedPlaylist.fromJson(Map<String, dynamic> json) {
    final rawEntries = json['entries'];
    final entries = <PlaylistEntry>[];
    if (rawEntries is List) {
      for (final item in rawEntries.whereType<Map>()) {
        final entry = PlaylistEntry.fromJson(Map<String, dynamic>.from(item));
        if (entry.trackKey.isEmpty) continue;
        entries.add(entry);
      }
    }
    return DedicatedPlaylist(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      workId: int.tryParse('${json['workId']}'),
      workTitle: (json['workTitle'] ?? '').toString(),
      entries: entries,
      createdAt: DateTime.tryParse('${json['createdAt']}') ?? DateTime.now(),
      updatedAt: DateTime.tryParse('${json['updatedAt']}') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'workId': workId,
    'workTitle': workTitle,
    'entries': entries.map((entry) => entry.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };
}
