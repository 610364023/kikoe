import 'dart:convert';

/// 标记类型：时间点 / 时间段。
enum MarkerKind {
  point('标记点'),
  segment('标记时间段');

  const MarkerKind(this.label);

  final String label;

  static MarkerKind fromName(String? name) => MarkerKind.values.firstWhere(
        (e) => e.name == name,
        orElse: () => MarkerKind.point,
      );
}

/// 用户标记（本地、按作品 + 曲目持久化）。
class PlaybackMarker {
  const PlaybackMarker({
    required this.id,
    required this.workId,
    required this.trackKey,
    required this.trackTitle,
    required this.kind,
    required this.name,
    required this.start,
    this.end,
    this.workTitle = '',
    required this.createdAt,
  });

  final String id;
  final int workId;
  final String workTitle;
  final String trackKey;
  final String trackTitle;
  final MarkerKind kind;
  final String name;
  final Duration start;
  final Duration? end;
  final DateTime createdAt;

  bool get isSegment =>
      kind == MarkerKind.segment && end != null && end! > start;

  Duration get duration => isSegment ? end! - start : Duration.zero;

  /// 格式化时间（mm:ss 或 h:mm:ss）。
  static String formatTime(Duration value) {
    final total = value.inMilliseconds;
    final negative = total < 0;
    final abs = Duration(milliseconds: total.abs());
    final h = abs.inHours;
    final m = abs.inMinutes % 60;
    final s = abs.inSeconds % 60;
    final base = h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    return negative ? '-$base' : base;
  }

  String get timeLabel => isSegment
      ? '${formatTime(start)} - ${formatTime(end!)}'
      : formatTime(start);

  String get subtitleLabel =>
      isSegment ? '$trackTitle · $timeLabel' : '$trackTitle · $timeLabel';

  PlaybackMarker copyWith({
    String? name,
    String? trackTitle,
    Duration? start,
    Duration? end,
  }) =>
      PlaybackMarker(
        id: id,
        workId: workId,
        workTitle: workTitle,
        trackKey: trackKey,
        trackTitle: trackTitle ?? this.trackTitle,
        kind: kind,
        name: name ?? this.name,
        start: start ?? this.start,
        end: end ?? this.end,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'workId': workId,
        'workTitle': workTitle,
        'trackKey': trackKey,
        'trackTitle': trackTitle,
        'kind': kind.name,
        'name': name,
        'startMs': start.inMilliseconds,
        if (end != null) 'endMs': end!.inMilliseconds,
        'createdAt': createdAt.toIso8601String(),
      };

  factory PlaybackMarker.fromJson(Map<String, dynamic> json) => PlaybackMarker(
        id: (json['id'] ?? '').toString(),
        workId: int.tryParse('${json['workId']}') ?? 0,
        workTitle: (json['workTitle'] ?? '').toString(),
        trackKey: (json['trackKey'] ?? '').toString(),
        trackTitle: (json['trackTitle'] ?? '').toString(),
        kind: MarkerKind.fromName(json['kind']?.toString()),
        name: (json['name'] ?? '未命名标记').toString(),
        start: Duration(milliseconds: int.tryParse('${json['startMs']}') ?? 0),
        end: json['endMs'] == null
            ? null
            : Duration(milliseconds: int.tryParse('${json['endMs']}') ?? 0),
        createdAt:
            DateTime.tryParse('${json['createdAt']}') ?? DateTime.now(),
      );

  String toJsonString() => jsonEncode(toJson());
}
