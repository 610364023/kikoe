import 'package:flutter/foundation.dart';

import 'core/constants.dart';
import 'core/db/app_database.dart';
import 'core/storage/secure_store.dart';
import '../data/api/kikoeru_api.dart';
import '../services/markers/marker_store.dart';
import '../services/playback/audio_channel_store.dart';
import '../services/playback/persistent_playlist_store.dart';
import '../services/playlist/dedicated_playlist_store.dart';
import '../services/subtitle/lyric_cache.dart';
import '../services/subtitle/subtitle_repository.dart';
import '../services/tags/tag_catalog.dart';
import 'state/app_settings.dart';
import 'state/auth_state.dart';

/// 应用级依赖容器：在启动时一次性构建，注入到 Provider。
class AppServices {
  AppServices({
    required this.settings,
    required this.auth,
    required this.api,
    required this.lyricCache,
    required this.subtitles,
    required this.tagCatalog,
    required this.markerStore,
    required this.persistentPlaylist,
    required this.dedicatedPlaylists,
    AudioChannelStore? audioChannels,
  }) : audioChannels = audioChannels ?? AudioChannelStore();

  final AppSettings settings;
  final AuthState auth;
  final KikoeruApi api;
  final LyricCache lyricCache;
  final SubtitleRepository subtitles;

  /// 标签 / 社团 / 声优联想目录（搜索页实时联想用）。
  final TagCatalog tagCatalog;

  /// 播放标记本地存储。
  final MarkerStore markerStore;

  /// 持久化播放记录（播放过的文件，非播放列表）。
  final PersistentPlaylistStore persistentPlaylist;

  /// 专门播放列表存储（命名的文件顺序表，可跨作品/单作品）。
  final DedicatedPlaylistStore dedicatedPlaylists;

  /// 按文件记录的声道合并偏好。
  final AudioChannelStore audioChannels;

  /// 首页全屏搜索预选框是否展开：展开时 AppShell 隐藏底栏与迷你播放器，
  /// 让预选框真正铺满整屏（键盘弹出时随可视区域收缩）。
  final ValueNotifier<bool> homeSearchMode = ValueNotifier<bool>(false);

  /// 底部 Tab 当前索引：放在 services 中，子页面（如详情页点击标签）可以
  /// 请求切回首页展示搜索结果页。
  final ValueNotifier<int> shellTabIndex = ValueNotifier<int>(0);

  /// 其它页面请求首页「用某个标签展示搜索结果页」的意图。
  ///
  /// 详情页点击作品标签时写入；[HomePage] 监听后把它作为搜索 token 提交，
  /// 然后清空（避免重复触发）。
  final ValueNotifier<TagSuggestion?> pendingSearchTag =
      ValueNotifier<TagSuggestion?>(null);

  /// 请求首页以该标签为条件展示搜索结果页（切换到底部「首页」Tab）。
  ///
  /// 不使用单独的「标签作品列表页」：走首页标准搜索结果页，搜索卡片里
  /// 会显示可删除的标签 token，也可继续叠加筛选/其它关键词。
  void requestTagSearch(TagSuggestion tag) {
    shellTabIndex.value = 0;
    pendingSearchTag.value = tag;
  }

  static Future<AppServices> bootstrap() async {
    final settings = await AppSettings.load();
    final api = KikoeruApi(baseUrl: settings.serverUrl);
    final auth = AuthState(api: api, settings: settings);
    final cache = LyricCache();
    final subtitles = SubtitleRepository(api: api, cache: cache);
    final tagCatalog = TagCatalog(api: api);
    final markerStore = MarkerStore();
    await markerStore.initialize();
    final persistentPlaylist = PersistentPlaylistStore();
    await persistentPlaylist.initialize();
    final dedicatedPlaylists = DedicatedPlaylistStore();
    await dedicatedPlaylists.initialize();
    final audioChannels = AudioChannelStore();
    await audioChannels.initialize();
    // 只读本地会话，不发起网络请求；网络校验由 main() 在首帧后异步执行。
    await auth.restoreLocal();
    // 兜底识别未写过 app_settings 的极早期旧版本用户：已有登录态、安全存储凭据
    // 或本地数据库用户数据时自动跳过欢迎引导，避免打扰已在使用中的老用户。
    if (!settings.welcomeCompleted) {
      final isLegacyUser = await _hasExistingUserState(
        auth: auth,
        markerStore: markerStore,
        persistentPlaylist: persistentPlaylist,
        dedicatedPlaylists: dedicatedPlaylists,
      );
      if (isLegacyUser) {
        settings.welcomeCompleted = true;
        await settings.flush();
      }
    }
    return AppServices(
      settings: settings,
      auth: auth,
      api: api,
      lyricCache: cache,
      subtitles: subtitles,
      tagCatalog: tagCatalog,
      markerStore: markerStore,
      persistentPlaylist: persistentPlaylist,
      dedicatedPlaylists: dedicatedPlaylists,
      audioChannels: audioChannels,
    );
  }

  static Future<bool> _hasExistingUserState({
    required AuthState auth,
    required MarkerStore markerStore,
    required PersistentPlaylistStore persistentPlaylist,
    required DedicatedPlaylistStore dedicatedPlaylists,
  }) async {
    if (auth.isAuthenticated) return true;
    if (markerStore.all.isNotEmpty ||
        persistentPlaylist.tracks.isNotEmpty ||
        dedicatedPlaylists.playlists.isNotEmpty) {
      return true;
    }
    try {
      for (final key in const <String>[
        StorageKeys.secureToken,
        StorageKeys.secureUserName,
        StorageKeys.secureServerUrl,
      ]) {
        final value = await SecureStore.instance.read(key);
        if (value != null && value.trim().isNotEmpty) return true;
      }
    } catch (_) {}
    return AppDatabase.instance.hasUserData();
  }
}
