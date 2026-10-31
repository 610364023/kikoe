import 'package:flutter/material.dart' show CustomScrollView, Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';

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

  Future<void> pumpDetail(WidgetTester tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.seedWorkDetail(work);
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);
  }

  testWidgets('作品详情渲染头部信息与曲目列表', (tester) async {
    await pumpDetail(tester);

    expect(find.text(TestData.work(0).title), findsWidgets);
    expect(find.textContaining('无糖可乐'), findsWidgets);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('下载全部'), findsOneWidget);

    // 曲目区在头部下方，滚动后可见。
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('曲目'), findsWidgets);
    expect(find.text('Track1 第1轨'), findsWidgets);
  });

  testWidgets('点击「播放全部」把曲目交给播放器', (tester) async {
    await pumpDetail(tester);

    await tester.tap(find.text('播放全部'));
    await tester.pump();
    await pumpFrames(tester, count: 6);

    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks.length, 3);
    expect(harness.playback.lastWork?.id, TestData.work(0).id);
    expect(harness.playback.current, isNotNull);
  });

  testWidgets('收藏按钮切换收藏状态', (tester) async {
    await pumpDetail(tester);
    expect(find.byIcon(Icons.favorite_border_rounded), findsWidgets);
    await tester.tap(find.byTooltip('收藏').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await flushTimers(tester);

    expect(harness.collection.isFavorite(TestData.work(0).id), isTrue);
  });

  testWidgets('加载失败显示错误重试', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.api.failWith = Exception('boom');
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);

    expect(find.textContaining('重试'), findsWidgets);
  });
}
