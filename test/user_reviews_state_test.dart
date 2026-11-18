import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:kikoe/state/user_reviews_state.dart';

import 'helpers/fake_api.dart';
import 'helpers/test_data.dart';
import 'helpers/test_env.dart';

RemoteReview _remote(
  Work work, {
  int? rating,
  String? reviewText,
  String? progress = 'marked',
  DateTime? updatedAt,
}) => RemoteReview(
  work: work,
  rating: rating,
  reviewText: reviewText,
  progress: progress,
  updatedAt: updatedAt ?? DateTime(2026, 11, 18, 12),
);

void main() {
  late FakeKikoeruApi api;
  late AppSettings settings;
  late AuthState auth;

  setUp(() async {
    await setUpTestEnvironment();
    settings = await AppSettings.load();
    api = FakeKikoeruApi(works: TestData.works());
    auth = AuthState(api: api, settings: settings);
    api.myReviews = [
      _remote(TestData.work(0), rating: 4, reviewText: '很好'),
      _remote(
        TestData.work(1),
        progress: 'listening',
        updatedAt: DateTime(2026, 11, 17, 8),
      ),
    ];
  });

  tearDown(() {
    auth.dispose();
    api.dispose();
  });

  Future<UserReviewsState> makeState({bool loggedIn = true}) async {
    if (loggedIn) {
      expect(await auth.login('user', 'pass'), isTrue);
    }
    final state = UserReviewsState(api: api, auth: auth);
    addTearDown(state.dispose);
    return state;
  }

  group('UserReviewsState', () {
    test('未登录不请求 /api/review，保存返回登录提示', () async {
      final state = await makeState(loggedIn: false);
      expect(state.canBrowse, isFalse);
      await state.load();
      expect(api.fetchMyReviewsCalls, 0);
      final error = await state.saveReview(
        TestData.work(0),
        rating: 4,
        reviewText: '好',
        progress: 'marked',
      );
      expect(error, contains('登录'));
      expect(api.putReviewCalls, isEmpty);
    });

    test('默认加载想听（filter=marked）并回填快照', () async {
      final state = await makeState();
      await state.load();
      expect(state.filter, ReviewListFilter.marked);
      expect(api.fetchMyReviewsCallsDetailed.single.filter, 'marked');
      expect(api.fetchMyReviewsCallsDetailed.single.order, 'updated_at');
      expect(api.fetchMyReviewsCallsDetailed.single.sort, 'desc');
      expect(state.reviews.length, 1);
      expect(state.reviews.single.work.id, TestData.work(0).id);
      expect(state.snapshotFor(TestData.work(0).id).rating, 4);
      expect(state.snapshotFor(TestData.work(0).id).reviewText, '很好');
    });

    test('切换范围与排序以新参数重新加载', () async {
      final state = await makeState();
      await state.load();
      await state.selectFilter(ReviewListFilter.listening);
      expect(api.fetchMyReviewsCallsDetailed.last.filter, 'listening');
      expect(state.reviews.single.progress, 'listening');
      await state.selectSort(ReviewListSort.rating);
      expect(api.fetchMyReviewsCallsDetailed.last.order, 'userRating');
      expect(api.fetchMyReviewsCallsDetailed.last.sort, 'desc');
      await state.selectSort(ReviewListSort.sfw);
      expect(api.fetchMyReviewsCallsDetailed.last.order, 'nsfw');
      expect(api.fetchMyReviewsCallsDetailed.last.sort, 'asc');
    });

    test('分页加载更多并去重', () async {
      api.myReviews = [
        for (var i = 0; i < 25; i++)
          _remote(TestData.work(i), rating: 3, reviewText: '评语$i'),
      ];
      final state = await makeState();
      await state.load();
      expect(state.reviews.length, 20);
      expect(state.hasMore, isTrue);
      await state.loadMore();
      expect(state.reviews.length, 25);
      expect(state.hasMore, isFalse);
      expect(state.isLoadingMore, isFalse);
    });

    test('保存评价：整体覆盖、更新本地快照与列表条目', () async {
      final state = await makeState();
      await state.load();
      final error = await state.saveReview(
        TestData.work(0),
        rating: 5,
        reviewText: '  非常棒  ',
        progress: 'listened',
      );
      expect(error, isNull);
      final call = api.putReviewCalls.single;
      expect(call.workId, TestData.work(0).id);
      expect(call.rating, 5);
      expect(call.reviewText, '非常棒');
      expect(call.progress, 'listened');
      expect(call.replaceAll, isTrue);
      // 当前列表是「想听」，进度改为听过 → 条目移出列表。
      expect(state.reviews, isEmpty);
      expect(state.snapshotFor(TestData.work(0).id).progress, 'listened');
      expect(state.snapshotFor(TestData.work(0).id).rating, 5);
    });

    test('保存失败返回可读错误且不污染快照', () async {
      final state = await makeState();
      api.putReviewFails = true;
      final error = await state.saveReview(
        TestData.work(0),
        rating: 3,
        reviewText: '',
        progress: 'marked',
      );
      expect(error, isNotNull);
      expect(state.snapshotFor(TestData.work(0).id).rating, isNull);
      expect(state.reviews, isEmpty);
    });

    test('删除评价：调用 DELETE 并移除条目与快照', () async {
      final state = await makeState();
      await state.load();
      expect(state.reviews, isNotEmpty);
      final error = await state.deleteReview(TestData.work(0).id);
      expect(error, isNull);
      expect(api.deleteReviewCalls, [TestData.work(0).id]);
      expect(state.reviews, isEmpty);
      expect(state.snapshotFor(TestData.work(0).id).isEmpty, isTrue);
    });

    test('退出登录清空列表与快照', () async {
      final state = await makeState();
      await state.load();
      expect(state.reviews, isNotEmpty);
      await auth.logout();
      expect(state.reviews, isEmpty);
      expect(state.snapshotFor(TestData.work(0).id).isEmpty, isTrue);
    });

    test('rememberSnapshot 记录详情返回的个人评价', () async {
      final state = await makeState();
      state.rememberSnapshot(
        TestData.work(0).id,
        const UserReviewSnapshot(
          rating: 5,
          reviewText: '详情里的评价',
          progress: 'replay',
        ),
      );
      expect(state.snapshotFor(TestData.work(0).id).rating, 5);
      expect(state.snapshotFor(TestData.work(0).id).progress, 'replay');
    });
  });

  group('Work 个人字段', () {
    test('解析 progress / userRating / review_text', () {
      final work = Work.fromJson({
        'id': 1,
        'title': '标题',
        'progress': 'postponed',
        'userRating': 4.5,
        'review_text': '评语',
      });
      expect(work.progress, 'postponed');
      expect(work.userRating, 4.5);
      expect(work.reviewText, '评语');
      final copy = work.copyWith(clearUserReview: true);
      expect(copy.progress, isNull);
      expect(copy.userRating, isNull);
      expect(copy.reviewText, isNull);
    });
  });
}
