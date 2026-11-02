import 'package:flutter/foundation.dart';

import '../data/models/dedicated_playlist.dart';
import '../services/playlist/dedicated_playlist_store.dart';

/// 专门播放列表状态：UI 层统一入口（资料库播放列表 Tab / 详情页专辑模式）。
class PlaylistState extends ChangeNotifier {
  PlaylistState({required DedicatedPlaylistStore store}) : _store = store {
    _store.addListener(_onStoreChanged);
  }

  final DedicatedPlaylistStore _store;

  void _onStoreChanged() => notifyListeners();

  bool get loaded => _store.loaded;

  List<DedicatedPlaylist> get playlists => _store.playlists;

  int get playlistCount => _store.playlistCount;

  DedicatedPlaylist? playlistById(String id) => _store.playlistById(id);

  /// 单作品专门播放列表（详情页专辑模式纵向排列）。
  List<DedicatedPlaylist> playlistsForWork(int workId) =>
      _store.playlistsForWork(workId);

  bool workHasPlaylists(int workId) => _store.hasPlaylistsForWork(workId);

  List<DedicatedPlaylist> get crossWorkPlaylists => _store.crossWorkPlaylists;

  Future<void> initialize() => _store.initialize();

  Future<DedicatedPlaylist> createPlaylist({
    required String name,
    int? workId,
    String workTitle = '',
    List<PlaylistEntry> entries = const <PlaylistEntry>[],
  }) => _store.createPlaylist(
    name: name,
    workId: workId,
    workTitle: workTitle,
    entries: entries,
  );

  Future<void> renamePlaylist(String id, String name) =>
      _store.renamePlaylist(id, name);

  Future<void> deletePlaylist(String id) => _store.deletePlaylist(id);

  Future<int> addEntries(String id, List<PlaylistEntry> entries) =>
      _store.addEntries(id, entries);

  Future<void> removeEntry(String id, String trackKey) =>
      _store.removeEntry(id, trackKey);

  Future<void> reorderEntries(String id, int oldIndex, int newIndex) =>
      _store.reorderEntries(id, oldIndex, newIndex);

  Future<void> moveEntry(String id, int index, int delta) =>
      _store.moveEntry(id, index, delta);

  Future<void> clearEntries(String id) => _store.clearEntries(id);

  Future<void> reorderPlaylists(int oldIndex, int newIndex) =>
      _store.reorderPlaylists(oldIndex, newIndex);
}
