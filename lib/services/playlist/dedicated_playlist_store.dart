import 'package:flutter/foundation.dart';

import '../../core/storage/local_store.dart';
import '../../data/models/dedicated_playlist.dart';

/// 专门播放列表存储：持久化的命名文件顺序表（可跨作品、可多个）。
///
/// 与播放器临时队列/播放记录无关：这里只维护用户主动创建与管理的列表。
class DedicatedPlaylistStore extends ChangeNotifier {
  DedicatedPlaylistStore({this.maxPlaylists = 200, this.maxEntries = 2000});

  final int maxPlaylists;
  final int maxEntries;

  final LocalJsonStore _store = LocalJsonStore('dedicated_playlists');
  final List<DedicatedPlaylist> _playlists = <DedicatedPlaylist>[];
  bool _loaded = false;
  int _idSeed = 0;

  List<DedicatedPlaylist> get playlists => List.unmodifiable(_playlists);

  bool get loaded => _loaded;

  int get playlistCount => _playlists.length;

  DedicatedPlaylist? playlistById(String id) {
    for (final playlist in _playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  /// 某作品的专门播放列表（专辑模式使用）。
  List<DedicatedPlaylist> playlistsForWork(int workId) => [
    for (final playlist in _playlists)
      if (playlist.workId == workId) playlist,
  ];

  /// 跨作品的独立列表（资料库新建）。
  List<DedicatedPlaylist> get crossWorkPlaylists => [
    for (final playlist in _playlists)
      if (playlist.workId == null) playlist,
  ];

  bool hasPlaylistsForWork(int workId) =>
      _playlists.any((playlist) => playlist.workId == workId);

  Future<void> initialize() async {
    if (_loaded) return;
    try {
      final data = await _store.read();
      final list = data['playlists'];
      if (list is List) {
        for (final item in list.whereType<Map>()) {
          final playlist = DedicatedPlaylist.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (playlist.id.isEmpty) continue;
          _playlists.add(playlist);
        }
      }
    } catch (_) {
      // 读取失败视为空。
    }
    _loaded = true;
    notifyListeners();
  }

  String _newId() {
    _idSeed += 1;
    return 'dp_${DateTime.now().microsecondsSinceEpoch}_$_idSeed';
  }

  /// 新建列表；[workId] 非空表示单作品列表（专辑模式）。
  Future<DedicatedPlaylist> createPlaylist({
    required String name,
    int? workId,
    String workTitle = '',
    List<PlaylistEntry> entries = const <PlaylistEntry>[],
  }) async {
    final now = DateTime.now();
    final trimmed = name.trim();
    final playlist = DedicatedPlaylist(
      id: _newId(),
      name: trimmed.isEmpty ? '未命名播放列表' : trimmed,
      workId: workId,
      workTitle: workTitle,
      entries: _dedupe(entries),
      createdAt: now,
      updatedAt: now,
    );
    _playlists.insert(0, playlist);
    if (_playlists.length > maxPlaylists) {
      _playlists.removeRange(maxPlaylists, _playlists.length);
    }
    await _persist();
    notifyListeners();
    return playlist;
  }

  Future<void> renamePlaylist(String id, String name) async {
    final index = _indexOf(id);
    if (index < 0) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _playlists[index] = _playlists[index].copyWith(
      name: trimmed,
      updatedAt: DateTime.now(),
    );
    await _persist();
    notifyListeners();
  }

  Future<void> deletePlaylist(String id) async {
    final before = _playlists.length;
    _playlists.removeWhere((playlist) => playlist.id == id);
    if (_playlists.length == before) return;
    await _persist();
    notifyListeners();
  }

  /// 追加文件到列表（同一 trackKey 去重）；返回实际新增数量。
  Future<int> addEntries(String id, List<PlaylistEntry> entries) async {
    final index = _indexOf(id);
    if (index < 0 || entries.isEmpty) return 0;
    final playlist = _playlists[index];
    final existing = {for (final entry in playlist.entries) entry.trackKey};
    final merged = <PlaylistEntry>[...playlist.entries];
    var added = 0;
    for (final entry in entries) {
      if (entry.trackKey.isEmpty || existing.contains(entry.trackKey)) continue;
      existing.add(entry.trackKey);
      merged.add(entry);
      added += 1;
    }
    if (added == 0) return 0;
    if (merged.length > maxEntries) {
      merged.removeRange(maxEntries, merged.length);
    }
    _playlists[index] = playlist.copyWith(
      entries: merged,
      updatedAt: DateTime.now(),
    );
    await _persist();
    notifyListeners();
    return added;
  }

  Future<void> removeEntry(String id, String trackKey) async {
    final index = _indexOf(id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final next = playlist.entries
        .where((entry) => entry.trackKey != trackKey)
        .toList(growable: false);
    if (next.length == playlist.entries.length) return;
    _playlists[index] = playlist.copyWith(
      entries: next,
      updatedAt: DateTime.now(),
    );
    await _persist();
    notifyListeners();
  }

  /// ReorderableListView 语义：newIndex 为移除前的位置。
  Future<void> reorderEntries(String id, int oldIndex, int newIndex) async {
    final index = _indexOf(id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final entries = List<PlaylistEntry>.of(playlist.entries);
    if (oldIndex < 0 || oldIndex >= entries.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, entries.length - 1);
    if (target == oldIndex) return;
    final item = entries.removeAt(oldIndex);
    entries.insert(target, item);
    _playlists[index] = playlist.copyWith(
      entries: entries,
      updatedAt: DateTime.now(),
    );
    await _persist();
    notifyListeners();
  }

  /// 上移 / 下移一位（[delta] 为 -1 或 1）。
  Future<void> moveEntry(String id, int index, int delta) async {
    final playlist = playlistById(id);
    if (playlist == null) return;
    final target = index + delta;
    if (target < 0 || target >= playlist.entries.length) return;
    await reorderEntries(id, index, delta > 0 ? target + 1 : target);
  }

  Future<void> clearEntries(String id) async {
    final index = _indexOf(id);
    if (index < 0) return;
    final playlist = _playlists[index];
    if (playlist.entries.isEmpty) return;
    _playlists[index] = playlist.copyWith(
      entries: const <PlaylistEntry>[],
      updatedAt: DateTime.now(),
    );
    await _persist();
    notifyListeners();
  }

  /// 列表本身排序（资料库手动整理）。
  Future<void> reorderPlaylists(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _playlists.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, _playlists.length - 1);
    if (target == oldIndex) return;
    final item = _playlists.removeAt(oldIndex);
    _playlists.insert(target, item);
    await _persist();
    notifyListeners();
  }

  int _indexOf(String id) =>
      _playlists.indexWhere((playlist) => playlist.id == id);

  List<PlaylistEntry> _dedupe(List<PlaylistEntry> entries) {
    final seen = <String>{};
    final result = <PlaylistEntry>[];
    for (final entry in entries) {
      if (entry.trackKey.isEmpty || !seen.add(entry.trackKey)) continue;
      result.add(entry);
    }
    return result;
  }

  Future<void> _persist() async {
    _store.write({
      'playlists': _playlists.map((playlist) => playlist.toJson()).toList(),
    });
    await _store.flush();
  }
}
