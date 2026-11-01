import '../../core/storage/local_store.dart';
import '../../data/models/track.dart';

/// 作品文件树缓存：进入详情页时先用缓存秒开文件列表，后台再刷新。
///
/// 存储结构（`stores/work_track_cache.json`）：
/// ```json
/// {
///   "works": {
///     "1707990": {"savedAt": "2026-11-01T12:00:00.000", "nodes": [ ... ]}
///   }
/// }
/// ```
/// 缓存有效期 7 天，过期后自动忽略并清理。
class WorkTrackCache {
  WorkTrackCache({LocalJsonStore? store})
    : _store = store ?? LocalJsonStore(fileName);

  /// LocalJsonStore 文件名（`stores/work_track_cache.json`）。
  static const String fileName = 'work_track_cache';

  /// 缓存有效期。
  static const Duration ttl = Duration(days: 7);

  final LocalJsonStore _store;

  /// 读取缓存（未过期才返回）。
  Future<WorkTrackCacheEntry?> read(int workId) async {
    try {
      final data = await _store.read();
      final works = data['works'];
      if (works is! Map) return null;
      final raw = works['$workId'];
      if (raw is! Map) return null;
      final entry = Map<String, dynamic>.from(raw);
      final savedAt = DateTime.tryParse('${entry['savedAt'] ?? ''}');
      if (savedAt == null) return null;
      final age = DateTime.now().difference(savedAt);
      if (age > ttl) {
        // 过期：移除后返回 null（由网络请求重新写入）。
        works.remove('$workId');
        _store.write(Map<String, dynamic>.from(data));
        return null;
      }
      final nodesJson = entry['nodes'];
      if (nodesJson is! List) return null;
      final nodes = <TrackNode>[
        for (final item in nodesJson)
          if (item is Map) TrackNode.fromJson(Map<String, dynamic>.from(item)),
      ];
      if (nodes.isEmpty) return null;
      return WorkTrackCacheEntry(nodes: nodes, savedAt: savedAt);
    } catch (_) {
      return null;
    }
  }

  /// 写入 / 更新缓存。
  Future<void> write(int workId, List<TrackNode> nodes) async {
    try {
      final data = Map<String, dynamic>.from(await _store.read());
      final works = data['works'] is Map
          ? Map<String, dynamic>.from(data['works'] as Map)
          : <String, dynamic>{};
      works['$workId'] = {
        'savedAt': DateTime.now().toIso8601String(),
        'nodes': [for (final node in nodes) node.toJson()],
      };
      data['works'] = works;
      _store.write(data);
      // 立即落盘，避免退出页面时丢失（写入本身已合并 300ms）。
      await _store.flush();
    } catch (_) {
      // 缓存写入失败不影响主流程。
    }
  }

  /// 删除某作品的缓存。
  Future<void> remove(int workId) async {
    try {
      final data = Map<String, dynamic>.from(await _store.read());
      final works = data['works'];
      if (works is Map && works.containsKey('$workId')) {
        works.remove('$workId');
        _store.write(Map<String, dynamic>.from(data));
      }
    } catch (_) {}
  }

  Future<void> dispose() => _store.dispose();
}

/// 一条文件树缓存。
class WorkTrackCacheEntry {
  const WorkTrackCacheEntry({required this.nodes, required this.savedAt});

  final List<TrackNode> nodes;
  final DateTime savedAt;
}
