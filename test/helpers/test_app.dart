import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/storage/secure_store.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/media/media_resolver.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/asr_state.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:kikoe/state/downloads_state.dart';
import 'package:kikoe/state/playback/playback_controller.dart';
import 'package:kikoe/state/playback_list_state.dart';
import 'package:kikoe/state/playback_source_state.dart';
import 'package:kikoe/state/playlist_state.dart';
import 'package:kikoe/state/search_state.dart';
import 'package:kikoe/state/server_playlists_state.dart';
import 'package:kikoe/state/user_reviews_state.dart';
import 'package:provider/provider.dart';

import 'fake_api.dart';
import 'fake_marker_store.dart';
import 'fake_playback_controller.dart';
import 'test_data.dart';
import 'test_env.dart';

/// 页面 widget 测试的统一依赖容器。
///
/// 用真实的状态类 + [FakeKikoeruApi] / [FakePlaybackController] 组出与
/// `lib/app.dart` 相同的 Provider 环境，因此页面代码无需任何改动即可测试。
class TestHarness {
  TestHarness._({
    required this.rootDir,
    required this.api,
    required this.settings,
    required this.auth,
    required this.services,
    required this.mediaResolver,
    required this.playback,
    required this.downloads,
    required this.asr,
    required this.search,
    required this.userReviews,
    required this.serverPlaylists,
    required this.collection,
    required this.tagCatalog,
    required this.markerStore,
    required this.persistentPlaylist,
    required this.playbackList,
    required this.dedicatedPlaylists,
    required this.playlists,
    required this.playbackSource,
    this.translation,
  }) : _ownsTranslation = translation != null;

  final Directory rootDir;
  final FakeKikoeruApi api;
  final AppSettings settings;
  final AuthState auth;
  final AppServices services;
  final MediaResolver mediaResolver;
  final FakePlaybackController playback;
  final DownloadsState downloads;
  final AsrState asr;
  final SearchState search;
  final UserReviewsState userReviews;
  final ServerPlaylistsState serverPlaylists;
  final CollectionState collection;
  final TagCatalog tagCatalog;
  final MarkerStore markerStore;
  final PersistentPlaylistStore persistentPlaylist;
  final PlaybackListState playbackList;
  final DedicatedPlaylistStore dedicatedPlaylists;
  final PlaylistState playlists;
  final PlaybackSourceState playbackSource;
  final TranslationController? translation;
  final bool _ownsTranslation;

