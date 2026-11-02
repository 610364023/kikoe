import 'package:flutter/foundation.dart';

/// 当前播放来源的播放列表名（用于播放页顶栏 / 迷你播放器显示）。
///
/// - 从「专门播放列表」开始播放时记录列表名；
/// - 从作品直接播放（播放全部 / 单曲）时清空 → UI 回退显示作品标题；
/// - 只影响展示，不参与播放队列逻辑。
class PlaybackSourceState extends ChangeNotifier {
  String? _playlistName;

  /// 当前播放来源的播放列表名；null 表示非播放列表来源。
  String? get playlistName => _playlistName;

  bool get fromPlaylist => _playlistName != null && _playlistName!.isNotEmpty;

  /// 设置来源列表名；传 null 清空（回退作品标题）。
  void setPlaylistName(String? name) {
    final normalized = (name ?? '').trim();
    final value = normalized.isEmpty ? null : normalized;
    if (_playlistName == value) return;
    _playlistName = value;
    notifyListeners();
  }

  void clear() => setPlaylistName(null);
}
