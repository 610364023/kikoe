import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_bing_client.dart';
import 'package:kikoe/services/translation/translation_models.dart';

/// 用假的 Dio adapter 模拟 Bing Edge 翻译网关，测试过程不联网。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  int get callCount => requests.length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioWith(_FakeAdapter adapter) {
  final dio = Dio(
    BaseOptions(
      validateStatus: (status) => status != null && status < 600,
      responseType: ResponseType.json,
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
    ),
  );
  dio.httpClientAdapter = adapter;
  return dio;
}

ResponseBody _json(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

/// 构造 Bing 响应：单条时服务端返回对象，多条时返回数组。
String _bingResponse(List<String> translations) {
  final items = [
    for (final text in translations)
      {
        'detectedLanguage': {'language': 'ja', 'score': 1.0},
        'translations': [
          {'text': text, 'to': 'zh-Hans'},
        ],
      },
  ];
  final payload = items.length == 1 ? items.first : items;
  return jsonEncode(payload);
}

BingTranslationClient _client(
  _FakeAdapter adapter, {
  TranslationLanguage language = TranslationLanguage.zhCN,
}) => BingTranslationClient(targetLanguage: language, dio: _dioWith(adapter));

List<String> _requestTexts(RequestOptions options) =>
    (jsonDecode(options.data as String) as List).cast<String>();

void main() {
  group('端点与语言码', () {
    test('endpointFor 使用 bingCode 且 from 为空', () {
      expect(
        BingTranslationClient.endpointFor(
          'https://edge.microsoft.com',
          TranslationLanguage.zhCN,
        ),
        'https://edge.microsoft.com/translate/translatetext'
        '?from=&to=zh-Hans&isEnterpriseClient=false',
      );
      expect(
        BingTranslationClient.endpointFor(
          'edge.microsoft.com/',
          TranslationLanguage.zhTW,
        ),
        contains('to=zh-Hant'),
      );
      expect(
        BingTranslationClient.endpointFor(
          'https://edge.microsoft.com',
          TranslationLanguage.en,
        ),
        contains('to=en'),
      );
      expect(
        BingTranslationClient.endpointFor(
          'https://edge.microsoft.com',
          TranslationLanguage.ja,
        ),
        contains('to=ja'),
      );
    });

    test('Base URL 兼容已填完整端点 / 末尾斜杠', () {
      expect(
        BingTranslationClient.endpointFor(
          'https://edge.microsoft.com/translate/translatetext?x=1',
          TranslationLanguage.zhCN,
        ),
        startsWith('https://edge.microsoft.com/translate/translatetext?from='),
      );
    });
  });

  group('parseTranslations', () {
    test('数组响应', () {
      final parsed = BingTranslationClient.parseTranslations(
        _bingResponse(['你好', '早上好']),
        2,
      );
      expect(parsed, ['你好', '早上好']);
    });

    test('单条对象响应', () {
      final parsed = BingTranslationClient.parseTranslations(
        _bingResponse(['你好']),
        1,
      );
      expect(parsed, ['你好']);
    });

    test('长度不匹配 / 结构异常返回 null', () {
      expect(
        BingTranslationClient.parseTranslations(_bingResponse(['你好']), 2),
        isNull,
      );
      expect(BingTranslationClient.parseTranslations('not json', 1), isNull);
      expect(BingTranslationClient.parseTranslations('[{"foo":1}]', 1), isNull);
    });
  });

  group('translateLines', () {
    test('POST 数组并解析译文；空行保留且不发送', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_bingResponse(['你好', '早上好'])),
      );
      final client = _client(adapter);
      final result = await client.translateLines(['こんにちは', '', 'おはよう']);
      expect(result, ['你好', '', '早上好']);
      expect(adapter.callCount, 1);
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/translate/translatetext');
      expect(request.uri.queryParameters['from'], '');
      expect(request.uri.queryParameters['to'], 'zh-Hans');
      expect(request.uri.queryParameters['isEnterpriseClient'], 'false');
      expect(_requestTexts(request), ['こんにちは', 'おはよう']);
    });

    test('单条请求时解析对象响应', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_bingResponse(['你好'])),
      );
      final client = _client(adapter);
      expect(await client.translateLines(['こんにちは']), ['你好']);
    });

    test('目标语言使用 Bing 语言码', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_bingResponse(['晚安'])),
      );
      final client = _client(adapter, language: TranslationLanguage.zhTW);
      await client.translateLines(['おやすみ']);
      expect(adapter.requests.single.uri.queryParameters['to'], 'zh-Hant');
    });

    test('超过每批上限时分批请求', () async {
      final adapter = _FakeAdapter((options) async {
        final texts = _requestTexts(options);
        return _json(_bingResponse([for (final t in texts) '译:$t']));
      });
      final client = _client(adapter);
      final lines = [for (var i = 0; i < 25; i++) '行$i'];
      final result = await client.translateLines(lines);
      expect(adapter.callCount, 2);
      expect(adapter.requests.first.uri.queryParameters['to'], 'zh-Hans');
      expect(result.length, 25);
      expect(result.first, '译:行0');
      expect(result.last, '译:行24');
    });

    test('非 2xx 时整批回退原文', () async {
      final adapter = _FakeAdapter((options) async => _json('', status: 400));
      final client = _client(adapter);
      expect(await client.translateLines(['こんにちは', 'おはよう']), ['こんにちは', 'おはよう']);
    });

    test('响应结构异常时回退原文', () async {
      final adapter = _FakeAdapter((options) async => _json('{"weird":true}'));
      final client = _client(adapter);
      expect(await client.translateLines(['こんにちは']), ['こんにちは']);
    });
  });

  group('translateWholeLines', () {
    test('超过 20 行仍一次 POST，返回等长映射', () async {
      final adapter = _FakeAdapter((options) async {
        final texts = _requestTexts(options);
        return _json(_bingResponse([for (final text in texts) '译:$text']));
      });
      final client = _client(adapter);
      final lines = <String>[for (var i = 0; i < 25; i++) '行$i'];
      final result = await client.translateWholeLines(lines);

      expect(adapter.callCount, 1);
      expect(_requestTexts(adapter.requests.single).length, 25);
      expect(result, <String>[for (final line in lines) '译:$line']);
    });

    test('整段失败时回退 translateLines 分批行为', () async {
      final adapter = _FakeAdapter((options) async {
        final texts = _requestTexts(options);
        if (texts.length > 20) return _json('', status: 400);
        return _json(_bingResponse([for (final text in texts) '译:$text']));
      });
      final client = _client(adapter);
      final lines = <String>[for (var i = 0; i < 25; i++) '行$i'];
      final result = await client.translateWholeLines(lines);

      // 1 次整段失败 + 2 次分批（20 + 5）。
      expect(adapter.callCount, 3);
      expect(result, <String>[for (final line in lines) '译:$line']);
    });
  });

  group('translateText', () {
    test('返回译文', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_bingResponse(['你好'])),
      );
      final client = _client(adapter);
      expect(
        await client.translateText('こんにちは', scene: TranslationScene.title),
        '你好',
      );
    });

    test('译文与原文相同时返回 null（避免缓存无效结果）', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_bingResponse(['こんにちは'])),
      );
      final client = _client(adapter);
      expect(
        await client.translateText('こんにちは', scene: TranslationScene.title),
        isNull,
      );
    });

    test('空文本不发请求', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_bingResponse(['你好'])),
      );
      final client = _client(adapter);
      expect(
        await client.translateText('   ', scene: TranslationScene.title),
        isNull,
      );
      expect(adapter.callCount, 0);
    });
  });

  group('ping', () {
    test('2xx 且可解析时返回 true', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_bingResponse(['你好'])),
      );
      final client = _client(adapter);
      expect(await client.ping(), isTrue);
      expect(adapter.requests.single.method, 'POST');
    });

    test('4xx 时返回 false', () async {
      final adapter = _FakeAdapter((options) async => _json('', status: 400));
      final client = _client(adapter);
      expect(await client.ping(), isFalse);
    });
  });
}
