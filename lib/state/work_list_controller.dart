import '../core/constants.dart';
import '../data/api/api_exception.dart';
import '../data/api/kikoeru_api.dart';
import '../data/models/work.dart';

import 'package:flutter/foundation.dart';

/// 列表查询条件。
@immutable
class WorkQuery {
  const WorkQuery({
    this.keyword,
    this.order = WorkOrder.createDate,
    this.sort = SortDirection.desc,
    this.subtitleOnly = false,
    this.hideNsfw = false,
    this.pageSize = ApiDefaults.pageSize,
    this.seed,
  });

  final String? keyword;
  final WorkOrder order;
  final SortDirection sort;
  final bool subtitleOnly;
  final bool hideNsfw;
  final int pageSize;

  /// 随机排序种子（`order=random` 时固定洗牌顺序）；null 时由控制器生成。
  final int? seed;

  WorkQuery copyWith({
    String? keyword,
    bool clearKeyword = false,
    WorkOrder? order,
    SortDirection? sort,
    bool? subtitleOnly,
    bool? hideNsfw,
    int? pageSize,
    int? seed,
  }) => WorkQuery(
    keyword: clearKeyword ? null : (keyword ?? this.keyword),
    order: order ?? this.order,
    sort: sort ?? this.sort,
    subtitleOnly: subtitleOnly ?? this.subtitleOnly,
    hideNsfw: hideNsfw ?? this.hideNsfw,
    pageSize: pageSize ?? this.pageSize,
    seed: seed ?? this.seed,
  );

  bool get hasKeyword => keyword != null && keyword!.trim().isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is WorkQuery &&
      other.keyword == keyword &&
      other.order == order &&
      other.sort == sort &&
      other.subtitleOnly == subtitleOnly &&
      other.hideNsfw == hideNsfw &&
      other.pageSize == pageSize &&
      other.seed == seed;

  @override
  int get hashCode =>
      Object.hash(keyword, order, sort, subtitleOnly, hideNsfw, pageSize, seed);
}

/// 通用作品列表控制器：分页、刷新、过滤、加载更多。
class WorkListController extends ChangeNotifier {
  WorkListController({
    required KikoeruApi api,
    required WorkQuery query,
    this.fetcher,
  }) : _api = api,
       _query = query;

  final KikoeruApi _api;

  /// 自定义分页加载器（如推荐流）；为空时走普通作品/搜索接口。
  final Future<WorkPage> Function(WorkQuery query, int page)? fetcher;

  /// 随机排序种子：控制器生命周期内固定，翻页不会重复/跳变。
  final int _randomSeed = DateTime.now().microsecondsSinceEpoch % 100;

  WorkQuery _query;

  int _lastPageCount = 0;

  final List<Work> _works = [];
  Pagination _pagination = Pagination.empty;
  bool _loading = false;
  bool _loadingMore = false;
  bool _initialized = false;
  String? _error;
  int _requestToken = 0;

  WorkQuery get query => _query;

  List<Work> get works => List.unmodifiable(_works);

  Pagination get pagination => _pagination;

  bool get isLoading => _loading;

  bool get isLoadingMore => _loadingMore;

  bool get initialized => _initialized;

  String? get error => _error;

  bool get hasMore {
    if (fetcher != null) {
      return _lastPageCount > 0 && _lastPageCount >= _query.pageSize;
    }
    if (_pagination.totalCount <= 0) return false;
    if (_pagination.pageSize <= 0) return false;
    return _works.length < _pagination.totalCount || _pagination.hasMore;
  }

  bool get isEmpty => _initialized && !_loading && _works.isEmpty;

  /// 更新查询条件；条件变化时重置列表。
  Future<void> updateQuery(WorkQuery next, {bool refresh = true}) async {
    if (_query == next) return;
    _query = next;
    // 让在途请求失效：token 递增后其 finally 分支不会写回状态。
    _requestToken++;
    _works.clear();
    _pagination = Pagination.empty;
    _initialized = false;
    // 主动放弃在途加载，否则 loadInitial 会因 _loading 为真而直接返回，
    // 且旧请求的 finally 不会复位 _loading，导致列表永久停在加载态。
    _loading = false;
    _loadingMore = false;
    _error = null;
    notifyListeners();
    if (refresh) await loadInitial();
  }

