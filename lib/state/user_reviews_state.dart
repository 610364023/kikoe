import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../data/api/api_exception.dart';
import '../data/api/kikoeru_api.dart';
import '../data/models/review.dart';
import '../data/models/work.dart';
import 'auth_state.dart';

/// 收藏页列表范围（对应 asmr.one `/favourites` 的「我的评价 / 我的进度」）。
///
/// - [review]：`GET /api/review` 不带 filter，即「评价过的/评论过的」作品；
/// - 其余为 `filter=<progress>`，即对应收听进度标记的作品。
enum ReviewListFilter {
  review(null, '我的评价'),
  marked('marked', '想听'),
  listening('listening', '在听'),
  listened('listened', '听过'),
  replay('replay', '重听'),
  postponed('postponed', '搁置');

  const ReviewListFilter(this.filter, this.label);

  /// `/api/review` 的 `filter` 查询参数；null 表示「我的评价」。
  final String? filter;
  final String label;
}

/// 收藏页排序（与 asmr.one `favourites.sortOptions` 一致）。
///
/// asmr.one 把「字段 + 方向」合并成一个下拉；其中「全年龄新作 / 18禁新作」
/// 都是 `order=nsfw`，只是方向不同。
enum ReviewListSort {
  markedTime('标记时间', 'updated_at', 'desc'),
  rating('评价', 'userRating', 'desc'),
  releaseDate('发布时间', 'release', 'desc'),
  reviewCount('评论数量', 'review_count', 'desc'),
  dlCount('售出数量', 'dl_count', 'desc'),
  sfw('全年龄新作', 'nsfw', 'asc'),
  nsfw('18禁新作', 'nsfw', 'desc');

  const ReviewListSort(this.label, this.order, this.sort);

  final String label;
  final String order;
  final String sort;
}

/// 收藏页「我的评价 / 我的进度」列表状态。
///
/// 列表数据来自 `GET /api/review`（需登录），并维护每个作品的评价快照
/// （评分 / 评论 / 进度），用于详情页评价面板回填与保存后的局部同步。
class UserReviewsState extends ChangeNotifier {
  UserReviewsState({required KikoeruApi api, required AuthState auth})
    : _api = api,
      _auth = auth {
    _auth.addListener(_onAuthChanged);
  }

  final KikoeruApi _api;
  final AuthState _auth;

  final List<RemoteReview> _reviews = [];
  final Map<int, UserReviewSnapshot> _snapshots = {};
  Pagination _pagination = Pagination.empty;
  ReviewListFilter _filter = ReviewListFilter.marked;
  ReviewListSort _sort = ReviewListSort.markedTime;
  bool _loading = false;
  bool _loadingMore = false;
  bool _initialized = false;
  String? _error;
  int _requestToken = 0;
  bool _disposed = false;

  ReviewListFilter get filter => _filter;
  ReviewListSort get sort => _sort;
  List<RemoteReview> get reviews => List.unmodifiable(_reviews);
  Pagination get pagination => _pagination;
  bool get isLoading => _loading;
  bool get isLoadingMore => _loadingMore;
  bool get initialized => _initialized;
  bool get hasMore {
    if (_pagination.totalCount <= 0) return false;
    if (_pagination.pageSize <= 0) return false;
    return _reviews.length < _pagination.totalCount;
  }

  String? get error => _error;

  /// 是否有可用于访问 `/api/review` 的登录态。
  bool get canBrowse => _auth.isLoggedIn;

  /// 已知的「我的评价」快照（未加载过时为空）。
  UserReviewSnapshot snapshotFor(int workId) =>
      _snapshots[workId] ?? UserReviewSnapshot.empty;

  /// 作品是否已有评价 / 进度标记（详情页收藏按钮的填充状态）。
  bool isMarked(Work work) => !snapshotForWork(work).isEmpty;

  /// 详情页 / 播放页「收藏」按钮：自动标记进度「在听」。
  ///
  /// 已经是「在听」时再次点击取消进度；若没有评分 / 评论文字则直接删除记录，
  /// 否则保留评分与评论、只清空进度。
  Future<String?> toggleListening(Work work) async {
    final snapshot = snapshotForWork(work);
    if (snapshot.progress == ReviewProgress.listening.value) {
      final hasRating = snapshot.rating != null;
      final hasText = (snapshot.reviewText ?? '').trim().isNotEmpty;
      if (!hasRating && !hasText) return deleteReview(work.id);
      return saveReview(
        work,
        rating: snapshot.rating,
        reviewText: snapshot.reviewText,
        progress: null,
      );
    }
    return saveReview(
      work,
      rating: snapshot.rating,
      reviewText: snapshot.reviewText,
      progress: ReviewProgress.listening.value,
    );
  }

  /// 优先使用本地已知快照，否则用作品详情里的个人字段。
  UserReviewSnapshot snapshotForWork(Work work) =>
      _snapshots[work.id] ?? UserReviewSnapshot.fromWork(work);

  /// 记录外部已知的评价快照（例如作品详情返回的 userRating / progress）。
  void rememberSnapshot(int workId, UserReviewSnapshot snapshot) {
    if (snapshot.isEmpty) return;
    _snapshots[workId] = snapshot;
  }

  void _onAuthChanged() {
    if (_auth.isLoggedIn) return;
    if (_reviews.isEmpty && _snapshots.isEmpty) return;
    _reviews.clear();
    _snapshots.clear();
    _pagination = Pagination.empty;
    _initialized = false;
    _notify();
  }