  /// 构造测试环境。
  ///
  /// [works] 为首页/搜索的假作品列表；默认为 [TestData.works]。
  static Future<TestHarness> create({
    FakeKikoeruApi? api,
    List<Work>? works,
    Map<String, Object> preferences = const {},
    bool initializeDownloads = false,
    DownloadsState Function(AppServices services)? downloadsBuilder,
    AsrState Function(AppServices services)? asrBuilder,
    SearchState Function(KikoeruApi api, int historyLimit)? searchBuilder,
    TagCatalog Function(KikoeruApi api)? tagCatalogBuilder,
    MarkerStore Function()? markerStoreBuilder,
    TranslationController? translation,
  }) async {
    final root = await setUpTestEnvironment(preferences: preferences);
    await SecureStore.instance.deleteAll();
    final fakeApi = api ?? FakeKikoeruApi(works: works ?? TestData.works());
    if (api == null) {
      _seedDetail(fakeApi);
    }
    final settings = await AppSettings.load();
    final auth = AuthState(api: fakeApi, settings: settings);
    // 无会话 + 未开启游客时不会发起网络请求。
    await auth.initialize();
    final cache = LyricCache();
    final subtitles = SubtitleRepository(api: fakeApi, cache: cache);
    final tagCatalog =
        tagCatalogBuilder?.call(fakeApi) ?? TagCatalog(api: fakeApi);
    final markerStore = markerStoreBuilder?.call() ?? FakeMarkerStore();
    await markerStore.initialize();
    final persistentPlaylist = PersistentPlaylistStore();
    await persistentPlaylist.initialize();
    final playbackList = PlaybackListState(store: persistentPlaylist);
    await playbackList.initialize();
    final dedicatedPlaylists = DedicatedPlaylistStore();
    await dedicatedPlaylists.initialize();
    final playlists = PlaylistState(store: dedicatedPlaylists);
    await playlists.initialize();
    final playbackSource = PlaybackSourceState();
    final services = AppServices(
      settings: settings,
      auth: auth,
      api: fakeApi,
      lyricCache: cache,
      subtitles: subtitles,
      tagCatalog: tagCatalog,
      markerStore: markerStore,
      persistentPlaylist: persistentPlaylist,
      dedicatedPlaylists: dedicatedPlaylists,
    );
    final mediaResolver = MediaResolver(services);
    final collection = CollectionState();
    final search =
        searchBuilder?.call(fakeApi, settings.searchHistoryLimit) ??
        SearchState(api: fakeApi, historyLimit: settings.searchHistoryLimit);
    final userReviews = UserReviewsState(api: fakeApi, auth: auth);
    final serverPlaylists = ServerPlaylistsState(api: fakeApi, auth: auth);
    final downloads =
        downloadsBuilder?.call(services) ?? DownloadsState(services);
    final asr = asrBuilder?.call(services) ?? AsrState(services);
    if (initializeDownloads) {
      // 不 await：文件扫描会立即完成，widget 测试里只需 pump 即可。
      downloads.initialize();
    }
    final playback = FakePlaybackController(services: services);
    // 等待本地 JSON 存储完成首轮读取：create 在 setUp 的真实异步环境中执行，
    // 这样进入 testWidgets 的 FakeAsync 区域时不会再有挂着的一次性异步任务。
    await _waitUntil(
      () => collection.loaded && !search.historyLoading,
      reason: '本地存储首次读取',
    );
    return TestHarness._(
      rootDir: root,
      api: fakeApi,
      settings: settings,
      auth: auth,
      services: services,
      mediaResolver: mediaResolver,
      playback: playback,
      downloads: downloads,
      asr: asr,
      search: search,
      userReviews: userReviews,
      serverPlaylists: serverPlaylists,
      collection: collection,
      tagCatalog: tagCatalog,
      markerStore: markerStore,
      persistentPlaylist: persistentPlaylist,
      playbackList: playbackList,
      dedicatedPlaylists: dedicatedPlaylists,
      playlists: playlists,
      playbackSource: playbackSource,
      translation: translation,
    );
  }

