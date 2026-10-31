import 'track.dart';
import 'work.dart';

/// 播放队列条目：把作品信息、曲目信息、媒体地址、字幕地址打包，
/// 供播放器、通知栏与本地缓存共用。
class PlaybackTrack {
  const PlaybackTrack({
    required this.workId,
    required this.workTitle,
    required this.workNo,
    required this.trackKey,
    required this.trackTitle,
    required this.url,
    required this.duration,
    this.coverUrl,
    this.lowQualityUrl,
    this.subtitleUrl,
    this.localPath,
    this.index = 0,
    this.trackCount = 0,
    this.groupPath = '',
    this.quality = 'high',
  });

  final int workId;
  final String workTitle;
  final String workNo;
  final String trackKey;
  final String trackTitle;
  final String url;
  final String? lowQualityUrl;
  final String? subtitleUrl;
  final String? coverUrl;

  /// 本地文件路径（已下载时）。
  final String? localPath;
  final Duration duration;
  final int index;
  final int trackCount;
  final String groupPath;
  final String quality;

  String get displayTitle => trackTitle;

  String get subtitle => groupPath.isEmpty ? workTitle : '$workTitle · $groupPath';

  Duration get effectiveDuration =>
      duration > Duration.zero ? duration : const Duration(minutes: 10);

  PlaybackTrack copyWith({
    String? url,
    String? lowQualityUrl,
    String? subtitleUrl,
    String? localPath,
    String? coverUrl,
    Duration? duration,
    String? quality,
    int? index,
    int? trackCount,
  }) =>
      PlaybackTrack(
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
        index: index ?? this.index,
        trackCount: trackCount ?? this.trackCount,
        groupPath: groupPath,
        quality: quality ?? this.quality,
      );

  factory PlaybackTrack.fromJson(Map<String, dynamic> json) => PlaybackTrack(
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
            milliseconds: int.tryParse('${json['durationMs']}') ?? 0),
        index: int.tryParse('${json['index']}') ?? 0,
        trackCount: int.tryParse('${json['trackCount']}') ?? 0,
        groupPath: (json['groupPath'] ?? '').toString(),
        quality: (json['quality'] ?? 'high').toString(),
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
        'index': index,
        'trackCount': trackCount,
        'groupPath': groupPath,
        'quality': quality,
      };
}

/// 从可播放曲目构建播放队列条目。
PlaybackTrack buildPlaybackTrack({
  required Work work,
  required PlayableTrack playableTrack,
  String? resolvedUrl,
  String? localPath,
  String quality = 'high',
  String? coverUrl,
  int? trackCount,
}) {
  return PlaybackTrack(
    workId: work.id,
    workTitle: work.title,
    workNo: work.workNo,
    trackKey: playableTrack.key,
    trackTitle: playableTrack.title,
    url: resolvedUrl ?? playableTrack.url,
    lowQualityUrl: playableTrack.lowQualityUrl,
    subtitleUrl: playableTrack.subtitleUrl,
    localPath: localPath,
    duration: playableTrack.duration,
    index: playableTrack.index,
    trackCount: trackCount ?? 0,
    groupPath: playableTrack.groupLabel,
    quality: quality,
    coverUrl: coverUrl ?? work.coverUrl,
  );
}
