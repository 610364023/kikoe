import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/services/translation/translation_models.dart';
import 'package:kikoe/services/translation/translation_settings.dart';
import 'package:kikoe/ui/work/script_document_sheet.dart';
import 'package:provider/provider.dart';

import '../helpers/test_app.dart';

/// 假的 Dio adapter：返回台本文档字节，测试过程不联网。
class _BytesAdapter implements HttpClientAdapter {
  _BytesAdapter(this.bytes);

  Uint8List bytes;
  int status = 200;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return ResponseBody.fromBytes(
      bytes,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 假翻译 API（不联网），译文格式为 `译:<原文>`。
class _FakeApi implements TranslationApi {
  int textCalls = 0;
  bool refuse = false;
  final List<String> seenTexts = <String>[];

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async {
    textCalls++;
    seenTexts.add(text);
    if (refuse) return null;
    final trimmed = text.trim();
    return trimmed.isEmpty ? null : '译:$trimmed';
  }

  @override
  Future<List<String>> translateLines(List<String> lines) async => lines;

  @override
  Future<bool> ping() async => !refuse;

  @override
  void dispose() {}
}

Future<TranslationController> _controller([_FakeApi? api]) async {
  final controller = TranslationController(
    settings: TranslationSettings.memory(apiKey: 'sk-test-key'),
    cache: TranslationCache.memory(),
    deepseekApi: api ?? _FakeApi(),
    bingApi: _FakeApi(),
    bilibiliApi: _FakeApi(),
  );
  await controller.initialize();
  return controller;
}

TrackNode _node() => const TrackNode(
  type: 'text',
  hash: '1/2',
  title: '第一章 台本',
  workId: 1,
  mediaDownloadUrl: 'https://api.asmr.one/api/media/1/script.txt',
);

Widget _app(
  TestHarness harness,
  TranslationController controller,
  TrackNode node,
) {
  return ChangeNotifierProvider<TranslationController>.value(
    value: controller,
    child: harness.app(
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              key: const ValueKey<String>('open-script-document'),
              onPressed: () => showScriptDocumentSheet(context, node: node),
              child: const Text('打开台本'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('open-script-document')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() => harness.dispose());

  testWidgets('台本文档：标题与正文显示，不再有副标题行', (tester) async {
    final adapter = _BytesAdapter(
      Uint8List.fromList(utf8.encode('第一幕：雨夜\n台本正文。')),
    );
    harness.api.dio.httpClientAdapter = adapter;
    final controller = await _controller();
    await tester.pumpWidget(_app(harness, controller, _node()));
    await _openSheet(tester);
    await tester.pumpAndSettle();

    expect(adapter.calls, 1);
    expect(find.text('第一章 台本'), findsOneWidget);
    expect(find.textContaining('第一幕：雨夜'), findsOneWidget);
    expect(find.textContaining('台本 / 文本文档'), findsNothing);
    expect(find.textContaining('编码：'), findsNothing);
    expect(find.byType(Scrollbar), findsOneWidget);
    // 编码入口保留（图标 + 当前编码 tooltip）。
    expect(find.byTooltip('文本编码（当前 UTF-8）'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('台本文档：手动翻译整篇并可在译文 / 原文间切换', (tester) async {
    harness.api.dio.httpClientAdapter = _BytesAdapter(
      Uint8List.fromList(utf8.encode('これは日本語の台本です。')),
    );
    final api = _FakeApi();
    final controller = await _controller(api);
    await tester.pumpWidget(_app(harness, controller, _node()));
    await _openSheet(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('これは日本語の台本です。'), findsOneWidget);

    await tester.tap(find.byTooltip('翻译'));
    await tester.pumpAndSettle();
    expect(api.textCalls, 1);
    expect(api.seenTexts.single, 'これは日本語の台本です。');
    expect(find.textContaining('译:これは日本語の台本です。'), findsOneWidget);

    await tester.tap(find.byTooltip('显示原文'));
    await tester.pump();
    expect(find.textContaining('これは日本語の台本です。'), findsOneWidget);
    expect(find.textContaining('译:'), findsNothing);

    await tester.tap(find.byTooltip('显示译文'));
    await tester.pump();
    expect(find.textContaining('译:これは日本語の台本です。'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('台本文档：读取失败显示重试，重试后恢复', (tester) async {
    final adapter = _BytesAdapter(Uint8List.fromList(utf8.encode('重试后的台本。')));
    adapter.status = 500;
    harness.api.dio.httpClientAdapter = adapter;
    final controller = await _controller();
    await tester.pumpWidget(_app(harness, controller, _node()));
    await _openSheet(tester);
    await tester.pumpAndSettle();

    expect(find.textContaining('读取文档失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    adapter.status = 200;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.textContaining('重试后的台本。'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('台本文档：编码菜单可展开并保留全部编码选项', (tester) async {
    harness.api.dio.httpClientAdapter = _BytesAdapter(
      Uint8List.fromList(utf8.encode('台本正文。')),
    );
    final controller = await _controller();
    await tester.pumpWidget(_app(harness, controller, _node()));
    await _openSheet(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('文本编码（当前 UTF-8）'));
    await tester.pumpAndSettle();
    for (final label in const ['自动检测', 'UTF-8', 'GBK', 'Shift-JIS']) {
      expect(find.text(label), findsWidgets);
    }
    controller.dispose();
  });
}
