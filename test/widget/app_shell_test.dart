import 'package:flutter/material.dart' show AppBar, Icons, NavigationBar;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/player/mini_player.dart';
import 'package:kikoe/ui/shell/app_shell.dart';

import '../helpers/fake_downloads_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';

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

  testWidgets('底部导航常驻：五个标签与首页默认内容', (tester) async {
    await pumpShell(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in ['首页', '搜索', '收藏', '下载', '设置']) {
      expect(navLabel(label), findsOneWidget, reason: '缺少导航标签 $label');
    }
    // 默认在首页。
    expect(find.text('Kikoe'), findsOneWidget);
    expect(find.text('最新'), findsOneWidget);
    expect(find.text('热门'), findsOneWidget);
    expect(find.text('高分'), findsOneWidget);
    // 无播放内容时迷你播放器不显示内容。
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsNothing);
  });

  testWidgets('切换标签时底部导航与迷你播放器保持常驻', (tester) async {
    await pumpShell(tester);
    harness.playback.seedPlayingTrack();
    await tester.pump();
    await pumpFrames(tester, count: 4);

    // 迷你播放器出现。
    expect(find.text('Track1 第1轨'), findsOneWidget);

    // 切到设置页。
    await tester.tap(navLabel('设置'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('账号与服务器'), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsOneWidget, reason: '迷你播放器应常驻');

    // 切到下载页。
    await tester.tap(navLabel('下载'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsOneWidget);

    // 切到搜索页（FakeTagCatalog，避免真实文件 IO）。
    await tester.tap(navLabel('搜索'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.text('RJ号 / 关键词 / 标签 / 声优'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('再次点击当前标签会回到该标签根页面', (tester) async {
    await pumpShell(tester);

    // 首页 → 推入搜索页（内部 Navigator）。
    await tester.tap(find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.search_rounded),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.text('RJ号 / 关键词 / 标签 / 声优'), findsOneWidget);
    expect(find.text('Kikoe'), findsNothing);

    // 再次点击「首页」标签（当前标签）→ 内部 Navigator 回到根（首页）。
    await tester.tap(navLabel('首页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.text('Kikoe'), findsOneWidget);
    expect(find.text('RJ号 / 关键词 / 标签 / 声优'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
