/// 全局常量与配置。
library;

class AppInfo {
  AppInfo._();

  static const String appName = 'Kikoe';
  static const String appNameCn = 'Kikoe';
  static const String subtitle = 'Kikoeru 移动客户端';

  /// 必须与 `pubspec.yaml` 的 `version` 保持完全一致（由
  /// `test/version_consistency_test.dart` 强制校验）。
  static const String version = '0.1.0-alpha.12';

  /// 对外展示的发布名（Alpha 阶段从 0.1.0 起）。
  static const String releaseName = 'Alpha 0.1.0';

  /// 完整展示串，例如 `Alpha 0.1.0 (0.1.0-alpha.1)`。
  static const String displayVersion = '$releaseName ($version)';

  static const String projectUrl =
      'https://github.com/kikoeru-project/kikoeru-express';
  static const String asmrOneUrl = 'https://asmr.one';
}

/// 内置路径 / 存储键。
class ApiDefaults {
  ApiDefaults._();

  /// 默认服务器（ASMR One 的公开 Kikoeru 兼容后端）。
  static const String defaultBaseUrl = 'https://api.asmr.one';

  /// ASMR One 允许的游客账号。
  static const String guestName = 'guest';
  static const String guestPassword = 'guest';

  /// 作品列表分页大小（与 asmr.one 作品页默认一致）。
  static const int pageSize = 20;

  /// 收藏 / 评价 / 进度列表分页大小（asmr.one 收藏页请求由服务端默认 20）。
  static const int reviewPageSize = 20;

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);
  static const Duration sendTimeout = Duration(seconds: 30);
}

/// 服务器类型：决定部分 UI 文案与媒体地址解析策略。
enum ServerKind {
  /// ASMR One 及其兼容部署（/api/work/{id}、/api/tracks/{id}）。
  asmrOne,

  /// 通用自建 Kikoeru 服务器。
  kikoeru;

  static ServerKind detect(String baseUrl) {
    final lower = baseUrl.toLowerCase();
    if (lower.contains('asmr.one') || lower.contains('asmr-200')) {
      return ServerKind.asmrOne;
    }
    return ServerKind.kikoeru;
  }
}

/// 作品排序字段。以 ASMR One / Kikoeru 的 `order` 查询参数为准。
///
/// 与 asmr.one 作品页排序下拉一致：`release` / `create_date` / `rating`
/// （我的评价）/ `dl_count` / `price` / `rate_average_2dp` / `review_count` /
/// `id` / `nsfw`（年龄分级）/ `random`；`betterRandom` 为 ASMR One 分叉的
/// 「跨全库随机」。
enum WorkOrder {
  release('release', '发售日期'),
  createDate('create_date', '收录时间'),
  dlCount('dl_count', '销量'),

  /// 我的评价排序（`order=rating`，需登录；匿名时由服务端回退）。
  userRating('rating', '我的评价'),

  /// 作品平均评分（`order=rate_average_2dp`）。
  rate('rate_average_2dp', '评价'),
  reviewCount('review_count', '评论数'),
  price('price', '价格'),

  /// RJ 号排序（`order=id`）。
  id('id', 'RJ号'),

  /// 年龄分级排序（`order=nsfw`）：升序为全年龄优先，降序为 R18 优先。
  nsfw('nsfw', '年龄分级'),

  /// 随机排序（`order=random`）：服务端在分页范围内洗牌，越往后翻越随机。
  random('random', '随机'),

  /// 更好随机（`order=betterRandom`，ASMR One）：跨全库随机，通常只返回
  /// 1 条且不支持分页。
  betterRandom('betterRandom', '更好随机');

  const WorkOrder(this.value, this.label);

  final String value;
  final String label;

  /// 是否为随机排序（与 `sort` 升/降序无关）。
  bool get isRandom =>
      this == WorkOrder.random || this == WorkOrder.betterRandom;

  /// 是否需要/支持升序、降序切换；随机排序下 UI 应隐藏方向选择。
  bool get supportsDirection => !isRandom;
}

/// 排序方向。
enum SortDirection {
  desc('desc', '降序'),
  asc('asc', '升序');

  const SortDirection(this.value, this.label);

  final String value;
  final String label;
}

/// 排序字段：排序面板中每种字段只占一行，升序/降序由右侧控件单独切换。
///
/// 字段顺序与 asmr.one 作品页排序下拉一致；随机类字段不参与方向切换。
enum WorkSortField {
  release(WorkOrder.release, '发售日期', SortDirection.desc),
  createDate(WorkOrder.createDate, '最新收录', SortDirection.desc),
  userRating(WorkOrder.userRating, '我的评价', SortDirection.desc),
  dlCount(WorkOrder.dlCount, '销量', SortDirection.desc),
  price(WorkOrder.price, '价格', SortDirection.asc),
  rate(WorkOrder.rate, '评价', SortDirection.desc),
  reviewCount(WorkOrder.reviewCount, '评论数', SortDirection.desc),
  id(WorkOrder.id, 'RJ号', SortDirection.desc),
  nsfw(WorkOrder.nsfw, '年龄分级', SortDirection.asc),
  random(WorkOrder.random, '随机排序', SortDirection.desc),
  betterRandom(WorkOrder.betterRandom, '更好随机', SortDirection.desc);

  const WorkSortField(this.order, this.label, this.defaultSort);

  final WorkOrder order;
  final String label;

  /// 首次选中该字段时使用的方向（用户之后可随时切换）。
  final SortDirection defaultSort;

  /// 是否需要/支持升序、降序切换；随机排序下 UI 隐藏方向控件。
  bool get supportsDirection => order.supportsDirection;
}

