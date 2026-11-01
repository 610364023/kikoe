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

  testWidgets('资料库三个 Tab 的空状态', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text('资料库'), findsWidgets);
    expect(find.byTooltip('下载管理'), findsWidgets);
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsNothing);
    expect(find.widgetWithText(Tab, '收藏'), findsOneWidget);
    expect(find.widgetWithText(Tab, '播放列表'), findsOneWidget);
    expect(find.widgetWithText(Tab, '历史'), findsOneWidget);
    expect(find.text('全部收藏'), findsWidgets);
    expect(find.text('还没有收藏'), findsOneWidget);

    await tester.tap(find.widgetWithText(Tab, '播放列表'));
    await pumpFrames(tester, count: 6);
    expect(find.text('播放列表为空'), findsOneWidget);
    expect(find.text('播放过的文件会自动出现在这里'), findsOneWidget);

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

  testWidgets('新建收藏夹并切换为当前收藏夹', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    // 第四轮：点「收藏」Tab 顶部标题（默认「全部收藏」）打开收藏夹菜单。
    await tester.tap(find.text('全部收藏').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('新建收藏夹').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '我的测试收藏夹');
    await tester.tap(find.text('创建'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await flushTimers(tester);

    expect(find.text('我的测试收藏夹'), findsWidgets);
    expect(harness.collection.playlists.length, 1);
    expect(find.text('收藏夹还是空的'), findsOneWidget);
  });

  testWidgets('播放列表 Tab 展示持久化播放记录', (tester) async {
    await setPhoneSurface(tester);
    final track = TestData.playbackTrack();
    await tester.runAsync(() => harness.persistentPlaylist.record(track));
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    await tester.tap(find.widgetWithText(Tab, '播放列表'));
    await pumpFrames(tester, count: 6);
    expect(find.textContaining('共 1 条'), findsOneWidget);
    expect(find.textContaining(track.trackTitle), findsWidgets);
  });
}
