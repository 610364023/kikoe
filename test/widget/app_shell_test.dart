import 'package:flutter/material.dart'
    show BackdropFilter, Key, NavigationBar, Theme, ValueKey, WidgetState;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/player/mini_player.dart';
import 'package:kikoe/ui/shell/app_shell.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';

import '../helpers/fake_downloads_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create(
      tagCatalogBuilder: (api) => FakeTagCatalog(api: api),
      downloadsBuilder: (services) => FakeDownloadsState(services),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpShell(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(harness.app(const AppShell()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
  }

  Finder navLabel(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  testWidgets('底部导航标签字号缩小到 10', (tester) async {
    await pumpShell(tester);
    final context = tester.element(find.byType(NavigationBar));
    final labelStyle = Theme.of(context).navigationBarTheme.labelTextStyle!
        .resolve(const <WidgetState>{})!;
    expect(labelStyle.fontSize, 10);
    expect(
      Theme.of(context).navigationBarTheme.labelTextStyle!
          .resolve(const <WidgetState>{WidgetState.selected})!
          .fontSize,
      10,
    );
  });

  testWidgets('底部导航三个标签；搜索框仅在首页 AppBar；无顶部常驻搜索栏', (tester) async {
    await pumpShell(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in ['首页', '资料库', '档案']) {
      expect(navLabel(label), findsOneWidget, reason: '缺少导航标签 $label');
    }
    // 第四轮：搜索入口只在首页 AppBar，不再有 AppShell 顶部搜索栏。
    expect(find.byKey(const ValueKey('shell-search-entry')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-field')), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
    // 第十五轮：首页只保留「最新」信息流，热门/推荐与底部悬浮胶囊已移除。
    expect(find.byKey(const ValueKey('home-tab-latest')), findsNothing);
    expect(find.text('最新'), findsNothing);
    expect(find.text('热门'), findsNothing);
    expect(find.text('推荐'), findsNothing);
    // 无播放内容时迷你播放器不显示内容。
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.byKey(const Key('mini-player')), findsNothing);
  });

  testWidgets('切换标签时底部导航与迷你播放器保持常驻；非首页无搜索框', (tester) async {
    await pumpShell(tester);
    harness.playback.seedPlayingTrack();
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.text('Track1 第1轨'), findsOneWidget);

    await tester.tap(navLabel('资料库'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsOneWidget, reason: '迷你播放器应常驻');
    expect(find.byKey(const ValueKey('home-search-field')), findsNothing);

    await tester.tap(navLabel('档案'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('档案'), findsWidgets);
    expect(find.text('本地内容'), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-field')), findsNothing);
  });

  testWidgets('首页全屏搜索：隐藏底栏与迷你播放器，返回后恢复', (tester) async {
    await pumpShell(tester);
    harness.playback.seedPlayingTrack();
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-search-field')));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const ValueKey('home-search-panel')), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(MiniPlayer), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const ValueKey('home-search-panel')), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
  });

  testWidgets('再次点击当前标签会回到该标签根页面', (tester) async {
    await pumpShell(tester);
    final work = TestData.work(0);

    // 首页 → 点卡片进入详情（内部 Navigator push）。
    await tester.tap(find.byKey(ValueKey('work-card-${work.id}')));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.byType(WorkDetailPage), findsOneWidget);

    // 再次点击「首页」标签（当前标签）→ 回到首页信息流。
    await tester.tap(navLabel('首页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.byType(WorkDetailPage), findsNothing);
    expect(find.byKey(const ValueKey('home-search-field')), findsOneWidget);
    // 回到首页「最新」信息流；悬浮分段已移除。
    expect(find.byKey(const ValueKey('home-tab-latest')), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('底栏不再创建无透出内容的 BackdropFilter', (tester) async {
    await pumpShell(tester);
    final navBar = find.byType(NavigationBar);
    expect(navBar, findsOneWidget);
    expect(
      find.descendant(of: navBar, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(
      find.ancestor(of: navBar, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
  });
}
