import 'work.dart';

/// 服务器端的「收藏 / 进度 / 评分」标记（asmr.one 用 `/api/review` 建模）。
class RemoteReview {
  const RemoteReview({
    required this.work,
    this.rating,
    this.reviewText,
    this.progress,
    this.updatedAt,
    this.userName,
  });

  final Work work;

  /// 1-5 星评分，未评分为 null。
  final int? rating;

  /// 用户评语。
  final String? reviewText;

  /// 收听进度：marked / listening / listened / replay / postponed。
  final String? progress;

  final DateTime? updatedAt;
  final String? userName;

  RemoteReview copyWith({
    Work? work,
    int? rating,
    String? reviewText,
    String? progress,
    DateTime? updatedAt,
    String? userName,
    bool clearRating = false,
    bool clearReviewText = false,
    bool clearProgress = false,
  }) => RemoteReview(
    work: work ?? this.work,
    rating: clearRating ? null : (rating ?? this.rating),
    reviewText: clearReviewText ? null : (reviewText ?? this.reviewText),
    progress: clearProgress ? null : (progress ?? this.progress),
    updatedAt: updatedAt ?? this.updatedAt,
    userName: userName ?? this.userName,
  );

  factory RemoteReview.fromJson(Map<String, dynamic> json) => RemoteReview(
    work: Work.fromJson(json),
    rating: _asInt(json['userRating']),
    reviewText: json['review_text']?.toString(),
    progress: json['progress']?.toString(),
    updatedAt: _asDate(json['updated_at']),
    userName: json['user_name']?.toString(),
  );

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse('${value ?? ''}');
  }

  static DateTime? _asDate(dynamic value) {
    final text = value?.toString() ?? '';
    if (text.isEmpty) return null;
    return DateTime.tryParse(text);
  }
}

/// 某个作品的「我的评价」快照（评分 / 评论 / 进度）。
///
/// 由作品详情（`userRating` / `review_text` / `progress`）或收藏列表
/// （`/api/review`）组装，用于评价编辑面板回填与保存后的本地状态同步。
class UserReviewSnapshot {
  const UserReviewSnapshot({
    this.rating,
    this.reviewText,
    this.progress,
    this.updatedAt,
  });

  static const UserReviewSnapshot empty = UserReviewSnapshot();

  final int? rating;
  final String? reviewText;
  final String? progress;
  final DateTime? updatedAt;

  bool get isEmpty =>
      rating == null &&
      (reviewText == null || reviewText!.isEmpty) &&
      (progress == null || progress!.isEmpty);

  UserReviewSnapshot copyWith({
    int? rating,
    String? reviewText,
    String? progress,
    DateTime? updatedAt,
    bool clearRating = false,
    bool clearReviewText = false,
    bool clearProgress = false,
  }) => UserReviewSnapshot(
    rating: clearRating ? null : (rating ?? this.rating),
    reviewText: clearReviewText ? null : (reviewText ?? this.reviewText),
    progress: clearProgress ? null : (progress ?? this.progress),
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// 从 `Work` / `RemoteReview` 组装快照。
  factory UserReviewSnapshot.fromWork(Work work) => UserReviewSnapshot(
    rating: work.userRating?.round(),
    reviewText: work.reviewText,
    progress: work.progress,
  );

  factory UserReviewSnapshot.fromReview(RemoteReview review) =>
      UserReviewSnapshot(
        rating: review.rating,
        reviewText: review.reviewText,
        progress: review.progress,
        updatedAt: review.updatedAt,
      );
}

/// `GET /api/review` 的分页结果。
class ReviewPage {
  const ReviewPage({required this.reviews, required this.pagination});

  final List<RemoteReview> reviews;
  final Pagination pagination;
}