  static Future<void> _waitUntil(
    bool Function() condition, {
    required String reason,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final watch = Stopwatch()..start();
    while (!condition()) {
      if (watch.elapsed > timeout) {
        throw StateError('TestHarness.create 等待超时: $reason');
      }
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  /// 让 fake API 能返回详情页需要的作品详情与曲目树。
  static void _seedDetail(FakeKikoeruApi api) {
    final detail = TestData.work(0);
    api.workDetails[detail.id] = detail;
    api.trackNodes[detail.id] = TestData.trackNodes();
    if (!api.works.any((w) => w.id == detail.id)) {
      api.works = [detail, ...api.works];
    }
  }

  /// 直接往 fake API 注入作品详情与曲目树。
  void seedWorkDetail(Work work, {List<TrackNode>? nodes}) {
    api.workDetails[work.id] = work;
    api.trackNodes[work.id] = nodes ?? TestData.trackNodes();
  }

  /// 用与 `lib/app.dart` 一致的 Provider + 主题包装被测页面。
  Widget app(
    Widget home, {
    ThemeMode themeMode = ThemeMode.light,
    Key? repaintKey,
    bool wrapRepaintBoundary = false,
    TranslationController? translation,
  }) {
    final seed = settings.seedColor;
    final effectiveTranslation = translation ?? this.translation;
    final lightScheme = AppTheme.light(primary: seed).colorScheme;
    final darkScheme = AppTheme.dark(primary: seed).colorScheme;
    ThemeData withTestFont(ThemeData theme) => theme.copyWith(
      textTheme: theme.textTheme.apply(fontFamily: 'Roboto'),
      primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: 'Roboto'),
    );
    final app = MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        Provider<MediaResolver>.value(value: mediaResolver),
        ChangeNotifierProvider<AppSettings>.value(value: settings),
        ChangeNotifierProvider<AuthState>.value(value: auth),
        ChangeNotifierProvider<PlaybackController>.value(value: playback),
        ChangeNotifierProvider<DownloadsState>.value(value: downloads),
        ChangeNotifierProvider<AsrState>.value(value: asr),
        ChangeNotifierProvider<SearchState>.value(value: search),
        ChangeNotifierProvider<UserReviewsState>.value(value: userReviews),
        ChangeNotifierProvider<ServerPlaylistsState>.value(
          value: serverPlaylists,
        ),
        ChangeNotifierProvider<CollectionState>.value(value: collection),
        ChangeNotifierProvider<TagCatalog>.value(value: tagCatalog),
        ChangeNotifierProvider<MarkerStore>.value(value: markerStore),
        ChangeNotifierProvider<PersistentPlaylistStore>.value(
          value: persistentPlaylist,
        ),
        ChangeNotifierProvider<PlaybackListState>.value(value: playbackList),
        ChangeNotifierProvider<DedicatedPlaylistStore>.value(
          value: dedicatedPlaylists,
        ),
        ChangeNotifierProvider<PlaylistState>.value(value: playlists),
        ChangeNotifierProvider<PlaybackSourceState>.value(
          value: playbackSource,
        ),
        if (effectiveTranslation != null)
          ChangeNotifierProvider<TranslationController>.value(
            value: effectiveTranslation,
          ),
      ],
      child: MaterialApp(
        title: AppInfo.appName,
        debugShowCheckedModeBanner: false,
        themeMode: themeMode,
        theme: withTestFont(
          AppTheme.fromScheme(lightScheme)
              .copyWith(extensions: [AppColors.fromScheme(lightScheme)]),
        ),
        darkTheme: withTestFont(
          AppTheme.fromScheme(darkScheme)
              .copyWith(extensions: [AppColors.fromScheme(darkScheme)]),
        ),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [
          Locale('zh', 'CN'),
          Locale('zh', 'TW'),
          Locale('en', 'US'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    );
    if (!wrapRepaintBoundary) return app;
    return RepaintBoundary(key: repaintKey, child: app);
  }

  /// 释放全部 ChangeNotifier 依赖，避免测试结束后仍有监听/定时器。
  void dispose() {
    playback.dispose();
    downloads.dispose();
    asr.dispose();
    search.dispose();
    userReviews.dispose();
    serverPlaylists.dispose();
    collection.dispose();
    tagCatalog.dispose();
    markerStore.dispose();
    playbackList.dispose();
    playlists.dispose();
    playbackSource.dispose();
    if (_ownsTranslation) translation?.dispose();
    dedicatedPlaylists.dispose();
    persistentPlaylist.dispose();
    auth.dispose();
    api.dispose();
  }
}

/// 把测试画布设为常见手机尺寸（默认 800x600 不利于移动端布局）。
Future<void> setPhoneSurface(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pump();
}

/// 触发 flutter_cache_manager 的 10s 清理定时器，避免残留在 FakeAsync 中
/// 导致 "A Timer is still pending"。
Future<void> drainImageCacheTimers(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
  await tester.pump(const Duration(milliseconds: 16));
}

/// 推进若干帧，等待一次性异步加载（fake API 立即完成）渲染。
Future<void> pumpFrames(WidgetTester tester, {int count = 4}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// 推进 300ms 合并写入定时器（AppSettings / LocalJsonStore），
/// 避免用例结束时仍有 pending timer。
Future<void> flushTimers(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
}
