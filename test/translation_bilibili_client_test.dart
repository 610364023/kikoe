import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_bilibili_client.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_controller.dart';
import 'package:kikoe/services/translation/translation_image.dart';
import 'package:kikoe/services/translation/translation_models.dart';
import 'package:kikoe/services/translation/translation_settings.dart';

/// 用假的 Dio adapter 模拟哔哩哔哩 Index-Translate 公开接口，测试过程不联网。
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

String _completion(String content, {String finishReason = 'stop'}) =>
    jsonEncode({
      'id': 'chatcmpl-bilibili-test',
      'object': 'chat.completion',
      'model': 'Index-Translate-9B',
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': content},
          'finish_reason': finishReason,
        },
      ],
      'usage': {
        'prompt_tokens': 10,
        'completion_tokens': 5,
        'total_tokens': 15,
      },
    });

BilibiliTranslationClient _client(
  _FakeAdapter adapter, {
  BilibiliModelSize size = BilibiliModelSize.medium,
  TranslationLanguage language = TranslationLanguage.zhCN,
}) => BilibiliTranslationClient(
  modelSize: size,
  targetLanguage: language,
  dio: _dioWith(adapter),
);

Map<String, dynamic> _requestBody(RequestOptions options) =>
    jsonDecode(options.data as String) as Map<String, dynamic>;

List<dynamic> _requestMessages(RequestOptions options) =>
    _requestBody(options)['messages'] as List<dynamic>;

String _lastUserContent(RequestOptions options) {
  final messages = _requestMessages(options);
  return (messages.last as Map)['content'] as String;
}

TranslationImage _image() => TranslationImage(
  bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
  mimeType: 'image/png',
);

/// 日文台词（含假名 → Nailong ja-zh 方向受支持）。
List<String> _japaneseLines(int count) => <String>[
  for (var i = 0; i < count; i++) 'これは${i + 1}行目のセリフです。',
];

/// 取提示词末尾 JSON 字符串数组（整段提示词把 jsonEncode(lines) 放最后）。
List<String> _jsonArrayInPrompt(String prompt) =>
    (jsonDecode(prompt.substring(prompt.indexOf('['))) as List).cast<String>();

/// 固定译文假 API（不联网），用于 controller 缓存 key 测试。
class _FixedApi implements TranslationApi {
  _FixedApi(this.result);

  final String? result;

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async => result;

  @override
  Future<List<String>> translateLines(List<String> lines) async => lines;

  @override
  Future<bool> ping() async => true;

  @override
  void dispose() {}
}