  /// 首次加载。
  Future<void> loadInitial({bool force = false}) async {
    if (_loading) return;
    if (_initialized && !force) return;
    final token = ++_requestToken;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final page = await _fetch(1);
      if (token != _requestToken) return;
      _appendPage(page, reset: true);
      _initialized = true;
    } catch (e) {
      if (token != _requestToken) return;
      _error = _describeError(e);
      _initialized = true;
    } finally {
      if (token == _requestToken) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// 刷新（保留滚动位置由页面处理）。
  Future<void> refresh() async {
    if (_loading) return;
    _requestToken++;
    _loading = true;
    _error = null;
    notifyListeners();
    final token = _requestToken;
    try {
      final page = await _fetch(1);
      if (token != _requestToken) return;
      _appendPage(page, reset: true);
      _initialized = true;
    } catch (e) {
      if (token != _requestToken) return;
      _error = _describeError(e);
    } finally {
      if (token == _requestToken) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// 追加下一页。
  Future<void> loadMore() async {
    if (_loading || _loadingMore || !hasMore) return;
    final token = _requestToken;
    _loadingMore = true;
    notifyListeners();
    try {
      final page = await _fetch(_pagination.currentPage + 1);
      if (token != _requestToken) return;
      _appendPage(page, reset: false);
    } catch (e) {
      if (token != _requestToken) return;
      _error = _describeError(e);
    } finally {
      if (token == _requestToken) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<WorkPage> _fetch(int page) async {
    final q = _query;
    final seed = q.seed ?? _randomSeed;
    final customFetcher = fetcher;
    if (customFetcher != null) {
      final pageResult = await customFetcher(q.copyWith(seed: seed), page);
      _lastPageCount = pageResult.works.length;
      return _filtered(pageResult, page);
    }
    WorkPage result;
    if (q.hasKeyword) {
      result = await _api.searchWorks(
        keyword: q.keyword!.trim(),
        page: page,
        pageSize: q.pageSize,
        order: q.order,
        sort: q.sort,
        subtitleOnly: q.subtitleOnly ? true : null,
        seed: seed,
      );
    } else {
      result = await _api.fetchWorks(
        page: page,
        pageSize: q.pageSize,
        order: q.order,
        sort: q.sort,
        subtitleOnly: q.subtitleOnly ? true : null,
        seed: seed,
      );
    }
    return _filtered(result, page);
  }

  WorkPage _filtered(WorkPage page, int pageNumber) {
    var works = page.works;
    if (_query.hideNsfw) {
      works = works.where((w) => !w.nsfw).toList();
    }
    if (_query.subtitleOnly) {
      works = works.where((w) => w.hasSubtitle).toList();
    }
    return WorkPage(
      works: works,
      pagination: Pagination(
        currentPage: page.pagination.currentPage == 0
            ? pageNumber
            : page.pagination.currentPage,
        pageSize: page.pagination.pageSize == 0
            ? _query.pageSize
            : page.pagination.pageSize,
        totalCount: page.pagination.totalCount,
      ),
    );
  }

  void _appendPage(WorkPage page, {required bool reset}) {
    if (reset) _works.clear();
    final existing = _works.map((e) => e.id).toSet();
    for (final work in page.works) {
      if (existing.add(work.id)) _works.add(work);
    }
    _pagination = page.pagination;
  }

  String _describeError(Object error) {
    if (error is ApiException) return error.friendlyMessage;
    final message = error.toString();
    if (message.contains('ApiException')) {
      return '网络请求失败，请检查网络或服务器地址';
    }
    return '加载失败，请稍后重试';
  }

  @override
  void dispose() {
    _requestToken++;
    super.dispose();
  }
}
