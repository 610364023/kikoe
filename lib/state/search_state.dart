import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/db/app_database.dart';
import '../core/db/daos/collection_dao.dart';
import '../core/db/daos/search_history_dao.dart';
import '../core/utils/rj_utils.dart';
import '../data/api/api_exception.dart';
import '../data/api/kikoeru_api.dart';
import '../data/models/collection.dart';
import '../data/models/review.dart';
import '../data/models/work.dart';
import 'auth_state.dart';
import 'work_list_controller.dart';

/// 搜索状态：关键词、历史、结果列表。
class SearchState extends ChangeNotifier {
  SearchState({required KikoeruApi api, required int historyLimit})
      : _api = api,
        _historyLimit = historyLimit {
    _loadHistory();
  }

  final KikoeruApi _api;
  final int _historyLimit;
  final SearchHistoryDao _historyDao = SearchHistoryDao();

  WorkListController? _controller;
  WorkQuery _query = const WorkQuery();
  String _keyword = '';
  List<SearchHistoryEntry> _history = [];
  bool _historyLoading = true;

  WorkListController? get controller => _controller;

  WorkQuery get query => _query;

  String get keyword => _keyword;

  List<SearchHistoryEntry> get history => List.unmodifiable(_history);

  bool get historyLoading => _historyLoading;

  bool get hasResults => _controller != null;

  bool get isWorkCode => RjUtils.isWorkCode(_keyword);

  List<Work> get works => _controller?.works ?? const [];

  bool get isLoading => _controller?.isLoading ?? false;

  bool get isLoadingMore => _controller?.isLoadingMore ?? false;

  bool get isEmpty => _controller?.isEmpty ?? false;

  String? get error => _controller?.error;

  bool get hasMore => _controller?.hasMore ?? false;

  /// 我的历史记录。
  Future<void> _loadHistory() async {
    try {
      final stored = await _historyDao.loadAll(limit: _historyLimit);
      // 与加载期间新产生的记录合并：内存优先，数据库补充未出现的关键词。
      final merged = <SearchHistoryEntry>[..._history];
      for (final entry in stored) {
        if (!merged.any((e) => e.keyword == entry.keyword)) {
          merged.add(entry);
        }
      }
      merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (merged.length > _historyLimit) {
        merged.removeRange(_historyLimit, merged.length);
      }
      _history = merged;
    } catch (error) {
      debugPrint('[search] 搜索历史读取失败: $error');
    }
    _historyLoading = false;
    notifyListeners();
  }

  Future<void> _persistHistory() async {
    try {
      await _historyDao.replaceAll(_history);
    } catch (error) {
      debugPrint('[search] 搜索历史写入失败: $error');
    }
  }

  Future<void> submit(String keyword) async {
    final text = keyword.trim();
    if (text.isEmpty) return;
    _keyword = text;
    _query = _query.copyWith(keyword: text);
    _controller?.dispose();
    _controller = WorkListController(api: _api, query: _query);
    notifyListeners();
    await _recordHistory(text);
    await _controller!.loadInitial();
    notifyListeners();
  }

  /// 用完整查询条件搜索（记录历史）；供搜索页使用。
  Future<void> searchWorks(WorkQuery query) async {
    final text = (query.keyword ?? '').trim();
    if (text.isEmpty) return;
    _query = query.copyWith(keyword: text);
    _keyword = text;
    _controller?.dispose();
    _controller = WorkListController(api: _api, query: _query);
    notifyListeners();
    await _recordHistory(text);
    await _controller!.loadInitial();
    notifyListeners();
  }

  /// 使用当前查询条件重新加载。
  Future<void> applyQuery(WorkQuery query) async {
    _query = query;
    _keyword = query.keyword ?? _keyword;
    _controller?.dispose();
    _controller = WorkListController(api: _api, query: _query);
    notifyListeners();
    await _controller!.loadInitial();
    notifyListeners();
  }

  Future<void> loadMore() async {
    await _controller?.loadMore();
    notifyListeners();
  }

  Future<void> refresh() async {
    await _controller?.refresh();
    notifyListeners();
  }

  void clearResults() {
    _controller?.dispose();
    _controller = null;
    _keyword = '';
    _query = _query.copyWith(clearKeyword: true);
    notifyListeners();
  }

