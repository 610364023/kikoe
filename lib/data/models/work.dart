import '../../core/utils/rj_utils.dart';

/// 声优信息。
class Va {
  const Va({required this.id, required this.name});

  final String id;
  final String name;

  factory Va.fromJson(Map<String, dynamic> json) => Va(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

/// 标签（带多语言名称）。
class Tag {
  const Tag({
    required this.id,
    required this.name,
    this.i18n = const {},
    this.count,
    this.upvote = 0,
    this.downvote = 0,
    this.voteRank = 0,
  });

  final int id;
  final String name;
  final Map<String, dynamic> i18n;
  final int? count;
  final int upvote;
  final int downvote;
  final int voteRank;

  /// 根据语言代码取本地化名称。
  String localizedName(String localeCode) {
    final normalized = localeCode.toLowerCase();
    String? candidateKey;
    if (normalized.startsWith('zh')) {
      candidateKey =
          normalized.contains('hant') ||
              normalized.contains('tw') ||
              normalized.contains('hk')
          ? 'zh-tw'
          : 'zh-cn';
    } else if (normalized.startsWith('ja')) {
      candidateKey = 'ja-jp';
    } else if (normalized.startsWith('en')) {
      candidateKey = 'en-us';
    }
    if (candidateKey != null) {
      final entry = i18n[candidateKey];
      if (entry is Map &&
          entry['name'] is String &&
          (entry['name'] as String).isNotEmpty) {
        return entry['name'] as String;
      }
    }
    for (final key in ['zh-cn', 'zh-tw', 'ja-jp', 'en-us']) {
      final entry = i18n[key];
      if (entry is Map &&
          entry['name'] is String &&
          (entry['name'] as String).isNotEmpty) {
        return entry['name'] as String;
      }
    }
    return name;
  }

  factory Tag.fromJson(Map<String, dynamic> json) => Tag(
    id: _asInt(json['id']) ?? 0,
    name: (json['name'] ?? '').toString(),
    i18n: json['i18n'] is Map<String, dynamic>
        ? json['i18n'] as Map<String, dynamic>
        : const {},
    count: _asInt(json['count']),
    upvote: _asInt(json['upvote']) ?? 0,
    downvote: _asInt(json['downvote']) ?? 0,
    voteRank: _asInt(json['voteRank']) ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'i18n': i18n,
    if (count != null) 'count': count,
    'upvote': upvote,
    'downvote': downvote,
    'voteRank': voteRank,
  };
}

/// 社团 / 同人圈子。
class Circle {
  const Circle({
    required this.id,
    required this.name,
    this.count,
    this.sourceId,
    this.sourceType,
  });

  final int id;
  final String name;
  final int? count;
  final String? sourceId;
  final String? sourceType;

  factory Circle.fromJson(Map<String, dynamic> json) => Circle(
    id: _asInt(json['id']) ?? 0,
    name: (json['name'] ?? '').toString(),
    count: _asInt(json['count']),
    sourceId: json['source_id']?.toString(),
    sourceType: json['source_type']?.toString(),
  );
}

/// 语言版本（例如同一作品的简中/繁中/日文版）。
class LanguageEdition {
  const LanguageEdition({
    required this.lang,
    required this.label,
    required this.workno,
    this.editionId,
    this.displayOrder = 0,
  });

  final String lang;
  final String label;
  final String workno;
  final int? editionId;
  final int displayOrder;

  factory LanguageEdition.fromJson(Map<String, dynamic> json) =>
      LanguageEdition(
        lang: (json['lang'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        workno: (json['workno'] ?? '').toString(),
        editionId: _asInt(json['edition_id']),
        displayOrder: _asInt(json['display_order']) ?? 0,
      );

  Map<String, dynamic> toJson() => {
    'lang': lang,
    'label': label,
    'workno': workno,
    if (editionId != null) 'edition_id': editionId,
    'display_order': displayOrder,
  };

  bool get isChinese => lang.toUpperCase().startsWith('CHI');
}

/// 作品（同时承载列表与详情接口返回的数据）。
class Work {
  const Work({
    required this.id,
    required this.title,
    this.circleId,
    this.circleName,
    this.nsfw = false,
    this.release,
    this.dlCount = 0,
    this.price = 0,
    this.reviewCount = 0,
    this.rateCount = 0,
    this.rateAverage2dp = 0,
    this.rank,
    this.hasSubtitle = false,
    this.createDate,
    this.vas = const [],
    this.tags = const [],
    this.durationSeconds,
    this.ageCategoryString,
    this.sourceType,
    this.sourceId,
    this.languageEditions = const [],
    this.otherLanguageEditions = const [],
    this.originalWorkno,
    this.userRating,
    this.reviewText,
    this.progress,
    this.workAttributes,
    this.thumbnailCoverUrl,
    this.samCoverUrl,
    this.mainCoverUrl,
    this.circle,
  });

  final int id;
  final String title;
  final int? circleId;
  final String? circleName;
  final bool nsfw;
  final String? release;
  final int dlCount;
  final int price;
  final int reviewCount;
  final int rateCount;
  final double rateAverage2dp;
  final int? rank;
  final bool hasSubtitle;
  final String? createDate;
  final List<Va> vas;
  final List<Tag> tags;
  final int? durationSeconds;
  final String? ageCategoryString;
  final String? sourceType;
  final String? sourceId;
  final List<LanguageEdition> languageEditions;
  final List<Map<String, dynamic>> otherLanguageEditions;
  final String? originalWorkno;
  final double? userRating;
  final String? reviewText;

  /// 当前账号的收听进度标记（`marked` / `listening` / `listened` /
  /// `replay` / `postponed`）；未标记或匿名访问时为 null。
  final String? progress;

  final String? workAttributes;
  final String? thumbnailCoverUrl;
  final String? samCoverUrl;
  final String? mainCoverUrl;
  final Circle? circle;

  /// 作品编号，如 RJ01707990；若无则根据 id 生成。
  String get workNo {
    final source = sourceId;
    if (source != null && source.isNotEmpty) return source.toUpperCase();
    return RjUtils.idToCode(id);
  }

  String get displayCircle => circle?.name ?? circleName ?? '';

  bool get hasChineseEdition => languageEditions.any((e) => e.isChinese);

  String get releaseDate => release ?? '';

  /// 评分（优先 2dp 平均值）。
  double get rating => rateAverage2dp;

  /// 标签文本。
  List<String> tagNames(String localeCode) =>
      tags.map((t) => t.localizedName(localeCode)).toList();

  String get vaNames => vas.map((v) => v.name).join(' / ');

  String get durationLabel => durationSeconds == null
      ? ''
      : Duration(seconds: durationSeconds!).inMinutes > 0
      ? '${Duration(seconds: durationSeconds!).inHours > 0 ? '${Duration(seconds: durationSeconds!).inHours} 小时 ' : ''}${Duration(seconds: durationSeconds!).inMinutes % 60} 分钟'
      : '${durationSeconds!} 秒';

  /// 最佳可用封面。
  String? get coverUrl => mainCoverUrl ?? samCoverUrl ?? thumbnailCoverUrl;

  Work copyWith({
    int? id,
    String? title,
    String? circleName,
    bool? nsfw,
    List<Tag>? tags,
    String? thumbnailCoverUrl,
    String? samCoverUrl,
    String? mainCoverUrl,
    int? durationSeconds,
    double? userRating,
    String? reviewText,
    String? progress,
    bool clearUserReview = false,
    bool clearUserRating = false,
    bool clearReviewText = false,
    bool clearProgress = false,
  }) => Work(
    id: id ?? this.id,
    title: title ?? this.title,
    circleId: circleId,
    circleName: circleName ?? this.circleName,
    nsfw: nsfw ?? this.nsfw,
    release: release,
    dlCount: dlCount,
    price: price,
    reviewCount: reviewCount,
    rateCount: rateCount,
    rateAverage2dp: rateAverage2dp,
    rank: rank,
    hasSubtitle: hasSubtitle,
    createDate: createDate,
    vas: vas,
    tags: tags ?? this.tags,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    ageCategoryString: ageCategoryString,
    sourceType: sourceType,
    sourceId: sourceId,
    languageEditions: languageEditions,
    otherLanguageEditions: otherLanguageEditions,
    originalWorkno: originalWorkno,
    userRating: clearUserReview || clearUserRating
        ? null
        : (userRating ?? this.userRating),
    reviewText: clearUserReview || clearReviewText
        ? null
        : (reviewText ?? this.reviewText),
    progress: clearUserReview || clearProgress
        ? null
        : (progress ?? this.progress),
    workAttributes: workAttributes,
    thumbnailCoverUrl: thumbnailCoverUrl ?? this.thumbnailCoverUrl,
    samCoverUrl: samCoverUrl ?? this.samCoverUrl,
    mainCoverUrl: mainCoverUrl ?? this.mainCoverUrl,
    circle: circle,
  );

  static Work fromJson(Map<String, dynamic> json) {
    final circleJson = json['circle'];
    final tagsJson = json['tags'];
    final vasJson = json['vas'];
    final editionsJson = json['language_editions'];
    final othersJson = json['other_language_editions_in_db'];
    return Work(
      id: _asInt(json['id']) ?? 0,
      title: (json['title'] ?? '').toString(),
      circleId: _asInt(json['circle_id']),
      circleName: (json['name'] ?? '').toString().isEmpty
          ? null
          : json['name'].toString(),
      nsfw: json['nsfw'] == true,
      release: json['release']?.toString(),
      dlCount: _asInt(json['dl_count']) ?? 0,
      price: _asInt(json['price']) ?? 0,
      reviewCount: _asInt(json['review_count']) ?? 0,
      rateCount: _asInt(json['rate_count']) ?? 0,
      rateAverage2dp: _asDouble(json['rate_average_2dp']) ?? 0,
      rank: _asInt(json['rank']),
      hasSubtitle: json['has_subtitle'] == true,
      createDate: json['create_date']?.toString(),
      vas: vasJson is List
          ? vasJson
                .whereType<Map>()
                .map((e) => Va.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : const [],
      tags: tagsJson is List
          ? tagsJson
                .whereType<Map>()
                .map((e) => Tag.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : const [],
      durationSeconds: _asInt(json['duration']),
      ageCategoryString: json['age_category_string']?.toString(),
      sourceType: json['source_type']?.toString(),
      sourceId: json['source_id']?.toString(),
      languageEditions: editionsJson is List
          ? editionsJson
                .whereType<Map>()
                .map(
                  (e) => LanguageEdition.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList()
          : const [],
      otherLanguageEditions: othersJson is List
          ? othersJson
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : const [],
      originalWorkno: json['original_workno']?.toString(),
      userRating: _asDouble(json['userRating']),
      reviewText: json['review_text']?.toString(),
      progress: json['progress']?.toString(),
      workAttributes: json['work_attributes']?.toString(),
      thumbnailCoverUrl: json['thumbnailCoverUrl']?.toString(),
      samCoverUrl: json['samCoverUrl']?.toString(),
      mainCoverUrl: json['mainCoverUrl']?.toString(),
      circle: circleJson is Map
          ? Circle.fromJson(Map<String, dynamic>.from(circleJson))
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (circleId != null) 'circle_id': circleId,
    'name': circleName,
    'nsfw': nsfw,
    'release': release,
    'dl_count': dlCount,
    'price': price,
    'review_count': reviewCount,
    'rate_count': rateCount,
    'rate_average_2dp': rateAverage2dp,
    'rank': rank,
    'has_subtitle': hasSubtitle,
    'create_date': createDate,
    'vas': vas.map((e) => e.toJson()).toList(),
    'tags': tags.map((e) => e.toJson()).toList(),
    'duration': durationSeconds,
    'age_category_string': ageCategoryString,
    'source_type': sourceType,
    'source_id': sourceId,
    'language_editions': languageEditions.map((e) => e.toJson()).toList(),
    'other_language_editions_in_db': otherLanguageEditions,
    'original_workno': originalWorkno,
    'userRating': userRating,
    'review_text': reviewText,
    'progress': progress,
    'work_attributes': workAttributes,
    'thumbnailCoverUrl': thumbnailCoverUrl,
    'samCoverUrl': samCoverUrl,
    'mainCoverUrl': mainCoverUrl,
  };
}

/// 分页信息。
class Pagination {
  const Pagination({
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
  });

  final int currentPage;
  final int pageSize;
  final int totalCount;

  bool get hasMore => currentPage * pageSize < totalCount;

  int get totalPages => pageSize <= 0 ? 0 : (totalCount / pageSize).ceil();

  factory Pagination.fromJson(Map<String, dynamic>? json) => Pagination(
    currentPage: _asInt(json?['currentPage']) ?? 1,
    pageSize: _asInt(json?['pageSize']) ?? 0,
    totalCount: _asInt(json?['totalCount']) ?? 0,
  );

  static const Pagination empty = Pagination(
    currentPage: 1,
    pageSize: 0,
    totalCount: 0,
  );
}

/// 作品分页结果。
class WorkPage {
  const WorkPage({required this.works, required this.pagination});

  final List<Work> works;
  final Pagination pagination;

  static const WorkPage empty = WorkPage(
    works: [],
    pagination: Pagination.empty,
  );

  factory WorkPage.fromJson(Map<String, dynamic> json) {
    final list = json['works'];
    return WorkPage(
      works: list is List
          ? list
                .whereType<Map>()
                .map((e) => Work.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : const [],
      pagination: Pagination.fromJson(
        json['pagination'] is Map
            ? Map<String, dynamic>.from(json['pagination'] as Map)
            : null,
      ),
    );
  }
}

int? _asInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

double? _asDouble(dynamic value) {
  if (value == null) return null;
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}
