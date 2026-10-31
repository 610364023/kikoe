import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/storage/local_store.dart';
import '../core/utils/rj_utils.dart';
import '../data/api/kikoeru_api.dart';
import '../data/models/collection.dart';
import '../data/models/work.dart';
import 'work_list_controller.dart';

/// 搜索状态：关键词、历史、结果列表。
class SearchState extends ChangeNotifier {
  SearchState({required KikoeruApi api, required int historyLimit})
      : _api = api,
        _historyLimit = historyLimit {
    _store = LocalJsonStore(StorageKeys.searchHistory);
    _loadHistory();
  }

  final KikoeruApi _api;
  final int _historyLimit;
  late final LocalJsonStore _store;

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
      final data = await _store.read();
      final list = data['items'];
      if (list is List) {
        _history = list
            .whereType<Map>()
            .map((e) => SearchHistoryEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    _historyLoading = false;
    notifyListeners();
  }

  Future<void> _persistHistory() async {
    await _store.flush();
    _store.write({
      'items': _history.map((e) => e.toJson()).toList(),
    });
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
    _store.dispose();
    super.dispose();
  }
}

/// 本地收藏 / 歌单 / 播放历史。
class CollectionState extends ChangeNotifier {
  CollectionState() {
    _store = LocalJsonStore(StorageKeys.collection);
    _load();
  }

  late final LocalJsonStore _store;

  final List<FavoriteEntry> _favorites = [];
  final List<LocalPlaylist> _playlists = [];
  final List<HistoryEntry> _history = [];
  bool _loaded = false;

  bool get loaded => _loaded;

  List<FavoriteEntry> get favorites => List.unmodifiable(_favorites);

  List<LocalPlaylist> get playlists => List.unmodifiable(_playlists);

  List<HistoryEntry> get history => List.unmodifiable(_history);

  int get favoriteCount => _favorites.length;

  bool get hasHistory => _history.isNotEmpty;

  Future<void> _load() async {
    try {
      final data = await _store.read();
      final favorites = data['favorites'];
      if (favorites is List) {
        _favorites.addAll(favorites.whereType<Map>().map(
            (e) => FavoriteEntry.fromJson(Map<String, dynamic>.from(e))));
      }
      final playlists = data['playlists'];
      if (playlists is List) {
        _playlists.addAll(playlists.whereType<Map>().map(
            (e) => LocalPlaylist.fromJson(Map<String, dynamic>.from(e))));
      }
      final history = data['history'];
      if (history is List) {
        _history.addAll(history.whereType<Map>().map(
            (e) => HistoryEntry.fromJson(Map<String, dynamic>.from(e))));
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  void _save() {
    _store.write({
      'favorites': _favorites.map((e) => e.toJson()).toList(),
      'playlists': _playlists.map((e) => e.toJson()).toList(),
      'history': _history.map((e) => e.toJson()).toList(),
    });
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
      _save();
      notifyListeners();
      return false;
    }
    _favorites.insert(
      0,
      FavoriteEntry(work: work, addedAt: DateTime.now()),
    );
    _save();
    notifyListeners();
    return true;
  }

  Future<void> removeFavorite(int workId) async {
    _favorites.removeWhere((e) => e.work.id == workId);
    _save();
    notifyListeners();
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
    _save();
    notifyListeners();
    return playlist;
  }

  Future<void> renamePlaylist(String id, String name) async {
    final index = _playlists.indexWhere((e) => e.id == id);
    if (index < 0) return;
    _playlists[index] = _playlists[index]
        .copyWith(name: name, updatedAt: DateTime.now());
    _save();
    notifyListeners();
  }

  Future<void> deletePlaylist(String id) async {
    _playlists.removeWhere((e) => e.id == id);
    _save();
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
    _save();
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
    _save();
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
    _save();
    notifyListeners();
  }

  Future<void> removeHistory(int workId) async {
    _history.removeWhere((e) => e.work.id == workId);
    _save();
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _history.clear();
    _save();
    notifyListeners();
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }
}

