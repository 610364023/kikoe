import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/services/audio/audio_channel_bridge.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/media/media_resolver.dart';
import 'package:kikoe/services/playback/audio_channel_store.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:kikoe/state/playback/player_controller.dart';

import 'helpers/test_env.dart';

PlaybackTrack _buildTrack(int workId, String key) {
  return PlaybackTrack(
    workId: workId,
    workTitle: '作品$workId',
    workNo: 'RJ00000$workId',
    trackKey: key,
    trackTitle: '曲目$key',
    url: 'https://fake.test/$workId/$key.mp3',
    duration: const Duration(seconds: 30),
  );
}

void main() {
  setUp(() async {
    await setUpTestEnvironment();
  });

  test('AudioChannelStore 按文件持久化声道合并开关', () async {
    final trackA = _buildTrack(101, 'a.mp3');
    final trackB = _buildTrack(101, 'b.mp3');

    final store1 = AudioChannelStore();
    await store1.initialize();
    expect(store1.isMonoForTrack(trackA), isFalse);
    expect(store1.isMonoForTrack(trackB), isFalse);

    await store1.setMonoForTrack(trackA, true);
    expect(store1.isMonoForTrack(trackA), isTrue);
    expect(store1.isMonoForTrack(trackB), isFalse);
    await store1.flush();
    store1.dispose();

    final store2 = AudioChannelStore();
    await store2.initialize();
    expect(store2.isMonoForTrack(trackA), isTrue);
    expect(store2.isMonoForTrack(trackB), isFalse);

    await store2.setMonoForTrack(trackA, false);
    await store2.flush();
    store2.dispose();

    final store3 = AudioChannelStore();
    await store3.initialize();
    expect(store3.isMonoForTrack(trackA), isFalse);
    store3.dispose();
  });

  test('KikoPlaybackController 切歌时按文件恢复声道合并状态并通知原生桥接', () async {
    final settings = await AppSettings.load();
    final api = KikoeruApi(baseUrl: 'https://fake.test');
    final cache = LyricCache();
    final audioChannels = AudioChannelStore();
    await audioChannels.initialize();
    final services = AppServices(
      settings: settings,
      auth: AuthState(api: api, settings: settings),
      api: api,
      lyricCache: cache,
      subtitles: SubtitleRepository(api: api, cache: cache),
      tagCatalog: TagCatalog(api: api),
      markerStore: MarkerStore(),
      persistentPlaylist: PersistentPlaylistStore(),
      dedicatedPlaylists: DedicatedPlaylistStore(),
      audioChannels: audioChannels,
    );

    final bridgeCalls = <bool>[];
    final controller = createPlaybackController(
      services,
      mediaResolver: MediaResolver(services),
      audioChannelBridge: AudioChannelBridge(
        onSetMonoEnabled: (enabled) async => bridgeCalls.add(enabled),
      ),
    );

    final trackA = _buildTrack(201, 'track_a.mp3');
    final trackB = _buildTrack(201, 'track_b.mp3');

    await controller.playQueue([trackA, trackB], startIndex: 0, play: false);
    expect(controller.monoChannelEnabled, isFalse);

    await controller.setMonoChannelEnabled(true);
    expect(controller.monoChannelEnabled, isTrue);
    expect(audioChannels.isMonoForTrack(trackA), isTrue);
    expect(audioChannels.isMonoForTrack(trackB), isFalse);
    expect(bridgeCalls.last, isTrue);

    await controller.playAt(1);
    expect(controller.current?.trackKey, 'track_b.mp3');
    expect(controller.monoChannelEnabled, isFalse);
    expect(bridgeCalls.last, isFalse);

    await controller.playAt(0);
    expect(controller.current?.trackKey, 'track_a.mp3');
    expect(controller.monoChannelEnabled, isTrue);
    expect(bridgeCalls.last, isTrue);

    await controller.clearQueue();
    expect(controller.monoChannelEnabled, isFalse);
    expect(bridgeCalls.last, isFalse);

    controller.dispose();
    services.auth.dispose();
    services.api.dispose();
    services.settings.dispose();
  });
}
