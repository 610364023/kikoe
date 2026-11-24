// 播放控制器（桌面模拟模式）行为测试：
// - 曲目播完自动进入下一首（不依赖 completed 事件里的 playing 状态）
// - 播到结尾后再次播放会从头开始
// - 删除正在播放的曲目时，历史记录归属于被删曲目而不是下一首
//
// Windows/Linux 上 just_audio 无原生实现，控制器进入模拟模式（计时推进），
// 因此这些用例无需真实音频、无需联网。
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/collection.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/media/media_resolver.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:kikoe/state/playback/playback_controller.dart';
import 'package:kikoe/state/playback/player_controller.dart';

import 'helpers/test_env.dart';

PlayableTrack _track(Work work, String hash, int seconds) {
  final node = TrackNode(
    type: 'audio',
    hash: hash,
    title: 'Track_$hash.mp3',
    workId: work.id,
    workTitle: work.title,
    mediaStreamUrl: 'https://media.example/$hash.mp3',
    mediaDownloadUrl: 'https://media.example/$hash.mp3',
    durationSeconds: seconds.toDouble(),
    sizeBytes: 1024,
  );
  return PlayableTrack(work: work, audio: node, index: 0);
}

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 8),
  String? reason,
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > timeout) {
      throw StateError('timeout: ${reason ?? 'condition not met'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  late AppServices services;
  late PlaybackController controller;
  late List<HistoryEntry> history;

  setUp(() async {
    await setUpTestEnvironment();
    final settings = await AppSettings.load();
    final api = KikoeruApi(baseUrl: 'https://fake.test');
    final cache = LyricCache();
    final markerStore = MarkerStore();
    services = AppServices(
      settings: settings,
      auth: AuthState(api: api, settings: settings),
      api: api,
      lyricCache: cache,
      subtitles: SubtitleRepository(api: api, cache: cache),
      tagCatalog: TagCatalog(api: api),
      markerStore: markerStore,
      persistentPlaylist: PersistentPlaylistStore(),
      dedicatedPlaylists: DedicatedPlaylistStore(),
    );
    history = <HistoryEntry>[];
    controller = createPlaybackController(
      services,
      mediaResolver: MediaResolver(services),
      onHistory: history.add,
    );
  });

  tearDown(() {
    controller.dispose();
    services.auth.dispose();
    services.api.dispose();
    services.settings.dispose();
  });

  test('曲目播完自动进入下一首并保持播放', () async {
    final work = Work(id: 1, title: '作品', sourceId: 'RJ00000001');
    final first = buildPlaybackTrack(
      work: work,
      playableTrack: _track(work, 'a', 1),
    );
    final second = buildPlaybackTrack(
      work: work,
      playableTrack: _track(work, 'b', 30),
    );
    await controller.playQueue([first, second], startIndex: 0);
    expect(controller.currentIndex, 0);
    await _waitUntil(
      () => controller.currentIndex == 1,
      timeout: const Duration(seconds: 6),
      reason: '播放结束后应自动切到第二首',
    );
    expect(controller.current?.trackKey, 'b');
    expect(controller.isPlaying, isTrue, reason: '自动连播应继续播放');
  });

  test('播到结尾后再次播放会从头开始', () async {
    final work = Work(id: 2, title: '作品', sourceId: 'RJ00000002');
    final track = buildPlaybackTrack(
      work: work,
      playableTrack: _track(work, 'end', 1),
    );
    await controller.playQueue([track], startIndex: 0);
    // 默认是列表循环；本用例验证“播到结尾后暂停”，先关闭循环。
    await controller.setRepeatMode(RepeatMode.off);
    expect(controller.duration, const Duration(seconds: 1));
    await _waitUntil(
      () => !controller.isPlaying && controller.position >= controller.duration,
      timeout: const Duration(seconds: 6),
      reason: '单曲播放到结尾后应暂停',
    );
    await controller.play();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(controller.isPlaying, isTrue);
    expect(
      controller.position,
      lessThan(controller.duration),
      reason: '重新播放应从 0 开始，而不是停在结尾',
    );
  });

  test('删除正在播放的曲目：历史归属于被删曲目', () async {
    final work = Work(id: 3, title: '作品', sourceId: 'RJ00000003');
    final first = buildPlaybackTrack(
      work: work,
      playableTrack: _track(work, 'first', 60),
    );
    final second = buildPlaybackTrack(
      work: work,
      playableTrack: _track(work, 'second', 60),
    );
    await controller.playQueue([first, second], startIndex: 0);
    await _waitUntil(
      () => controller.position > Duration.zero,
      timeout: const Duration(seconds: 4),
      reason: '开始播放',
    );
    await controller.removeAt(0);
    HistoryEntry? entry;
    for (final item in history) {
      if (item.work.id == work.id) entry = item;
    }
    expect(entry, isNotNull);
    expect(entry!.trackKey, 'first');
    expect(entry.positionMs, greaterThan(0));
  });
}
