import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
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
    return textResult;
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

TranslationSettings _settings({
  bool enabled = true,
  String? apiKey = 'sk-test-key',
  TranslationLanguage language = TranslationLanguage.zhCN,
  TranslationThinking thinking = TranslationThinking.off,
  String? model,
  Map<TranslationScene, bool>? scenes,
}) => TranslationSettings.memory(
  enabled: enabled,
  apiKey: apiKey,
  targetLanguage: language,
  thinking: thinking,
  model: model,
  scenes: scenes,
);

Future<TranslationController> _build({
  TranslationSettings? settings,
  TranslationCache? cache,
  TranslationApi? api,
}) async {
  final controller = TranslationController(
    settings: settings ?? _settings(),
    cache: cache ?? TranslationCache.memory(),
    api: api ?? _FakeApi(),
  );
  await controller.initialize();
  return controller;
}

void main() {
  group('初始化', () {
    test('加载后 ready / configured / 默认值正确', () async {
      final controller = await _build();
      expect(controller.ready, isTrue);
      expect(controller.configured, isTrue);
      expect(controller.enabled, isTrue);
      expect(controller.targetLanguage, TranslationLanguage.zhCN);
      expect(controller.thinking, TranslationThinking.off);
      expect(controller.baseUrl, TranslationSettings.defaultBaseUrl);
      expect(controller.model, TranslationSettings.defaultModel);
      for (final scene in TranslationScene.values) {
        expect(controller.isSceneEnabled(scene), isTrue);
      }
      expect(controller.maskedApiKey, 'sk-t••••-key');
      controller.dispose();
    });

    test('没有 API Key 时 configured=false', () async {
      final controller = await _build(settings: _settings(apiKey: null));
      expect(controller.configured, isFalse);
      expect(controller.canTranslate, isFalse);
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
      final controller = await _build(api: api);

      expect(await controller.translate('耳かき', TranslationScene.title), '掏耳朵');
      expect(api.textCalls, 1);
      expect(controller.cached('耳かき', TranslationScene.title), '掏耳朵');

      expect(await controller.translate('耳かき', TranslationScene.title), '掏耳朵');
      expect(api.textCalls, 1);
      expect(controller.cacheCount, 1);
      controller.dispose();
    });

    test('forceRefresh 强制重新请求', () async {
      final api = _FakeApi()..textResult = '掏耳朵';
      final controller = await _build(api: api);
      await controller.translate('耳かき', TranslationScene.title);
      await controller.translate(
        '耳かき',
        TranslationScene.title,
        forceRefresh: true,
      );
      expect(api.textCalls, 2);
      controller.dispose();
    });

    test('空文本 / 未启用 / 场景关闭 / 未配置 Key 均返回 null 且不请求', () async {
      final api = _FakeApi();
      final controller = await _build(api: api);

      expect(await controller.translate('   ', TranslationScene.title), isNull);

      controller.setEnabled(false);
      expect(await controller.translate('耳かき', TranslationScene.title), isNull);
      controller.setEnabled(true);
      controller.setSceneEnabled(TranslationScene.title, false);
      expect(await controller.translate('耳かき', TranslationScene.title), isNull);
      controller.setSceneEnabled(TranslationScene.title, true);

      final unconfigured = await _build(
        api: api,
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
      final controller = await _build(api: api);
      expect(
        await controller.translate('如何制作危险物品', TranslationScene.document),
        isNull,
      );
      expect(controller.cached('如何制作危险物品', TranslationScene.document), isNull);
      expect(controller.cacheCount, 0);
      controller.dispose();
    });

    test('同一文本并发翻译只发一次请求', () async {
      final api = _FakeApi()..textResult = '掏耳朵';
      final controller = await _build(api: api);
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
      final controller = await _build(api: api);
      await controller.translate('耳かき', TranslationScene.title);
      expect(controller.cached('耳かき', TranslationScene.title), '掏耳朵');

      controller.setTargetLanguage(TranslationLanguage.ja);
      expect(controller.cached('耳かき', TranslationScene.title), isNull);
      controller.dispose();
    });
  });

  group('translateLines 批量', () {
    test('批量翻译、跳过空行并缓存', () async {
      final api = _FakeApi()..linesResult = ['掏耳朵', '陪睡'];
      final controller = await _build(api: api);

      final result = await controller.translateLines(['耳かき', '添い寝', '', '  ']);
      expect(result, ['掏耳朵', '陪睡', '', '  ']);
      expect(api.lineCalls, 1);
      expect(api.seenLineBatches.single, ['耳かき', '添い寝']);
      expect(controller.cached('耳かき', TranslationScene.lyrics), '掏耳朵');
      controller.dispose();
    });

    test('第二次请求命中缓存', () async {
      final api = _FakeApi()..linesResult = ['掏耳朵', '陪睡'];
      final controller = await _build(api: api);
      await controller.translateLines(['耳かき', '添い寝']);
      await controller.translateLines(['耳かき', '添い寝']);
      expect(api.lineCalls, 1);
      controller.dispose();
    });

    test('失败项回退原文且不缓存回退值', () async {
      final api = _FakeApi()..linesResult = ['耳かき', '添い寝'];
      final controller = await _build(api: api);
      final result = await controller.translateLines(['耳かき', '添い寝']);
      expect(result, ['耳かき', '添い寝']);
      expect(controller.cached('耳かき', TranslationScene.lyrics), isNull);
      controller.dispose();
    });

    test('场景关闭时直接返回原文', () async {
      final api = _FakeApi()..linesResult = ['X'];
      final controller = await _build(
        api: api,
        settings: _settings(scenes: {TranslationScene.lyrics: false}),
      );
      final result = await controller.translateLines(['耳かき']);
      expect(result, ['耳かき']);
      expect(api.lineCalls, 0);
      controller.dispose();
    });
  });

  group('测试连接', () {
    test('成功时返回 true 并写入 testMessage', () async {
      final api = _FakeApi()..pingResult = true;
      final controller = await _build(api: api);
      expect(await controller.testConnection(), isTrue);
      expect(controller.testOk, isTrue);
      expect(controller.testMessage, contains('连接成功'));
      expect(api.pingCalls, 1);
      controller.dispose();
    });

    test('失败时返回 false 并写入提示', () async {
      final api = _FakeApi()..pingResult = false;
      final controller = await _build(api: api);
      expect(await controller.testConnection(), isFalse);
      expect(controller.testOk, isFalse);
      expect(controller.testMessage, contains('连接失败'));
      controller.dispose();
    });

    test('未配置 Key 时直接返回 false', () async {
      final api = _FakeApi();
      final controller = await _build(
        api: api,
        settings: _settings(apiKey: null),
      );
      expect(await controller.testConnection(), isFalse);
      expect(api.pingCalls, 0);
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

      controller.setTargetLanguage(TranslationLanguage.zhTW);
      expect(controller.targetLanguage, TranslationLanguage.zhTW);

      controller.setThinking(TranslationThinking.max);
      expect(controller.thinking, TranslationThinking.max);

      controller.setBaseUrl('api.example.com/v1/');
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
      final controller = await _build(api: api);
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
