import 'package:flutter/material.dart'
    show
        AlertDialog,
        Axis,
        NavigationBar,
        Scrollable,
        Size,
        TextField,
        ThemeMode,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/services/asr/asr_provider.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/services/translation/translation_models.dart';
import 'package:kikoe/services/translation/translation_settings.dart';
import 'package:kikoe/ui/shell/app_shell.dart';
import 'package:kikoe/ui/welcome/welcome_page.dart';

import '../helpers/fake_downloads_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';

class _FakeTranslationApi implements TranslationApi {
  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async => '译:$text';

  @override
  Future<List<String>> translateLines(List<String> lines) async =>
      lines.map((line) => '译:$line').toList();

  @override
  Future<bool> ping() async => true;

  @override
  void dispose() {}
}

Future<TranslationController> _buildTranslation() async {
  final controller = TranslationController(
    settings: TranslationSettings.memory(),
    cache: TranslationCache.memory(),
    deepseekApi: _FakeTranslationApi(),
    bingApi: _FakeTranslationApi(),
    bilibiliApi: _FakeTranslationApi(),
  );
  await controller.initialize();
  return controller;
}

void main() {
  late TestHarness harness;
  late TranslationController translation;

  setUp(() async {
    translation = await _buildTranslation();
    harness = await TestHarness.create(
      tagCatalogBuilder: (api) => FakeTagCatalog(api: api),
      downloadsBuilder: (services) => FakeDownloadsState(services),
      translation: translation,
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpWelcome(
    WidgetTester tester, {
    bool firstRun = true,
    int initialStep = 0,
  }) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(WelcomePage(firstRun: firstRun, initialStep: initialStep)),
    );
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 4);
  }

  Finder stepListScrollable(int step) => find.descendant(
    of: find.byKey(ValueKey<String>('welcome-step-$step-list')),
    matching: find.byWidgetPredicate(
      (widget) => widget is Scrollable && widget.axis == Axis.vertical,
    ),
  );

  Future<void> tapNext(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('welcome-next')));
    await tester.pump();
    await settleRealAsync(tester, ms: 40);
    await tester.pump(const Duration(milliseconds: 350));
    await pumpFrames(tester, count: 6);
  }

  testWidgets('五步引导流转、每页独立设置标题与系统返回键逐级回退', (tester) async {
    await pumpWelcome(tester);

    expect(find.text('1 / 5 · 登录'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);

    await tapNext(tester);
    expect(find.text('2 / 5 · 外观与隐私'), findsOneWidget);
    expect(find.text('主题模式'), findsOneWidget);
    expect(find.text('音质偏好'), findsNothing);

    await tapNext(tester);
    expect(find.text('3 / 5 · 播放与下载'), findsOneWidget);
    expect(find.text('音质偏好'), findsOneWidget);
    expect(find.text('启用 AI 翻译'), findsNothing);

    await tapNext(tester);
    expect(find.text('4 / 5 · AI 翻译'), findsOneWidget);
    expect(find.text('启用 AI 翻译'), findsOneWidget);
    expect(find.text('识别语言'), findsNothing);

    await tapNext(tester);
    expect(find.text('5 / 5 · ASR 歌词'), findsOneWidget);
    expect(find.text('识别语言'), findsOneWidget);
    expect(find.text('进入 Kikoe'), findsOneWidget);

    // 系统返回键：从第 5 步回到第 4 步；「上一步」再回到第 3 步。
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('4 / 5 · AI 翻译'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('welcome-prev')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('3 / 5 · 播放与下载'), findsOneWidget);

    await flushTimers(tester);
  });

  testWidgets('登录页重构：登录框占主体、无冗余免登录说明且服务器选择位于下方', (tester) async {
    await pumpWelcome(tester);

    expect(find.textContaining('免登录'), findsNothing);
    expect(find.textContaining('登录不是必填项'), findsNothing);
    expect(find.textContaining('欢迎使用 Kikoe'), findsNothing);

    final loginCardRect = tester.getRect(
      find.byKey(const ValueKey<String>('welcome-login-card')),
    );
    final serverCard = find.byKey(
      const ValueKey<String>('welcome-server-card'),
    );
    await tester.scrollUntilVisible(
      serverCard,
      200,
      scrollable: stepListScrollable(0),
    );
    final serverCardRect = tester.getRect(serverCard);
    expect(loginCardRect.top, lessThan(serverCardRect.top));

    await flushTimers(tester);
  });

  testWidgets('登录步骤：账号登录成功后自动进入外观与隐私，失败显示错误', (tester) async {
    await pumpWelcome(tester);

    harness.api.loginSucceeds = false;
    final nameField = find.widgetWithText(TextField, '用户名');
    final passwordField = find.widgetWithText(TextField, '密码');
    await Scrollable.ensureVisible(tester.element(nameField), alignment: 0.5);
    await tester.pump();
    await tester.enterText(nameField, 'alice');
    await tester.enterText(passwordField, 'wrong');
    await tester.pump();

    final loginBtnFinder = find.byKey(
      const ValueKey<String>('welcome-login-submit'),
    );
    await Scrollable.ensureVisible(
      tester.element(loginBtnFinder),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(loginBtnFinder);
    await tester.pump();
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 6);

    expect(find.text('1 / 5 · 登录'), findsOneWidget);
    expect(find.text('登录状态已失效，请重新登录'), findsOneWidget);

    harness.api.loginSucceeds = true;
    await tester.enterText(passwordField, 'correct');
    await tester.pump();
    await tester.tap(loginBtnFinder);
    await tester.pump();
    await settleRealAsync(tester, ms: 80);
    await tester.pump(const Duration(milliseconds: 350));
    await pumpFrames(tester, count: 6);

    expect(harness.auth.isLoggedIn, isTrue);
    expect(harness.auth.user.name, 'alice');
    expect(find.text('2 / 5 · 外观与隐私'), findsOneWidget);

    // 回到登录页可看到已登录状态横幅与「下一步」按钮。
    await tester.tap(find.byKey(const ValueKey<String>('welcome-prev')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('已登录：alice'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);

    await flushTimers(tester);
  });

  testWidgets('登录步骤：ASMR One 游客登录自动进入下一步，自定义服务器保存生效', (tester) async {
    await pumpWelcome(tester);

    final guestBtn = find.byKey(const ValueKey<String>('welcome-login-guest'));
    await Scrollable.ensureVisible(tester.element(guestBtn), alignment: 0.5);
    await tester.pump();
    await tester.tap(guestBtn);
    await tester.pump();
    await settleRealAsync(tester, ms: 80);
    await tester.pump(const Duration(milliseconds: 350));
    await pumpFrames(tester, count: 6);
    expect(harness.auth.isGuest, isTrue);
    expect(find.text('2 / 5 · 外观与隐私'), findsOneWidget);

    // 返回并切换自定义服务器：非 ASMR One 隐藏游客登录，点下一步保存地址。
    await tester.tap(find.byKey(const ValueKey<String>('welcome-prev')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final customServer = find.text('自定义服务器');
    await tester.scrollUntilVisible(
      customServer,
      200,
      scrollable: stepListScrollable(0),
    );
    await Scrollable.ensureVisible(
      tester.element(customServer),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(customServer);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(
      find.byKey(const ValueKey<String>('welcome-login-guest')),
      findsNothing,
    );

    final addressField = find.widgetWithText(TextField, '服务器地址');
    await tester.scrollUntilVisible(
      addressField,
      200,
      scrollable: stepListScrollable(0),
    );
    await Scrollable.ensureVisible(
      tester.element(addressField),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.enterText(addressField, '192.168.1.50:8888/api');
    await tester.pump();

    await tapNext(tester);
    await settleRealAsync(tester, ms: 80);

    expect(harness.settings.serverUrl, 'http://192.168.1.50:8888');
    expect(find.text('2 / 5 · 外观与隐私'), findsOneWidget);
    await flushTimers(tester);
  });

  testWidgets('外观隐私、播放下载、AI 翻译（含普通文本 Key）与 ASR 独立页面配置生效', (tester) async {
    await pumpWelcome(tester, initialStep: 1);

    // 第 2 页：外观与隐私
    final darkModeChip = find.byKey(
      const ValueKey<String>('welcome-theme-mode-dark'),
    );
    await Scrollable.ensureVisible(
      tester.element(darkModeChip),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(darkModeChip);
    await tester.pump();
    expect(harness.settings.themeMode, ThemeMode.dark);

    final colorDot = find.byKey(
      const ValueKey<String>('welcome-theme-color-2'),
    );
    await Scrollable.ensureVisible(tester.element(colorDot), alignment: 0.5);
    await tester.pump();
    await tester.tap(colorDot);
    await tester.pump();
    expect(harness.settings.seedColorValue, isNotNull);

    final blurNsfw = find.byKey(const ValueKey<String>('welcome-blur-nsfw'));
    await tester.scrollUntilVisible(
      blurNsfw,
      200,
      scrollable: stepListScrollable(1),
    );
    await Scrollable.ensureVisible(tester.element(blurNsfw), alignment: 0.5);
    await tester.pump();
    await tester.tap(blurNsfw);
    final hideNsfw = find.byKey(const ValueKey<String>('welcome-hide-nsfw'));
    await Scrollable.ensureVisible(tester.element(hideNsfw), alignment: 0.5);
    await tester.pump();
    await tester.tap(hideNsfw);
    await tester.pump();
    expect(harness.settings.blurNsfwCovers, isTrue);
    expect(harness.settings.hideNsfwInHome, isTrue);

    // 第 3 页：播放与下载
    await tapNext(tester);
    expect(find.text('3 / 5 · 播放与下载'), findsOneWidget);
    final lossless = find.byKey(
      const ValueKey<String>('welcome-audio-quality-lossless'),
    );
    await Scrollable.ensureVisible(tester.element(lossless), alignment: 0.5);
    await tester.pump();
    await tester.tap(lossless);
    final streamCache = find.byKey(
      const ValueKey<String>('welcome-stream-cache'),
    );
    await Scrollable.ensureVisible(tester.element(streamCache), alignment: 0.5);
    await tester.pump();
    await tester.tap(streamCache);
    final wifiOnly = find.byKey(const ValueKey<String>('welcome-wifi-only'));
    await tester.scrollUntilVisible(
      wifiOnly,
      200,
      scrollable: stepListScrollable(2),
    );
    await Scrollable.ensureVisible(tester.element(wifiOnly), alignment: 0.5);
    await tester.pump();
    await tester.tap(wifiOnly);
    await tester.pump();
    expect(harness.settings.preferLowQuality, isFalse);
    expect(harness.settings.wifiOnlyDownloads, isTrue);
    expect(harness.settings.enableStreamCache, isFalse);

    // 第 4 页：AI 翻译（Index 命名规范 & 普通文本 API Key）
    await tapNext(tester);
    expect(find.text('4 / 5 · AI 翻译'), findsOneWidget);
    final indexProvider = find.byKey(
      const ValueKey<String>('welcome-translation-provider-bilibili'),
    );
    await tester.scrollUntilVisible(
      indexProvider,
      200,
      scrollable: stepListScrollable(3),
    );
    await Scrollable.ensureVisible(
      tester.element(indexProvider),
      alignment: 0.5,
    );
    await tester.pump();
    expect(find.textContaining('哔哩哔哩'), findsNothing);
    expect(find.textContaining('B站'), findsNothing);
    await tester.tap(indexProvider);
    await tester.pump();
    expect(
      translation.providerFor(TranslationScene.title),
      TranslationProvider.bilibili,
    );
    expect(
      translation.providerFor(TranslationScene.image),
      TranslationProvider.bilibili,
    );
    expect(find.text('2B'), findsOneWidget);
    expect(find.text('9B'), findsOneWidget);
    expect(find.text('35B-A3B'), findsOneWidget);
    expect(find.text('轻量'), findsNothing);
    expect(find.text('均衡'), findsNothing);
    expect(find.text('旗舰'), findsNothing);

    final largeModel = find.byKey(
      const ValueKey<String>('welcome-translation-index-large'),
    );
    await Scrollable.ensureVisible(tester.element(largeModel), alignment: 0.5);
    await tester.pump();
    await tester.tap(largeModel);
    await tester.pump();
    expect(translation.bilibiliModel, BilibiliModelSize.large);

    final zhTw = find.byKey(
      const ValueKey<String>('welcome-translation-lang-zh-TW'),
    );
    await tester.scrollUntilVisible(
      zhTw,
      -200,
      scrollable: stepListScrollable(3),
    );
    await Scrollable.ensureVisible(tester.element(zhTw), alignment: 0.5);
    await tester.pump();
    await tester.tap(zhTw);
    await tester.pump();
    expect(translation.targetLanguage, TranslationLanguage.zhTW);

    final deepseekChip = find.byKey(
      const ValueKey<String>('welcome-translation-provider-deepseek'),
    );
    await tester.scrollUntilVisible(
      deepseekChip,
      200,
      scrollable: stepListScrollable(3),
    );
    await Scrollable.ensureVisible(
      tester.element(deepseekChip),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(deepseekChip);
    await tester.pump();

    final llmKeyTile = find.byKey(const ValueKey<String>('welcome-llm-key'));
    await tester.scrollUntilVisible(
      llmKeyTile,
      200,
      scrollable: stepListScrollable(3),
    );
    await Scrollable.ensureVisible(tester.element(llmKeyTile), alignment: 0.5);
    await tester.pump();
    await tester.tap(
      find.descendant(of: llmKeyTile, matching: find.text('设置')),
    );
    await tester.pump();
    await pumpFrames(tester, count: 6);
    final llmKeyField = tester.widget<TextField>(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
    );
    expect(llmKeyField.obscureText, isFalse, reason: 'API Key 必须可粘贴，不能用密码框');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'sk-llm-welcome-1234',
    );
    await tester.tap(find.text('保存'));
    await tester.pump();
    await settleRealAsync(tester, ms: 80);
    await tester.pump(const Duration(milliseconds: 300));
    await pumpFrames(tester, count: 6);
    expect(translation.configured, isTrue);

    // 第 5 页：ASR 歌词（选填）
    await tapNext(tester);
    expect(find.text('5 / 5 · ASR 歌词'), findsOneWidget);
    final asrKeyTile = find.byKey(const ValueKey<String>('welcome-asr-key'));
    await tester.scrollUntilVisible(
      asrKeyTile,
      200,
      scrollable: stepListScrollable(4),
    );
    await Scrollable.ensureVisible(tester.element(asrKeyTile), alignment: 0.5);
    await tester.pump();
    await tester.tap(
      find.descendant(of: asrKeyTile, matching: find.text('设置')),
    );
    await tester.pump();
    await pumpFrames(tester, count: 6);
    final asrKeyField = tester.widget<TextField>(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
    );
    expect(asrKeyField.obscureText, isFalse, reason: 'ASR Key 必须可粘贴，不能用密码框');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'sk-asr-welcome-5678',
    );
    await tester.tap(find.text('保存'));
    await tester.pump();
    await settleRealAsync(tester, ms: 80);
    expect(harness.asr.configured, isTrue);

    final asrZh = find.byKey(const ValueKey<String>('welcome-asr-lang-zh'));
    await tester.scrollUntilVisible(
      asrZh,
      200,
      scrollable: stepListScrollable(4),
    );
    await Scrollable.ensureVisible(tester.element(asrZh), alignment: 0.5);
    await tester.pump();
    await tester.tap(asrZh);
    await tester.pump();
    expect(harness.asr.languageHint, 'zh');

    final openaiChip = find.byKey(
      const ValueKey<String>('welcome-asr-provider-openai'),
    );
    await tester.scrollUntilVisible(
      openaiChip,
      -200,
      scrollable: stepListScrollable(4),
    );
    await Scrollable.ensureVisible(tester.element(openaiChip), alignment: 0.5);
    await tester.pump();
    await tester.tap(openaiChip);
    await tester.pump();
    expect(harness.asr.provider, AsrProvider.openai);

    await flushTimers(tester);
  });

  testWidgets('点击「进入 Kikoe」标记完成并进入主框架；冷启动入口随状态切换', (tester) async {
    expect(harness.settings.welcomeCompleted, isFalse);
    expect(buildKikoeInitialHome(harness.settings), isA<WelcomePage>());

    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(buildKikoeInitialHome(harness.settings)),
    );
    await pumpFrames(tester, count: 10);
    expect(find.byType(WelcomePage), findsOneWidget);

    for (var step = 0; step < 4; step++) {
      await tapNext(tester);
    }

    await tester.tap(find.byKey(const ValueKey<String>('welcome-finish')));
    await tester.pump();
    await settleRealAsync(tester, ms: 120);
    await tester.pump(const Duration(milliseconds: 450));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await drainImageCacheTimers(tester);

    expect(harness.settings.welcomeCompleted, isTrue);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(WelcomePage), findsNothing);
    expect(buildKikoeInitialHome(harness.settings), isA<AppShell>());
    await flushTimers(tester);
  });

  testWidgets('任意步骤点击「跳过」不被自定义空地址阻塞，直接进入主框架', (tester) async {
    await pumpWelcome(tester);
    final customServer = find.text('自定义服务器');
    await tester.scrollUntilVisible(
      customServer,
      200,
      scrollable: stepListScrollable(0),
    );
    await Scrollable.ensureVisible(
      tester.element(customServer),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(customServer);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('welcome-skip')));
    await tester.pump();
    await settleRealAsync(tester, ms: 120);
    await tester.pump(const Duration(milliseconds: 450));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await drainImageCacheTimers(tester);

    expect(harness.settings.welcomeCompleted, isTrue);
    expect(harness.settings.serverUrl, ApiDefaults.defaultBaseUrl);
    expect(find.byType(AppShell), findsOneWidget);
    await flushTimers(tester);
  });

  testWidgets('窄屏 320x640 + 1.8x 字号在五步页面与滚动到底均无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    await tester.pumpWidget(harness.app(const WelcomePage(firstRun: true)));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);

    // Step 0 登录页滚动到底
    await tester.scrollUntilVisible(
      find.text('测试连接'),
      200,
      scrollable: stepListScrollable(0),
    );
    expect(tester.takeException(), isNull);

    // Step 1 外观与隐私
    await tapNext(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('welcome-hide-nsfw')),
      200,
      scrollable: stepListScrollable(1),
    );
    expect(tester.takeException(), isNull);

    // Step 2 播放与下载
    await tapNext(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('welcome-wifi-only')),
      200,
      scrollable: stepListScrollable(2),
    );
    expect(tester.takeException(), isNull);

    // Step 3 AI 翻译
    await tapNext(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('welcome-translation-enabled')),
      200,
      scrollable: stepListScrollable(3),
    );
    expect(tester.takeException(), isNull);

    // Step 4 ASR 歌词
    await tapNext(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('welcome-asr-lang-auto')),
      200,
      scrollable: stepListScrollable(4),
    );
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });
}
