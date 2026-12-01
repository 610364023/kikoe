import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'app_services.dart';
import 'core/constants.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/glass.dart';
import 'data/models/collection.dart';
import 'services/media/media_resolver.dart';
import 'state/app_settings.dart';
import 'state/asr_state.dart';
import 'services/markers/marker_store.dart';
import 'services/tags/tag_catalog.dart';
import 'services/translation/translation_controller.dart';
import 'services/translation/translation_models.dart';
import 'state/auth_state.dart';
import 'state/downloads_state.dart';
import 'state/playback/playback_controller.dart';
import 'state/playback/player_controller.dart';
import 'state/playback_list_state.dart';
import 'state/playback_source_state.dart';
import 'state/playlist_state.dart';
import 'state/search_state.dart';
import 'state/server_playlists_state.dart';
import 'state/user_reviews_state.dart';
import 'ui/shell/app_shell.dart';
import 'ui/welcome/welcome_page.dart';

/// 应用根组件：负责构建全部长期存活的依赖并注入 Provider。
class KikoeApp extends StatefulWidget {
  const KikoeApp({super.key, required this.services});

  final AppServices services;

  @override
  State<KikoeApp> createState() => _KikoeAppState();
}

class _KikoeAppState extends State<KikoeApp> with WidgetsBindingObserver {
  late final AppServices _services;
  late final MediaResolver _mediaResolver;
  late final CollectionState _collection;
  late final SearchState _search;
  late final UserReviewsState _userReviews;
  late final ServerPlaylistsState _serverPlaylists;
  late final DownloadsState _downloads;
  late final AsrState _asr;
  late final PlaybackController _playback;
  late final TranslationController _translation;
  late final PlaybackListState _playbackList;
  late final PlaylistState _playlists;
  late final PlaybackSourceState _playbackSource;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _services = widget.services;
    AppEffects.glassEnabled = _services.settings.enableGlassEffects;
    _mediaResolver = MediaResolver(_services);
    _collection = CollectionState(api: _services.api, auth: _services.auth);
    _services.auth.addListener(_handleAuthChanged);
    if (_services.auth.isLoggedIn) {
      _favoritesAutoSynced = true;
      unawaited(_collection.autoSyncFavorites());
    }
    _search = SearchState(
      api: _services.api,
      historyLimit: _services.settings.searchHistoryLimit,
    );
    _userReviews = UserReviewsState(api: _services.api, auth: _services.auth);
    _serverPlaylists = ServerPlaylistsState(
      api: _services.api,
      auth: _services.auth,
    );
    _downloads = DownloadsState(_services);
    _downloads.initialize();
    _asr = AsrState(_services);
    _asr.initialize();
    _translation = TranslationController();
    _translation.initialize();
    // ASR 字幕手动翻译：调用翻译控制器「歌词字幕」场景（未启用/未配置时返回 null）。
    _asr.lyricsTranslator = (lines) async {
      await _translation.initialize();
      if (!_translation.isSceneAvailable(TranslationScene.lyrics)) {
        return null;
      }
      return _translation.translateLyricLines(lines);
    };
    _asr.translationTargetCode = () => _translation.targetLanguage.code;
    _asr.translationTargetLabel = () => _translation.targetLanguage.label;
    _playbackList = PlaybackListState(store: _services.persistentPlaylist);
    _playbackList.initialize();
    _playlists = PlaylistState(store: _services.dedicatedPlaylists);
    _playlists.initialize();
    _playbackSource = PlaybackSourceState();
    _playback = createPlaybackController(
      _services,
      mediaResolver: _mediaResolver,
      onHistory: (HistoryEntry entry) => _collection.recordHistory(entry),
    );
  }

  bool _favoritesAutoSynced = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 进入后台/退出前强制落库，避免防抖窗口内的设置与下载索引丢失。
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_services.settings.flush());
      unawaited(_downloads.flush());
    } else if (state == AppLifecycleState.resumed) {
      // 回到前台时静默补一次云端收藏同步（失败由右上角离线图标提示）。
      unawaited(_collection.autoSyncFavorites());
    }
  }

  void _handleAuthChanged() {
    final auth = _services.auth;
    if (auth.isLoggedIn && !_favoritesAutoSynced) {
      _favoritesAutoSynced = true;
      unawaited(_collection.autoSyncFavorites(force: true));
    } else if (!auth.isLoggedIn) {
      _favoritesAutoSynced = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playback.dispose();
    _downloads.dispose();
    _asr.dispose();
    _search.dispose();
    _userReviews.dispose();
    _serverPlaylists.dispose();
    _translation.dispose();
    _playbackList.dispose();
    _playlists.dispose();
    _playbackSource.dispose();
    _services.auth.removeListener(_handleAuthChanged);
    _collection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppServices>.value(value: _services),
        Provider<MediaResolver>.value(value: _mediaResolver),
        ChangeNotifierProvider<AppSettings>.value(value: _services.settings),
        ChangeNotifierProvider<AuthState>.value(value: _services.auth),
        ChangeNotifierProvider<PlaybackController>.value(value: _playback),
        ChangeNotifierProvider<DownloadsState>.value(value: _downloads),
        ChangeNotifierProvider<AsrState>.value(value: _asr),
        ChangeNotifierProvider<SearchState>.value(value: _search),
        ChangeNotifierProvider<UserReviewsState>.value(value: _userReviews),
        ChangeNotifierProvider<ServerPlaylistsState>.value(
          value: _serverPlaylists,
        ),
        ChangeNotifierProvider<PlaybackListState>.value(value: _playbackList),
        ChangeNotifierProvider<PlaylistState>.value(value: _playlists),
        ChangeNotifierProvider<PlaybackSourceState>.value(
          value: _playbackSource,
        ),
        ChangeNotifierProvider<CollectionState>.value(value: _collection),
        ChangeNotifierProvider<TagCatalog>.value(value: _services.tagCatalog),
        ChangeNotifierProvider<MarkerStore>.value(value: _services.markerStore),
        ChangeNotifierProvider<TranslationController>.value(
          value: _translation,
        ),
      ],
      child: const _MaterialAppRoot(),
    );
  }
}

/// 根据引导完成状态决定应用冷启动时的首页（首次启动进入欢迎页，否则进入主框架）。
@visibleForTesting
Widget buildKikoeInitialHome(AppSettings settings) => settings.welcomeCompleted
    ? const AppShell()
    : const WelcomePage(firstRun: true);

class _MaterialAppRoot extends StatefulWidget {
  const _MaterialAppRoot();

  @override
  State<_MaterialAppRoot> createState() => _MaterialAppRootState();
}

class _MaterialAppRootState extends State<_MaterialAppRoot> {
  late final Widget _initialHome;

  @override
  void initState() {
    super.initState();
    _initialHome = buildKikoeInitialHome(context.read<AppSettings>());
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final seed = settings.seedColor;
    final themeMode = settings.themeMode;

    final lightScheme = AppTheme.light(primary: seed).colorScheme;
    final darkScheme = AppTheme.dark(primary: seed).colorScheme;
    return MaterialApp(
      title: AppInfo.appName,
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: AppTheme.fromScheme(lightScheme)
          .copyWith(extensions: [AppColors.fromScheme(lightScheme)]),
      darkTheme: AppTheme.fromScheme(darkScheme)
          .copyWith(extensions: [AppColors.fromScheme(darkScheme)]),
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
      home: _initialHome,
    );
  }
}
