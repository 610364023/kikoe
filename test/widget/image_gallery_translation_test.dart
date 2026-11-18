import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/services/translation/translation_image.dart';
import 'package:kikoe/services/translation/translation_models.dart';
import 'package:kikoe/services/translation/translation_settings.dart';
import 'package:kikoe/ui/translation/image_translation_panel.dart';
import 'package:kikoe/ui/work/work_image_rail.dart' show showWorkImageGallery;
import 'package:provider/provider.dart';

import '../helpers/test_app.dart';

/// 让图片字节下载立即失败，面板进入错误态即可，不依赖真实图片解码。
class _FailingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '',
      500,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeTranslationApi implements TranslationApi, ImageTranslationApi {
  @override
  Future<String?> translateImage(TranslationImage image) async => '图片译文';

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

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  testWidgets('图片翻译与图片预览并列展示（非弹窗），可收起且图片仍可翻页', (tester) async {
    await setPhoneSurface(tester);
    harness.api.dio.httpClientAdapter = _FailingAdapter();
    final controller = TranslationController(
      settings: TranslationSettings.memory(),
      cache: TranslationCache.memory(),
      bilibiliApi: _FakeTranslationApi(),
    );
    await controller.initialize();
    final images = <TrackNode>[
      const TrackNode(
        type: 'image',
        title: 'a.png',
        mediaStreamUrl: 'https://api.asmr.one/api/media/a.png',
      ),
      const TrackNode(
        type: 'image',
        title: 'b.png',
        mediaStreamUrl: 'https://api.asmr.one/api/media/b.png',
      ),
    ];

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppServices>.value(value: harness.services),
          ChangeNotifierProvider<TranslationController>.value(
            value: controller,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWorkImageGallery(
                  context,
                  images: images,
                  initialIndex: 0,
                ),
                child: const Text('打开图集'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开图集'));
    await pumpFrames(tester, count: 6);
    // 网络图片在测试环境失败由 errorWidget 兜底，忽略图片加载异常。
    tester.takeException();

    expect(find.byType(PageView), findsOneWidget);
    expect(find.byKey(const Key('image-gallery-translate')), findsOneWidget);
    expect(find.byType(ImageTranslationPanel), findsNothing);

    // 打开翻译：图片预览与译文面板同时存在（不是弹窗 / 底部弹层）。
    await tester.tap(find.byKey(const Key('image-gallery-translate')));
    await pumpFrames(tester, count: 4);
    expect(find.byType(ImageTranslationPanel), findsOneWidget);
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    tester.takeException();

    // 收起面板后图片预览仍在。
    await tester.tap(find.byKey(const Key('image-translation-close')));
    await pumpFrames(tester, count: 4);
    expect(find.byType(ImageTranslationPanel), findsNothing);
    expect(find.byType(PageView), findsOneWidget);
    controller.dispose();
  });
}
