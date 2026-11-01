/// 全局常量与配置。
library;

class AppInfo {
  AppInfo._();

  static const String appName = 'Kikoe';
  static const String appNameCn = 'Kikoe';
  static const String subtitle = 'Kikoeru 移动客户端';
  static const String version = '1.0.0';
  static const String projectUrl = 'https://github.com/kikoeru-project/kikoeru-express';
  static const String asmrOneUrl = 'https://asmr.one';
}

class ApiDefaults {
  ApiDefaults._();

  /// 默认服务器（ASMR One 的公开 Kikoeru 兼容后端）。
  static const String defaultBaseUrl = 'https://api.asmr.one';

  /// ASMR One 允许的游客账号。
  static const String guestName = 'guest';
  static const String guestPassword = 'guest';

  /// 作品列表分页大小。
  static const int pageSize = 24;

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
enum WorkOrder {
  release('release', '发售日期'),
  createDate('create_date', '收录时间'),
  dlCount('dl_count', '销量'),
  rate('rate_average_2dp', '评分'),
  reviewCount('review_count', '评价数'),
  price('price', '价格');

  const WorkOrder(this.value, this.label);

  final String value;
  final String label;
}

/// 排序方向。
enum SortDirection {
  desc('desc', '降序'),
  asc('asc', '升序');

  const SortDirection(this.value, this.label);

  final String value;
  final String label;
}

/// 详情页文件列表模式。
enum DetailFileMode {
  album('album', '专辑模式'),
  original('original', '原始模式');

  const DetailFileMode(this.value, this.label);

  final String value;
  final String label;

  static DetailFileMode fromValue(String? raw) {
    for (final mode in DetailFileMode.values) {
      if (mode.value == raw) return mode;
    }
    return DetailFileMode.album;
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


