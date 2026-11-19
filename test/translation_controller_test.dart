import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/services/translation/translation_image.dart';
import 'package:kikoe/services/translation/translation_models.dart';
import 'package:kikoe/services/translation/translation_settings.dart';

/// 假翻译 API（不联网），可控制返回值与调用次数。
class _FakeApi implements TranslationApi {
  int textCalls = 0;
  int lineCalls = 0;
  int pingCalls = 0;
  String? textResult = '译文';
  List<String>? linesResult;
  bool pingResult = true;
  bool disposed = false;
  final List<String> seenTexts = <String>[];
  final List<List<String>> seenLineBatches = <List<String>>[];

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async {
    textCalls++;
    seenTexts.add(text);
    return textResult ?? text;
  }

  @override
  Future<List<String>> translateLines(List<String> lines) async {
    lineCalls++;
    seenLineBatches.add(List<String>.from(lines));
    return linesResult ?? List<String>.from(lines);
  }

  @override
  Future<bool> ping() async {
    pingCalls++;
    return pingResult;
  }

  @override
  void dispose() {
    disposed = true;
  }
}

/// 假哔哩哔哩 API：同时支持文本与图片翻译。
class _FakeBilibiliApi extends _FakeApi implements ImageTranslationApi {
  int imageCalls = 0;
  String? imageResult = '图片译文';
  TranslationImage? lastImage;

  @override
  Future<String?> translateImage(TranslationImage image) async {
    imageCalls++;
    lastImage = image;
    return imageResult;
  }
}

/// 假「整段字幕翻译」API：记录整段调用参数，可注入映射函数 / 异常。
class _FakeWholeApi extends _FakeApi implements WholeSegmentTranslationApi {
  int wholeCalls = 0;
  bool throwOnWhole = false;
  final List<List<String>> seenWholeBatches = <List<String>>[];
  List<String> Function(List<String> lines)? wholeMapper;

  @override
  Future<List<String>> translateWholeLines(List<String> lines) async {
    wholeCalls++;
    seenWholeBatches.add(List<String>.from(lines));
    if (throwOnWhole) throw StateError('whole segment failed');
    final mapper = wholeMapper;
    if (mapper != null) return mapper(List<String>.from(lines));
    return List<String>.from(lines);
  }
}

TranslationImage _image([List<int> bytes = const [1, 2, 3]]) =>
    TranslationImage(bytes: Uint8List.fromList(bytes), mimeType: 'image/png');

TranslationSettings _settings({
  bool enabled = true,
  String? apiKey = 'sk-test-key',
  TranslationLanguage language = TranslationLanguage.zhCN,
  String thinking = 'none',
  String? model,
  BilibiliModelSize? bilibiliModel,
  Map<TranslationScene, bool>? scenes,
  Map<TranslationScene, TranslationProvider>? sceneProviders,
}) => TranslationSettings.memory(
  enabled: enabled,
  apiKey: apiKey,
  targetLanguage: language,
  thinking: thinking,
  model: model,
  bilibiliModel: bilibiliModel,
  scenes: scenes,
  sceneProviders: sceneProviders,
);

Future<TranslationController> _build({
  TranslationSettings? settings,
  TranslationCache? cache,
  TranslationApi? deepseekApi,
  TranslationApi? bingApi,
  TranslationApi? bilibiliApi,
}) async {
  final controller = TranslationController(
    settings: settings ?? _settings(),
    cache: cache ?? TranslationCache.memory(),
    deepseekApi: deepseekApi ?? _FakeApi(),
    // 默认也给 fake Bing / 哔哩哔哩，避免测试意外走真实网络。
    bingApi: bingApi ?? _FakeApi(),
    bilibiliApi: bilibiliApi ?? _FakeApi(),
  );
  await controller.initialize();
  return controller;
}

