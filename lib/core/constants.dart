/// 全局常量与配置。
library;

class AppInfo {
  AppInfo._();

  static const String appName = 'Kikoe';
  static const String appNameCn = 'Kikoe';
  static const String subtitle = 'Kikoeru 移动客户端';

  /// 必须与 `pubspec.yaml` 的 `version` 保持完全一致（由
  /// `test/version_consistency_test.dart` 强制校验）。
  static const String version = '0.1.0-alpha.10';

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

/// 带方向的排序预设（对应 asmr.one 作品页排序下拉）。
///
/// asmr.one 把「字段 + 方向」合并在一个下拉里（例如「发售日期倒序」），
/// 因此客户端也用预设列表表达，避免用户先选字段再猜方向。
class WorkSortOption {
  const WorkSortOption(this.label, this.order, this.sort);

  final String label;
  final WorkOrder order;
  final SortDirection sort;

  /// 唯一键：`order:direction`。
  String get key => '${order.value}:${sort.value}';
}

/// asmr.one 作品页 / 搜索页的完整排序选项（顺序与官方前端一致）。
///
/// 末尾额外保留 ASMR One 分叉的「更好随机」，便于自建服务器使用。
const List<WorkSortOption> workSortOptions = [
  WorkSortOption('发售日期倒序', WorkOrder.release, SortDirection.desc),
  WorkSortOption('最新收录', WorkOrder.createDate, SortDirection.desc),
  WorkSortOption('我的评价倒序', WorkOrder.userRating, SortDirection.desc),
  WorkSortOption('发售日期顺序', WorkOrder.release, SortDirection.asc),
  WorkSortOption('销量倒序', WorkOrder.dlCount, SortDirection.desc),
  WorkSortOption('价格顺序', WorkOrder.price, SortDirection.asc),
  WorkSortOption('价格倒序', WorkOrder.price, SortDirection.desc),
  WorkSortOption('评价倒序', WorkOrder.rate, SortDirection.desc),
  WorkSortOption('评论数量倒序', WorkOrder.reviewCount, SortDirection.desc),
  WorkSortOption('RJ号倒序', WorkOrder.id, SortDirection.desc),
  WorkSortOption('RJ号顺序', WorkOrder.id, SortDirection.asc),
  WorkSortOption('全年龄顺序', WorkOrder.nsfw, SortDirection.asc),
  WorkSortOption('随机排序', WorkOrder.random, SortDirection.desc),
  WorkSortOption('更好随机', WorkOrder.betterRandom, SortDirection.desc),
];

/// 找到与 [order]/[sort] 对应的排序预设；没有匹配时返回第一项。
WorkSortOption workSortOptionFor(WorkOrder order, SortDirection sort) {
  for (final option in workSortOptions) {
    if (option.order == order && option.sort == sort) return option;
  }
  return workSortOptions.first;
}

/// 按 [key] 查找排序预设（用于持久化恢复）；找不到时返回 null。
WorkSortOption? workSortOptionFromKey(String? key) {
  if (key == null || key.isEmpty) return null;
  for (final option in workSortOptions) {
    if (option.key == key) return option;
  }
  return null;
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
