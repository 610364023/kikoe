import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/storage/local_store.dart';
import '../../data/models/playback_track.dart';

/// 按文件（`workId/trackKey`）记录声道合并开关状态。
class AudioChannelStore extends ChangeNotifier {
  AudioChannelStore({LocalJsonStore? store})
    : _store = store ?? LocalJsonStore('audio_channel_preferences');

  final LocalJsonStore _store;
  final Set<String> _monoKeys = <String>{};
  bool _loaded = false;

  bool get loaded => _loaded;

  static String keyForTrack(PlaybackTrack track) =>
      '${track.workId}/${track.trackKey}';

  Future<void> initialize() async {
    if (_loaded) return;
    try {
      final data = await _store.read();
      final raw = data['monoKeys'];
      _monoKeys.clear();
      if (raw is List) {
        for (final item in raw) {
          final key = item?.toString() ?? '';
          if (key.isNotEmpty) {
            _monoKeys.add(key);
          }
        }
      }
    } catch (error) {
      debugPrint('[audio_channel] 读取声道偏好失败: $error');
    }
    _loaded = true;
    notifyListeners();
  }

  bool isMonoForKey(String key) => _monoKeys.contains(key);

  bool isMonoForTrack(PlaybackTrack track) =>
      _monoKeys.contains(keyForTrack(track));

  Future<void> setMonoForTrack(PlaybackTrack track, bool enabled) async {
    final key = keyForTrack(track);
    final changed = enabled ? _monoKeys.add(key) : _monoKeys.remove(key);
    if (!changed) return;
    notifyListeners();
    _store.write(<String, dynamic>{'monoKeys': _monoKeys.toList()..sort()});
  }

  Future<void> clear() async {
    _monoKeys.clear();
    notifyListeners();
    await _store.clear();
  }

  Future<void> flush() => _store.flush();

  @override
  void dispose() {
    unawaited(_store.dispose());
    super.dispose();
  }
}