  Future<void> _recordHistory(String keyword) async {
    _history.removeWhere((e) => e.keyword == keyword);
    _history.insert(
      0,
      SearchHistoryEntry(keyword: keyword, createdAt: DateTime.now()),
    );
    if (_history.length > _historyLimit) {
      _history = _history.take(_historyLimit).toList();
    }
    notifyListeners();
    await _persistHistory();
  }

  Future<void> removeHistory(String keyword) async {
    _history.removeWhere((e) => e.keyword == keyword);
    notifyListeners();
    await _persistHistory();
  }

  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
    await _persistHistory();
  }

  /// 热门标签（用于搜索建议），延迟加载并缓存。
  List<Tag>? _tags;
  bool _tagsLoading = false;

  List<Tag> get tags => _tags ?? const [];

  Future<List<Tag>> loadTags({bool force = false}) async {
    if (_tags != null && !force) return _tags!;
    if (_tagsLoading) return _tags ?? const [];
    _tagsLoading = true;
    try {
      _tags = await _api.fetchTags();
      final sorted = List<Tag>.from(_tags!)
        ..sort((a, b) => (b.count ?? 0).compareTo(a.count ?? 0));
      _tags = sorted;
      return _tags!;
    } catch (_) {
      return _tags ?? const [];
    } finally {
      _tagsLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}

/// 本地收藏 / 歌单 / 播放历史。
///
/// 内存列表作为读缓存，所有写操作同步更新内存并异步落库（SQLite）。
/// 落库失败不会回滚内存，但会打印日志；云端同步以内存为准整体收敛。
class CollectionState extends ChangeNotifier {
  CollectionState({KikoeruApi? api, AuthState? auth, CollectionDao? dao})
      : _api = api,
        _auth = auth,
        _dao = dao ?? CollectionDao() {
    _loadFuture = _load();
  }

  final CollectionDao _dao;
  final KikoeruApi? _api;
  final AuthState? _auth;

  final List<FavoriteEntry> _favorites = [];
  final List<LocalPlaylist> _playlists = [];
  final List<HistoryEntry> _history = [];
  bool _loaded = false;
  late final Future<void> _loadFuture;

  bool _syncingFavorites = false;
  DateTime? _lastFavoritesSyncedAt;
  String? _favoritesSyncError;

  bool get loaded => _loaded;

  /// 是否有可用的登录态用于云端收藏同步。
  bool get canSyncFavorites =>
      _api != null && (_auth?.isLoggedIn ?? false);

  bool get isSyncingFavorites => _syncingFavorites;

  DateTime? get lastFavoritesSyncedAt => _lastFavoritesSyncedAt;

  String? get favoritesSyncError => _favoritesSyncError;

  /// 云端同步当前不可用（已登录但最近一次同步失败 / 离线）。
  ///
  /// UI 用它决定是否在右上角显示「离线」云图标。
  bool get favoritesSyncUnavailable =>
      canSyncFavorites && _favoritesSyncError != null;

  List<FavoriteEntry> get favorites => List.unmodifiable(_favorites);

  List<LocalPlaylist> get playlists => List.unmodifiable(_playlists);

  List<HistoryEntry> get history => List.unmodifiable(_history);

  int get favoriteCount => _favorites.length;

  bool get hasHistory => _history.isNotEmpty;

  Future<void> _load() async {
    List<FavoriteEntry> favorites = const [];
    List<LocalPlaylist> playlists = const [];
    List<HistoryEntry> history = const [];
    DateTime? syncedAt;
    try {
      favorites = await _dao.loadFavorites();
      playlists = await _dao.loadPlaylists();
      history = await _dao.loadHistory();
      final meta = await AppDatabase.instance.readDocument('collection_meta');
      syncedAt = DateTime.tryParse('${meta?['favoritesSyncedAt'] ?? ''}');
    } catch (error) {
      debugPrint('[collection] 读取本地数据失败: $error');
    }
    if (_disposed) return;
    // 加载完成前可能已有本地写入，按主键去重，避免出现重复条目。
    for (final entry in favorites) {
      if (!_favorites.any((e) => e.work.id == entry.work.id)) {
        _favorites.add(entry);
      }
    }
    for (final playlist in playlists) {
      if (!_playlists.any((e) => e.id == playlist.id)) {
        _playlists.add(playlist);
      }
    }
    for (final entry in history) {
      if (!_history.any((e) => e.work.id == entry.work.id)) {
        _history.add(entry);
      }
    }
    _favorites.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    _playlists.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _history.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _lastFavoritesSyncedAt ??= syncedAt;
    _loaded = true;
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _ensureLoaded() => _loadFuture;

  /// 等待本地数据加载完成（备份导入等场景使用）。
  Future<void> ensureLoaded() => _loadFuture;

  /// 从备份合并收藏 / 歌单 / 历史：只新增缺失项，不触发云端推送。
  Future<({int favorites, int playlists, int history})> importBackup({
    required List<FavoriteEntry> favorites,
    required List<LocalPlaylist> playlists,
    required List<HistoryEntry> history,
  }) async {
    await _ensureLoaded();
    var addedFavorites = 0;
    var addedPlaylists = 0;
    var addedHistory = 0;
    for (final entry in favorites) {
      if (entry.work.id <= 0) continue;
      if (_favorites.any((item) => item.work.id == entry.work.id)) continue;
      _favorites.add(entry);
      await _dao.upsertFavorite(entry);
      addedFavorites += 1;
    }
    for (final playlist in playlists) {
      if (playlist.id.isEmpty) continue;
      final index = _playlists.indexWhere((item) => item.id == playlist.id);
      if (index < 0) {
        _playlists.add(playlist);
        await _dao.savePlaylist(playlist);
        addedPlaylists += 1;
      } else {
        final existing = _playlists[index];
        final missing = playlist.works
            .where(
              (work) => !existing.works.any((item) => item.id == work.id),
            )
            .toList();
        if (missing.isEmpty) continue;
        final merged = existing.copyWith(
          works: [...existing.works, ...missing],
          updatedAt: DateTime.now(),
        );
        _playlists[index] = merged;
        await _dao.savePlaylist(merged);
        addedPlaylists += 1;
      }
    }
    for (final entry in history) {
      if (entry.work.id <= 0) continue;
      if (_history.any((item) => item.work.id == entry.work.id)) continue;
      _history.add(entry);
      await _dao.upsertHistory(entry);
      addedHistory += 1;
    }
    _favorites.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    _playlists.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _history.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (_history.length > 60) {
      _history.removeRange(60, _history.length);
    }
    notifyListeners();
    return (
      favorites: addedFavorites,
      playlists: addedPlaylists,
      history: addedHistory,
    );
  }

  Future<void> _persist(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      debugPrint('[collection] 落库失败: $error');
    }
  }

  // ---------------------------------------------------------------------------
  // 收藏
  // ---------------------------------------------------------------------------

  bool isFavorite(int workId) =>
      _favorites.any((e) => e.work.id == workId);

  Future<bool> toggleFavorite(Work work) async {
    final index = _favorites.indexWhere((e) => e.work.id == work.id);
    if (index >= 0) {
      _favorites.removeAt(index);
      unawaited(_persist(() => _dao.deleteFavorite(work.id)));
      notifyListeners();
      _deleteFavoriteFromCloud(work.id);
      return false;
    }
    _favorites.insert(
      0,
      FavoriteEntry(work: work, addedAt: DateTime.now()),
    );
    unawaited(_persist(() => _dao.upsertFavorite(_favorites.first)));
    notifyListeners();
    _pushFavoriteToCloud(work);
    return true;
  }

  Future<void> removeFavorite(int workId) async {
    _favorites.removeWhere((e) => e.work.id == workId);
    unawaited(_persist(() => _dao.deleteFavorite(workId)));
    notifyListeners();
    _deleteFavoriteFromCloud(workId);
  }

  /// 收藏后推送到服务器（静默失败：下次同步会重试）。
  void _pushFavoriteToCloud(Work work) {
    final api = _api;
    if (api == null || !canSyncFavorites) return;
    unawaited(() async {
      try {
        await api.putReview(workId: work.id, progress: 'marked');
        final index = _favorites.indexWhere((e) => e.work.id == work.id);
        if (index >= 0) {
          _favorites[index] = _favorites[index].copyWith(
            cloudProgress: 'marked',
            cloudSynced: true,
            cloudUpdatedAt: DateTime.now(),
          );
          unawaited(_persist(() => _dao.upsertFavorite(_favorites[index])));
          notifyListeners();
        }
      } catch (_) {}
    }());
  }

  /// 取消收藏时同步删除云端标记（静默失败）。
  void _deleteFavoriteFromCloud(int workId) {
    final api = _api;
    if (api == null || !canSyncFavorites) return;
    unawaited(() async {
      try {
        await api.deleteReview(workId);
      } catch (_) {}
    }());
  }

  // ---------------------------------------------------------------------------
  // 云端收藏同步（/api/review，收藏 = progress: marked）
  // ---------------------------------------------------------------------------

  /// 自动同步冷却时间：无失败且最近成功同步过时跳过重复请求。
  static const Duration _autoSyncInterval = Duration(minutes: 5);

  /// 自动同步云端收藏（静默）：启动、登录、回到前台、下拉刷新时调用。
  ///
  /// 不再提供显式「立即同步」按钮；同步失败也不弹错误，由 UI 右上角的
  /// 离线云图标提示，用户点击图标可重试。
  Future<void> autoSyncFavorites({bool force = false}) async {
    if (!canSyncFavorites) return;
    if (_syncingFavorites) return;
    final last = _lastFavoritesSyncedAt;
    if (!force &&
        _favoritesSyncError == null &&
        last != null &&
        DateTime.now().difference(last) < _autoSyncInterval) {
      return;
    }
    await syncFavorites();
  }

  /// 与账号云端收藏双向同步：
  /// 1. 拉取 `filter=marked` 的云端标记（只同步真正的「收藏」，不含收听进度）；
  /// 2. 云端 → 本地（新增/更新）；
  /// 3. 本地 → 云端（推送尚未同步的收藏，progress=marked）；
  /// 4. 云端已删除的已同步条目从本地移除。
  Future<void> syncFavorites() async {
    final api = _api;
    final auth = _auth;
    if (api == null || auth == null) return;
    if (!auth.isLoggedIn) {
      _favoritesSyncError = null;
      notifyListeners();
      return;
    }
    if (_syncingFavorites) return;
    _syncingFavorites = true;
    _favoritesSyncError = null;
    notifyListeners();
    try {
      await _ensureLoaded();
      final remote = <int, RemoteReview>{};
      var page = 1;
      var hasMore = true;
      // 安全上限：100 页（50/页 × 100 = 5000 条收藏），避免服务端分页异常时死循环。
      while (hasMore && page <= 100) {
        final result = await api.fetchMyReviews(
          page: page,
          pageSize: 50,
          // `/api/review` 是「进度 + 评分 + 收藏」的混合列表，只有 marked
          // 才是收藏；不筛选会把收听进度当成收藏一起拉下来。
          filter: 'marked',
        );
        for (final review in result.reviews) {
          if (review.work.id <= 0) continue;
          final progress = review.progress;
          // 服务端不支持 filter 时可能仍返回全部进度，这里再兜底过滤；
          // progress 缺失（部分自建服务器）时保守视为收藏。
          if (progress != null &&
              progress.isNotEmpty &&
              progress != 'marked') {
            continue;
          }
          remote[review.work.id] = review;
        }
        hasMore = result.pagination.hasMore;
        page += 1;
      }
      final now = DateTime.now();
      final remoteIds = remote.keys.toSet();
      // 云端 → 本地
      for (final review in remote.values) {
        final index =
            _favorites.indexWhere((e) => e.work.id == review.work.id);
        if (index >= 0) {
          _favorites[index] = _favorites[index].copyWith(
            work: review.work,
            cloudRating: review.rating,
            cloudProgress: review.progress,
            cloudUpdatedAt: review.updatedAt,
            cloudSynced: true,
          );
        } else {
          _favorites.add(FavoriteEntry(
            work: review.work,
            addedAt: review.updatedAt ?? now,
            cloudRating: review.rating,
            cloudProgress: review.progress,
            cloudUpdatedAt: review.updatedAt,
            cloudSynced: true,
          ));
        }
      }
      // 云端已删除 → 移除本地已同步项
      _favorites.removeWhere(
        (e) => e.cloudSynced && !remoteIds.contains(e.work.id),
      );
      // 本地 → 云端
      for (final entry in List<FavoriteEntry>.of(_favorites)) {
        if (entry.cloudSynced) continue;
        try {
          await api.putReview(
            workId: entry.work.id,
            rating: entry.cloudRating,
            progress: entry.cloudProgress ?? 'marked',
          );
          final index =
              _favorites.indexWhere((e) => e.work.id == entry.work.id);
          if (index >= 0) {
            _favorites[index] = _favorites[index].copyWith(
              cloudProgress: entry.cloudProgress ?? 'marked',
              cloudSynced: true,
              cloudUpdatedAt: now,
            );
          }
        } catch (_) {
          // 单条失败不阻塞整体同步
        }
      }
      _lastFavoritesSyncedAt = now;
      await _dao.replaceFavorites(List<FavoriteEntry>.of(_favorites));
      await AppDatabase.instance.writeDocument('collection_meta', {
        'favoritesSyncedAt': now.toIso8601String(),
      });
    } on ApiException catch (error) {
      _favoritesSyncError = error.friendlyMessage;
      debugPrint('[collection] 收藏同步失败: $error');
    } catch (error) {
      _favoritesSyncError = '暂时无法同步云端收藏';
      debugPrint('[collection] 收藏同步异常: $error');
    } finally {
      _syncingFavorites = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // 歌单
  // ---------------------------------------------------------------------------

  Future<LocalPlaylist> createPlaylist(String name) async {
    final now = DateTime.now();
    final playlist = LocalPlaylist(
      id: 'pl_${now.millisecondsSinceEpoch}',
      name: name.trim().isEmpty ? '未命名歌单' : name.trim(),
      works: const [],
      createdAt: now,
      updatedAt: now,
    );
    _playlists.insert(0, playlist);
    unawaited(_persist(() => _dao.savePlaylist(playlist)));
    notifyListeners();
    return playlist;
  }

  Future<void> renamePlaylist(String id, String name) async {
    final index = _playlists.indexWhere((e) => e.id == id);
    if (index < 0) return;
    _playlists[index] = _playlists[index]
        .copyWith(name: name, updatedAt: DateTime.now());
    unawaited(_persist(() => _dao.savePlaylist(_playlists[index])));
    notifyListeners();
  }

  Future<void> deletePlaylist(String id) async {
    _playlists.removeWhere((e) => e.id == id);
    unawaited(_persist(() => _dao.deletePlaylist(id)));
    notifyListeners();
  }

  bool isInPlaylist(String playlistId, int workId) {
    final playlist = _playlists.cast<LocalPlaylist?>().firstWhere(
          (p) => p?.id == playlistId,
          orElse: () => null,
        );
    return playlist?.works.any((w) => w.id == workId) ?? false;
  }

  Future<void> addToPlaylist(String playlistId, Work work) async {
    final index = _playlists.indexWhere((e) => e.id == playlistId);
    if (index < 0) return;
    final playlist = _playlists[index];
    if (playlist.works.any((w) => w.id == work.id)) return;
    _playlists[index] = playlist.copyWith(
      works: [work, ...playlist.works],
      updatedAt: DateTime.now(),
    );
    unawaited(_persist(() => _dao.savePlaylist(_playlists[index])));
    notifyListeners();
  }

  Future<void> removeFromPlaylist(String playlistId, int workId) async {
    final index = _playlists.indexWhere((e) => e.id == playlistId);
    if (index < 0) return;
    final playlist = _playlists[index];
    _playlists[index] = playlist.copyWith(
      works: playlist.works.where((w) => w.id != workId).toList(),
      updatedAt: DateTime.now(),
    );
    unawaited(_persist(() => _dao.savePlaylist(_playlists[index])));
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 播放历史
  // ---------------------------------------------------------------------------

  HistoryEntry? historyFor(int workId) {
    for (final entry in _history) {
      if (entry.work.id == workId) return entry;
    }
    return null;
  }

  Future<void> recordHistory(HistoryEntry entry) async {
    _history.removeWhere((e) => e.work.id == entry.work.id);
    _history.insert(0, entry);
    if (_history.length > 60) {
      _history.removeRange(60, _history.length);
    }
    unawaited(_persist(() => _dao.upsertHistory(entry)));
    notifyListeners();
  }

  Future<void> removeHistory(int workId) async {
    _history.removeWhere((e) => e.work.id == workId);
    unawaited(_persist(() => _dao.deleteHistory(workId)));
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _history.clear();
    unawaited(_persist(_dao.clearHistory));
    notifyListeners();
  }
}