void main() {
  group('初始化', () {
    test('加载后 ready / 默认值与渠道正确', () async {
      final controller = await _build();
      expect(controller.ready, isTrue);
      expect(controller.configured, isTrue);
      expect(controller.enabled, isTrue);
      expect(controller.targetLanguage, TranslationLanguage.zhCN);
      expect(controller.thinking, 'none');
      expect(controller.baseUrl, TranslationSettings.defaultBaseUrl);
      expect(controller.model, TranslationSettings.defaultModel);
      for (final scene in TranslationScene.values) {
        expect(controller.isSceneEnabled(scene), isTrue);
        // 文本场景默认 LLM；图片翻译默认哔哩哔哩免费视觉渠道。
        expect(
          controller.providerFor(scene),
          scene == TranslationScene.image
              ? TranslationProvider.bilibili
              : TranslationProvider.deepseek,
        );
      }
      expect(controller.bilibiliModel, BilibiliModelSize.medium);
      expect(controller.imageTranslationAvailable, isTrue);
      expect(controller.maskedApiKey, 'sk-t••••-key');
      controller.dispose();
    });

    test('没有 API Key 时 DeepSeek 不可用，但 Bing / 哔哩哔哩场景仍可用', () async {
      final controller = await _build(
        settings: _settings(
          apiKey: null,
          sceneProviders: {TranslationScene.lyrics: TranslationProvider.bing},
        ),
      );
      expect(controller.configured, isFalse);
      expect(controller.isSceneAvailable(TranslationScene.title), isFalse);
      expect(controller.isSceneAvailable(TranslationScene.lyrics), isTrue);
      expect(controller.isSceneAvailable(TranslationScene.image), isTrue);
      expect(controller.hasAvailableChannel, isTrue);
      expect(controller.canTranslate, isTrue);
      controller.dispose();
    });

    test('initialize 幂等，可重复调用', () async {
      final controller = await _build();
      await controller.initialize();
      await controller.initialize();
      expect(controller.ready, isTrue);
      controller.dispose();
    });
  });

  group('translate 单段', () {
    test('成功翻译并写入缓存，第二次命中缓存不再请求', () async {
      final api = _FakeApi()..textResult = '掏耳朵';
      final controller = await _build(deepseekApi: api);

      expect(await controller.translate('耳かき', TranslationScene.title), '掏耳朵');
      expect(api.textCalls, 1);
      expect(controller.cached('耳かき', TranslationScene.title), '掏耳朵');

      expect(await controller.translate('耳かき', TranslationScene.title), '掏耳朵');
      expect(api.textCalls, 1);
      expect(controller.cacheCount, 1);
      controller.dispose();
    });

    test('已是目标语言时跳过请求并返回 null', () async {
      final api = _FakeApi();
      final controller = await _build(deepseekApi: api);
      // 中文目标 + 已是中文文本。
      expect(
        await controller.translate('这是已经写好的中文台本', TranslationScene.document),
        isNull,
      );
      expect(api.textCalls, 0);
      expect(controller.cacheCount, 0);
      controller.dispose();
    });

    test('目标英文时日文不会被认为已是英文', () async {
      final api = _FakeApi()..textResult = 'Hello';
      final controller = await _build(
        settings: _settings(language: TranslationLanguage.en),
        deepseekApi: api,
      );
      expect(
        await controller.translate('こんにちは', TranslationScene.title),
        'Hello',
      );
      expect(api.textCalls, 1);
      controller.dispose();
    });

    test('forceRefresh 强制重新请求', () async {
      final api = _FakeApi()..textResult = '掏耳朵';
      final controller = await _build(deepseekApi: api);
      await controller.translate('耳かき', TranslationScene.title);
      await controller.translate(
        '耳かき',
        TranslationScene.title,
        forceRefresh: true,
      );
      expect(api.textCalls, 2);
      controller.dispose();
    });

    test('空文本 / 未启用 / 场景关闭 / DeepSeek 未配置 Key 均返回 null 且不请求', () async {
      final api = _FakeApi();
      final controller = await _build(deepseekApi: api);

      expect(await controller.translate('   ', TranslationScene.title), isNull);

      controller.setEnabled(false);
      expect(await controller.translate('耳かき', TranslationScene.title), isNull);
      controller.setEnabled(true);
      controller.setSceneEnabled(TranslationScene.title, false);
      expect(await controller.translate('耳かき', TranslationScene.title), isNull);
      controller.setSceneEnabled(TranslationScene.title, true);

      final unconfigured = await _build(
        deepseekApi: api,
        settings: _settings(apiKey: null),
      );
      expect(
        await unconfigured.translate('耳かき', TranslationScene.title),
        isNull,
      );
      expect(api.textCalls, 0);
      controller.dispose();
      unconfigured.dispose();
    });

    test('模型拒答（返回 null）时回退 null 且不写缓存', () async {
      final api = _FakeApi()..textResult = null;
      final controller = await _build(deepseekApi: api);
      expect(
        await controller.translate('危険物の作り方', TranslationScene.document),
        isNull,
      );
      expect(controller.cached('危険物の作り方', TranslationScene.document), isNull);
      expect(controller.cacheCount, 0);
      controller.dispose();
    });

    test('同一文本并发翻译只发一次请求', () async {
      final api = _FakeApi()..textResult = '掏耳朵';
      final controller = await _build(deepseekApi: api);
      final results = await Future.wait([
        controller.translate('耳かき', TranslationScene.title),
        controller.translate('耳かき', TranslationScene.title),
      ]);
      expect(results, ['掏耳朵', '掏耳朵']);
      expect(api.textCalls, 1);
      controller.dispose();
    });

    test('切换目标语言后缓存 key 不同', () async {
      final api = _FakeApi()..textResult = '掏耳朵';
      final controller = await _build(deepseekApi: api);
      await controller.translate('耳かき', TranslationScene.title);
      expect(controller.cached('耳かき', TranslationScene.title), '掏耳朵');

      controller.setTargetLanguage(TranslationLanguage.ja);
      expect(controller.cached('耳かき', TranslationScene.title), isNull);
      controller.dispose();
    });
  });

  group('场景渠道路由', () {
    test('场景切到 Bing 后使用 Bing 客户端，DeepSeek 不请求', () async {
      final deepseek = _FakeApi()..textResult = 'DeepSeek译文';
      final bing = _FakeApi()..textResult = 'Bing译文';
      final controller = await _build(
        deepseekApi: deepseek,
        bingApi: bing,
        settings: _settings(
          sceneProviders: {TranslationScene.title: TranslationProvider.bing},
        ),
      );
      expect(
        controller.providerFor(TranslationScene.title),
        TranslationProvider.bing,
      );
      expect(
        await controller.translate('耳かき', TranslationScene.title),
        'Bing译文',
      );
      expect(bing.textCalls, 1);
      expect(deepseek.textCalls, 0);
      controller.dispose();
    });

    test('setSceneProvider 切换后生效并可持久化到设置', () async {
      final settings = _settings();
      final deepseek = _FakeApi()..textResult = 'DS';
      final bing = _FakeApi()..textResult = 'Bing';
      final controller = await _build(
        settings: settings,
        deepseekApi: deepseek,
        bingApi: bing,
      );
      controller.setSceneProvider(
        TranslationScene.fileName,
        TranslationProvider.bing,
      );
      expect(
        controller.providerFor(TranslationScene.fileName),
        TranslationProvider.bing,
      );
      expect(
        settings.providerFor(TranslationScene.fileName),
        TranslationProvider.bing,
      );
      expect(
        await controller.translate('トラック01.mp3', TranslationScene.fileName),
        'Bing',
      );
      expect(bing.textCalls, 1);
      expect(deepseek.textCalls, 0);
      controller.dispose();
    });
  });

  group('translateLines 批量（lyrics 渠道）', () {
    test('批量翻译、跳过空行并缓存', () async {
      final api = _FakeApi()..linesResult = ['掏耳朵', '陪睡'];
      final controller = await _build(deepseekApi: api);

      final result = await controller.translateLines(['耳かき', '添い寝', '', '  ']);
      expect(result, ['掏耳朵', '陪睡', '', '  ']);
      expect(api.lineCalls, 1);
      expect(api.seenLineBatches.single, ['耳かき', '添い寝']);
      expect(controller.cached('耳かき', TranslationScene.lyrics), '掏耳朵');
      controller.dispose();
    });

    test('已经是目标语言的行不参与请求', () async {
      final api = _FakeApi()..linesResult = ['訳文'];
      final controller = await _build(deepseekApi: api);
      final result = await controller.translateLines(['这是中文行', 'こんにちは']);
      expect(result[0], '这是中文行');
      expect(result[1], '訳文');
      expect(api.seenLineBatches.single, ['こんにちは']);
      controller.dispose();
    });

    test('第二次请求命中缓存', () async {
      final api = _FakeApi()..linesResult = ['掏耳朵', '陪睡'];
      final controller = await _build(deepseekApi: api);
      await controller.translateLines(['耳かき', '添い寝']);
      await controller.translateLines(['耳かき', '添い寝']);
      expect(api.lineCalls, 1);
      controller.dispose();
    });

    test('失败项回退原文且不缓存回退值', () async {
      final api = _FakeApi()..linesResult = ['耳かき', '添い寝'];
      final controller = await _build(deepseekApi: api);
      final result = await controller.translateLines(['耳かき', '添い寝']);
      expect(result, ['耳かき', '添い寝']);
      expect(controller.cached('耳かき', TranslationScene.lyrics), isNull);
      controller.dispose();
    });

    test('场景关闭时直接返回原文', () async {
      final api = _FakeApi()..linesResult = ['X'];
      final controller = await _build(
        deepseekApi: api,
        settings: _settings(scenes: {TranslationScene.lyrics: false}),
      );
      final result = await controller.translateLines(['耳かき']);
      expect(result, ['耳かき']);
      expect(api.lineCalls, 0);
      controller.dispose();
    });

    test('lyrics 场景切到 Bing 时使用 Bing 批量接口', () async {
      final deepseek = _FakeApi();
      final bing = _FakeApi()..linesResult = ['Bing译文'];
      final controller = await _build(
        deepseekApi: deepseek,
        bingApi: bing,
        settings: _settings(
          sceneProviders: {TranslationScene.lyrics: TranslationProvider.bing},
        ),
      );
      final result = await controller.translateLines(['こんにちは']);
      expect(result, ['Bing译文']);
      expect(bing.lineCalls, 1);
      expect(deepseek.lineCalls, 0);
      controller.dispose();
    });

    test('translateLyricLines 在渠道不支持整段时与 translateLines 等价（预热用）', () async {
      final api = _FakeApi()..linesResult = ['掏耳朵', '陪睡'];
      final controller = await _build(deepseekApi: api);
      final result = await controller.translateLyricLines(['耳かき', '添い寝']);
      expect(result, ['掏耳朵', '陪睡']);
      expect(controller.cached('耳かき', TranslationScene.lyrics), '掏耳朵');
      controller.dispose();
    });
  });

  group('translateLyricLines 整段（ASR 字幕）', () {
    test('>20 行一次性整段请求：跳过空行/目标语言行，按原下标回填并写缓存', () async {
      final api = _FakeWholeApi()
        ..textResult = '旧译文'
        ..wholeMapper = (texts) => [for (final text in texts) '译:$text'];
      final controller = await _build(deepseekApi: api);
      // 预置一条逐行缓存：整段调用不能因命中缓存就跳过该行，否则上下文不完整。
      await controller.translate('テスト1', TranslationScene.lyrics);
      expect(controller.cached('テスト1', TranslationScene.lyrics), '旧译文');

      final lines = <String>['', '这是中文行'];
      for (var i = 1; i <= 25; i++) {
        lines.add('テスト$i');
      }
      final result = await controller.translateLyricLines(lines);

      // 25 行待译文本只发一次整段请求（含已缓存行），不走逐行/分批接口。
      expect(api.wholeCalls, 1);
      expect(api.lineCalls, 0);
      expect(api.seenWholeBatches.single.length, 25);
      expect(api.seenWholeBatches.single.first, 'テスト1');
      expect(api.seenWholeBatches.single.last, 'テスト25');

      // 空行 / 已是目标语言行保留原文，其余按原始下标回填。
      expect(result.length, lines.length);
      expect(result[0], '');
      expect(result[1], '这是中文行');
      expect(result[2], '译:テスト1');
      expect(result[26], '译:テスト25');
      expect(result, <String>[
        '',
        '这是中文行',
        for (var i = 1; i <= 25; i++) '译:テスト$i',
      ]);

      // 发生变化的译文写入逐行缓存（旧缓存被整段新结果覆盖）。
      expect(controller.cached('テスト1', TranslationScene.lyrics), '译:テスト1');
      expect(controller.cached('テスト25', TranslationScene.lyrics), '译:テスト25');
      expect(controller.cached('这是中文行', TranslationScene.lyrics), isNull);
      controller.dispose();
    });

    test('整段结果仍是原文（逐行兜底失败）时返回原始行且不写缓存', () async {
      final api = _FakeWholeApi();
      final controller = await _build(deepseekApi: api);
      final lines = <String>['テスト1', ' テスト2 ', '', '这是中文行'];
      final result = await controller.translateLyricLines(lines);

      expect(api.wholeCalls, 1);
      // 空行不作为空串发给模型；文本使用 trim 后内容。
      expect(api.seenWholeBatches.single, <String>['テスト1', 'テスト2']);
      expect(result, lines);
      expect(controller.cacheCount, 0);
      controller.dispose();
    });

    test('渠道未实现整段接口时回退原有 translateLines 行为', () async {
      final api = _FakeApi()
        ..linesResult = [for (var i = 1; i <= 25; i++) '译$i'];
      final controller = await _build(deepseekApi: api);
      final lines = <String>[for (var i = 1; i <= 25; i++) 'テスト$i'];
      final result = await controller.translateLyricLines(lines);

      // 回退路径仍由 translateLines 统一收集待译行（真实客户端内部再分批）。
      expect(api.lineCalls, 1);
      expect(api.seenLineBatches.single.length, 25);
      expect(result, <String>[for (var i = 1; i <= 25; i++) '译$i']);
      expect(controller.cached('テスト1', TranslationScene.lyrics), '译1');
      controller.dispose();
    });

    test('整段调用异常时回退 translateLines，不向 UI 抛错', () async {
      final api = _FakeWholeApi()
        ..throwOnWhole = true
        ..linesResult = ['译1', '译2'];
      final controller = await _build(deepseekApi: api);
      final result = await controller.translateLyricLines(['テスト1', 'テスト2']);

      expect(api.wholeCalls, 1);
      expect(api.lineCalls, 1);
      expect(result, ['译1', '译2']);
      controller.dispose();
    });
  });

  group('测试连接（三渠道）', () {
    test('LLM、Bing 与哔哩哔哩都成功时返回 true，消息包含三行', () async {
      final deepseek = _FakeApi()..pingResult = true;
      final bing = _FakeApi()..pingResult = true;
      final bilibili = _FakeApi()..pingResult = true;
      final controller = await _build(
        deepseekApi: deepseek,
        bingApi: bing,
        bilibiliApi: bilibili,
      );
      expect(await controller.testConnection(), isTrue);
      expect(controller.testOk, isTrue);
      expect(controller.testMessage, contains('LLM 连接成功'));
      expect(controller.testMessage, contains('Bing 免费通道正常'));
      expect(controller.testMessage, contains('Index 免费通道正常'));
      expect(deepseek.pingCalls, 1);
      expect(bing.pingCalls, 1);
      expect(bilibili.pingCalls, 1);
      controller.dispose();
    });

    test('任一渠道失败时返回 false', () async {
      final deepseek = _FakeApi()..pingResult = false;
      final bing = _FakeApi()..pingResult = true;
      final bilibili = _FakeApi()..pingResult = true;
      final controller = await _build(
        deepseekApi: deepseek,
        bingApi: bing,
        bilibiliApi: bilibili,
      );
      expect(await controller.testConnection(), isFalse);
      expect(controller.testMessage, contains('LLM 连接失败'));
      expect(controller.testMessage, contains('Bing 免费通道正常'));
      expect(controller.testMessage, contains('Index 免费通道正常'));
      controller.dispose();
    });

    test('哔哩哔哩失败也计入失败', () async {
      final bilibili = _FakeApi()..pingResult = false;
      final controller = await _build(bilibiliApi: bilibili);
      expect(await controller.testConnection(), isFalse);
      expect(controller.testMessage, contains('Index 免费通道连接失败'));
      controller.dispose();
    });

    test('未配置 Key 时只测 Bing 与哔哩哔哩，仍可返回 true', () async {
      final deepseek = _FakeApi();
      final bing = _FakeApi()..pingResult = true;
      final bilibili = _FakeApi()..pingResult = true;
      final controller = await _build(
        settings: _settings(apiKey: null),
        deepseekApi: deepseek,
        bingApi: bing,
        bilibiliApi: bilibili,
      );
      expect(await controller.testConnection(), isTrue);
      expect(controller.testMessage, contains('LLM 未配置 API Key'));
      expect(deepseek.pingCalls, 0);
      expect(bing.pingCalls, 1);
      expect(bilibili.pingCalls, 1);
      controller.dispose();
    });
  });

  group('哔哩哔哩渠道与图片翻译', () {
    test('场景切到哔哩哔哩后使用该客户端，DeepSeek 不请求', () async {
      final deepseek = _FakeApi()..textResult = 'DS译文';
      final bilibili = _FakeApi()..textResult = 'B站译文';
      final controller = await _build(
        deepseekApi: deepseek,
        bilibiliApi: bilibili,
        settings: _settings(
          sceneProviders: {
            TranslationScene.title: TranslationProvider.bilibili,
          },
        ),
      );
      expect(await controller.translate('耳かき', TranslationScene.title), 'B站译文');
      expect(bilibili.textCalls, 1);
      expect(deepseek.textCalls, 0);
      controller.dispose();
    });

    test('切换模型尺寸后缓存 key 变化并重新请求', () async {
      final bilibili = _FakeApi()..textResult = 'B站译文';
      final controller = await _build(
        bilibiliApi: bilibili,
        settings: _settings(
          sceneProviders: {
            TranslationScene.title: TranslationProvider.bilibili,
          },
        ),
      );
      expect(controller.bilibiliModel, BilibiliModelSize.medium);
      await controller.translate('耳かき', TranslationScene.title);
      expect(controller.cached('耳かき', TranslationScene.title), 'B站译文');

      controller.setBilibiliModel(BilibiliModelSize.small);
      expect(controller.bilibiliModel, BilibiliModelSize.small);
      expect(controller.cached('耳かき', TranslationScene.title), isNull);
      await controller.translate('耳かき', TranslationScene.title);
      expect(bilibili.textCalls, 2);
      controller.dispose();
    });

    test('translateImage 首次请求后可命中缓存，forceRefresh 重新请求', () async {
      final bilibili = _FakeBilibiliApi();
      final controller = await _build(bilibiliApi: bilibili);
      expect(await controller.translateImage(_image()), '图片译文');
      expect(bilibili.imageCalls, 1);
      expect(bilibili.lastImage?.mimeType, 'image/png');

      expect(await controller.translateImage(_image()), '图片译文');
      expect(bilibili.imageCalls, 1);

      expect(
        await controller.translateImage(_image(), forceRefresh: true),
        '图片译文',
      );
      expect(bilibili.imageCalls, 2);
      controller.dispose();
    });

    test('图片场景关闭或渠道不支持时返回 null', () async {
      final disabled = await _build(
        bilibiliApi: _FakeBilibiliApi(),
        settings: _settings(scenes: {TranslationScene.image: false}),
      );
      expect(await disabled.translateImage(_image()), isNull);
      disabled.dispose();

      final unsupported = await _build(
        settings: _settings(
          sceneProviders: {TranslationScene.image: TranslationProvider.bing},
        ),
      );
      expect(await unsupported.translateImage(_image()), isNull);
      unsupported.dispose();
    });

    test('setBilibiliModel 写入设置且相同值不重复通知', () async {
      final settings = _settings();
      final controller = await _build(settings: settings);
      controller.setBilibiliModel(BilibiliModelSize.large);
      expect(controller.bilibiliModel, BilibiliModelSize.large);
      expect(settings.bilibiliModel, BilibiliModelSize.large);
      // 相同值直接返回（不触发客户端重建 / 通知）。
      controller.setBilibiliModel(BilibiliModelSize.large);
      expect(controller.bilibiliModel, BilibiliModelSize.large);
      controller.dispose();
    });
  });

  group('设置项与缓存管理', () {
    test('setter 更新并持久化到设置对象', () async {
      final settings = _settings();
      final controller = await _build(settings: settings);

      controller.setEnabled(false);
      expect(controller.enabled, isFalse);
      controller.setEnabled(true);

      controller.setSceneEnabled(TranslationScene.lyrics, false);
      expect(controller.isSceneEnabled(TranslationScene.lyrics), isFalse);

      controller.setSceneProvider(
        TranslationScene.lyrics,
        TranslationProvider.bing,
      );
      expect(
        controller.providerFor(TranslationScene.lyrics),
        TranslationProvider.bing,
      );

      controller.setTargetLanguage(TranslationLanguage.zhTW);
      expect(controller.targetLanguage, TranslationLanguage.zhTW);

      // 思考等级是自由文本，读写原样保留（旧配置 none/low/high/max 也兼容）。
      controller.setThinking('max');
      expect(controller.thinking, 'max');
      controller.setThinking('medium');
      expect(controller.thinking, 'medium');

      controller.setBaseUrl('api.example.com/v1/');
      expect(controller.baseUrl, 'https://api.example.com/v1');
      // 用户填写完整 chat completions 端点时归一化为 Base URL，避免重复拼接。
      controller.setBaseUrl('https://api.example.com/v1/chat/completions');
      expect(controller.baseUrl, 'https://api.example.com/v1');

      controller.setModel('deepseek-v4-pro');
      expect(controller.model, 'deepseek-v4-pro');

      await controller.setApiKey('sk-new-key-123456');
      expect(controller.configured, isTrue);

      await controller.clearApiKey();
      expect(controller.configured, isFalse);
      expect(controller.maskedApiKey, '未设置');
      controller.dispose();
    });

    test('clearCache 清空缓存', () async {
      final api = _FakeApi()..textResult = '掏耳朵';
      final controller = await _build(deepseekApi: api);
      await controller.translate('耳かき', TranslationScene.title);
      expect(controller.cacheCount, 1);
      await controller.clearCache();
      expect(controller.cacheCount, 0);
      expect(controller.cached('耳かき', TranslationScene.title), isNull);
      controller.dispose();
    });

    test('dispose 后 translate 返回 null 不抛错', () async {
      final controller = await _build();
      controller.dispose();
      expect(await controller.translate('耳かき', TranslationScene.title), isNull);
    });
  });
}
