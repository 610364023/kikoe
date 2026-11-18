// 资料库收藏页：本地收藏 + 服务端「我的评价 / 我的进度」列表。
import 'package:flutter/material.dart' show Icons, Offset, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/ui/library/collection_page.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  RemoteReview review(
    int index, {
    String? progress,
    int? rating,
    String? text,
  }) => RemoteReview(
    work: TestData.work(index),
    rating: rating,
    reviewText: text,
    progress: progress,
  );

  Future<void> pumpLibrary(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);
  }

  /// 点击收藏 Tab 顶部的范围 chip（先滚动到可见，兼容窄屏被裁掉的项）。
  Future<void> tapScope(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey('library-scope-$key'));
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await pumpFrames(tester, count: 8);
  }

  /// 结束用例前排空图片缓存定时器与 JSON 合并写入定时器。
  Future<void> finish(WidgetTester tester) async {
    await drainImageCacheTimers(tester);
    await flushTimers(tester);
  }

  testWidgets('未登录时服务端范围显示登录提示，切回后恢复本地收藏', (tester) async {
    await pumpLibrary(tester);
    expect(harness.api.fetchMyReviewsCalls, 0);

    await tapScope(tester, 'marked');
    // 未登录不发起 /api/review 请求，展示登录提示空态。
    expect(harness.api.fetchMyReviewsCalls, 0);
    expect(find.byKey(const ValueKey('review-login-required')), findsOneWidget);
    expect(find.text('登录后可查看我的评价与进度'), findsOneWidget);

    await tapScope(tester, 'local');
    expect(find.text('还没有收藏'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-login-required')), findsNothing);
    await finish(tester);
  });

  testWidgets('登录后「想听」按 marked 加载服务端列表并展示进度标签', (tester) async {
    harness.api.myReviews = [
      review(0, progress: 'marked'),
      review(1, progress: 'marked'),
    ];
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
    await pumpLibrary(tester);

    // 本地收藏范围不请求服务端列表。
    expect(harness.api.fetchMyReviewsCalls, 0);

    await tapScope(tester, 'marked');
    expect(harness.api.fetchMyReviewsCallsDetailed, isNotEmpty);
    final call = harness.api.fetchMyReviewsCallsDetailed.first;
    expect(call.filter, 'marked');
    expect(call.page, 1);

    final work = TestData.work(0);
    final itemFinder = find.byKey(ValueKey('review-item-${work.id}'));
    expect(itemFinder, findsOneWidget);
    expect(find.text(work.title), findsWidgets);
    expect(
      find.descendant(of: itemFinder, matching: find.text('想听')),
      findsOneWidget,
      reason: '进度标签应使用 ReviewProgress 的中文 label',
    );
    // 两条记录都应渲染为列表项。
    expect(
      find.byKey(ValueKey('review-item-${TestData.work(1).id}')),
      findsOneWidget,
    );
    await finish(tester);
  });

  testWidgets('「我的评价」展示评价文字与 amber 评分星星', (tester) async {
    final work = TestData.work(0);
    const reviewText = '深夜听很治愈，耳朵按摩的部分特别舒服。';
    harness.api.myReviews = [
      review(0, rating: 4, text: reviewText, progress: 'listened'),
    ];
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
    await pumpLibrary(tester);

    await tapScope(tester, 'reviews');
    final call = harness.api.fetchMyReviewsCallsDetailed.last;
    expect(call.filter, isNull, reason: '「我的评价」不带 filter 查询参数');

    final itemFinder = find.byKey(ValueKey('review-item-${work.id}'));
    expect(itemFinder, findsOneWidget);
    expect(
      find.descendant(of: itemFinder, matching: find.text(reviewText)),
      findsOneWidget,
      reason: '「我的评价」范围应展示评价文字',
    );
    final starsFinder = find.byKey(ValueKey('review-item-stars-${work.id}'));
    expect(starsFinder, findsOneWidget);
    expect(
      find.descendant(
        of: starsFinder,
        matching: find.byIcon(Icons.star_rounded),
      ),
      findsNWidgets(4),
    );
    expect(
      find.descendant(
        of: starsFinder,
        matching: find.byIcon(Icons.star_border_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: itemFinder, matching: find.text('听过')),
      findsOneWidget,
    );
    await finish(tester);
  });

  testWidgets('切换排序下拉触发带新 order 的重新加载', (tester) async {
    harness.api.myReviews = [
      review(0, rating: 4, text: '很喜欢', progress: 'listened'),
      review(1, rating: 5, text: '也很喜欢', progress: 'listened'),
    ];
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
    await pumpLibrary(tester);
    await tapScope(tester, 'reviews');
    final callsBefore = harness.api.fetchMyReviewsCalls;

    await tester.tap(find.byKey(const ValueKey('review-sort-dropdown')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('评价').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);

    expect(harness.api.fetchMyReviewsCalls, greaterThan(callsBefore));
    final call = harness.api.fetchMyReviewsCallsDetailed.last;
    expect(call.order, 'userRating');
    expect(call.sort, 'desc');
    expect(call.filter, isNull, reason: '排序不应改变当前列表范围');
    expect(call.page, 1);
    await finish(tester);
  });

  testWidgets('点击编辑按钮打开评价面板', (tester) async {
    final work = TestData.work(0);
    harness.api.myReviews = [
      review(0, rating: 3, text: '还行', progress: 'marked'),
    ];
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
    await pumpLibrary(tester);
    await tapScope(tester, 'marked');

    await tester.tap(find.byKey(ValueKey('review-item-edit-${work.id}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('review-save')), findsOneWidget);
    expect(find.text('评分'), findsOneWidget);

    // 关闭面板，避免用例结束时残留路由。
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('review-save')), findsNothing);
    await finish(tester);
  });

  testWidgets('滚动到底自动加载下一页', (tester) async {
    final pageSize = ApiDefaults.reviewPageSize;
    final total = pageSize + 2;
    harness.api.myReviews = [
      for (var index = 0; index < total; index++)
        review(index, progress: 'marked'),
    ];
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
    await pumpLibrary(tester);
    await tapScope(tester, 'marked');

    expect(harness.userReviews.reviews.length, pageSize);
    expect(harness.api.fetchMyReviewsCallsDetailed.first.page, 1);

    final listFinder = find.byKey(const ValueKey('review-list'));
    expect(listFinder, findsOneWidget);
    // 一次大幅上滑直接到底，触发滚动监听里的翻页。
    await tester.drag(listFinder, const Offset(0, -5000));
    await tester.pump();
    await pumpFrames(tester, count: 10);

    expect(
      harness.api.fetchMyReviewsCallsDetailed.map((call) => call.page),
      contains(2),
      reason: '滚动到底应请求第 2 页',
    );
    expect(harness.userReviews.reviews.length, total);
    await finish(tester);
  });
}
