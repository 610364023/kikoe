import 'package:flutter/foundation.dart';

import '../data/models/playback_track.dart';
import '../services/playback/persistent_playlist_store.dart';

/// 资料库「播放列表」状态：持久化播放记录（跨作品）。
class PlaybackListState extends ChangeNotifier {
  PlaybackListState({required PersistentPlaylistStore store}) : _store = store {
    _store.addListener(_onStoreChanged);
  }

  final PersistentPlaylistStore _store;

  void _onStoreChanged() => notifyListeners();

  List<PlaybackTrack> get tracks => _store.tracks;

  bool get isEmpty => _store.tracks.isEmpty;

  Future<void> initialize() async {
    await _store.initialize();
  }

  Future<void> record(PlaybackTrack track) => _store.record(track);

  Future<void> remove(String trackKey) => _store.remove(trackKey);

  Future<void> clear() => _store.clear();
}