  /// 切换列表范围；已初始化时立即用新条件重新加载。
  Future<void> selectFilter(ReviewListFilter value) async {
    if (_filter == value) return;
    _filter = value;
    _initialized = false;
    _requestToken++;
    _reviews.clear();
    _pagination = Pagination.empty;
    _error = null;
    _loading = false;
    _loadingMore = false;
    _notify();
    if (canBrowse) await load();
  }

  /// 切换排序；已初始化时立即重新加载。
  Future<void> selectSort(ReviewListSort value) async {
    if (_sort == value) return;
    _sort = value;
    _initialized = false;
    _requestToken++;
    _reviews.clear();
    _pagination = Pagination.empty;
    _error = null;
    _loading = false;
    _loadingMore = false;
    _notify();
    if (canBrowse) await load();
  }

  /// 首次加载（沿用当前范围与排序）。
  Future<void> load({bool force = false}) async {
    if (!canBrowse) return;
    if (_loading) return;
    if (_initialized && !force) return;
    final token = ++_requestToken;
    _loading = true;
    _error = null;
    _notify();
    try {
      final page = await _api.fetchMyReviews(
        page: 1,
        pageSize: ApiDefaults.reviewPageSize,
        filter: _filter.filter,
        order: _sort.order,
        sort: _sort.sort,
      );
      if (token != _requestToken) return;
      _reviews
        ..clear()
        ..addAll(page.reviews);
      _pagination = page.pagination;
      _rememberAll(page.reviews);
      _initialized = true;
    } on ApiException catch (error) {
      if (token != _requestToken) return;
      _error = error.friendlyMessage;
      _initialized = true;
    } catch (error) {
      if (token != _requestToken) return;
      _error = '加载失败，请稍后重试';
      debugPrint('[reviews] 加载失败: $error');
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
    if (!canBrowse) return;
    if (_loading || _loadingMore || !hasMore) return;
    final token = _requestToken;
    _loadingMore = true;
    _notify();
    try {
      final page = await _api.fetchMyReviews(
        page: _pagination.currentPage + 1,
        pageSize: ApiDefaults.reviewPageSize,
        filter: _filter.filter,
        order: _sort.order,
        sort: _sort.sort,
      );
      if (token != _requestToken) return;
      final existing = _reviews.map((e) => e.work.id).toSet();
      for (final review in page.reviews) {
        if (existing.add(review.work.id)) _reviews.add(review);
      }
      _pagination = page.pagination;
      _rememberAll(page.reviews);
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

  void _rememberAll(List<RemoteReview> reviews) {
    for (final review in reviews) {
      _snapshots[review.work.id] = UserReviewSnapshot.fromReview(review);
    }
  }

  /// 保存评价（整体覆盖语义，与 asmr.one 前端一致）。
  ///
  /// 返回 null 表示成功；否则返回可展示的错误文案。
  Future<String?> saveReview(
    Work work, {
    required int? rating,
    required String? reviewText,
    required String? progress,
  }) async {
    if (!canBrowse) return '请先登录后再评价';
    final normalizedRating = rating == null || rating <= 0
        ? null
        : rating.clamp(1, 5);
    final normalizedText = (reviewText ?? '').trim();
    final normalizedProgress = (progress ?? '').trim().isEmpty
        ? null
        : progress!.trim();
    final snapshot = UserReviewSnapshot(
      rating: normalizedRating,
      reviewText: normalizedText.isEmpty ? null : normalizedText,
      progress: normalizedProgress,
      updatedAt: DateTime.now(),
    );
    try {
      await _api.putReview(
        workId: work.id,
        rating: snapshot.rating,
        reviewText: snapshot.reviewText,
        progress: snapshot.progress,
        replaceAll: true,
      );
    } on ApiException catch (error) {
      return error.friendlyMessage;
    } catch (error) {
      debugPrint('[reviews] 保存评价失败: $error');
      return '保存失败，请稍后重试';
    }
    _snapshots[work.id] = snapshot;
    _applyLocalUpdate(work.id, snapshot);
    _notify();
    return null;
  }

  /// 删除评价（`DELETE /api/review?work_id=`），同时移除列表中的条目。
  Future<String?> deleteReview(int workId) async {
    if (!canBrowse) return '请先登录后再操作';
    try {
      await _api.deleteReview(workId);
    } on ApiException catch (error) {
      return error.friendlyMessage;
    } catch (error) {
      debugPrint('[reviews] 删除评价失败: $error');
      return '删除失败，请稍后重试';
    }
    _snapshots.remove(workId);
    _reviews.removeWhere((review) => review.work.id == workId);
    _notify();
    return null;
  }

  void _applyLocalUpdate(int workId, UserReviewSnapshot snapshot) {
    final index = _reviews.indexWhere((review) => review.work.id == workId);
    if (index < 0) return;
    final current = _reviews[index];
    final matchesFilter = _filter.filter == null
        ? (snapshot.rating != null || (snapshot.reviewText ?? '').isNotEmpty)
        : snapshot.progress == _filter.filter;
    if (!matchesFilter) {
      _reviews.removeAt(index);
      return;
    }
    _reviews[index] = current.copyWith(
      work: current.work.copyWith(
        userRating: snapshot.rating?.toDouble(),
        reviewText: snapshot.reviewText,
        progress: snapshot.progress,
        clearUserRating: snapshot.rating == null,
        clearReviewText: snapshot.reviewText == null,
        clearProgress: snapshot.progress == null,
      ),
      rating: snapshot.rating,
      reviewText: snapshot.reviewText,
      progress: snapshot.progress,
      updatedAt: snapshot.updatedAt,
      clearRating: snapshot.rating == null,
      clearReviewText: snapshot.reviewText == null,
      clearProgress: snapshot.progress == null,
    );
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
