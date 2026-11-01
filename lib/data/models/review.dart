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

/// `GET /api/review` 的分页结果。
class ReviewPage {
  const ReviewPage({required this.reviews, required this.pagination});

  final List<RemoteReview> reviews;
  final Pagination pagination;
}
