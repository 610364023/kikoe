import 'package:kikoe/core/constants.dart';
import 'package:kikoe/data/api/api_exception.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/auth.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/data/models/server_playlist.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';

/// 一次 putReview 调用的参数快照。
class PutReviewCall {
  const PutReviewCall({
    required this.workId,
    this.rating,
    this.reviewText,
    this.progress,
    this.replaceAll = false,
  });

  final int workId;
  final int? rating;
  final String? reviewText;
  final String? progress;
  final bool replaceAll;
}

/// 一次 fetchWorks / searchWorks 调用的参数快照，便于断言。
class WorkListCall {
  WorkListCall({
    required this.page,
    required this.pageSize,
    this.keyword,
    this.order,
    this.sort,
    this.subtitleOnly,
    this.seed,
  });

  final int page;
  final int pageSize;
  final String? keyword;
  final WorkOrder? order;
  final SortDirection? sort;
  final bool? subtitleOnly;
  final int? seed;
}

/// 一次 fetchMyReviews 调用的参数快照。
class ReviewListCall {
  const ReviewListCall({
    required this.page,
    required this.pageSize,
    this.filter,
    this.order,
    this.sort,
  });

  final int page;
  final int pageSize;
  final String? filter;
  final String? order;
  final String? sort;
}

/// 不联网的 KikoeruApi 假实现。
///
/// 覆盖全部网络方法：默认从内存数据合成分页结果；可通过
/// [worksHandler] / [failWith] / [delay] 控制分页、错误与延迟。
class FakeKikoeruApi extends KikoeruApi {
  FakeKikoeruApi({List<Work>? works, super.baseUrl = 'https://api.asmr.one'})
    : works = works ?? const [];

  List<Work> works;

  /// 自定义分页逻辑（按时间序交出假数据）。
  WorkPage Function(int page)? worksHandler;

  /// 非空时所有网络方法直接抛出该异常。
  Object? failWith;

  /// 模拟网络延迟。
  Duration delay = Duration.zero;

  bool healthy = true;
  bool tokenValid = true;
  bool loginSucceeds = true;
  String issuedToken = 'fake-token';

  final List<WorkListCall> workCalls = [];
  int fetchRecommendationsCalls = 0;
  int fetchPopularCalls = 0;
  final List<WorkListCall> popularCalls = [];
  final List<String> searchKeywords = [];
  final List<int> workDetailCalls = [];
  final List<int> trackCalls = [];
  final List<String> textCalls = [];
  int fetchTagsRawCalls = 0;
  int fetchCirclesRawCalls = 0;
  int fetchVasRawCalls = 0;

  final Map<int, Work> workDetails = {};
  final Map<int, List<TrackNode>> trackNodes = {};
  final Map<String, String> texts = {};

  /// TagCatalog 数据源（`/api/tags/`）。
  ///
  /// i18n 键顺序与真实 ASMR One 接口一致（`en-us → ja-jp → zh-cn`），
  /// 用于防止「按出现顺序取展示名」的回归（会优先显示日语原文）。
  List<Map<String, dynamic>> tagsRaw = [
    {
      'id': 497,
      'name': 'ASMR',
      'count': 10783,
      'i18n': {
        'en-us': {'name': 'ASMR'},
        'ja-jp': {'name': 'ASMR'},
        'zh-cn': {'name': 'ASMR'},
      },
    },
    {
      'id': 500,
      'name': '耳かき',
      'count': 820,
      'i18n': {
        'en-us': {'name': 'Ear cleaning'},
        'ja-jp': {'name': '耳かき'},
        'zh-cn': {'name': '掏耳'},
      },
    },
    {'id': 526, 'name': '睡眠', 'count': 1200},
    {
      'id': 68,
      'name': '淫語',
      'count': 640,
      'i18n': {
        'zh-cn': {'name': '淫语'},
      },
    },
  ];