/// 排序预设：字段 + 方向。
///
/// 面板按字段逐行展示，右侧切换方向；[label] 附加方向文案，例如
/// 「最新收录 · 降序」，便于在筛选 / 高级搜索里展示当前选择。
class WorkSortOption {
  const WorkSortOption(this.field, this.sort);

  final WorkSortField field;
  final SortDirection sort;

  WorkOrder get order => field.order;

  /// 展示文案：方向字段附加「 · 升序/降序」，随机字段只展示字段名。
  String get label =>
      field.supportsDirection ? '${field.label} · ${sort.label}' : field.label;

  /// 唯一键：`order:direction`（随机字段方向固定为默认方向）。
  String get key => '${order.value}:${sort.value}';

  @override
  bool operator ==(Object other) =>
      other is WorkSortOption && other.order == order && other.sort == sort;

  @override
  int get hashCode => Object.hash(order, sort);
}

/// 全部「字段 + 方向」组合（随机字段只有默认方向一项）。
///
/// 仅用于需要枚举所有预设的场景；排序面板本身按 [WorkSortField] 逐行展示。
final List<WorkSortOption> workSortOptions = List.unmodifiable([
  for (final field in WorkSortField.values)
    if (field.supportsDirection) ...[
      WorkSortOption(field, SortDirection.desc),
      WorkSortOption(field, SortDirection.asc),
    ] else
      WorkSortOption(field, field.defaultSort),
]);

/// 按 [order] 查找排序字段；未知字段回退到「最新收录」。
WorkSortField workSortFieldFor(WorkOrder order) {
  for (final field in WorkSortField.values) {
    if (field.order == order) return field;
  }
  return WorkSortField.createDate;
}

/// 由 [order]/[sort] 组装当前排序预设；随机字段忽略方向。
WorkSortOption workSortOptionFor(WorkOrder order, SortDirection sort) {
  final field = workSortFieldFor(order);
  return WorkSortOption(
    field,
    field.supportsDirection ? sort : field.defaultSort,
  );
}

/// 按 [key] 查找排序预设（用于持久化恢复）；找不到时返回 null。
WorkSortOption? workSortOptionFromKey(String? key) {
  if (key == null || key.isEmpty) return null;
  final index = key.lastIndexOf(':');
  if (index <= 0 || index >= key.length - 1) return null;
  final orderValue = key.substring(0, index);
  final sortValue = key.substring(index + 1);
  WorkSortField? field;
  for (final candidate in WorkSortField.values) {
    if (candidate.order.value == orderValue) {
      field = candidate;
      break;
    }
  }
  SortDirection? sort;
  for (final candidate in SortDirection.values) {
    if (candidate.value == sortValue) {
      sort = candidate;
      break;
    }
  }
  if (field == null || sort == null) return null;
  return WorkSortOption(
    field,
    field.supportsDirection ? sort : field.defaultSort,
  );
}

/// 首页信息流数据源：默认普通作品流，可切换为热门 / 推荐。
enum HomeFeedSource {
  latest('latest', '最新作品'),
  popular('popular', '热门作品'),
  recommend('recommend', '推荐作品');

  const HomeFeedSource(this.value, this.label);

  final String value;
  final String label;

  static HomeFeedSource fromValue(String? raw) {
    for (final source in values) {
      if (source.value == raw || source.name == raw) return source;
    }
    return HomeFeedSource.latest;
  }

  /// 是否走普通 `/api/works`（可叠加排序字段 / 随机 seed）。
  bool get usesWorksApi => this == HomeFeedSource.latest;
}

/// 收听进度标记（asmr.one `/api/review` 的 `progress` 枚举）。
enum ReviewProgress {
  marked('marked', '想听'),
  listening('listening', '在听'),
  listened('listened', '听过'),
  replay('replay', '重听'),
  postponed('postponed', '搁置');

  const ReviewProgress(this.value, this.label);

  final String value;
  final String label;

  static ReviewProgress? fromValue(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final progress in ReviewProgress.values) {
      if (progress.value == raw) return progress;
    }
    return null;
  }
}

/// 封面尺寸类型（ASMR One 的 /api/cover/{id}.jpg?type=）。
enum CoverSize {
  thumbnail('240x240'),
  sam('sam'),
  main('main');

  const CoverSize(this.queryValue);

  final String queryValue;
}

/// 音频质量偏好。
enum AudioQuality {
  /// 原始文件（wav/flac 等），体积大。
  lossless('原声', 'high'),

  /// 低码率 m4a（streamLowQualityUrl），节省流量。
  compressed('压缩', 'low');

  const AudioQuality(this.label, this.value);

  final String label;
  final String value;
}

/// 作品集展示布局。
enum WorkLayout {
  /// 卡片流（网格）。
  card('card', '卡片流'),

  /// 列表（单列）。
  list('list', '列表');

  const WorkLayout(this.value, this.label);

  final String value;
  final String label;

  static WorkLayout fromValue(String? raw) {
    for (final layout in WorkLayout.values) {
      if (layout.value == raw || layout.name == raw) return layout;
    }
    return WorkLayout.card;
  }
}

/// 内置路径 / 存储键。
class StorageKeys {
  StorageKeys._();

  static const String settings = 'app_settings';
  static const String collection = 'collection';
  static const String searchHistory = 'search_history';
  static const String downloadsIndex = 'downloads_index';
  static const String markers = 'playback_markers';

  static const String secureToken = 'auth_token';
  static const String securePassword = 'auth_password';
  static const String secureUserName = 'auth_user_name';
  static const String secureServerUrl = 'server_url';
}

/// 通用 padding / 圆角，保证整个 App 的视觉节奏统一。
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusXl = 24;
  static const double pagePadding = 16;
}
