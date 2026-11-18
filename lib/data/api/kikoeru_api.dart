import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/constants.dart';
import '../models/auth.dart';
import '../models/track.dart';
import '../models/review.dart';
import '../models/server_playlist.dart';
import '../models/work.dart';
import 'api_exception.dart';

/// 是否打印网络日志（`flutter run --dart-define=KIKOE_NETWORK_LOG=true`）。
const bool enableNetworkLog = bool.fromEnvironment('KIKOE_NETWORK_LOG');

/// Kikoeru / ASMR One HTTP 客户端。
///
/// 兼容两类后端：
/// - ASMR One 及其分叉：详情 `/api/work/{id}`，音轨 `/api/tracks/{id}`；
/// - 自建 Kikoeru：详情 `/api/works/{id}`，音轨 `/api/works/{id}/tracks`。
/// 两者都支持时会自动回退，因此只需要一个客户端。
class KikoeruApi {
  KikoeruApi({String baseUrl = ApiDefaults.defaultBaseUrl}) {
    _applyBaseUrl(baseUrl);
    _dio = _createDio();
  }

  late Dio _dio;
  String _baseUrl = ApiDefaults.defaultBaseUrl;
  String _origin = 'https://api.asmr.one';
  String? _token;
  final ResponseType _defaultResponseType = ResponseType.json;

  /// 401 时的全局回调（由 AuthState 注册，用于静默重新登录）。
  Future<void> Function()? onUnauthorized;

  /// 进行中的重新登录流程（并发 401 共享同一次刷新，避免重复登录）。
  Future<void>? _refreshFuture;

  String get baseUrl => _baseUrl;
  String get origin => _origin;
  String get apiBase => '$_origin/api';
  String? get token => _token;
  ServerKind get kind => ServerKind.detect(_baseUrl);

  /// 供下载等场景直接复用的 Dio 实例。
  Dio get dio => _dio;

  Map<String, String> get authHeaders => {
    if (_token != null && _token!.isNotEmpty) 'Authorization': 'Bearer $_token',
  };

  /// 仅对同源 URL 返回鉴权头；第三方 CDN（封面/媒体直链）绝不携带 token。
  Map<String, String> authHeadersFor(String url) {
    final token = _token;
    if (token == null || token.isEmpty || url.isEmpty) return const {};
    final uri = Uri.tryParse(url);
    if (uri == null) return const {};
    final origin = Uri.tryParse(_origin);
    if (origin == null) return const {};
    if (uri.scheme != origin.scheme || uri.host != origin.host) {
      return const {};
    }
    return authHeaders;
  }