  /// TagCatalog 数据源（`/api/circles/`）。
  List<Map<String, dynamic>> circlesRaw = [
    {'id': 1006034, 'name': '无糖可乐', 'count': 45},
    {'id': 42470, 'name': '耳元工作室', 'count': 12},
  ];

  /// TagCatalog 数据源（`/api/vas/`）。
  List<Map<String, dynamic>> vasRaw = [
    {'id': 'va-1', 'name': '恋鈴桃歌', 'count': 90},
    {'id': 'va-2', 'name': '陽向葵ゅか', 'count': 5},
  ];

  Future<void> _maybeDelay() async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
  }

  void _maybeFail() {
    final error = failWith;
    if (error != null) throw error;
  }

  WorkPage _pageFor(int page, int pageSize, {String? keyword}) {
    final handler = worksHandler;
    if (handler != null) return handler(page);
    var list = works;
    if (keyword != null && keyword.trim().isNotEmpty) {
      final lower = keyword.trim().toLowerCase();
      list = list
          .where(
            (w) =>
                w.title.toLowerCase().contains(lower) ||
                w.workNo.toLowerCase() == lower,
          )
          .toList();
    }
    final start = (page - 1) * pageSize;
    final end = (start + pageSize).clamp(0, list.length);
    final slice = start >= list.length ? <Work>[] : list.sublist(start, end);
    return WorkPage(
      works: slice,
      pagination: Pagination(
        currentPage: page,
        pageSize: pageSize,
        totalCount: list.length,
      ),
    );
  }

  @override
  Future<WorkPage> fetchWorks({
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    String? keyword,
    WorkOrder? order,
    SortDirection? sort,
    bool? subtitleOnly,
    int? seed,
    Map<String, dynamic>? extraParams,
  }) async {
    workCalls.add(
      WorkListCall(
        page: page,
        pageSize: pageSize,
        keyword: keyword,
        order: order,
        sort: sort,
        subtitleOnly: subtitleOnly,
        seed: seed,
      ),
    );
    await _maybeDelay();
    _maybeFail();
    return _pageFor(page, pageSize, keyword: keyword);
  }

  @override
  Future<WorkPage> fetchPopularWorks({
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    String keyword = '',
    bool? subtitleOnly,
  }) async {
    fetchPopularCalls++;
    popularCalls.add(
      WorkListCall(
        page: page,
        pageSize: pageSize,
        keyword: keyword,
        subtitleOnly: subtitleOnly,
      ),
    );
    await _maybeDelay();
    _maybeFail();
    return _pageFor(page, pageSize, keyword: keyword.isEmpty ? null : keyword);
  }

  @override
  Future<WorkPage> fetchRecommendations({
    required String recommenderUuid,
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    String keyword = '',
    bool? subtitleOnly,
  }) async {
    fetchRecommendationsCalls++;
    await _maybeDelay();
    _maybeFail();
    return _pageFor(page, pageSize, keyword: keyword.isEmpty ? null : keyword);
  }

  @override
  Future<WorkPage> searchWorks({
    required String keyword,
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    WorkOrder? order,
    SortDirection? sort,
    bool? subtitleOnly,
    int? seed,
  }) async {
    searchKeywords.add(keyword);
    await _maybeDelay();
    _maybeFail();
    return _pageFor(page, pageSize, keyword: keyword);
  }

  @override
  Future<Work> fetchWork(int id) async {
    workDetailCalls.add(id);
    await _maybeDelay();
    _maybeFail();
    final detail = workDetails[id];
    if (detail != null) return detail;
    for (final work in works) {
      if (work.id == id) return work;
    }
    throw ApiException('作品不存在', type: ApiErrorType.notFound);
  }

  @override
  Future<List<TrackNode>> fetchTracks(int workId) async {
    trackCalls.add(workId);
    await _maybeDelay();
    _maybeFail();
    return trackNodes[workId] ?? const [];
  }

  @override
  Future<List<PlayableTrack>> fetchPlayableTracks(
    Work work, {
    bool preferLossless = false,
    bool dedupeVersions = true,
  }) async {
    final nodes = await fetchTracks(work.id);
    final tracks = TrackTreeParser.parse(work, nodes);
    if (!dedupeVersions) return tracks;
    return TrackTreeParser.dedupeVersions(
      tracks,
      preferLossless: preferLossless,
    );
  }

  @override
  Future<List<Tag>> fetchTags() async {
    await _maybeDelay();
    _maybeFail();
    return const [];
  }

  @override
  Future<List<Circle>> fetchCircles() async {
    await _maybeDelay();
    _maybeFail();
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTagsRaw() async {
    fetchTagsRawCalls++;
    await _maybeDelay();
    _maybeFail();
    return tagsRaw
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchCirclesRaw() async {
    fetchCirclesRawCalls++;
    await _maybeDelay();
    _maybeFail();
    return circlesRaw
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchVasRaw() async {
    fetchVasRawCalls++;
    await _maybeDelay();
    _maybeFail();
    return vasRaw
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  @override
  Future<String> fetchText(String url) async {
    textCalls.add(url);
    await _maybeDelay();
    _maybeFail();
    final value = texts[url];
    if (value != null) return value;
    throw ApiException('字幕不存在', type: ApiErrorType.notFound);
  }

  @override
  Future<bool> healthCheck({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await _maybeDelay();
    _maybeFail();
    return healthy;
  }

  @override
  Future<AuthSession> login(String name, String password) async {
    await _maybeDelay();
    _maybeFail();
    if (!loginSucceeds) {
      throw ApiException('账号或密码错误', type: ApiErrorType.unauthorized);
    }
    return AuthSession(
      token: issuedToken,
      user: AuthUser(name: name.trim().isEmpty ? 'unknown' : name.trim()),
    );
  }

  @override
  Future<AuthSession> guestLogin() async => login('guest', 'guest');

  @override
  Future<bool> validateToken() async {
    await _maybeDelay();
    _maybeFail();
    return tokenValid;
  }

  // ---------------------------------------------------------------------------
  // /review 云端收藏（收藏同步用）
  // ---------------------------------------------------------------------------

  /// 云端收藏列表（fetchMyReviews 数据源）。
  List<RemoteReview> myReviews = [];

  /// 为 true 时 putReview 抛错（用于同步失败分支）。
  bool putReviewFails = false;

  int fetchMyReviewsCalls = 0;
  final List<String?> fetchMyReviewsFilters = [];
  final List<ReviewListCall> fetchMyReviewsCallsDetailed = [];
  final List<PutReviewCall> putReviewCalls = [];
  final List<int> deleteReviewCalls = [];

  @override
  Future<ReviewPage> fetchMyReviews({
    int page = 1,
    int pageSize = 20,
    String? filter,
    String order = 'updated_at',
    String sort = 'desc',
  }) async {
    fetchMyReviewsCalls++;
    fetchMyReviewsFilters.add(filter);
    fetchMyReviewsCallsDetailed.add(
      ReviewListCall(
        page: page,
        pageSize: pageSize,
        filter: filter,
        order: order,
        sort: sort,
      ),
    );
    await _maybeDelay();
    _maybeFail();
    final source = filter == null || filter.isEmpty
        ? myReviews
        : myReviews
              .where((review) => review.progress == filter)
              .toList(growable: false);
    final start = (page - 1) * pageSize;
    final slice = start >= source.length
        ? <RemoteReview>[]
        : source.sublist(start, (start + pageSize).clamp(0, source.length));
    return ReviewPage(
      reviews: slice,
      pagination: Pagination(
        currentPage: page,
        pageSize: pageSize,
        totalCount: source.length,
      ),
    );
  }

  @override
  Future<void> putReview({
    required int workId,
    int? rating,
    String? reviewText,
    String? progress,
    bool replaceAll = false,
  }) async {
    putReviewCalls.add(
      PutReviewCall(
        workId: workId,
        rating: rating,
        reviewText: reviewText,
        progress: progress,
        replaceAll: replaceAll,
      ),
    );
    await _maybeDelay();
    _maybeFail();
    if (putReviewFails) {
      throw ApiException('评分保存失败', type: ApiErrorType.server);
    }
  }

  @override
  Future<void> deleteReview(int workId) async {
    deleteReviewCalls.add(workId);
    await _maybeDelay();
    _maybeFail();
  }

  // -------------------------------------------------------------------------
  // 账号播放列表（/api/playlist）
  // -------------------------------------------------------------------------

  List<ServerPlaylist> serverPlaylists = [];
  Map<String, List<Work>> playlistWorks = {};
  List<ServerPlaylist> workPlaylists = [];
  final List<ServerPlaylist> createdPlaylists = [];
  final List<({String id, String name})> editedPlaylists = [];
  final List<String> deletedPlaylistIds = [];
  final List<({String id, int workId, bool member})> playlistWorkCalls = [];
  int fetchMyPlaylistsCalls = 0;

  @override
  Future<ServerPlaylistPage> fetchMyPlaylists({
    int page = 1,
    int pageSize = 20,
    String filterBy = 'owned',
  }) async {
    fetchMyPlaylistsCalls++;
    await _maybeDelay();
    _maybeFail();
    final start = (page - 1) * pageSize;
    final slice = start >= serverPlaylists.length
        ? <ServerPlaylist>[]
        : serverPlaylists.sublist(
            start,
            (start + pageSize).clamp(0, serverPlaylists.length),
          );
    return ServerPlaylistPage(
      playlists: slice,
      pagination: Pagination(
        currentPage: page,
        pageSize: pageSize,
        totalCount: serverPlaylists.length,
      ),
    );
  }

  @override
  Future<WorkPage> fetchPlaylistWorks(
    String id, {
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
  }) async {
    await _maybeDelay();
    _maybeFail();
    final source = playlistWorks[id] ?? const <Work>[];
    final start = (page - 1) * pageSize;
    final slice = start >= source.length
        ? <Work>[]
        : source.sublist(start, (start + pageSize).clamp(0, source.length));
    return WorkPage(
      works: slice,
      pagination: Pagination(
        currentPage: page,
        pageSize: pageSize,
        totalCount: source.length,
      ),
    );
  }

  @override
  Future<ServerPlaylist> createPlaylist({
    required String name,
    int privacy = 0,
    String description = '',
  }) async {
    await _maybeDelay();
    _maybeFail();
    final playlist = ServerPlaylist(
      id: 'playlist-${serverPlaylists.length + 1}',
      name: name,
      privacy: privacy,
      description: description,
    );
    serverPlaylists = [...serverPlaylists, playlist];
    createdPlaylists.add(playlist);
    return playlist;
  }

  @override
  Future<void> editPlaylistMetadata({
    required String id,
    required String name,
    int privacy = 0,
    String description = '',
  }) async {
    editedPlaylists.add((id: id, name: name));
    serverPlaylists = [
      for (final item in serverPlaylists)
        if (item.id == id) item.copyWith(name: name) else item,
    ];
    await _maybeDelay();
    _maybeFail();
  }

  @override
  Future<void> deletePlaylist(String id) async {
    deletedPlaylistIds.add(id);
    serverPlaylists = serverPlaylists.where((item) => item.id != id).toList();
    await _maybeDelay();
    _maybeFail();
  }

  @override
  Future<void> addWorksToPlaylist({
    required String id,
    required List<int> works,
  }) async {
    for (final workId in works) {
      playlistWorkCalls.add((id: id, workId: workId, member: true));
    }
    await _maybeDelay();
    _maybeFail();
  }

  @override
  Future<void> removeWorksFromPlaylist({
    required String id,
    required List<int> works,
  }) async {
    for (final workId in works) {
      playlistWorkCalls.add((id: id, workId: workId, member: false));
    }
    await _maybeDelay();
    _maybeFail();
  }

  @override
  Future<List<ServerPlaylist>> fetchWorkPlaylists(int workId) async {
    await _maybeDelay();
    _maybeFail();
    return workPlaylists;
  }
}
