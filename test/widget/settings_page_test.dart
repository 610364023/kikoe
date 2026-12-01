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
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);
  }

  testWidgets('设置页渲染分组与账号状态', (tester) async {
    await pumpSettings(tester);

    expect(find.text('设置'), findsWidgets);
    expect(find.text('账号与服务器'), findsOneWidget);
    expect(find.text('服务器'), findsWidgets);
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('未登录 · 匿名浏览'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('退出登录'), findsNothing);
    expect(find.text('外观'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('详情页标题默认显示原文'), 300);
    final titleTile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, '详情页标题默认显示原文'),
    );
    titleTile.onChanged!(true);
    await tester.pump();
    await flushTimers(tester);
    expect(harness.settings.detailTitleShowOriginal, isTrue);

    await tester.scrollUntilVisible(find.text('翻译'), 300);
    expect(find.text('翻译'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('已下载作品'), 300);
    expect(find.text('音频缓存'), findsOneWidget);
    expect(find.text('歌词缓存'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('关于'), 300);
    expect(find.text('版本'), findsOneWidget);
  });

  testWidgets('窄屏 / 大字体下主题选项换行且滚动到底无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(harness.app(const SettingsPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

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
    await flushTimers(tester);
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
