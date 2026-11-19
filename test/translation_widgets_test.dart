import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/services/translation/translation_models.dart';
import 'package:kikoe/services/translation/translation_settings.dart';
import 'package:kikoe/ui/translation/document_sheet.dart';
import 'package:kikoe/ui/translation/translated_text.dart';
import 'package:kikoe/ui/translation/translation_settings_section.dart';
import 'package:provider/provider.dart';

/// 假翻译 API（不联网），译文格式为 `译:<原文>`。
class _FakeApi implements TranslationApi {
  int textCalls = 0;
  int lineCalls = 0;
  bool refuse = false;
  final List<String> seenTexts = <String>[];
  final List<List<String>> seenLineBatches = <List<String>>[];

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async {
    textCalls++;
    seenTexts.add(text);
    if (refuse) return null;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    return '译:$trimmed';
  }

  @override
  Future<List<String>> translateLines(List<String> lines) async {
    lineCalls++;
    seenLineBatches.add(List<String>.from(lines));
    return lines
        .map((line) => line.trim().isEmpty ? line : '译:${line.trim()}')
        .toList();
  }

  @override
  Future<bool> ping() async => !refuse;

  @override
  void dispose() {}
}

Future<TranslationController> _controller({
  bool enabled = true,
  String? apiKey = 'sk-test-key',
  bool refuse = false,
  Map<TranslationScene, bool>? scenes,
  Map<TranslationScene, TranslationProvider>? sceneProviders,
  _FakeApi? deepseekApi,
}) async {
  final controller = TranslationController(
    settings: TranslationSettings.memory(
      enabled: enabled,
      apiKey: apiKey,
      scenes: scenes,
      sceneProviders: sceneProviders,
    ),
    cache: TranslationCache.memory(),
    deepseekApi: deepseekApi ?? (_FakeApi()..refuse = refuse),
    bingApi: _FakeApi()..refuse = refuse,
    bilibiliApi: _FakeApi()..refuse = refuse,
  );
  await controller.initialize();
  return controller;
}

Widget _wrap(TranslationController controller, Widget child) =>
    ChangeNotifierProvider<TranslationController>.value(
      value: controller,
      child: MaterialApp(home: Scaffold(body: child)),
    );

Widget _text(String text, {bool showOriginal = false}) => AutoTranslatedText(
  text: text,
  scene: TranslationScene.title,
  showOriginal: showOriginal,
);