void main() {
  group('端点与模型', () {
    test('chatEndpoint / modelsEndpoint', () {
      expect(
        BilibiliTranslationClient.chatEndpoint(
          'https://index-translate.bilibili.com/v1',
        ),
        'https://index-translate.bilibili.com/v1/chat/completions',
      );
      expect(
        BilibiliTranslationClient.chatEndpoint(
          'https://index-translate.bilibili.com/v1/',
        ),
        'https://index-translate.bilibili.com/v1/chat/completions',
      );
      expect(
        BilibiliTranslationClient.chatEndpoint(
          'https://index-translate.bilibili.com/v1/chat/completions',
        ),
        'https://index-translate.bilibili.com/v1/chat/completions',
      );
      expect(
        BilibiliTranslationClient.modelsEndpoint(
          'https://index-translate.bilibili.com/v1',
        ),
        'https://index-translate.bilibili.com/v1/models',
      );
      expect(
        BilibiliTranslationClient.modelsEndpoint(
          'https://index-translate.bilibili.com/v1/chat/completions',
        ),
        'https://index-translate.bilibili.com/v1/models',
      );
    });

    test('三档模型标识', () {
      expect(BilibiliModelSize.small.id, 'Index-Translate-2B');
      expect(BilibiliModelSize.medium.id, 'Index-Translate-9B');
      expect(BilibiliModelSize.large.id, 'Index-Translate-35B-A3B');
      expect(
        BilibiliModelSize.fromId('Index-Translate-2B'),
        BilibiliModelSize.small,
      );
      expect(BilibiliModelSize.fromId('35B-A3B'), BilibiliModelSize.large);
      expect(
        BilibiliModelSize.fromId('IndexTeam/Index-Translate-9B'),
        BilibiliModelSize.medium,
      );
      expect(BilibiliModelSize.fromId('unknown'), BilibiliModelSize.medium);
      expect(BilibiliModelSize.fromId(null), BilibiliModelSize.medium);
    });
  });

  group('提示词', () {
    test('单条文本使用官方默认模板', () {
      final prompt = BilibiliTranslationClient.buildTextPrompt(
        'こんにちは',
        target: TranslationLanguage.zhCN,
        scene: TranslationScene.title,
      );
      expect(prompt, contains('请将以下文本翻译为简体中文'));
      expect(prompt, contains('直接输出翻译结果'));
      expect(prompt, contains('こんにちは'));
      expect(prompt, isNot(contains('【源文】')));
    });

    test('文件名场景带格式约束（instTrans 模板）', () {
      final prompt = BilibiliTranslationClient.buildTextPrompt(
        'トラック01.mp3',
        target: TranslationLanguage.en,
        scene: TranslationScene.fileName,
      );
      expect(prompt, contains('翻译为英语'));
      expect(prompt, contains('【源文】'));
      expect(prompt, contains('【约束要求】'));
      expect(prompt, contains(TranslationScene.fileName.promptHint));
    });

    test('批量提示词包含 JSON 数组', () {
      final prompt = BilibiliTranslationClient.buildBatchPrompt(<String>[
        'こんにちは',
        'おはよう',
      ], target: TranslationLanguage.zhCN);
      expect(prompt, contains('JSON 字符串数组'));
      expect(prompt, contains('简体中文'));
      expect(prompt, contains('["こんにちは","おはよう"]'));
    });

    test('图片提示词约束只输出文字译文', () {
      final prompt = BilibiliTranslationClient.buildImagePrompt(
        target: TranslationLanguage.zhTW,
      );
      expect(prompt, contains('识别图片中的所有文字并翻译为繁体中文'));
      expect(prompt, contains('不要描述画面'));
      expect(prompt, contains(BilibiliTranslationClient.noTextSentinel));
    });

    test('isNoTextResult 识别无文字标记', () {
      expect(BilibiliTranslationClient.isNoTextResult('NO_TEXT'), isTrue);
      expect(BilibiliTranslationClient.isNoTextResult(' no_text。 '), isTrue);
      expect(BilibiliTranslationClient.isNoTextResult('`NO_TEXT`'), isTrue);
      expect(BilibiliTranslationClient.isNoTextResult('未检测到文字'), isTrue);
      expect(BilibiliTranslationClient.isNoTextResult('你好'), isFalse);
      expect(BilibiliTranslationClient.isNoTextResult(''), isFalse);
    });

    test('stripThinking 去掉思维链包裹', () {
      expect(
        BilibiliTranslationClient.stripThinking('<think>思考中</think>你好'),
        '你好',
      );
      expect(BilibiliTranslationClient.stripThinking('  你好  '), '你好');
    });
  });

  group('请求构造', () {
    test('无鉴权头，带官方 UA，模型/温度/思考参数正确', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('你好，世界。')),
      );
      final client = _client(adapter, size: BilibiliModelSize.large);
      expect(
        await client.translateText('Hello', scene: TranslationScene.title),
        '你好，世界。',
      );
      final request = adapter.requests.single;
      expect(
        request.uri.toString(),
        'https://index-translate.bilibili.com/v1/chat/completions',
      );
      expect(request.method, 'POST');
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(
        request.headers['User-Agent'],
        BilibiliTranslationClient.userAgent,
      );
      final body = _requestBody(request);
      expect(body['model'], 'Index-Translate-35B-A3B');
      expect(body['temperature'], 0.0);
      expect(body['stream'], false);
      expect(body['max_tokens'], isA<int>());
      expect(body['chat_template_kwargs'], {'enable_thinking': false});
      final messages = _requestMessages(request);
      expect(messages.length, 1);
      expect((messages.single as Map)['role'], 'user');
      expect(_lastUserContent(request), contains('请将以下文本翻译为简体中文'));
    });

    test('目标语言变化反映到提示词与模型尺寸', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('Hello, world.')),
      );
      final client = _client(
        adapter,
        size: BilibiliModelSize.small,
        language: TranslationLanguage.en,
      );
      await client.translateText('こんにちは', scene: TranslationScene.title);
      final request = adapter.requests.single;
      expect(_requestBody(request)['model'], 'Index-Translate-2B');
      expect(_lastUserContent(request), contains('翻译为英语'));
    });

    test('译文清理：代码围栏 / 前后空白', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('```\n掏耳朵\n```')),
      );
      final client = _client(adapter);
      expect(
        await client.translateText('耳かき', scene: TranslationScene.title),
        '掏耳朵',
      );
    });

    test('空文本不发请求', () async {
      final adapter = _FakeAdapter((options) async => _json(_completion('译文')));
      final client = _client(adapter);
      expect(
        await client.translateText('   ', scene: TranslationScene.title),
        isNull,
      );
      expect(adapter.callCount, 0);
    });

    test('finish_reason=length / content_filter 返回 null', () async {
      for (final reason in ['length', 'content_filter']) {
        final adapter = _FakeAdapter(
          (options) async => _json(_completion('abc', finishReason: reason)),
        );
        final client = _client(adapter);
        expect(
          await client.translateText('テスト', scene: TranslationScene.title),
          isNull,
        );
      }
    });

    test('500 自动重试一次后回退 null', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"error":"boom"}', status: 500),
      );
      final client = _client(adapter);
      expect(
        await client.translateText('耳かき', scene: TranslationScene.title),
        isNull,
      );
      expect(adapter.callCount, 2);
    });

    test('429 自动重试一次', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"error":"rate limited"}', status: 429),
      );
      final client = _client(adapter);
      expect(
        await client.translateText('耳かき', scene: TranslationScene.title),
        isNull,
      );
      expect(adapter.callCount, 2);
    });

    test('401 不重试直接回退 null', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"error":"unauthorized"}', status: 401),
      );
      final client = _client(adapter);
      expect(
        await client.translateText('耳かき', scene: TranslationScene.title),
        isNull,
      );
      expect(adapter.callCount, 1);
    });
  });

  group('ping', () {
    test('GET /models 200 返回 true，带官方 UA', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"object":"list","data":[]}'),
      );
      final client = _client(adapter);
      expect(await client.ping(), isTrue);
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.path, '/v1/models');
      expect(
        request.headers['User-Agent'],
        BilibiliTranslationClient.userAgent,
      );
    });

    test('4xx / 网络异常返回 false', () async {
      final unauthorized = _FakeAdapter(
        (options) async => _json('', status: 401),
      );
      expect(await _client(unauthorized).ping(), isFalse);

      final broken = _FakeAdapter(
        (options) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'network down',
        ),
      );
      expect(await _client(broken).ping(), isFalse);
    });
  });

  group('translateLines', () {
    test('批量翻译返回与输入等长结果，请求包含 JSON 数组', () async {
      final adapter = _FakeAdapter((options) async {
        final prompt = _lastUserContent(options);
        final start = prompt.indexOf('[');
        final lines = (jsonDecode(prompt.substring(start)) as List)
            .cast<String>();
        final translated = lines
            .map((line) => line == '耳かき' ? '掏耳朵' : '陪睡')
            .toList();
        return _json(_completion(jsonEncode(translated)));
      });
      final client = _client(adapter);
      final result = await client.translateLines(<String>['耳かき', '添い寝']);
      expect(result, <String>['掏耳朵', '陪睡']);
      expect(adapter.callCount, 1);
      expect(
        _lastUserContent(adapter.requests.single),
        contains('["耳かき","添い寝"]'),
      );
    });

    test('空行保留原样，不参与请求', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('["掏耳朵"]')),
      );
      final client = _client(adapter);
      final result = await client.translateLines(<String>['耳かき', '', '   ']);
      expect(result, <String>['掏耳朵', '', '   ']);
    });

    test('批量 JSON 解析失败时逐行兜底', () async {
      final adapter = _FakeAdapter((options) async {
        final prompt = _lastUserContent(options);
        if (prompt.startsWith('将下方 JSON')) {
          return _json(_completion('这不是 JSON'));
        }
        if (prompt.contains('耳かき')) return _json(_completion('掏耳朵'));
        return _json(_completion('陪睡'));
      });
      final client = _client(adapter);
      final result = await client.translateLines(<String>['耳かき', '添い寝']);
      expect(result, <String>['掏耳朵', '陪睡']);
      // 2 次批量尝试 + 2 次逐行请求。
      expect(adapter.callCount, 4);
    });

    test('逐行也失败时回退原文', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"error":"boom"}', status: 500),
      );
      final client = _client(adapter);
      final result = await client.translateLines(<String>['耳かき', '添い寝']);
      expect(result, <String>['耳かき', '添い寝']);
    });
  });

  group('translateWholeLines（整段字幕）', () {
    test('25 行日文字幕：一次 Index-Nailong-2B 请求携带全部行并解析映射', () async {
      final lines = _japaneseLines(25);
      List<String>? requested;
      final adapter = _FakeAdapter((options) async {
        final body = _requestBody(options);
        if (body['model'] != BilibiliTranslationClient.nailongModelId) {
          fail('整段翻译不应走通用批量请求：${body['model']}');
        }
        expect(body.containsKey('max_tokens'), isFalse);
        expect(
          options.receiveTimeout,
          BilibiliTranslationClient.defaultDocumentTimeout,
        );
        final prompt = _lastUserContent(options);
        expect(prompt, contains('同一段音频 / 字幕'));
        expect(prompt, contains('人名、称谓和术语一致'));
        requested = _jsonArrayInPrompt(prompt);
        return _json(
          _completion(
            jsonEncode(<String>[for (final line in requested!) '译:$line']),
          ),
        );
      });
      final client = _client(adapter);
      final result = await client.translateWholeLines(lines);

      expect(adapter.callCount, 1);
      expect(requested, lines);
      expect(result, <String>[for (final line in lines) '译:$line']);
      final request = adapter.requests.single;
      expect(
        request.uri.toString(),
        'https://index-translate.bilibili.com/v1/chat/completions',
      );
      expect(request.method, 'POST');
      expect(
        request.headers['User-Agent'],
        BilibiliTranslationClient.userAgent,
      );
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(_requestBody(request)['temperature'], 0.0);
    });

    test('不支持的方向（韩文→中文）：回退通用模型整段请求，仅一次', () async {
      final lines = <String>[
        for (var i = 0; i < 25; i++) '안녕하세요 ${i + 1}번째 자막입니다.',
      ];
      List<String>? requested;
      final adapter = _FakeAdapter((options) async {
        final body = _requestBody(options);
        expect(body['model'], BilibiliModelSize.medium.id);
        expect(body['max_tokens'], isA<int>());
        requested = _jsonArrayInPrompt(_lastUserContent(options));
        return _json(
          _completion(
            jsonEncode(<String>[for (final line in requested!) '译:$line']),
          ),
        );
      });
      final client = _client(adapter);
      final result = await client.translateWholeLines(lines);

      expect(adapter.callCount, 1);
      expect(requested, lines);
      expect(result, <String>[for (final line in lines) '译:$line']);
    });

    test('Nailong 返回非法 JSON 时回退通用整段请求', () async {
      final lines = _japaneseLines(25);
      final adapter = _FakeAdapter((options) async {
        final body = _requestBody(options);
        if (body['model'] == BilibiliTranslationClient.nailongModelId) {
          return _json(_completion('这不是 JSON 数组'));
        }
        expect(body['model'], BilibiliModelSize.medium.id);
        final requested = _jsonArrayInPrompt(_lastUserContent(options));
        return _json(
          _completion(
            jsonEncode(<String>[for (final line in requested) '译:$line']),
          ),
        );
      });
      final client = _client(adapter);
      final result = await client.translateWholeLines(lines);

      // 1 次 Nailong 失败 + 1 次通用整段成功。
      expect(adapter.callCount, 2);
      expect(result, <String>[for (final line in lines) '译:$line']);
    });

    test('空行保留原样且不进入请求', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('["译文"]')),
      );
      final client = _client(adapter);
      final result = await client.translateWholeLines(<String>[
        'これはセリフです。',
        '',
        '   ',
      ]);

      expect(result, <String>['译文', '', '   ']);
      expect(adapter.callCount, 1);
      expect(
        _jsonArrayInPrompt(_lastUserContent(adapter.requests.single)),
        <String>['これはセリフです。'],
      );
    });
  });

  group('translateImage', () {
    test('OpenAI 多模态 image_url（base64 data URL）请求', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('你好，世界。')),
      );
      final client = _client(adapter);
      expect(await client.translateImage(_image()), '你好，世界。');
      final request = adapter.requests.single;
      final body = _requestBody(request);
      expect(body['model'], 'Index-Translate-9B');
      final message = _requestMessages(request).single as Map;
      final content = message['content'] as List;
      expect(content.length, 2);
      final textPart = content[0] as Map;
      final imagePart = content[1] as Map;
      expect(textPart['type'], 'text');
      expect(textPart['text'], contains('识别图片中的所有文字并翻译为简体中文'));
      expect(imagePart['type'], 'image_url');
      expect(
        (imagePart['image_url'] as Map)['url'],
        'data:image/png;base64,${base64Encode(<int>[1, 2, 3, 4])}',
      );
    });

    test('思维链包裹会被丢弃', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('<think>识别中</think>你好')),
      );
      final client = _client(adapter);
      expect(await client.translateImage(_image()), '你好');
    });

    test('失败返回 null', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"error":"server"}', status: 503),
      );
      final client = _client(adapter);
      expect(await client.translateImage(_image()), isNull);
    });
  });

  group('TranslationImage', () {
    test('文件头识别 MIME', () {
      expect(
        TranslationImage.detectMimeType(
          Uint8List.fromList(<int>[
            0x89,
            0x50,
            0x4E,
            0x47,
            0x0D,
            0x0A,
            0x1A,
            0x0A,
          ]),
        ),
        'image/png',
      );
      expect(
        TranslationImage.detectMimeType(
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0]),
        ),
        'image/jpeg',
      );
      expect(
        TranslationImage.detectMimeType(
          Uint8List.fromList(<int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61]),
        ),
        'image/gif',
      );
      expect(
        TranslationImage.detectMimeType(
          Uint8List.fromList(<int>[
            0x52,
            0x49,
            0x46,
            0x46,
            0,
            0,
            0,
            0,
            0x57,
            0x45,
            0x42,
            0x50,
          ]),
        ),
        'image/webp',
      );
      expect(
        TranslationImage.detectMimeType(
          Uint8List.fromList(<int>[0x42, 0x4D, 0, 0]),
        ),
        'image/bmp',
      );
      expect(
        TranslationImage.detectMimeType(Uint8List.fromList(<int>[1, 2, 3])),
        isNull,
      );
    });

    test('dataUrl 带 MIME 前缀与 base64', () {
      final image = _image();
      expect(
        image.dataUrl,
        'data:image/png;base64,${base64Encode(<int>[1, 2, 3, 4])}',
      );
    });
  });

  group('Nailong 长文档翻译', () {
    test('日文→中文文档：Index-Nailong-2B + 官方模板 + 不传 max_tokens', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('这是译文。')),
      );
      final client = _client(adapter);
      const text = 'これは日本語の台本です。\n彼は走った。';
      expect(
        await client.translateText(text, scene: TranslationScene.document),
        '这是译文。',
      );
      final request = adapter.requests.single;
      final body = _requestBody(request);
      expect(body['model'], 'Index-Nailong-2B');
      expect(body.containsKey('max_tokens'), isFalse);
      expect(body['temperature'], 0.0);
      expect(body['stream'], false);
      expect(body['chat_template_kwargs'], {'enable_thinking': false});
      expect(BilibiliTranslationClient.nailongModelId, 'Index-Nailong-2B');
      expect(BilibiliTranslationClient.nailongContextTokens, 262144);

      final prompt = _lastUserContent(request);
      expect(
        prompt,
        BilibiliTranslationClient.buildNailongPrompt(
          text,
          direction: NailongDirection.jaZh,
        ),
      );
      expect(prompt, startsWith('请将以下日文小说翻译成中文'));
      expect(prompt, contains('【源文】'));
      expect(prompt, contains('【约束要求】'));
      expect(prompt, endsWith(text));
      // 标记行被完整源文替换，不残留占位符。
      expect(prompt, isNot(contains('（在这里放入需要翻译的完整日文原文）')));
    });

    test('英文→中文文档：使用 en-zh 模板', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('这是译文。')),
      );
      final client = _client(adapter);
      const text = 'This is the first chapter of a long English novel.';
      await client.translateText(text, scene: TranslationScene.document);
      final body = _requestBody(adapter.requests.single);
      expect(body['model'], 'Index-Nailong-2B');
      expect(body.containsKey('max_tokens'), isFalse);
      final prompt = _lastUserContent(adapter.requests.single);
      expect(prompt, startsWith('请将以下英文小说翻译成中文'));
      expect(prompt, endsWith(text));
    });

    test('中文→英文 / 中文→日文文档：使用 zh-en / zh-ja 模板', () async {
      for (final entry in <TranslationLanguage, String>{
        TranslationLanguage.en: '请将以下中文小说翻译成英语',
        TranslationLanguage.ja: '请将以下中文小说翻译成日语',
      }.entries) {
        final adapter = _FakeAdapter(
          (options) async => _json(_completion('Translated.')),
        );
        final client = _client(adapter, language: entry.key);
        const text = '这是第一章，故事从这里开始。';
        await client.translateText(text, scene: TranslationScene.document);
        final body = _requestBody(adapter.requests.single);
        expect(body['model'], 'Index-Nailong-2B');
        expect(body.containsKey('max_tokens'), isFalse);
        final prompt = _lastUserContent(adapter.requests.single);
        expect(prompt, startsWith(entry.value));
        expect(prompt, contains('【源文】'));
        expect(prompt, endsWith(text));
      }
    });

    test('方向检测：ja→zh / en→zh / zh→en / zh→ja', () {
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          'これは日本語の台本です。',
          target: TranslationLanguage.zhCN,
        ),
        NailongDirection.jaZh,
      );
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          'This is a long English novel chapter.',
          target: TranslationLanguage.zhCN,
        ),
        NailongDirection.enZh,
      );
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          '这是中文台本正文。',
          target: TranslationLanguage.en,
        ),
        NailongDirection.zhEn,
      );
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          '这是中文台本正文。',
          target: TranslationLanguage.ja,
        ),
        NailongDirection.zhJa,
      );
      // 繁体中文目标同样支持 zh→en / zh→ja 与 en→zh / ja→zh。
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          'This is a long English novel chapter.',
          target: TranslationLanguage.zhTW,
        ),
        NailongDirection.enZh,
      );
      // 原文已是目标语言、韩文、日文→英文均无固定方向。
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          '这是中文台本正文。',
          target: TranslationLanguage.zhCN,
        ),
        isNull,
      );
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          '안녕하세요. 반갑습니다.',
          target: TranslationLanguage.zhCN,
        ),
        isNull,
      );
      expect(
        BilibiliTranslationClient.detectDocumentDirection(
          'これは日本語です。',
          target: TranslationLanguage.en,
        ),
        isNull,
      );
    });

    test('不支持的方向回退 Index-Translate 通用模型与通用提示词', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('你好。')),
      );
      final client = _client(adapter);
      const text = '안녕하세요. 반갑습니다.';
      expect(
        await client.translateText(text, scene: TranslationScene.document),
        '你好。',
      );
      final body = _requestBody(adapter.requests.single);
      expect(body['model'], BilibiliModelSize.medium.id);
      expect(body['max_tokens'], isA<int>());
      final prompt = _lastUserContent(adapter.requests.single);
      expect(prompt, contains('请将以下文本翻译为简体中文'));
      expect(prompt, isNot(contains('【约束要求】')));
      expect(prompt, contains(text));
    });

    test('非 document 场景仍使用 Index-Translate 尺寸模型并带 max_tokens', () async {
      final adapter = _FakeAdapter((options) async => _json(_completion('译文')));
      final client = _client(adapter, size: BilibiliModelSize.large);
      await client.translateText(
        'これは日本語の歌詞です。',
        scene: TranslationScene.lyrics,
      );
      final body = _requestBody(adapter.requests.single);
      expect(body['model'], 'Index-Translate-35B-A3B');
      expect(body['max_tokens'], isA<int>());
    });

    test('controller 缓存 key：B站台本正文使用 Nailong，其它场景保持模型尺寸', () async {
      final cache = TranslationCache.memory();
      final controller = TranslationController(
        settings: TranslationSettings.memory(
          apiKey: 'sk-test-key',
          sceneProviders: {
            TranslationScene.document: TranslationProvider.bilibili,
            TranslationScene.title: TranslationProvider.bilibili,
          },
        ),
        cache: cache,
        bilibiliApi: _FixedApi('这是译文。'),
      );
      await controller.initialize();

      const source = 'これは日本語の台本です。';
      expect(
        await controller.translate(source, TranslationScene.document),
        '这是译文。',
      );
      final nailongKey = TranslationCache.buildKey(
        scene: TranslationScene.document,
        language: TranslationLanguage.zhCN.code,
        model: BilibiliTranslationClient.nailongModelId,
        text: source,
      );
      expect(cache.containsKey(nailongKey), isTrue);
      // 旧 Index-Translate 模型尺寸的 key 不再命中台本正文。
      final indexKey = TranslationCache.buildKey(
        scene: TranslationScene.document,
        language: TranslationLanguage.zhCN.code,
        model: BilibiliModelSize.medium.id,
        text: source,
      );
      expect(cache.containsKey(indexKey), isFalse);

      // 其它场景仍以哔哩哔哩模型尺寸为缓存 key。
      const title = 'こんにちは';
      await controller.translate(title, TranslationScene.title);
      final titleKey = TranslationCache.buildKey(
        scene: TranslationScene.title,
        language: TranslationLanguage.zhCN.code,
        model: BilibiliModelSize.medium.id,
        text: title,
      );
      expect(cache.containsKey(titleKey), isTrue);
      controller.dispose();
    });
  });
}
