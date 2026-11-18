import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/ui/work/detail_header.dart';
import 'package:kikoe/ui/work/work_review_sheet.dart';

import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() => harness.dispose());

  Future<void> openSheet(WidgetTester tester, Work work) async {
    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                key: const ValueKey<String>('open-review'),
                onPressed: () => showWorkReviewSheet(context, work),
                child: const Text('打开评价'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-review')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('评价面板回填并整体保存（评分 / 进度 / 评论）', (tester) async {
    await tester.runAsync(() => harness.auth.login('user', 'pass'));
    final work = TestData.work(0);
    harness.userReviews.rememberSnapshot(
      work.id,
      const UserReviewSnapshot(
        rating: 3,
        progress: 'marked',
        reviewText: '旧评价',
      ),
    );
    await openSheet(tester, work);
    expect(find.byKey(const ValueKey('review-save')), findsOneWidget);
    expect(find.text('3 星'), findsOneWidget);
    expect(find.text('旧评价'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('review-rating-4')));
    await tester.tap(find.byKey(const ValueKey('review-progress-listening')));
    await tester.enterText(
      find.byKey(const ValueKey('review-text')),
      '  非常棒  ',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('review-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final call = harness.api.putReviewCalls.single;
    expect(call.workId, work.id);
    expect(call.rating, 4);
    expect(call.progress, 'listening');
    expect(call.reviewText, '非常棒');
    expect(call.replaceAll, isTrue, reason: '评价面板使用整体覆盖语义');
    expect(find.byKey(const ValueKey('review-save')), findsNothing);
  });

  testWidgets('再次点击当前星级可取消评分，保存时发送 null', (tester) async {
    await tester.runAsync(() => harness.auth.login('user', 'pass'));
    final work = TestData.work(0);
    harness.userReviews.rememberSnapshot(
      work.id,
      const UserReviewSnapshot(rating: 4, progress: 'marked'),
    );
    await openSheet(tester, work);
    await tester.tap(find.byKey(const ValueKey('review-rating-4')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('review-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(harness.api.putReviewCalls.single.rating, isNull);
  });

  testWidgets('删除评价需要二次确认，并同步删除云端标记', (tester) async {
    await tester.runAsync(() => harness.auth.login('user', 'pass'));
    final work = TestData.work(0);
    harness.userReviews.rememberSnapshot(
      work.id,
      const UserReviewSnapshot(rating: 2, reviewText: '一般', progress: 'marked'),
    );
    await openSheet(tester, work);
    await tester.tap(find.byKey(const ValueKey('review-delete')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('删除评价'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('review-delete-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(harness.api.deleteReviewCalls, [work.id]);
    expect(find.byKey(const ValueKey('review-delete')), findsNothing);
  });

  testWidgets('未登录时详情页评价按钮提示先登录，不打开面板', (tester) async {
    final work = TestData.work(0);
    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: WorkDetailActions(work: work, tracks: const []),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.rate_review_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('请先登录后再评价或标记进度'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-save')), findsNothing);
  });
}
