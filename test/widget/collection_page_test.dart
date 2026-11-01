import 'package:flutter/material.dart' show Tab, TextField, ValueKey;
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('收藏页三个 Tab 的空状态', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    // 第四轮：资料库标题 + 下载管理二级入口 + 无布局切换。
    expect(find.text('资料库'), findsWidgets);
    expect(find.byTooltip('下载管理'), findsWidgets);
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsNothing);
    expect(find.text('收藏'), findsWidgets);
    expect(find.widgetWithText(Tab, '歌单'), findsOneWidget);
    expect(find.widgetWithText(Tab, '历史'), findsOneWidget);
    expect(find.text('还没有收藏'), findsOneWidget);

    await tester.tap(find.widgetWithText(Tab, '歌单'));
    await pumpFrames(tester, count: 6);
    expect(find.text('还没有歌单'), findsOneWidget);
    expect(find.text('新建歌单'), findsWidgets);

    await tester.tap(find.widgetWithText(Tab, '历史'));
    await pumpFrames(tester, count: 6);
    expect(find.text('暂无播放记录'), findsOneWidget);
  });

  testWidgets('收藏的作品显示在收藏网格', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    await harness.collection.toggleFavorite(work);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text(work.title), findsWidgets);
    expect(find.text('还没有收藏'), findsNothing);
    await flushTimers(tester);
  });

  testWidgets('播放历史显示最近播放与进度', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    await harness.collection.recordHistory(TestData.historyEntry(forWork: work));
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);
    // 让 CollectionState 的 300ms 合并写入定时器落地。
    await flushTimers(tester);

    await tester.tap(find.widgetWithText(Tab, '历史'));
    await pumpFrames(tester, count: 6);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text(work.title), findsWidgets);
    expect(find.textContaining('共 1 条'), findsOneWidget);
  });

  testWidgets('新建歌单并显示在歌单 Tab', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    await tester.tap(find.widgetWithText(Tab, '歌单'));
    await pumpFrames(tester, count: 6);
    await tester.tap(find.text('新建歌单').last);
    await tester.pump();
    await pumpFrames(tester, count: 4);

    // 弹出新建对话框，输入名称并确认。
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '我的测试歌单');
    await tester.tap(find.text('创建'));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    await flushTimers(tester);

    expect(find.text('我的测试歌单'), findsWidgets);
    expect(harness.collection.playlists.length, 1);
  });
}
