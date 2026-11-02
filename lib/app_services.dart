import '../data/api/kikoeru_api.dart';
import '../services/markers/marker_store.dart';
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
  });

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
    await auth.initialize();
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
    );
  }
}
