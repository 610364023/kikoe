import 'work.dart';

/// 收藏条目。
///
/// 除本地收藏信息外，还记录与服务器 `/api/review` 同步的状态
/// （评分 / 收听进度 / 更新时间 / 是否已同步）。
class FavoriteEntry {
  const FavoriteEntry({
    required this.work,
    required this.addedAt,
    this.cloudRating,
    this.cloudProgress,
    this.cloudUpdatedAt,
    this.cloudSynced = false,
  });

  final Work work;
  final DateTime addedAt;

  /// 云端评分（1-5，未评分为 null）。
  final int? cloudRating;

  /// 云端收听进度：marked / listening / listened / replay / postponed。
  final String? cloudProgress;

  /// 云端最后更新时间。
  final DateTime? cloudUpdatedAt;

  /// 是否已与云端同步。
  final bool cloudSynced;

  FavoriteEntry copyWith({
    Work? work,
    DateTime? addedAt,
    int? cloudRating,
    String? cloudProgress,
    DateTime? cloudUpdatedAt,
    bool? cloudSynced,
    bool clearCloudRating = false,
  }) =>
      FavoriteEntry(
        work: work ?? this.work,
        addedAt: addedAt ?? this.addedAt,
        cloudRating: clearCloudRating ? null : (cloudRating ?? this.cloudRating),
        cloudProgress: cloudProgress ?? this.cloudProgress,
        cloudUpdatedAt: cloudUpdatedAt ?? this.cloudUpdatedAt,
        cloudSynced: cloudSynced ?? this.cloudSynced,
      );

  factory FavoriteEntry.fromJson(Map<String, dynamic> json) => FavoriteEntry(
        work: Work.fromJson(
            Map<String, dynamic>.from(json['work'] as Map? ?? const {})),
        addedAt: DateTime.tryParse('${json['addedAt']}') ?? DateTime.now(),
        cloudRating: int.tryParse('${json['cloudRating'] ?? ''}'),
        cloudProgress: json['cloudProgress']?.toString(),
        cloudUpdatedAt: DateTime.tryParse('${json['cloudUpdatedAt'] ?? ''}'),
        cloudSynced: json['cloudSynced'] == true,
      );

  Map<String, dynamic> toJson() => {
        'work': work.toJson(),
        'addedAt': addedAt.toIso8601String(),
        if (cloudRating != null) 'cloudRating': cloudRating,
        if (cloudProgress != null) 'cloudProgress': cloudProgress,
        if (cloudUpdatedAt != null)
          'cloudUpdatedAt': cloudUpdatedAt!.toIso8601String(),
        'cloudSynced': cloudSynced,
      };
}

/// 本地歌单（收藏合集，非服务器歌单）。
class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    required this.works,
    required this.createdAt,
    required this.updatedAt,
    this.description = '',
  });

  final String id;
  final String name;
  final String description;
  final List<Work> works;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get length => works.length;

  LocalPlaylist copyWith({
    String? name,
    String? description,
    List<Work>? works,
    DateTime? updatedAt,
  }) =>
      LocalPlaylist(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        works: works ?? this.works,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  factory LocalPlaylist.fromJson(Map<String, dynamic> json) => LocalPlaylist(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '未命名歌单').toString(),
        description: (json['description'] ?? '').toString(),
        works: (json['works'] as List?)
                ?.whereType<Map>()
                .map((e) => Work.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        createdAt: DateTime.tryParse('${json['createdAt']}') ?? DateTime.now(),
        updatedAt: DateTime.tryParse('${json['updatedAt']}') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'works': works.map((e) => e.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };
}

/// 播放历史（继续播放）。
class HistoryEntry {
  const HistoryEntry({
    required this.work,
    required this.trackKey,
    required this.trackTitle,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
    this.trackIndex = 0,
    this.trackCount = 0,
  });

  final Work work;
  final String trackKey;
  final String trackTitle;
  final int trackIndex;
  final int trackCount;
  final int positionMs;
  final int durationMs;
  final DateTime updatedAt;

  double get progressRatio => durationMs <= 0
      ? 0
      : (positionMs / durationMs).clamp(0.0, 1.0).toDouble();

  bool get isFinished => progressRatio >= 0.98;

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        work: Work.fromJson(
            Map<String, dynamic>.from(json['work'] as Map? ?? const {})),
        trackKey: (json['trackKey'] ?? '').toString(),
        trackTitle: (json['trackTitle'] ?? '').toString(),
        trackIndex: int.tryParse('${json['trackIndex']}') ?? 0,
        trackCount: int.tryParse('${json['trackCount']}') ?? 0,
        positionMs: int.tryParse('${json['positionMs']}') ?? 0,
        durationMs: int.tryParse('${json['durationMs']}') ?? 0,
        updatedAt: DateTime.tryParse('${json['updatedAt']}') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'work': work.toJson(),
        'trackKey': trackKey,
        'trackTitle': trackTitle,
        'trackIndex': trackIndex,
        'trackCount': trackCount,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'updatedAt': updatedAt.toIso8601String(),
      };
}

/// 搜索历史。
class SearchHistoryEntry {
  const SearchHistoryEntry({
    required this.keyword,
    required this.createdAt,
    this.resultCount,
  });

  final String keyword;
  final DateTime createdAt;
  final int? resultCount;

  factory SearchHistoryEntry.fromJson(Map<String, dynamic> json) =>
      SearchHistoryEntry(
        keyword: (json['keyword'] ?? '').toString(),
        createdAt: DateTime.tryParse('${json['createdAt']}') ?? DateTime.now(),
        resultCount: json['resultCount'] == null
            ? null
            : int.tryParse('${json['resultCount']}'),
      );

  Map<String, dynamic> toJson() => {
        'keyword': keyword,
        'createdAt': createdAt.toIso8601String(),
        'resultCount': resultCount,
      };
}