void main() {
  group('AutoTranslatedText', () {
    testWidgets('先显示原文，防抖 200ms 后显示译文', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(_wrap(controller, _text('耳かき')));
      expect(find.text('耳かき'), findsOneWidget);

      // 防抖未到，不发请求。
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('耳かき'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(find.text('译:耳かき'), findsOneWidget);
      expect(find.text('耳かき'), findsNothing);
      controller.dispose();
    });

    testWidgets('缓存命中时首帧同步显示译文', (tester) async {
      final controller = await _controller();
      // 预先写入缓存，模拟其他页面已经翻译过。
      await controller.translate('耳かき', TranslationScene.title);

      await tester.pumpWidget(_wrap(controller, _text('耳かき')));
      expect(find.text('译:耳かき'), findsOneWidget);
      controller.dispose();
    });

    testWidgets('已经是目标语言时显示原文且不请求', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(_wrap(controller, _text('这是已经写好的中文标题')));
      expect(find.text('这是已经写好的中文标题'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('这是已经写好的中文标题'), findsOneWidget);
      expect(find.textContaining('译:'), findsNothing);
      controller.dispose();
    });

    testWidgets('showOriginal=true 时原文与译文双行显示', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(controller, _text('耳かき', showOriginal: true)),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('耳かき'), findsOneWidget);
      expect(find.text('译:耳かき'), findsOneWidget);
      controller.dispose();
    });

    testWidgets('总开关关闭时只显示原文', (tester) async {
      final controller = await _controller(enabled: false);
      await tester.pumpWidget(_wrap(controller, _text('耳かき')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('耳かき'), findsOneWidget);
      expect(find.text('译:耳かき'), findsNothing);
      controller.dispose();
    });

    testWidgets('DeepSeek 未配置 Key 且场景为 DeepSeek 时只显示原文', (tester) async {
      final controller = await _controller(apiKey: null);
      await tester.pumpWidget(_wrap(controller, _text('耳かき')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('耳かき'), findsOneWidget);
      expect(find.text('译:耳かき'), findsNothing);
      controller.dispose();
    });

    testWidgets('Bing 场景无 Key 也可翻译', (tester) async {
      final controller = await _controller(
        apiKey: null,
        sceneProviders: {TranslationScene.title: TranslationProvider.bing},
      );
      await tester.pumpWidget(_wrap(controller, _text('耳かき')));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('译:耳かき'), findsOneWidget);
      controller.dispose();
    });

    testWidgets('模型拒答时回退原文，不抛错', (tester) async {
      final controller = await _controller(refuse: true);
      await tester.pumpWidget(_wrap(controller, _text('耳かき')));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('耳かき'), findsOneWidget);
      expect(find.text('译:耳かき'), findsNothing);
      expect(tester.takeException(), isNull);
      controller.dispose();
    });

    testWidgets('Provider 未接入时显示原文，不抛错', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: _text('耳かき'))));
      expect(find.text('耳かき'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('耳かき'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('DocumentTranslationSheet（整篇翻译，不截断）', () {
    testWidgets('整篇一次请求并显示译文', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          DocumentTranslationSheet(
            title: '台本译文',
            loadText: () async => 'だいいちだん\nだいにだん',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('台本译文'), findsOneWidget);
      // 整篇原文作为一次请求提交。
      expect(find.textContaining('译:だいいちだん'), findsOneWidget);
      controller.dispose();
    });

    testWidgets('长文本不截断，完整原文一次提交', (tester) async {
      final api = _FakeApi();
      final controller = await _controller(deepseekApi: api);
      final source = 'あ${'い' * 32000}';
      await tester.pumpWidget(
        _wrap(
          controller,
          DocumentTranslationSheet(title: '台本', loadText: () async => source),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.textCalls, 1);
      expect(api.seenTexts.single, source);
      expect(find.textContaining('文本超过'), findsNothing);
      expect(find.textContaining('仅翻译前'), findsNothing);
      expect(find.textContaining('未翻译'), findsNothing);
      controller.dispose();
    });

    testWidgets('已是目标语言时提示「无需翻译」且不请求', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          DocumentTranslationSheet(
            title: '台本',
            loadText: () async => '这是已经翻译好的中文台本。',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('已是简体中文，无需翻译'), findsWidgets);
      expect(find.textContaining('译:'), findsNothing);
      controller.dispose();
    });

    testWidgets('DeepSeek 未配置 Key 时提示可切换 Bing', (tester) async {
      final controller = await _controller(apiKey: null);
      await tester.pumpWidget(
        _wrap(
          controller,
          DocumentTranslationSheet(
            title: '台本',
            loadText: () async => 'これはテストです',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Bing 免费渠道'), findsOneWidget);
      expect(find.textContaining('これはテストです'), findsOneWidget);
      controller.dispose();
    });

    testWidgets('Bing 渠道整段翻译', (tester) async {
      final controller = await _controller(
        apiKey: null,
        sceneProviders: {TranslationScene.document: TranslationProvider.bing},
      );
      await tester.pumpWidget(
        _wrap(
          controller,
          DocumentTranslationSheet(
            title: '台本',
            loadText: () async => 'これはテストです',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('译:これはテストです'), findsOneWidget);
      controller.dispose();
    });
  });

  group('TranslationSettingsSection', () {
    testWidgets('渲染场景渠道/总开关/Bing 说明并可切换', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          ListView(children: const [TranslationSettingsSection()]),
        ),
      );
      expect(find.text('启用 AI 翻译'), findsOneWidget);
      expect(find.text('目标语言'), findsOneWidget);
      expect(find.text('思考等级'), findsOneWidget);
      expect(find.text('LLM Endpoint'), findsOneWidget);
      expect(find.text('LLM API Key'), findsOneWidget);
      expect(find.text('Bing 免费通道'), findsOneWidget);
      expect(find.text('Index 免费通道'), findsOneWidget);
      expect(find.text('模型尺寸'), findsOneWidget);
      expect(find.text('测试连接'), findsOneWidget);
      // 紧凑布局：不再显示逐项灰色说明文字。
      expect(find.textContaining('已是目标语言的文本自动跳过'), findsNothing);
      expect(find.textContaining('仅 LLM 渠道'), findsNothing);
      // 渠道名统一显示 LLM（不再出现 DeepSeek 用户可见文案）。
      expect(find.textContaining('DeepSeek'), findsNothing);
      for (final scene in TranslationScene.values) {
        expect(find.text(scene.label), findsOneWidget);
      }
      // 每个翻译场景各有一个渠道下拉（第六轮新增 playlistTrack）。
      expect(
        find.byType(DropdownButton<TranslationProvider>),
        findsNWidgets(TranslationScene.values.length),
      );

      // 切换总开关。
      expect(controller.enabled, isTrue);
      await tester.tap(find.widgetWithText(SwitchListTile, '启用 AI 翻译'));
      await tester.pumpAndSettle();
      expect(controller.enabled, isFalse);

      // 把第一个场景（标题）切到 Bing。
      await tester.tap(find.byType(DropdownButton<TranslationProvider>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bing').last);
      await tester.pumpAndSettle();
      expect(
        controller.providerFor(TranslationScene.title),
        TranslationProvider.bing,
      );
      controller.dispose();
    });

    testWidgets('Index 模型尺寸可切换，图片场景仅支持 B站 渠道', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          ListView(children: const [TranslationSettingsSection()]),
        ),
      );
      expect(controller.bilibiliModel, BilibiliModelSize.medium);
      final smallChip = find.byKey(
        const Key('translation-bilibili-model-small'),
      );
      await tester.ensureVisible(smallChip);
      await tester.pumpAndSettle();
      await tester.tap(smallChip);
      await tester.pumpAndSettle();
      expect(controller.bilibiliModel, BilibiliModelSize.small);

      final imageTile = find.widgetWithText(ListTile, '图片翻译');
      await tester.ensureVisible(imageTile);
      await tester.pumpAndSettle();
      // 场景的灰色说明文字已移除：只保留场景名 + 行尾渠道选择。
      expect(find.text('作品图片中的文字（视觉翻译，需视觉渠道）'), findsNothing);
      final dropdown = find.descendant(
        of: imageTile,
        matching: find.byType(DropdownButton<TranslationProvider>),
      );
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      // 图片场景下拉只有 Index 一项（当前值 + 菜单项）。
      expect(find.text('Index'), findsNWidgets(2));
      await tester.tap(find.text('Index').last);
      await tester.pumpAndSettle();
      expect(
        controller.providerFor(TranslationScene.image),
        TranslationProvider.bilibili,
      );
      controller.dispose();
    });

    testWidgets('思考等级为文本框：默认 none，可自由填写并保存', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          ListView(children: const [TranslationSettingsSection()]),
        ),
      );
      final field = find.byKey(const Key('translation-thinking-field'));
      expect(field, findsOneWidget);
      expect((tester.widget<TextField>(field).controller?.text), 'none');

      await tester.enterText(field, 'medium');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(controller.thinking, 'medium');

      // 留空提交回退默认 none。
      await tester.enterText(field, '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(controller.thinking, 'none');
      controller.dispose();
    });

    testWidgets('LLM Endpoint 弹窗可填写任意兼容地址并归一化', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          ListView(children: const [TranslationSettingsSection()]),
        ),
      );
      await tester.ensureVisible(find.widgetWithText(TextButton, '编辑'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '编辑'));
      await tester.pumpAndSettle();
      expect(find.text('LLM Endpoint'), findsWidgets);
      expect(find.textContaining('OpenAI Chat Completions'), findsWidgets);

      final dialogField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(
        dialogField,
        'https://llm.example.com/v1/chat/completions',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(controller.baseUrl, 'https://llm.example.com/v1');
      // 让 SnackBar 的 2s 计时器走完，避免用例结束时有挂起定时器。
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      controller.dispose();
    });

    testWidgets('Endpoint 校验：非法地址拒绝保存', (tester) async {
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          ListView(children: const [TranslationSettingsSection()]),
        ),
      );
      await tester.ensureVisible(find.widgetWithText(TextButton, '编辑'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '编辑'));
      await tester.pumpAndSettle();
      final dialogField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogField, 'not a url');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('请输入 http'), findsOneWidget);
      expect(controller.baseUrl, TranslationSettings.defaultBaseUrl);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      controller.dispose();
    });

    testWidgets('Provider 未接入时降级提示，不抛错', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TranslationSettingsSection())),
      );
      expect(find.text('翻译服务'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏 360dp 下紧凑布局无溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = await _controller();
      await tester.pumpWidget(
        _wrap(
          controller,
          ListView(children: const [TranslationSettingsSection()]),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      controller.dispose();
    });
  });
}
