import 'package:flutter/foundation.dart';

import '../../core/storage/local_store.dart';
import '../../data/models/playback_track.dart';

/// 持久化播放列表：记录播放过的文件（跨作品），与播放页队列同构。
///
/// 新播放的曲目追加到末尾（重复曲目移动到末尾），最多保留 [maxItems] 条。
class PersistentPlaylistStore extends ChangeNotifier {
  PersistentPlaylistStore({this.maxItems = 500});

  final int maxItems;

  final LocalJsonStore _store = LocalJsonStore('persistent_playlist');
  final List<PlaybackTrack> _tracks = [];
  bool _loaded = false;

  List<PlaybackTrack> get tracks => List.unmodifiable(_tracks);

  bool get loaded => _loaded;

  Future<void> initialize() async {
    if (_loaded) return;
    try {
      final data = await _store.read();
      final list = data['tracks'];
      if (list is List) {
        for (final item in list.whereType<Map>()) {
          final track = PlaybackTrack.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (track.trackKey.isEmpty) continue;
          _tracks.add(track);
        }
      }
    } catch (_) {
      // 读取失败视为空列表。
    }
    _loaded = true;
    notifyListeners();
  }

  /// 记录一次播放（已存在则移动到末尾）。
  Future<void> record(PlaybackTrack track) async {
    if (track.trackKey.isEmpty) return;
    _tracks.removeWhere((e) => e.trackKey == track.trackKey);
    _tracks.add(track);
    if (_tracks.length > maxItems) {
      _tracks.removeRange(0, _tracks.length - maxItems);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String trackKey) async {
    final before = _tracks.length;
    _tracks.removeWhere((e) => e.trackKey == trackKey);
    if (_tracks.length != before) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> clear() async {
    if (_tracks.isEmpty) return;
    _tracks.clear();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    _store.write({
      'tracks': _tracks.map((e) => e.toJson()).toList(),
    });
    await _store.flush();
  }
}

