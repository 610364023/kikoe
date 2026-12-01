import 'package:flutter/material.dart'
    show Scrollable, Size, SwitchListTile, ThemeMode, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/theme/glass.dart';
import 'package:kikoe/state/downloads_state.dart';
import 'package:kikoe/ui/settings/settings_page.dart';
import 'package:kikoe/ui/welcome/welcome_page.dart';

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
    // 紧凑账号卡片保留登录入口（未登录时显示「登录」，登录后变为「退出登录」）。
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('退出登录'), findsNothing);
    expect(find.text('外观'), findsOneWidget);

    // 详情页标题默认语言开关（切换后立即写入设置）。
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
    // 翻译分组：分组标题仍在；测试环境未注入 TranslationController，
    // 组内显示「翻译服务」占位（真实 App 中为完整的翻译设置）。
    await tester.scrollUntilVisible(find.text('翻译'), 300);
    expect(find.text('翻译'), findsOneWidget);
    expect(find.text('翻译服务'), findsOneWidget);
    expect(find.textContaining('DeepSeek'), findsNothing);
  });

  testWidgets('窄屏 / 大字体下主题模式与主题色选项换行，不挤竖列', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(harness.app(const SettingsPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 200);

    await tester.scrollUntilVisible(find.text('主题模式'), 200);
    expect(find.text('主题模式'), findsOneWidget);
    expect(find.text('主题色'), findsOneWidget);
    for (final mode in ['跟随系统', '浅色', '深色']) {
      expect(find.text(mode), findsOneWidget, reason: '主题模式选项 $mode');
    }
    expect(
      find.byKey(const ValueKey<String>('settings-theme-mode-system')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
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
    // 版本号收在应用身份行行尾（「版本」+ 版本值上下两行）。
    expect(find.text('版本'), findsOneWidget);
  });

  testWidgets('下载设置区块可调整并发数', (tester) async {
    await pumpSettings(tester);

    await tester.scrollUntilVisible(find.text('同时下载数'), 250);
    expect(find.text('同时下载数'), findsOneWidget);
    expect(harness.settings.maxConcurrentDownloads, greaterThan(0));
  });

  testWidgets('紧凑布局：去掉冗长灰字说明，只保留行尾数据', (tester) async {
    await pumpSettings(tester);

    // 外观：隐私 / 标题开关不再带说明文字。
    await tester.scrollUntilVisible(find.text('详情页标题默认显示原文'), 250);
    expect(find.text('公共场合遮挡成人作品封面'), findsNothing);
    expect(find.text('只展示全年龄作品'), findsNothing);
    expect(find.text('关闭时显示译文，单击标题可切换'), findsNothing);

    // 播放：定时淡出改名为「睡眠模式淡出」，说明文字移除。
    await tester.scrollUntilVisible(find.text('睡眠模式淡出'), 250);
    expect(find.text('定时淡出'), findsNothing);
    expect(find.text('播放时防止息屏'), findsNothing);
    expect(find.text('定时关闭时音量渐弱'), findsNothing);

    // 下载：Wi-Fi / 缓存策略不再有解释段落。
    await tester.scrollUntilVisible(find.text('仅 Wi-Fi 下载'), 250);
    expect(find.textContaining('移动网络下不开始新下载'), findsNothing);
    expect(find.textContaining('卸载应用会被清除'), findsNothing);

    // 存储：只保留三行用量，说明段落已删除。
    await tester.scrollUntilVisible(find.text('已下载作品'), 300);
    expect(find.textContaining('清理缓存不会删除已下载作品'), findsNothing);
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('清理缓存'), findsOneWidget);
  });

  testWidgets('窄屏（360dp）滚动到底无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(harness.app(const SettingsPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 200);

    await tester.scrollUntilVisible(find.text('关于'), 300);
    await tester.pump();
    expect(find.text('关于'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });

  testWidgets('关于分组的「欢迎引导」可重开欢迎页并关闭返回', (tester) async {
    await pumpSettings(tester);

    final entry = find.byKey(const ValueKey<String>('settings-open-welcome'));
    await tester.scrollUntilVisible(entry, 300);
    await Scrollable.ensureVisible(tester.element(entry), alignment: 0.5);
    await tester.pump();
    expect(find.text('欢迎引导'), findsOneWidget);
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);

    expect(find.byType(WelcomePage), findsOneWidget);
    expect(find.text('1 / 5 · 登录'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('welcome-skip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);

    expect(find.byType(WelcomePage), findsNothing);
    expect(find.byType(SettingsPage), findsOneWidget);
    await flushTimers(tester);
  });

  testWidgets('毛玻璃效果开关写入设置并同步 AppEffects.glassEnabled', (tester) async {
    AppEffects.glassEnabled = true;
    addTearDown(() => AppEffects.glassEnabled = true);

    await pumpSettings(tester);
    final switchFinder = find.byKey(
      const ValueKey<String>('settings-enable-glass'),
    );
    await tester.scrollUntilVisible(
      switchFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(switchFinder),
      alignment: 0.5,
    );
    await pumpFrames(tester, count: 4);

    expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
    expect(AppEffects.glassEnabled, isTrue);

    await tester.tap(switchFinder);
    await pumpFrames(tester, count: 4);

    expect(harness.settings.enableGlassEffects, isFalse);
    expect(AppEffects.glassEnabled, isFalse);
    expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);
    await flushTimers(tester);
  });
}
