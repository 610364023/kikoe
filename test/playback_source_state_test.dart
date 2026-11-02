import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/state/playback_source_state.dart';

void main() {
  test('初始为空，setPlaylistName 更新并通知，重复设置不通知', () {
    final state = PlaybackSourceState();
    addTearDown(state.dispose);
    var notified = 0;
    state.addListener(() => notified++);

    expect(state.playlistName, isNull);
    expect(state.fromPlaylist, isFalse);

    state.setPlaylistName('我的播放列表');
    expect(state.playlistName, '我的播放列表');
    expect(state.fromPlaylist, isTrue);
    expect(notified, 1);

    // 相同值不重复通知。
    state.setPlaylistName('我的播放列表');
    expect(notified, 1);

    // 空白值归一化为 null。
    state.setPlaylistName('   ');
    expect(state.playlistName, isNull);
    expect(state.fromPlaylist, isFalse);
    expect(notified, 2);
  });

  test('clear 清空来源并通知', () {
    final state = PlaybackSourceState();
    addTearDown(state.dispose);
    var notified = 0;
    state.addListener(() => notified++);

    state.setPlaylistName('列表 A');
    state.clear();
    expect(state.playlistName, isNull);
    expect(state.fromPlaylist, isFalse);
    expect(notified, 2);

    // 已是空时 clear 不通知。
    state.clear();
    expect(notified, 2);
  });
}
