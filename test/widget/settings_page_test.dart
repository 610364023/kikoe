import 'package:flutter/material.dart' show SwitchListTile, ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/state/downloads_state.dart';
import 'package:kikoe/ui/settings/settings_page.dart';

import '../helpers/fake_downloads_state.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create(
      downloadsBuilder: (services) => FakeDownloadsState(
        services,
        fakeStats: const StorageStats(
          downloadsBytes: 15728640,
          audioCacheBytes: 2097152,
          lyricsBytes: 65536,
        ),
      ),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const SettingsPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 200);
  }

  testWidgets('设置页渲染分组与账号状态', (tester) async {
    await pumpSettings(tester);

    expect(find.text('设置'), findsWidgets);
    expect(find.text('账号与服务器'), findsOneWidget);
    expect(find.text('服务器'), findsWidgets);
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('未登录 · 匿名浏览'), findsOneWidget);
    expect(find.text('外观'), findsOneWidget);

    // 第四轮：详情页标题默认语言开关（切换后立即写入设置）。
    await tester.scrollUntilVisible(find.text('详情页标题默认显示原文'), 300);
    expect(find.text('详情页标题默认显示原文'), findsOneWidget);
    final titleTile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, '详情页标题默认显示原文'),
    );
    titleTile.onChanged!(true);
    await tester.pump();
    await flushTimers(tester);
    expect(harness.settings.detailTitleShowOriginal, isTrue);
    await tester.scrollUntilVisible(find.text('播放'), 250);
    expect(find.text('播放'), findsWidgets);
    await tester.scrollUntilVisible(find.text('歌词'), 250);
    expect(find.text('歌词'), findsWidgets);
    // 第三轮新增：AI 翻译分组。渠道名统一为 LLM，不再出现 DeepSeek。
    await tester.scrollUntilVisible(find.text('翻译'), 300);
    expect(find.text('翻译'), findsOneWidget);
    expect(find.textContaining('AI 翻译'), findsWidgets);
    expect(find.textContaining('DeepSeek'), findsNothing);
  });

  testWidgets('主题模式切换立即生效并持久化到设置', (tester) async {
    await pumpSettings(tester);

    final darkChoice = find.text('深色');
    await tester.scrollUntilVisible(darkChoice, 200);
    await tester.tap(darkChoice);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await flushTimers(tester);

    expect(harness.settings.themeMode, ThemeMode.dark);
  });

  testWidgets('滚动到存储与关于分组', (tester) async {
    await pumpSettings(tester);

    await tester.scrollUntilVisible(find.text('已下载作品'), 300);
    expect(find.text('音频缓存'), findsOneWidget);
    expect(find.text('歌词缓存'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('关于'), 300);
    expect(find.text('关于'), findsOneWidget);
    expect(find.text('版本'), findsOneWidget);
  });

  testWidgets('下载设置区块可调整并发数', (tester) async {
    await pumpSettings(tester);

    await tester.scrollUntilVisible(find.text('同时下载数'), 250);
    expect(find.text('同时下载数'), findsOneWidget);
    expect(harness.settings.maxConcurrentDownloads, greaterThan(0));
  });
}
