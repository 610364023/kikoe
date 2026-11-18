import 'package:flutter/foundation.dart';

import '../data/api/api_exception.dart';
import '../data/api/kikoeru_api.dart';
import '../data/models/server_playlist.dart';
import '../data/models/work.dart';
import 'auth_state.dart';

/// 账号「播放列表」（服务端歌单）状态。
///
/// 歌单以服务端 `/api/playlist/*` 为准（需登录）；本地 `DedicatedPlaylist`
/// 仍由 `PlaylistState` 管理，两者在资料库中并列展示。
class ServerPlaylistsState extends ChangeNotifier {
  ServerPlaylistsState({required KikoeruApi api, required AuthState auth})
      : _api = api,
        _auth = auth {
    _auth.addListener(_onAuthChanged);
  }

  final KikoeruApi _api;
  final AuthState _auth;

  List<ServerPlaylist> _playlists = const [];
  Pagination _pagination = Pagination.empty;
  bool _loading = false;
  bool _loadingMore = false;
  bool _initialized = false;
  String? _error;
  int _requestToken = 0;
  bool _disposed = false;

  List<ServerPlaylist> get playlists => List.unmodifiable(_playlists);
  bool get isLoading => _loading;
  bool get isLoadingMore => _loadingMore;
  bool get initialized => _initialized;
  String? get error => _error;
  bool get canUse => _auth.isLoggedIn;

  bool get hasMore {
    if (_pagination.totalCount <= 0) return false;
    if (_pagination.pageSize <= 0) return false;
    return _playlists.length < _pagination.totalCount;
  }

  void _onAuthChanged() {
    if (_auth.isLoggedIn) return;
    if (_playlists.isEmpty && !_initialized) return;
    _playlists = const [];
    _pagination = Pagination.empty;
    _initialized = false;
    _error = null;
    _notify();
  }

  Future<void> load({bool force = false}) async {
    if (!canUse) return;
    if (_loading) return;
    if (_initialized && !force) return;
    final token = ++_requestToken;
    _loading = true;
    _error = null;
    _notify();
    try {
      final page = await _api.fetchMyPlaylists(page: 1, pageSize: 20);
      if (token != _requestToken) return;
      _playlists = page.playlists;
      _pagination = page.pagination;
      _initialized = true;
    } on ApiException catch (error) {
      if (token != _requestToken) return;
      _error = error.friendlyMessage;
      _initialized = true;
    } catch (error) {
      if (token != _requestToken) return;
      _error = '加载播放列表失败';
      debugPrint('[playlists] 加载失败: $error');
      _initialized = true;
    } finally {
      if (token == _requestToken) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<void> refresh() => load(force: true);

  Future<void> loadMore() async {
    if (!canUse || _loading || _loadingMore || !hasMore) return;
    final token = _requestToken;
    _loadingMore = true;
    _notify();
    try {
      final page = await _api.fetchMyPlaylists(
        page: _pagination.currentPage + 1,
        pageSize: 20,
      );
      if (token != _requestToken) return;
      final ids = _playlists.map((e) => e.id).toSet();
      _playlists = [
        ..._playlists,
        ...page.playlists.where((item) => ids.add(item.id)),
      ];
      _pagination = page.pagination;
    } on ApiException catch (error) {
      if (token != _requestToken) return;
      _error = error.friendlyMessage;
    } finally {
      if (token == _requestToken) {
        _loadingMore = false;
        _notify();
      }
    }
  }

  Future<String?> createPlaylist(String name, {int privacy = 0}) async {
    if (!canUse) return '请先登录后再创建播放列表';
    try {
      await _api.createPlaylist(name: name, privacy: privacy);
    } on ApiException catch (error) {
      return error.friendlyMessage;
    } catch (error) {
      debugPrint('[playlists] 创建失败: $error');
      return '创建失败，请稍后重试';
    }
    await load(force: true);
    return null;
  }

  Future<String?> renamePlaylist(String id, String name) async {
    if (!canUse) return '请先登录后再操作';
    ServerPlaylist? target;
    for (final item in _playlists) {
      if (item.id == id) {
        target = item;
        break;
      }
    }
    try {
      await _api.editPlaylistMetadata(
        id: id,
        name: name,
        privacy: target?.privacy ?? 0,
        description: target?.description ?? '',
      );
    } on ApiException catch (error) {
      return error.friendlyMessage;
    } catch (error) {
      debugPrint('[playlists] 重命名失败: $error');
      return '重命名失败，请稍后重试';
    }
    await load(force: true);
    return null;
  }

  Future<String?> deletePlaylist(String id) async {
    if (!canUse) return '请先登录后再操作';
    try {
      await _api.deletePlaylist(id);
    } on ApiException catch (error) {
      return error.friendlyMessage;
    } catch (error) {
      debugPrint('[playlists] 删除失败: $error');
      return '删除失败，请稍后重试';
    }
    _playlists = _playlists.where((item) => item.id != id).toList();
    _notify();
    return null;
  }

  /// 把作品加入 / 移出某个播放列表。
  Future<String?> setWorkInPlaylist(
    String playlistId,
    int workId, {
    required bool member,
  }) async {
    if (!canUse) return '请先登录后再操作';
    try {
      if (member) {
        await _api.addWorksToPlaylist(id: playlistId, works: [workId]);
      } else {
        await _api.removeWorksFromPlaylist(id: playlistId, works: [workId]);
      }
    } on ApiException catch (error) {
      return error.friendlyMessage;
    } catch (error) {
      debugPrint('[playlists] 更新作品失败: $error');
      return '操作失败，请稍后重试';
    }
    return null;
  }

  /// 某作品当前位于哪些账号播放列表（用于长按选择面板的勾选状态）。
  Future<List<ServerPlaylist>?> playlistsForWork(int workId) async {
    if (!canUse) return const [];
    try {
      return await _api.fetchWorkPlaylists(workId);
    } on ApiException catch (error) {
      debugPrint('[playlists] 查询作品所属列表失败: ${error.message}');
      return null;
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }
}
