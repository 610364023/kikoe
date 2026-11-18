import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/services/translation/translation_image.dart';
import 'package:kikoe/services/translation/translation_models.dart';
import 'package:kikoe/services/translation/translation_settings.dart';
import 'package:kikoe/ui/translation/image_translation_panel.dart';
import 'package:provider/provider.dart';

/// 假哔哩哔哩 API：记录图片翻译调用次数并返回可控译文。
class _FakeBilibiliApi implements TranslationApi, ImageTranslationApi {
  int imageCalls = 0;
  String? imageResult = '你好，世界。';
  TranslationImage? lastImage;

  @override
  Future<String?> translateImage(TranslationImage image) async {
    imageCalls++;
    lastImage = image;
    return imageResult;
  }

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async => '译:$text';

  @override
  Future<List<String>> translateLines(List<String> lines) async => lines;

  @override
  Future<bool> ping() async => true;

  @override
  void dispose() {}
}

Future<TranslationController> _build(
  _FakeBilibiliApi api, {
  Map<TranslationScene, bool>? scenes,
}) async {
  final controller = TranslationController(
    settings: TranslationSettings.memory(scenes: scenes),
    cache: TranslationCache.memory(),
    deepseekApi: _FakeBilibiliApi(),
    bingApi: _FakeBilibiliApi(),
    bilibiliApi: api,
  );
  await controller.initialize();
  return controller;
}

Widget _wrap(TranslationController controller, Widget child) =>
    ChangeNotifierProvider<TranslationController>.value(
      value: controller,
      child: MaterialApp(home: Scaffold(body: child)),
    );

TranslationImage _prepared(Uint8List bytes) =>
    TranslationImage(bytes: bytes, mimeType: 'image/png');

ImageTranslationPanel _sheet({
  required Future<Uint8List> Function() loadImage,
  ImagePrepare? prepareImage,
}) => ImageTranslationPanel(
  loadImage: loadImage,
  prepareImage: prepareImage ?? (bytes) async => _prepared(bytes),
);

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxFrames = 40,
}) async {
  for (var i = 0; i < maxFrames; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (condition()) return;
  }
  fail('等待超时：条件未满足');
}

bool _resultVisible() =>
    find.byKey(const Key('image-translation-result')).evaluate().isNotEmpty;

bool _errorVisible() =>
    find.byKey(const Key('image-translation-error')).evaluate().isNotEmpty;

void main() {
  testWidgets('加载后展示译文；切换模型尺寸后重新翻译', (tester) async {
    final api = _FakeBilibiliApi();
    final controller = await _build(api);
    await tester.pumpWidget(
      _wrap(
        controller,
        _sheet(loadImage: () async => Uint8List.fromList(<int>[1, 2, 3])),
      ),
    );
    await _pumpUntil(tester, _resultVisible);

    final result = tester.widget<SelectableText>(
      find.byKey(const Key('image-translation-result')),
    );
    expect(result.data, '你好，世界。');
    expect(api.imageCalls, 1);
    expect(find.text('图片翻译'), findsOneWidget);
    expect(find.text('译为简体中文'), findsOneWidget);
    expect(find.text('2B 轻量'), findsOneWidget);
    expect(find.text('9B 均衡'), findsOneWidget);
    expect(find.text('35B-A3B 旗舰'), findsOneWidget);
    expect(controller.bilibiliModel, BilibiliModelSize.medium);

    await tester.tap(find.byKey(const Key('image-translation-model-large')));
    await _pumpUntil(tester, () => api.imageCalls == 2 && _resultVisible());
    expect(controller.bilibiliModel, BilibiliModelSize.large);
    expect(api.lastImage?.mimeType, 'image/png');
    controller.dispose();
  });

  testWidgets('图片没有文字时展示提示且不可复制', (tester) async {
    final api = _FakeBilibiliApi()..imageResult = 'NO_TEXT';
    final controller = await _build(api);
    await tester.pumpWidget(
      _wrap(
        controller,
        _sheet(loadImage: () async => Uint8List.fromList(<int>[1, 2, 3])),
      ),
    );
    await _pumpUntil(
      tester,
      () => find
          .byKey(const Key('image-translation-no-text'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text('图片中没有检测到可翻译的文字。'), findsOneWidget);
    expect(find.byKey(const Key('image-translation-result')), findsNothing);
    final copy = tester.widget<TextButton>(
      find.ancestor(
        of: find.text('复制'),
        matching: find.byWidgetPredicate((widget) => widget is TextButton),
      ),
    );
    expect(copy.onPressed, isNull);
    controller.dispose();
  });

  testWidgets('图片场景关闭时展示不可用提示', (tester) async {
    final api = _FakeBilibiliApi();
    final controller = await _build(
      api,
      scenes: {TranslationScene.image: false},
    );
    await tester.pumpWidget(
      _wrap(
        controller,
        _sheet(loadImage: () async => Uint8List.fromList(<int>[1])),
      ),
    );
    await _pumpUntil(tester, () => _errorVisible());
    expect(find.textContaining('图片翻译不可用'), findsOneWidget);
    expect(api.imageCalls, 0);
    controller.dispose();
  });

  testWidgets('读取图片失败展示格式错误，可重试成功', (tester) async {
    final api = _FakeBilibiliApi();
    final controller = await _build(api);
    var fail = true;
    await tester.pumpWidget(
      _wrap(
        controller,
        _sheet(
          loadImage: () async {
            if (fail) throw const FormatException('不支持的图片格式');
            return Uint8List.fromList(<int>[1, 2, 3]);
          },
        ),
      ),
    );
    await _pumpUntil(tester, () => _errorVisible());
    expect(find.text('不支持的图片格式'), findsOneWidget);
    expect(api.imageCalls, 0);

    fail = false;
    await tester.tap(find.text('重新翻译'));
    await _pumpUntil(tester, _resultVisible);
    expect(api.imageCalls, 1);
    controller.dispose();
  });

  testWidgets('复制译文后按钮短暂显示已复制', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') return null;
        return null;
      },
    );
    final api = _FakeBilibiliApi();
    final controller = await _build(api);
    await tester.pumpWidget(
      _wrap(
        controller,
        _sheet(loadImage: () async => Uint8List.fromList(<int>[1])),
      ),
    );
    await _pumpUntil(tester, _resultVisible);
    await tester.tap(find.text('复制'));
    await tester.pump();
    expect(find.text('已复制'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2, milliseconds: 100));
    expect(find.text('复制'), findsOneWidget);
    controller.dispose();
  });
}
