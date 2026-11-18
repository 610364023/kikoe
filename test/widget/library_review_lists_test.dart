// 资料库收藏页：「我的评价 / 我的进度」服务端列表统一使用卡片流。
import 'package:flutter/material.dart'
    show Icons, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/ui/common/work_card.dart';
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

  Future<void> login(WidgetTester tester) async {
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
  }

  Future<void> tapScope(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey('library-scope-$key'));
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);
  }

  Future<void> finish(WidgetTester tester) async {
    await drainImageCacheTimers(tester);
    await flushTimers(tester);
  }

  testWidgets('未登录时收藏页显示登录提示（收藏 = 账号「我的评价」）', (tester) async {
    await pumpLibrary(tester);
    expect(harness.api.fetchMyReviewsCalls, 0);
    expect(find.byKey(const ValueKey('review-login-required')), findsOneWidget);
    expect(find.text('登录后可查看我的评价与进度'), findsOneWidget);
    // 不再有本地收藏夹入口。
    expect(find.byKey(const ValueKey('library-scope-local')), findsNothing);
    expect(find.text('全部收藏'), findsNothing);
    await finish(tester);
  });

  testWidgets('登录后默认加载「我的评价」并以卡片流展示', (tester) async {
    harness.api.myReviews = [review(0, rating: 4, text: '深夜听很治愈')];
    await login(tester);
    await pumpLibrary(tester);

    expect(harness.api.fetchMyReviewsCalls, greaterThan(0));
    expect(harness.api.fetchMyReviewsCallsDetailed.first.filter, isNull);
    expect(find.byType(WorkCard), findsOneWidget);
    expect(find.text(TestData.work(0).title), findsWidgets);
    expect(find.byKey(const ValueKey('review-list')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('切换进度范围按对应 filter 重新加载并展示卡片', (tester) async {
    harness.api.myReviews = [
      review(0, progress: 'listening'),
      review(1, progress: 'listening'),
    ];
    await login(tester);
    await pumpLibrary(tester);
    await tapScope(tester, 'listening');

    final call = harness.api.fetchMyReviewsCallsDetailed.last;
    expect(call.filter, 'listening');
    expect(call.page, 1);
    expect(find.byType(WorkCard), findsNWidgets(2));
    await finish(tester);
  });

  testWidgets('长按评价卡片打开评价面板', (tester) async {
    harness.api.myReviews = [review(0, rating: 4)];
    await login(tester);
    await pumpLibrary(tester);

    await tester.longPress(find.byType(WorkCard));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('review-rating-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('review-save')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('空态：我的评价无记录时提示去详情页评分', (tester) async {
    await login(tester);
    await pumpLibrary(tester);
    expect(find.byKey(const ValueKey('review-empty')), findsOneWidget);
    expect(find.text('还没有评价过作品'), findsOneWidget);
    expect(find.byIcon(Icons.rate_review_outlined), findsWidgets);
    await finish(tester);
  });
}
