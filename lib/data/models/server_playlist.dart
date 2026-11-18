import 'work.dart';

/// asmr.one 的「播放列表」（账号歌单）模型。
///
/// 客户端里的「歌单」对应服务端 `/api/playlist/*` 的播放列表；本地也可以有
/// 歌单（`DedicatedPlaylist`），两者在资料库中并列展示。
class ServerPlaylist {
  const ServerPlaylist({
    required this.id,
    required this.name,
    this.description = '',
    this.privacy = 0,
    this.userName = '',
    this.worksCount = 0,
    this.latestWorkId,
    this.mainCoverUrl,
    this.createdAt,
    this.updatedAt,
    this.liked,
    this.likedCount,
  });

  final String id;
  final String name;
  final String description;

  /// 0 = 私密，1 = 不公开，2 = 公开。
  final int privacy;
  final String userName;
  final int worksCount;
  final int? latestWorkId;
  final String? mainCoverUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  final bool? liked;
  final int? likedCount;

  /// 系统保留歌单（`__SYS_PLAYLIST_*`）。
  bool get isSystem =>
      id.startsWith('__SYS_') || name.startsWith('__SYS_');

  /// 展示名：系统歌单 `__SYS_PLAYLIST_MARKED/LIKED` 显示为「我标记的 / 我喜欢的」。
  String get displayName {
    final raw = name.isNotEmpty ? name : id;
    if (raw == '__SYS_PLAYLIST_MARKED') return '我标记的';
    if (raw == '__SYS_PLAYLIST_LIKED') return '我喜欢的';
    return raw;
  }

  String get privacyLabel => switch (privacy) {
    0 => '私密',
    1 => '不公开',
    2 => '公开',
    _ => '未知',
  };

  ServerPlaylist copyWith({
    String? name,
    String? description,
    int? privacy,
    int? worksCount,
  }) =>
      ServerPlaylist(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        privacy: privacy ?? this.privacy,
        userName: userName,
        worksCount: worksCount ?? this.worksCount,
        latestWorkId: latestWorkId,
        mainCoverUrl: mainCoverUrl,
        createdAt: createdAt,
        updatedAt: updatedAt,
        liked: liked,
        likedCount: likedCount,
      );

  factory ServerPlaylist.fromJson(Map<String, dynamic> json) =>
      ServerPlaylist(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        privacy: _asInt(json['privacy']) ?? 0,
        userName: (json['user_name'] ?? json['userName'] ?? '').toString(),
        worksCount: _asInt(json['works_count'] ?? json['worksCount']) ?? 0,
        latestWorkId: _asInt(
          json['latestWorkID'] ?? json['latestWorkId'] ?? json['latest_work_id'],
        ),
        mainCoverUrl: json['mainCoverUrl']?.toString(),
        createdAt: _asDate(json['created_at'] ?? json['createdAt']),
        updatedAt: _asDate(
          json['updated_at'] ?? json['updatedAt'] ?? json['marked_at'],
        ),
        liked: json['liked'] is bool ? json['liked'] as bool : null,
        likedCount: _asInt(json['liked_count'] ?? json['likedCount']),
      );

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse('${value ?? ''}');
  }

  static DateTime? _asDate(dynamic value) {
    final text = value?.toString() ?? '';
    return text.isEmpty ? null : DateTime.tryParse(text);
  }
}

/// 播放列表分页结果。
class ServerPlaylistPage {
  const ServerPlaylistPage({required this.playlists, required this.pagination});

  final List<ServerPlaylist> playlists;
  final Pagination pagination;

  static const empty = ServerPlaylistPage(
    playlists: <ServerPlaylist>[],
    pagination: Pagination.empty,
  );

  factory ServerPlaylistPage.fromJson(Map<String, dynamic> json) {
    final raw = json['playlists'];
    final playlists = <ServerPlaylist>[];
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        playlists.add(ServerPlaylist.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return ServerPlaylistPage(
      playlists: playlists,
      pagination: Pagination.fromJson(
        json['pagination'] is Map
            ? Map<String, dynamic>.from(json['pagination'] as Map)
            : null,
      ),
    );
  }
}