  /// 归一化服务器地址：支持 "api.asmr.one"、"http://ip:8888/api" 等写法。
  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return ApiDefaults.defaultBaseUrl;
    if (!value.contains('://')) {
      value = 'https://$value';
    }
    value = value.replaceAll(RegExp(r'/+$'), '');
    // 去掉用户误填的 /api 后缀
    if (value.toLowerCase().endsWith('/api')) {
      value = value.substring(0, value.length - 4);
    }
    if (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  void configure({String? baseUrl, String? token}) {
    var recreate = false;
    if (baseUrl != null && baseUrl.trim().isNotEmpty) {
      final normalized = normalizeBaseUrl(baseUrl);
      if (normalized != _baseUrl) {
        _applyBaseUrl(normalized);
        recreate = true;
      }
    }
    if (token != null) _token = token;
    if (recreate) {
      final old = _dio;
      _dio = _createDio();
      old.close(force: true);
    }
  }

  void setToken(String? token) => _token = token;

  void _applyBaseUrl(String value) {
    final normalized = normalizeBaseUrl(value);
    _baseUrl = normalized;
    final uri = Uri.parse(normalized);
    _origin = '${uri.scheme}://${uri.authority}';
  }

  Dio _createDio() {
    final dio = Dio(
      BaseOptions(
        baseUrl: apiBase,
        connectTimeout: ApiDefaults.connectTimeout,
        receiveTimeout: ApiDefaults.receiveTimeout,
        sendTimeout: ApiDefaults.sendTimeout,
        responseType: _defaultResponseType,
        headers: {
          'User-Agent':
              'Kikoe/${AppInfo.version} (Flutter; ${Platform.operatingSystem})',
          'Accept': 'application/json',
        },
        validateStatus: (status) => status != null && status < 400,
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // 显式跳过鉴权（第三方 CDN 的图片 / 资源），避免 token 泄漏。
          final skipAuth = options.extra['kikoe_skip_auth'] == true;
          if (!skipAuth && _token != null && _token!.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $_token';
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          final options = error.requestOptions;
          final alreadyRetried = options.extra['kikoe_auth_retried'] == true;
          final skipAuth = options.extra['kikoe_skip_auth'] == true;
          if (error.response?.statusCode == 401 &&
              !alreadyRetried &&
              !skipAuth) {
            // 并发 401 共享同一次刷新；刷新完成后每个请求各自重试一次。
            final refresh = _refreshFuture ??= _runUnauthorizedCallback();
            try {
              await refresh;
            } catch (_) {
              // 刷新失败：保留原始 401，不继续重试。
            } finally {
              if (identical(_refreshFuture, refresh)) _refreshFuture = null;
            }
            if (_token != null && _token!.isNotEmpty) {
              try {
                options.extra['kikoe_auth_retried'] = true;
                options.headers['Authorization'] = 'Bearer $_token';
                final retryResponse = await _dio.fetch<dynamic>(options);
                handler.resolve(retryResponse);
                return;
              } catch (_) {
                // 重试仍失败：交回原始错误。
              }
            }
          }
          handler.next(error);
        },
      ),
    );
    if (enableNetworkLog) {
      dio.interceptors.add(
        LogInterceptor(
          requestBody: false,
          responseBody: false,
          request: false,
          requestHeader: false,
          responseHeader: false,
          logPrint: (object) => developer.log('$object', name: 'http'),
        ),
      );
    }
    return dio;
  }

  /// 执行 401 恢复回调；异常在此吞掉，由调用方决定是否重试。
  Future<void> _runUnauthorizedCallback() async {
    final callback = onUnauthorized;
    if (callback == null) return;
    try {
      await callback();
    } catch (error) {
      developer.log('401 恢复失败: $error', name: 'auth');
    }
  }

  // ---------------------------------------------------------------------------
  // 认证
  // ---------------------------------------------------------------------------

  Future<AuthSession> login(String name, String password) async {
    final json = await _postJson('/auth/me', {
      'name': name.trim(),
      'password': password,
    });
    final session = AuthSession.fromJson(json);
    if (session.token.isEmpty) {
      throw ApiException('登录返回数据异常', type: ApiErrorType.parse);
    }
    return session;
  }

  /// ASMR One 的游客账号登录（匿名只读访问）。
  Future<AuthSession> guestLogin() =>
      login(ApiDefaults.guestName, ApiDefaults.guestPassword);

  /// 校验当前 token 是否可用。
  Future<bool> validateToken() async {
    try {
      await fetchWorks(page: 1, pageSize: 1);
      return true;
    } on ApiException catch (e) {
      if (e.isAuthorization) return false;
      rethrow;
    }
  }

  /// 服务器连通性探测（`/api/health`），不依赖登录态。
  Future<bool> healthCheck({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        '/health',
        queryParameters: {'cache': false},
        options: Options(
          responseType: ResponseType.plain,
          receiveTimeout: timeout,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final status = response.statusCode ?? 0;
      return status >= 200 && status < 300;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _dio.post<dynamic>(
        path,
        data: jsonEncode(body),
        options: Options(
          contentType: 'application/json',
          responseType: ResponseType.json,
          headers: authHeaders,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final status = response.statusCode ?? 0;
      if (status >= 200 && status < 300) {
        final data = response.data;
        if (data is Map<String, dynamic>) return data;
        if (data is Map) return Map<String, dynamic>.from(data);
        if (data is String) {
          final decoded = jsonDecode(data);
          if (decoded is Map<String, dynamic>) return decoded;
        }
        throw ApiException('响应格式异常', type: ApiErrorType.parse);
      }
      if (status == 401 || status == 403) {
        throw ApiException('账号或密码错误', type: ApiErrorType.unauthorized);
      }
      if (status == 422) {
        throw ApiException('账号或密码错误', type: ApiErrorType.unauthorized);
      }
      throw ApiException(
        _errorMessage(response.data) ?? '登录失败（$status）',
        type: ApiErrorType.server,
        statusCode: status,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  String? _errorMessage(dynamic data) {
    if (data is Map) {
      for (final key in ['message', 'error', 'msg']) {
        final value = data[key];
        if (value is String && value.isNotEmpty) return value;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // 作品 / 搜索
  // ---------------------------------------------------------------------------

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
    final params = <String, dynamic>{
      'page': page,
      'pageSize': pageSize,
      if (keyword != null && keyword.trim().isNotEmpty)
        'keyword': keyword.trim(),
      if (order != null) 'order': order.value,
      if (sort != null) 'sort': sort.value,
      if (subtitleOnly == true) 'subtitle': 1,
      // 随机排序用 seed 固定本次会话的洗牌顺序，翻页不会重复/跳变
      // （与 asmr.one 作品页一致：仅 order=random 时携带）。
      if (seed != null && order == WorkOrder.random) 'seed': seed,
      ...?extraParams,
    };
    final data = await _getJson('/works', query: params);
    return WorkPage.fromJson(data);
  }

  /// 热门作品（对应 asmr.one 首页「热门作品」）：
  /// `POST /api/recommender/popular`，匿名可用。
  Future<WorkPage> fetchPopularWorks({
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    String keyword = '',
    bool? subtitleOnly,
  }) async {
    final data = await _postJson('/recommender/popular', {
      'keyword': keyword,
      'page': page,
      'pageSize': pageSize,
      'subtitle': subtitleOnly == true ? 1 : 0,
      'localSubtitledWorks': <int>[],
      'withPlaylistStatus': <String>[],
    });
    return WorkPage.fromJson(data);
  }

  /// 推荐作品（对应 asmr.one 首页「推荐作品」）：
  /// `POST /api/recommender/recommend-for-user`，匿名使用本地随机 UUID 亦可。
  Future<WorkPage> fetchRecommendations({
    required String recommenderUuid,
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    String keyword = '',
    bool? subtitleOnly,
  }) async {
    final data = await _postJson('/recommender/recommend-for-user', {
      'keyword': keyword,
      'recommenderUuid': recommenderUuid,
      'page': page,
      'pageSize': pageSize,
      'subtitle': subtitleOnly == true ? 1 : 0,
      'localSubtitledWorks': <int>[],
      'withPlaylistStatus': <String>[],
    });
    return WorkPage.fromJson(data);
  }

  /// 搜索：ASMR One 使用 `/search/{keyword}`（支持 `$tag:xxx$` 等 DSL），
  /// 自建 Kikoeru 可能只有 `/search?keyword=` 或 `/works?keyword=`，因此按顺序回退。
  ///
  /// 注意：匿名访问时 `/works?keyword=` 会被服务端忽略而返回全部作品，
  /// 所以必须优先使用 `/search` 端点。
  ///
  /// 与 asmr.one 一致：关键词长度 > 500 时改用 `POST /api/search/`（把
  /// 关键词放进 body，避免超长 URL）；`includeTranslationWorks` 固定为 true。
  Future<WorkPage> searchWorks({
    required String keyword,
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
    WorkOrder? order,
    SortDirection? sort,
    bool? subtitleOnly,
    int? seed,
  }) async {
    final text = keyword.trim();
    if (text.isEmpty) return WorkPage.empty;
    final encoded = Uri.encodeComponent(text);
    final query = <String, dynamic>{
      'page': page,
      'pageSize': pageSize,
      if (order != null) 'order': order.value,
      if (sort != null) 'sort': sort.value,
      if (subtitleOnly == true) 'subtitle': 1,
      if (seed != null && order == WorkOrder.random) 'seed': seed,
      'includeTranslationWorks': true,
    };
    final attempts = <Future<Map<String, dynamic>> Function()>[
      if (text.length > 500)
        () => _postJson('/search/', {
          'keyword': text,
          ...query,
          'localSubtitledWorks': <int>[],
          'withPlaylistStatus': <String>[],
        })
      else
        () => _getJson('/search/$encoded', query: query),
      () => _getJson('/search', query: {...query, 'keyword': text}),
      () => _getJson('/works', query: {...query, 'keyword': text}),
    ];
    ApiException? lastError;
    for (final attempt in attempts) {
      try {
        return WorkPage.fromJson(await attempt());
      } on ApiException catch (e) {
        lastError = e;
        if (e.isAuthorization) rethrow;
        if (e.type == ApiErrorType.network ||
            e.type == ApiErrorType.timeout ||
            e.type == ApiErrorType.rateLimited) {
          rethrow;
        }
      }
    }
    throw lastError ?? ApiException('搜索失败', type: ApiErrorType.unknown);
  }

  Future<Work> fetchWork(int id) async {
    // ASMR One 使用单数 /work/{id}，原版 Kikoeru 使用 /works/{id}。
    Map<String, dynamic> data;
    try {
      data = await _getJson('/work/$id');
    } on ApiException catch (e) {
      if (e.type != ApiErrorType.notFound) rethrow;
      data = await _getJson('/works/$id');
    }
    return Work.fromJson(data);
  }

  /// 获取作品文件树。
  Future<List<TrackNode>> fetchTracks(int workId) async {
    List<dynamic> list;
    try {
      list = await _getJsonList('/tracks/$workId');
    } on ApiException catch (e) {
      if (e.type != ApiErrorType.notFound) rethrow;
      list = await _getJsonList('/works/$workId/tracks');
    }
    return list
        .whereType<Map>()
        .map((e) => TrackNode.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// 获取作品的可播放列表（自动配对字幕；默认按标题去重多版本音轨）。
  ///
  /// [preferLossless] 为 true 时保留 flac/wav 版本，否则保留 mp3/m4a 等体积更小的版本。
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

  /// 标签列表（ASMR One 匿名可用的路径为 `/tags/`，自建 Kikoeru 可能只支持 `/tags`）。
  Future<List<Tag>> fetchTags() async {
    final list = await _getJsonListWithFallback(['/tags/', '/tags']);
    return list
        .whereType<Map>()
        .map((e) => Tag.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<Circle>> fetchCircles() async {
    final list = await _getJsonListWithFallback(['/circles/', '/circles']);
    return list
        .whereType<Map>()
        .map((e) => Circle.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// 声优列表（用于搜索联想）。
  Future<List<Map<String, dynamic>>> fetchVasRaw() async {
    final list = await _getJsonListWithFallback(['/vas/', '/vas']);
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// 标签原始列表（保留 i18n 字段，用于搜索联想）。
  Future<List<Map<String, dynamic>>> fetchTagsRaw() async {
    final list = await _getJsonListWithFallback(['/tags/', '/tags']);
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// 社团原始列表（用于搜索联想）。
  Future<List<Map<String, dynamic>>> fetchCirclesRaw() async {
    final list = await _getJsonListWithFallback(['/circles/', '/circles']);
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  // ---------------------------------------------------------------------------
  // 收藏 / 进度 / 评分（/api/review，需登录）
  // ---------------------------------------------------------------------------

  /// 拉取当前账号的收藏 / 评价 / 进度列表（分页）。
  ///
  /// 与 asmr.one 收藏页一致：
  /// - `filter` 为空 → 「我的评价」（评分 / 评论过的作品）；
  /// - `filter=marked|listening|listened|replay|postponed` → 对应进度的作品；
  /// - `order` + `sort` 控制排序（收藏页默认 `updated_at desc`）。
  Future<ReviewPage> fetchMyReviews({
    int page = 1,
    int pageSize = 20,
    String? filter,
    String order = 'updated_at',
    String sort = 'desc',
  }) async {
    final json = await _requestJson(
      'GET',
      '/review',
      query: {
        'page': page,
        'pageSize': pageSize,
        'order': order,
        'sort': sort,
        if (filter != null && filter.isNotEmpty) 'filter': filter,
      },
    );
    final works = json['works'];
    final reviews = <RemoteReview>[];
    if (works is List) {
      for (final item in works.whereType<Map>()) {
        reviews.add(RemoteReview.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return ReviewPage(
      reviews: reviews,
      pagination: Pagination.fromJson(
        json['pagination'] is Map
            ? Map<String, dynamic>.from(json['pagination'] as Map)
            : null,
      ),
    );
  }

  /// 写入/更新评价与进度标记。
  ///
  /// [replaceAll] 为 true 时按 asmr.one 前端的整体覆盖语义发送全部字段
  /// （`rating` / `review_text` / `progress` 均为 null 时对应值被清空），
  /// 用于「编辑评价」；收藏同步等增量场景保持 false，只发送非空字段。
  Future<void> putReview({
    required int workId,
    int? rating,
    String? reviewText,
    String? progress,
    bool replaceAll = false,
  }) async {
    await _requestJson(
      'PUT',
      '/review',
      body: {
        'work_id': workId,
        if (replaceAll) ...{
          'rating': rating,
          'review_text': reviewText,
          'progress': progress,
        } else ...{
          if (rating != null) 'rating': rating,
          if (reviewText != null) 'review_text': reviewText,
          if (progress != null) 'progress': progress,
        },
      },
    );
  }

  /// 删除收藏标记。
  Future<void> deleteReview(int workId) async {
    await _requestJson('DELETE', '/review', query: {'work_id': workId});
  }

  // ---------------------------------------------------------------------------
  // 播放列表（账号歌单，/api/playlist，需登录）
  // ---------------------------------------------------------------------------

  /// 我的播放列表（`filterBy`: all / owned / liked）。
  Future<ServerPlaylistPage> fetchMyPlaylists({
    int page = 1,
    int pageSize = 20,
    String filterBy = 'owned',
  }) async {
    final json = await _requestJson(
      'GET',
      '/playlist/get-playlists',
      query: {'page': page, 'pageSize': pageSize, 'filterBy': filterBy},
    );
    return ServerPlaylistPage.fromJson(json);
  }

  /// 播放列表内的作品（分页）。
  Future<WorkPage> fetchPlaylistWorks(
    String id, {
    int page = 1,
    int pageSize = ApiDefaults.pageSize,
  }) async {
    final json = await _requestJson(
      'GET',
      '/playlist/get-playlist-works',
      query: {'id': id, 'page': page, 'pageSize': pageSize},
    );
    return WorkPage.fromJson(json);
  }

  /// 新建播放列表；服务端若只返回成功消息，则回查列表按名称匹配。
  Future<ServerPlaylist> createPlaylist({
    required String name,
    int privacy = 0,
    String description = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/playlist/create-playlist',
      body: {
        'name': name,
        'privacy': privacy,
        'locale': 'zh-CN',
        'description': description,
        'works': <int>[],
      },
    );
    final direct = json['playlist'] is Map
        ? Map<String, dynamic>.from(json['playlist'] as Map)
        : json;
    if ((direct['id'] ?? '').toString().isNotEmpty) {
      return ServerPlaylist.fromJson(direct);
    }
    final page = await fetchMyPlaylists(pageSize: 100);
    for (final playlist in page.playlists) {
      if (playlist.name == name) return playlist;
    }
    throw ApiException('创建播放列表失败', type: ApiErrorType.parse);
  }

  /// 修改播放列表元信息（名称 / 描述 / 可见性）。
  Future<void> editPlaylistMetadata({
    required String id,
    required String name,
    int privacy = 0,
    String description = '',
  }) async {
    await _requestJson(
      'POST',
      '/playlist/edit-playlist-metadata',
      body: {
        'id': id,
        'data': {'name': name, 'privacy': privacy, 'description': description},
      },
    );
  }

  Future<void> deletePlaylist(String id) async {
    await _requestJson('POST', '/playlist/delete-playlist', body: {'id': id});
  }

  Future<void> addWorksToPlaylist({
    required String id,
    required List<int> works,
  }) async {
    await _requestJson(
      'POST',
      '/playlist/add-works-to-playlist',
      body: {'id': id, 'works': works},
    );
  }

  Future<void> removeWorksFromPlaylist({
    required String id,
    required List<int> works,
  }) async {
    await _requestJson(
      'POST',
      '/playlist/remove-works-from-playlist',
      body: {'id': id, 'works': works},
    );
  }

  /// 某作品位于我的哪些播放列表中（`exist` 字段由模型忽略，仅用于回填勾选）。
  Future<List<ServerPlaylist>> fetchWorkPlaylists(int workId) async {
    final json = await _requestJson(
      'GET',
      '/playlist/get-work-exist-status-in-my-playlists',
      query: {'workID': workId, 'page': 1, 'pageSize': 50, 'version': 2},
    );
    final raw = json['playlists'];
    final result = <ServerPlaylist>[];
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final map = Map<String, dynamic>.from(item);
        if ((map['id'] ?? '').toString().isEmpty) continue;
        result.add(ServerPlaylist.fromJson(map));
      }
    }
    return result;
  }

  /// 带登录态的分页 JSON 请求（PUT/DELETE 兼容）。
  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
  }) async {
    try {
      final response = await _dio.request<dynamic>(
        path,
        data: body == null ? null : jsonEncode(body),
        queryParameters: query,
        options: Options(
          method: method,
          contentType: 'application/json',
          responseType: ResponseType.json,
          headers: authHeaders,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final status = response.statusCode ?? 0;
      dynamic data = response.data;
      if (data is String && data.isNotEmpty) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      Map<String, dynamic>? json;
      if (data is Map) json = Map<String, dynamic>.from(data);
      if (status >= 200 && status < 300) {
        return json ?? <String, dynamic>{};
      }
      if (status == 401) {
        throw ApiException(
          '请先登录后再同步云端收藏',
          type: ApiErrorType.unauthorized,
          statusCode: status,
        );
      }
      final message = (json?['error'] ?? '请求失败（$status）').toString();
      throw ApiException(
        message,
        type: status == 404 ? ApiErrorType.notFound : ApiErrorType.server,
        statusCode: status,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  // ---------------------------------------------------------------------------
  // 媒体 / 字幕
  // ---------------------------------------------------------------------------

  /// 封面地址（优先使用接口返回的完整 URL）。
  String coverUrl(Work work, {CoverSize size = CoverSize.thumbnail}) {
    final stored = switch (size) {
      CoverSize.thumbnail => work.thumbnailCoverUrl,
      CoverSize.sam => work.samCoverUrl,
      CoverSize.main => work.mainCoverUrl,
    };
    if (stored != null && stored.isNotEmpty) return stored;
    if (kind == ServerKind.asmrOne) {
      return '$_origin/api/cover/${work.id}.jpg?type=${size.queryValue}';
    }
    return '$_origin/api/works/${work.id}/cover';
  }

  /// 解析媒体地址：补全相对路径，并在需要时附加 token。
  String resolveMediaUrl(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    var value = raw.trim();
    final parsed = Uri.tryParse(value);
    if (parsed == null) return value;
    if (!parsed.hasScheme) {
      value = parsed.hasAuthority
          ? '${parsed.scheme}:$value'
          : '$_origin$value';
    }
    final resolved = Uri.tryParse(value);
    if (resolved == null) return value;
    // 鉴权统一走 Authorization header（见 [authHeaders]），不再把 token 拼进 URL：
    // - URL 会进入图片/媒体缓存键与日志，token 轮换后缓存全部失效且存在泄漏风险；
    // - 封面/字幕/播放等调用方必须显式携带 header。
    return value;
  }

  /// 下载/读取文本资源（字幕、台本等）。
  Future<String> fetchText(String url) async {
    final target = resolveMediaUrl(url);
    try {
      final response = await _dio.get<dynamic>(
        target,
        options: Options(
          responseType: ResponseType.plain,
          // 只对同源地址发送鉴权头，避免把 token 泄露给第三方 CDN。
          headers: authHeadersFor(target),
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final status = response.statusCode ?? 0;
      if (status >= 200 && status < 300) {
        final data = response.data;
        if (data is String) return data;
        return data?.toString() ?? '';
      }
      if (status == 401) {
        throw ApiException('字幕需要登录后访问', type: ApiErrorType.unauthorized);
      }
      throw ApiException(
        '获取字幕失败（$status）',
        type: status == 404 ? ApiErrorType.notFound : ApiErrorType.server,
        statusCode: status,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 下载二进制媒体资源（图片翻译等场景）。
  ///
  /// - 只对同源地址附带鉴权头（第三方 CDN 不会拿到 token）；
  /// - 默认上限 [maxBytes]（20 MB），超过时抛 [ApiException] 防止内存峰值；
  /// - 401 / 404 与 [fetchText] 一致转换成可读错误。
  Future<Uint8List> fetchBytes(
    String url, {
    int maxBytes = 20 * 1024 * 1024,
  }) async {
    final target = resolveMediaUrl(url);
    final authHeaders = authHeadersFor(target);
    try {
      final response = await _dio.get<List<int>>(
        target,
        options: Options(
          responseType: ResponseType.bytes,
          headers: authHeaders,
          // 第三方 CDN 不带 token（拦截器也会读取该标记跳过注入）。
          extra: {'kikoe_skip_auth': authHeaders.isEmpty},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final status = response.statusCode ?? 0;
      if (status >= 200 && status < 300) {
        final data = response.data;
        if (data == null || data.isEmpty) {
          throw ApiException('图片内容为空', type: ApiErrorType.parse);
        }
        final bytes = Uint8List.fromList(data);
        if (bytes.length > maxBytes) {
          throw ApiException(
            '图片过大（${(bytes.length / 1024 / 1024).toStringAsFixed(1)} MB）',
            type: ApiErrorType.parse,
          );
        }
        return bytes;
      }
      if (status == 401) {
        throw ApiException('图片需要登录后访问', type: ApiErrorType.unauthorized);
      }
      throw ApiException(
        '读取图片失败（$status）',
        type: status == 404 ? ApiErrorType.notFound : ApiErrorType.server,
        statusCode: status,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  // ---------------------------------------------------------------------------
  // 底层请求
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final data = await _get(path, query: query);
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw ApiException('响应格式异常', type: ApiErrorType.parse);
  }

  Future<List<dynamic>> _getJsonList(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final data = await _get(path, query: query);
    if (data is List) return data;
    // 部分部署把列表包在对象里
    if (data is Map) {
      for (final key in ['data', 'items', 'list', 'result']) {
        final value = data[key];
        if (value is List) return value;
      }
    }
    throw ApiException('响应格式异常', type: ApiErrorType.parse);
  }

  /// 依次尝试多个路径，用于兼容不同部署的尾部斜杠差异
  /// （ASMR One 的 `/tags/` 匿名可用，而 `/tags` 需要登录）。
  Future<List<dynamic>> _getJsonListWithFallback(
    List<String> paths, {
    Map<String, dynamic>? query,
  }) async {
    ApiException? lastError;
    for (final path in paths) {
      try {
        return await _getJsonList(path, query: query);
      } on ApiException catch (e) {
        lastError = e;
        if (e.type == ApiErrorType.network || e.type == ApiErrorType.timeout) {
          rethrow;
        }
      }
    }
    throw lastError ?? ApiException('资源不存在', type: ApiErrorType.notFound);
  }

  Future<dynamic> _get(String path, {Map<String, dynamic>? query}) async {
    try {
      final response = await _dio.get<dynamic>(path, queryParameters: query);
      return response.data;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  void dispose() => _dio.close(force: true);
}
