import 'dart:convert';

import 'package:flutter/material.dart' show Color, ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/db/app_database.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/core/storage/secure_store.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/auth.dart';
import 'package:kikoe/data/models/collection.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/data/models/work.dart';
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
import 'package:kikoe/state/playback_source_state.dart';
import 'package:kikoe/state/search_state.dart';
import 'package:kikoe/state/work_list_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_api.dart';
import 'helpers/test_env.dart';

Work _work(
  int id, {
  String? title,
  bool nsfw = false,
  bool hasSubtitle = false,
}) =>
    Work(id: id, title: title ?? '作品$id', nsfw: nsfw, hasSubtitle: hasSubtitle);

void main() {
  late FakeKikoeruApi api;
  late AppSettings settings;

  setUp(() async {
    await setUpTestEnvironment();
    await SecureStore.instance.deleteAll();
    api = FakeKikoeruApi(works: [_work(1), _work(2), _work(3, nsfw: true)]);
    settings = await AppSettings.load();
  });

  group('AppSettings', () {
    test('默认值', () {
      expect(settings.themeMode, ThemeMode.system);
      expect(settings.useDynamicColor, isTrue);
      expect(settings.seedColor, isNull);
      expect(settings.blurNsfwCovers, isFalse);
      expect(settings.pageSize, ApiDefaults.pageSize);
      expect(settings.defaultOrder, WorkOrder.createDate);
      expect(settings.defaultSort, SortDirection.desc);
      expect(settings.homeFeedSource, HomeFeedSource.latest);
      expect(settings.hideNsfwInHome, isFalse);
      expect(settings.preferLowQuality, isTrue);
      expect(settings.autoPlayNext, isTrue);
      expect(settings.keepScreenOn, isTrue);
      expect(settings.sleepFadeOut, isTrue);
      expect(settings.playbackSpeed, 1.0);
      expect(settings.lyricFontSize, 17.0);
      expect(settings.lyricCenter, isTrue);
      expect(settings.showLyricInNotification, isTrue);
      expect(settings.maxConcurrentDownloads, 3);
      expect(settings.downloadSubtitles, isTrue);
      expect(settings.audioCacheLimitMb, 2048);
      expect(settings.enableStreamCache, isTrue);
      expect(settings.serverUrl, ApiDefaults.defaultBaseUrl);
      expect(settings.autoGuestLogin, isFalse);
      expect(settings.searchHistoryLimit, 20);
      expect(settings.asrBaseUrl, 'https://api.openai.com/v1');
      expect(settings.asrModel, 'whisper-1');
      expect(settings.asrLanguage, 'ja');
      expect(settings.asrChunkSeconds, 600);
      expect(settings.asrConcurrency, 2);
      expect(settings.asrAutoSave, isTrue);
      expect(settings.hasAsrApiKey, isFalse);
      expect(settings.welcomeCompleted, isFalse);
    });

    test('setter 持久化并可在新实例读取', () async {
      settings
        ..themeMode = ThemeMode.dark
        ..useDynamicColor = false
        ..seedColorValue = 0xFFE05A7A
        ..blurNsfwCovers = false
        ..pageSize = 12
        ..defaultOrder = WorkOrder.dlCount
        ..defaultSort = SortDirection.asc
        ..homeFeedSource = HomeFeedSource.popular
        ..hideNsfwInHome = true
        ..preferLowQuality = true
        ..autoPlayNext = false
        ..keepScreenOn = false
        ..sleepFadeOut = false
        ..playbackSpeed = 1.5
        ..lyricFontSize = 20
        ..lyricCenter = false
        ..showLyricInNotification = false
        ..maxConcurrentDownloads = 5
        ..downloadSubtitles = false
        ..audioCacheLimitMb = 1024
        ..enableStreamCache = false
        ..serverUrl = 'http://192.168.1.2:8888'
        ..autoGuestLogin = true
        ..asrBaseUrl = 'https://asr.test/v1'
        ..asrModel = 'whisper-large-v3'
        ..asrLanguage = 'zh'
        ..asrChunkSeconds = 300
        ..asrConcurrency = 4
        ..asrAutoSave = false
        ..hasAsrApiKey = true;
      expect(settings.seedColor, const Color(0xFFE05A7A));
      await settings.flush();
      final reloaded = await AppSettings.load();
      expect(reloaded.themeMode, ThemeMode.dark);
      expect(reloaded.useDynamicColor, isFalse);
      expect(reloaded.seedColorValue, 0xFFE05A7A);
      expect(reloaded.blurNsfwCovers, isFalse);
      expect(reloaded.pageSize, 12);
      expect(reloaded.defaultOrder, WorkOrder.dlCount);
      expect(reloaded.defaultSort, SortDirection.asc);
      expect(reloaded.homeFeedSource, HomeFeedSource.popular);
      expect(reloaded.hideNsfwInHome, isTrue);
      expect(reloaded.preferLowQuality, isTrue);
      expect(reloaded.autoPlayNext, isFalse);
      expect(reloaded.keepScreenOn, isFalse);
      expect(reloaded.sleepFadeOut, isFalse);
      expect(reloaded.playbackSpeed, 1.5);
      expect(reloaded.lyricFontSize, 20);
      expect(reloaded.lyricCenter, isFalse);
      expect(reloaded.showLyricInNotification, isFalse);
      expect(reloaded.maxConcurrentDownloads, 5);
      expect(reloaded.downloadSubtitles, isFalse);
      expect(reloaded.audioCacheLimitMb, 1024);
      expect(reloaded.enableStreamCache, isFalse);
      expect(reloaded.serverUrl, 'http://192.168.1.2:8888');
      expect(reloaded.autoGuestLogin, isTrue);
      expect(reloaded.asrBaseUrl, 'https://asr.test/v1');
      expect(reloaded.asrModel, 'whisper-large-v3');
      expect(reloaded.asrLanguage, 'zh');
      expect(reloaded.asrChunkSeconds, 300);
      expect(reloaded.asrConcurrency, 4);
      expect(reloaded.asrAutoSave, isFalse);
      expect(reloaded.hasAsrApiKey, isTrue);
    });

    test('updateHomeFeed 一次性保存数据源与排序（单次通知）', () async {
      var notifications = 0;
      void listener() => notifications++;
      settings.addListener(listener);
      settings.updateHomeFeed(
        source: HomeFeedSource.recommend,
        order: WorkOrder.release,
        sort: SortDirection.asc,
      );
      expect(notifications, 1);
      expect(settings.homeFeedSource, HomeFeedSource.recommend);
      expect(settings.defaultOrder, WorkOrder.release);
      expect(settings.defaultSort, SortDirection.asc);
      // 值未变化时不重复通知，避免首页信息流被无谓重建。
      settings.updateHomeFeed(
        source: HomeFeedSource.recommend,
        order: WorkOrder.release,
        sort: SortDirection.asc,
      );
      expect(notifications, 1);
      await settings.flush();
      final reloaded = await AppSettings.load();
      expect(reloaded.homeFeedSource, HomeFeedSource.recommend);
      expect(reloaded.defaultOrder, WorkOrder.release);
      expect(reloaded.defaultSort, SortDirection.asc);
      settings.removeListener(listener);
    });

    test('seedColorValue 可清除', () async {
      settings.seedColorValue = 0xFF000000;
      expect(settings.seedColorValue, 0xFF000000);
      settings.seedColorValue = null;
      expect(settings.seedColor, isNull);
    });

    test('extra 扩展键与类型回退', () async {
      expect(settings.extra<int>('missing', 7), 7);
      settings.setExtra('answer', 42);
      expect(settings.extra<int>('answer', 0), 42);
      settings.setExtra('ratio', 0.25);
      expect(settings.extra<double>('ratio', 0), 0.25);
      settings.setExtra('flag', true);
      expect(settings.extra<bool>('flag', false), isTrue);
      // 字符串可被解析为 int / bool。
      settings.setExtra('numText', '15');
      expect(settings.extra<int>('numText', 0), 15);
      settings.setExtra('boolText', 'true');
      expect(settings.extra<bool>('boolText', false), isTrue);
      expect(settings.raw['answer'], 42);
    });

    test('损坏的存储 JSON 回退默认值', () async {
      SharedPreferences.setMockInitialValues({
        StorageKeys.settings: 'not-json',
      });
      final loaded = await AppSettings.load();
      expect(loaded.serverUrl, ApiDefaults.defaultBaseUrl);
      expect(loaded.pageSize, ApiDefaults.pageSize);
      expect(loaded.welcomeCompleted, isFalse);
    });

    test('welcomeCompleted：全新安装重启仍为 false，旧配置升级自动跳过', () async {
      // 全新安装（空 prefs）加载后未完成引导：再次加载仍应停留在 false，
      // 不会因为写入了迁移键而被误判成老用户。
      final freshFirst = await AppSettings.load();
      expect(freshFirst.welcomeCompleted, isFalse);
      final freshSecond = await AppSettings.load();
      expect(freshSecond.welcomeCompleted, isFalse);

      freshSecond.welcomeCompleted = true;
      await freshSecond.flush();
      final completed = await AppSettings.load();
      expect(completed.welcomeCompleted, isTrue);

      // 模拟旧版本用户（已存过设置，但 JSON 中尚无 welcomeCompleted 键）。
      SharedPreferences.setMockInitialValues({
        StorageKeys.settings: jsonEncode({'asrLineLimitV2Migrated': true}),
      });
      final upgraded = await AppSettings.load();
      expect(upgraded.welcomeCompleted, isTrue);
    });
  });

  group('AuthState', () {
    test('无会话且未开启游客时初始化为未登录', () async {
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.isLoggedIn, isFalse);
      expect(auth.isGuest, isFalse);
      expect(auth.user.name, '未登录');
      expect(auth.error, isNull);
      auth.dispose();
    });

    test('开启 autoGuestLogin 时自动游客登录', () async {
      settings.autoGuestLogin = true;
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      expect(auth.status, AuthStatus.guest);
      expect(auth.isGuest, isTrue);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.isLoggedIn, isFalse);
      expect(api.token, 'fake-token');
      auth.dispose();
    });

    test('登录成功/失败/退出', () async {
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      expect(await auth.login('alice', 'pw'), isTrue);
      expect(auth.status, AuthStatus.authenticated);
      expect(auth.isLoggedIn, isTrue);
      expect(auth.user.name, 'alice');
      expect(auth.error, isNull);
      await auth.logout();
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.isLoggedIn, isFalse);
      expect(api.token, isNull);

      api.loginSucceeds = false;
      expect(await auth.login('alice', 'bad'), isFalse);
      // 注：ApiException(unauthorized) 的 friendlyMessage 是通用登录失效文案，
      // 「账号或密码错误」的具体原因保留在 e.message 中（已知 UX 小问题）。
      expect(auth.error, '登录状态已失效，请重新登录');
      auth.clearError();
      expect(auth.error, isNull);
      auth.dispose();
    });

    test('已存 token 校验通过后恢复登录态', () async {
      await SecureStore.instance.write(
        StorageKeys.secureToken,
        jsonEncode({
          'token': 'stored-token',
          'user': {'name': 'stored-user', 'group': 'user'},
        }),
      );
      api.tokenValid = true;
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      expect(auth.status, AuthStatus.authenticated);
      expect(auth.user.name, 'stored-user');
      expect(api.token, 'stored-token');
      auth.dispose();
    });

    test('已存 token 失效且无凭据时变为未登录', () async {
      await SecureStore.instance.write(
        StorageKeys.secureToken,
        jsonEncode({
          'token': 'expired-token',
          'user': {'name': 'old', 'group': 'user'},
        }),
      );
      api.tokenValid = false;
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.session, isNull);
      auth.dispose();
    });

    test('changeServer 归一化地址并清理登录态', () async {
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      await auth.login('alice', 'pw');
      final ok = await auth.changeServer('http://192.168.1.9:8888/api');
      expect(ok, isTrue);
      expect(auth.serverUrl, 'http://192.168.1.9:8888');
      expect(settings.serverUrl, 'http://192.168.1.9:8888');
      expect(api.baseUrl, 'http://192.168.1.9:8888');
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.session, isNull);
      auth.dispose();
    });

    test('changeServer 传入凭据时直接登录', () async {
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      final ok = await auth.changeServer(
        'http://192.168.1.9:8888',
        name: 'bob',
        password: 'pw',
      );
      expect(ok, isTrue);
      expect(auth.status, AuthStatus.authenticated);
      expect(auth.user.name, 'bob');
      auth.dispose();
    });

    test('401 回调在未开启游客时给出失效提示', () async {
      final auth = AuthState(api: api, settings: settings);
      await auth.initialize();
      expect(api.onUnauthorized, isNotNull);
      await api.onUnauthorized!();
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.error, '登录状态已失效，请重新登录');
      auth.dispose();
    });

    test('dispose 移除 401 回调', () {
      final auth = AuthState(api: api, settings: settings);
      auth.dispose();
      expect(api.onUnauthorized, isNull);
    });
  });

  group('SearchState', () {
    late SearchState search;

    setUp(() async {
      search = SearchState(api: api, historyLimit: 3);
      await waitUntil(() => !search.historyLoading, reason: '搜索历史加载');
    });

    tearDown(() {
      search.dispose();
    });

    test('初始历史为空', () {
      expect(search.history, isEmpty);
      expect(search.historyLoading, isFalse);
      expect(search.hasResults, isFalse);
      expect(search.controller, isNull);
    });

    test('提交搜索创建控制器并记录历史', () async {
      await search.submit('  作品  ');
      expect(search.keyword, '作品');
      expect(search.hasResults, isTrue);
      expect(search.controller, isNotNull);
      expect(search.controller!.query.keyword, '作品');
      expect(search.works.length, 3);
      expect(search.history.first.keyword, '作品');
      expect(search.isWorkCode, isFalse);

      await search.submit('RJ01707990');
      expect(search.isWorkCode, isTrue);
      expect(search.history.first.keyword, 'RJ01707990');
      expect(search.history.length, 2);
    });

    test('历史去重、限量与删除', () async {
      for (final keyword in ['a', 'b', 'c', 'd', 'a']) {
        await search.submit(keyword);
      }
      expect(search.history.length, 3);
      expect(search.history.map((e) => e.keyword).toList(), ['a', 'd', 'c']);
      await search.removeHistory('d');
      expect(search.history.map((e) => e.keyword).toList(), ['a', 'c']);
      await search.clearHistory();
      expect(search.history, isEmpty);
    });

    test('applyQuery / loadMore / refresh / clearResults', () async {
      await search.submit('作品');
      await search.applyQuery(
        const WorkQuery(keyword: '作品', order: WorkOrder.dlCount, pageSize: 10),
      );
      expect(search.keyword, '作品');
      expect(search.controller!.query.order, WorkOrder.dlCount);
      expect(search.works.length, 3);
      await search.refresh();
      expect(search.works.length, 3);
      search.clearResults();
      expect(search.controller, isNull);
      expect(search.keyword, '');
      expect(search.hasResults, isFalse);
    });

    test('搜索历史持久化到本地文件', () async {
      await search.submit('持久化关键词');
      // _persistHistory 先 flush 再 write，write 有 300ms 合并窗口。
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final restored = SearchState(api: api, historyLimit: 20);
      await waitUntil(() => !restored.historyLoading, reason: '历史文件读取');
      expect(restored.history.map((e) => e.keyword), contains('持久化关键词'));
      restored.dispose();
    });

    test('loadTags 按 count 降序排序', () async {
      final tagApi = _TagApi();
      final state = SearchState(api: tagApi, historyLimit: 5);
      await waitUntil(() => !state.historyLoading, reason: '历史加载');
      final tags = await state.loadTags();
      expect(tags.map((t) => t.name).toList(), ['多', '中', '少']);
      final cached = await state.loadTags();
      expect(cached.length, 3);
      expect(tagApi.tagCalls, 1, reason: '缓存命中不重复请求');
      await state.loadTags(force: true);
      expect(tagApi.tagCalls, 2);
      state.dispose();
    });
  });

  group('CollectionState', () {
    late CollectionState collection;

    setUp(() async {
      collection = CollectionState();
      await waitUntil(() => collection.loaded, reason: '收藏数据加载');
    });

    tearDown(() {
      collection.dispose();
    });

    test('收藏切换与查询', () async {
      final work = _work(1);
      expect(collection.loaded, isTrue);
      expect(collection.isFavorite(1), isFalse);
      expect(await collection.toggleFavorite(work), isTrue);
      expect(collection.isFavorite(1), isTrue);
      expect(collection.favoriteCount, 1);
      expect(collection.favorites.single.work.id, 1);
      expect(await collection.toggleFavorite(work), isFalse);
      expect(collection.isFavorite(1), isFalse);
      await collection.toggleFavorite(work);
      await collection.removeFavorite(1);
      expect(collection.favorites, isEmpty);
    });

    test('歌单增删改查与成员管理', () async {
      final playlist = await collection.createPlaylist('  我的歌单  ');
      expect(playlist.name, '我的歌单');
      expect(collection.playlists.length, 1);
      await collection.createPlaylist('   ');
      expect(collection.playlists.first.name, '未命名歌单');
      await collection.renamePlaylist(playlist.id, '改名');
      final renamed = collection.playlists.firstWhere(
        (p) => p.id == playlist.id,
      );
      expect(renamed.name, '改名');

      await collection.addToPlaylist(playlist.id, _work(1));
      await collection.addToPlaylist(playlist.id, _work(2));
      await collection.addToPlaylist(playlist.id, _work(1));
      final playlistById = collection.playlists.firstWhere(
        (p) => p.id == playlist.id,
      );
      expect(playlistById.length, 2);
      expect(collection.isInPlaylist(playlist.id, 1), isTrue);
      await collection.removeFromPlaylist(playlist.id, 1);
      expect(collection.isInPlaylist(playlist.id, 1), isFalse);
      expect(
        collection.playlists.firstWhere((p) => p.id == playlist.id).length,
        1,
      );
      await collection.deletePlaylist(playlist.id);
      expect(collection.playlists.any((p) => p.id == playlist.id), isFalse);
    });

    test('播放历史记录、查询、清空', () async {
      HistoryEntry entry(int workId, int position) => HistoryEntry(
        work: _work(workId),
        trackKey: 'k$workId',
        trackTitle: '曲目',
        positionMs: position,
        durationMs: 100,
        updatedAt: DateTime.now(),
      );
      await collection.recordHistory(entry(1, 50));
      await collection.recordHistory(entry(2, 10));
      await collection.recordHistory(entry(1, 90));
      expect(collection.history.length, 2);
      expect(collection.history.first.work.id, 1);
      expect(collection.historyFor(1)?.positionMs, 90);
      expect(collection.historyFor(2), isNotNull);
      expect(collection.historyFor(9), isNull);
      expect(collection.hasHistory, isTrue);
      await collection.removeHistory(1);
      expect(collection.historyFor(1), isNull);
      await collection.clearHistory();
      expect(collection.history, isEmpty);
      expect(collection.hasHistory, isFalse);
    });

    test('收藏持久化到本地文件', () async {
      await collection.toggleFavorite(_work(42));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final restored = CollectionState();
      await waitUntil(() => restored.loaded, reason: '收藏文件读取');
      expect(restored.isFavorite(42), isTrue);
      expect(restored.favorites.single.work.id, 42);
      restored.dispose();
    });
  });

  group('AppPaths', () {
    test('初始化后各目录存在', () async {
      expect(await AppPaths.root.exists(), isTrue);
      expect(await AppPaths.lyrics.exists(), isTrue);
      expect(await AppPaths.audioCache.exists(), isTrue);
      expect(await AppPaths.downloads.exists(), isTrue);
      expect(await AppPaths.tmp.exists(), isTrue);
      final workDir = await AppPaths.workDownloadDir(99);
      expect(await workDir.exists(), isTrue);
      expect(workDir.path, contains('99'));
      await AppPaths.clearDirectory(AppPaths.tmp);
      expect(await AppPaths.tmp.list().isEmpty, isTrue);
      expect(
        await AppPaths.directorySize(AppPaths.lyrics),
        greaterThanOrEqualTo(0),
      );
    });
  });

  group('PlaybackSourceState', () {
    test('初始为空，setPlaylistName / clear 更新、去重并通知', () {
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

      state.setPlaylistName('我的播放列表');
      expect(notified, 1);

      state.setPlaylistName('   ');
      expect(state.playlistName, isNull);
      expect(state.fromPlaylist, isFalse);
      expect(notified, 2);

      state.setPlaylistName('列表 A');
      state.clear();
      expect(state.playlistName, isNull);
      expect(notified, 4);
      state.clear();
      expect(notified, 4);
    });
  });

  group('AudioChannelStore', () {
    PlaybackTrack buildTrack(int workId, String key) => PlaybackTrack(
      workId: workId,
      workTitle: '作品$workId',
      workNo: 'RJ00000$workId',
      trackKey: key,
      trackTitle: '曲目$key',
      url: 'https://fake.test/$workId/$key.mp3',
      duration: const Duration(seconds: 30),
    );

    test('按文件持久化声道合并开关', () async {
      final trackA = buildTrack(101, 'a.mp3');
      final trackB = buildTrack(101, 'b.mp3');

      final store1 = AudioChannelStore();
      await store1.initialize();
      expect(store1.isMonoForTrack(trackA), isFalse);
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
      final apiLocal = KikoeruApi(baseUrl: 'https://fake.test');
      final cache = LyricCache();
      final audioChannels = AudioChannelStore();
      await audioChannels.initialize();
      final services = AppServices(
        settings: settings,
        auth: AuthState(api: apiLocal, settings: settings),
        api: apiLocal,
        lyricCache: cache,
        subtitles: SubtitleRepository(api: apiLocal, cache: cache),
        tagCatalog: TagCatalog(api: apiLocal),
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

      final trackA = buildTrack(201, 'track_a.mp3');
      final trackB = buildTrack(201, 'track_b.mp3');

      await controller.playQueue([trackA, trackB], startIndex: 0, play: false);
      expect(controller.monoChannelEnabled, isFalse);

      await controller.setMonoChannelEnabled(true);
      expect(controller.monoChannelEnabled, isTrue);
      expect(audioChannels.isMonoForTrack(trackA), isTrue);
      expect(bridgeCalls.last, isTrue);

      await controller.playAt(1);
      expect(controller.monoChannelEnabled, isFalse);
      expect(bridgeCalls.last, isFalse);

      await controller.playAt(0);
      expect(controller.monoChannelEnabled, isTrue);
      expect(bridgeCalls.last, isTrue);

      await controller.clearQueue();
      expect(controller.monoChannelEnabled, isFalse);
      expect(bridgeCalls.last, isFalse);

      controller.dispose();
      services.auth.dispose();
      services.api.dispose();
    });
  });

  group('AppServices.bootstrap', () {
    test('装配完整、不发起网络请求、默认匿名且未完成欢迎页', () async {
      final services = await AppServices.bootstrap();
      addTearDown(services.markerStore.dispose);

      expect(services.settings.welcomeCompleted, isFalse);
      expect(services.api.baseUrl, services.settings.serverUrl);
      expect(services.auth.isLoggedIn, isFalse);
      expect(services.markerStore.all, isEmpty);
      expect(services.persistentPlaylist.tracks, isEmpty);
      expect(services.dedicatedPlaylists.playlists, isEmpty);
      expect(services.homeSearchMode.value, isFalse);
    });

    test('读取已保存服务器地址并同步到 API（旧配置自动跳过欢迎页）', () async {
      await setUpTestEnvironment(
        preferences: {
          StorageKeys.settings: jsonEncode({
            'serverUrl': 'http://192.168.1.20:8888',
          }),
        },
      );
      await SecureStore.instance.deleteAll();
      final services = await AppServices.bootstrap();
      addTearDown(services.markerStore.dispose);

      expect(services.settings.serverUrl, 'http://192.168.1.20:8888');
      expect(services.settings.welcomeCompleted, isTrue);
      expect(services.api.baseUrl, 'http://192.168.1.20:8888');
      expect(services.api.kind.name, 'kikoeru');
    });

    test('识别安全存储或历史数据库中的老用户并跳过欢迎页', () async {
      await SecureStore.instance.write(
        StorageKeys.secureToken,
        jsonEncode({
          'token': 'stored-token',
          'user': {'name': 'legacy-user', 'group': 'user'},
        }),
      );
      final withAuth = await AppServices.bootstrap();
      addTearDown(withAuth.markerStore.dispose);
      expect(withAuth.settings.welcomeCompleted, isTrue);

      await setUpTestEnvironment();
      await SecureStore.instance.deleteAll();
      await AppDatabase.instance.open();
      await AppDatabase.instance.writeDocument('legacy_scope', {'k': 1});
      final withDb = await AppServices.bootstrap();
      addTearDown(withDb.markerStore.dispose);
      expect(withDb.settings.welcomeCompleted, isTrue);
    });
  });
}

/// 仅用于测试 tags 排序的 API 假实现。
class _TagApi extends FakeKikoeruApi {
  _TagApi() : super();

  int tagCalls = 0;

  @override
  Future<List<Tag>> fetchTags() async {
    tagCalls++;
    return const [
      Tag(id: 1, name: '少', count: 1),
      Tag(id: 2, name: '多', count: 100),
      Tag(id: 3, name: '中', count: 50),
    ];
  }
}
