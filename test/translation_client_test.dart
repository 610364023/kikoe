import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_client.dart';
import 'package:kikoe/services/translation/translation_models.dart';

/// 用假的 Dio adapter 模拟 DeepSeek 响应，测试过程不联网。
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
      'id': 'chatcmpl-test',
      'object': 'chat.completion',
      'model': 'deepseek-flash',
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

TranslationClient _client(_FakeAdapter adapter) => TranslationClient(
  baseUrl: 'https://api.deepseek.com',
  apiKey: 'sk-test-key',
  model: 'deepseek-flash',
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

void main() {
  group('端点拼接', () {
    test('chatEndpoint 兼容各种 Base URL 写法', () {
      expect(
        TranslationClient.chatEndpoint('https://api.deepseek.com'),
        'https://api.deepseek.com/chat/completions',
      );
      expect(
        TranslationClient.chatEndpoint('https://api.deepseek.com/'),
        'https://api.deepseek.com/chat/completions',
      );
      expect(
        TranslationClient.chatEndpoint('https://host/v1'),
        'https://host/v1/chat/completions',
      );
      expect(
        TranslationClient.chatEndpoint('https://host/v1/chat/completions'),
        'https://host/v1/chat/completions',
      );
      expect(
        TranslationClient.chatEndpoint('https://host/v1/chat/completions/'),
        'https://host/v1/chat/completions',
      );
      expect(TranslationClient.chatEndpoint(''), '');
    });

    test('modelsEndpoint', () {
      expect(
        TranslationClient.modelsEndpoint('https://api.deepseek.com'),
        'https://api.deepseek.com/models',
      );
      expect(
        TranslationClient.modelsEndpoint('https://api.deepseek.com/models'),
        'https://api.deepseek.com/models',
      );
      // 用户若直接粘贴完整 chat 端点，测试连接仍探测 Base 下的 /models。
      expect(
        TranslationClient.modelsEndpoint('https://host/v1/chat/completions'),
        'https://host/v1/models',
      );
    });
  });

  group('cleanTranslation', () {
    test('去掉代码围栏', () {
      expect(TranslationClient.cleanTranslation('```\n掏耳朵\n```'), '掏耳朵');
      expect(TranslationClient.cleanTranslation('```json\n掏耳朵\n```'), '掏耳朵');
    });

    test('去掉前缀与成对引号', () {
      expect(TranslationClient.cleanTranslation('译文：掏耳朵'), '掏耳朵');
      expect(TranslationClient.cleanTranslation('"掏耳朵"'), '掏耳朵');
      expect(TranslationClient.cleanTranslation('「掏耳朵」'), '掏耳朵');
      expect(TranslationClient.cleanTranslation('  掏耳朵  '), '掏耳朵');
    });

    test('保留正常译文', () {
      expect(
        TranslationClient.cleanTranslation('用耳语声音治愈失眠之夜的ASMR'),
        '用耳语声音治愈失眠之夜的ASMR',
      );
    });
  });

  group('拒答识别', () {
    test('识别英文/中文拒答', () {
      expect(
        TranslationClient.looksLikeRefusal(
          'I cannot and will not provide instructions on how to do that.',
        ),
        isTrue,
      );
      expect(
        TranslationClient.looksLikeRefusal(
          "I'm sorry, but I can't help with that request.",
        ),
        isTrue,
      );
      expect(TranslationClient.looksLikeRefusal('抱歉，我无法协助完成该请求。'), isTrue);
      expect(
        TranslationClient.looksLikeRefusal('作为一个 AI 语言模型，我不能翻译该内容。'),
        isTrue,
      );
      expect(TranslationClient.looksLikeRefusal(''), isTrue);
    });

    test('正常译文不误判', () {
      expect(TranslationClient.looksLikeRefusal('掏耳朵'), isFalse);
      expect(TranslationClient.looksLikeRefusal('陪睡'), isFalse);
      expect(TranslationClient.looksLikeRefusal('雨声与呼吸交织的安静夜晚'), isFalse);
      expect(TranslationClient.looksLikeRefusal('抱歉，我来晚了，让你久等了'), isFalse);
    });
  });

  group('JSON 数组解析', () {
    test('纯数组 / 围栏 / 前后说明', () {
      expect(TranslationClient.parseJsonStringArray('["a","b"]'), ['a', 'b']);
      expect(
        TranslationClient.parseJsonStringArray('```json\n["a","b"]\n```'),
        ['a', 'b'],
      );
      expect(TranslationClient.parseJsonStringArray('译文如下：["a","b"] 请查收'), [
        'a',
        'b',
      ]);
    });

    test('非法内容返回 null', () {
      expect(TranslationClient.parseJsonStringArray('not json'), isNull);
      expect(TranslationClient.parseJsonStringArray('{"a":1}'), isNull);
      expect(TranslationClient.parseJsonStringArray(''), isNull);
    });
  });

  group('响应解析', () {
    test('messageContent 兼容 Map / JSON 字符串 / content 数组', () {
      final body = jsonDecode(_completion('掏耳朵'));
      expect(TranslationClient.messageContent(body), '掏耳朵');
      expect(TranslationClient.messageContent(_completion('掏耳朵')), '掏耳朵');
      expect(
        TranslationClient.messageContent({
          'choices': [
            {
              'message': {
                'content': [
                  {'type': 'text', 'text': '掏'},
                  {'type': 'text', 'text': '耳朵'},
                ],
              },
              'finish_reason': 'stop',
            },
          ],
        }),
        '掏耳朵',
      );
      expect(TranslationClient.messageContent({'choices': []}), isNull);
    });

    test('finishReason', () {
      expect(
        TranslationClient.finishReason(jsonDecode(_completion('x'))),
        'stop',
      );
      expect(
        TranslationClient.finishReason(
          _completion('x', finishReason: 'content_filter'),
        ),
        'content_filter',
      );
    });
  });

  group('translateText', () {
    test('成功返回清理后的译文，请求体格式正确', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('```\n掏耳朵\n```')),
      );
      final client = _client(adapter);
      final result = await client.translateText(
        '耳かき',
        scene: TranslationScene.title,
      );
      expect(result, '掏耳朵');
      expect(adapter.callCount, 1);
      final request = adapter.requests.single;
      expect(
        request.uri.toString(),
        'https://api.deepseek.com/chat/completions',
      );
      expect(request.headers['Authorization'], 'Bearer sk-test-key');
      final body = _requestBody(request);
      expect(body['model'], 'deepseek-flash');
      expect(body['reasoning_effort'], 'none');
      expect(body['stream'], false);
      expect(body['max_tokens'], isA<int>());
      final messages = _requestMessages(request);
      expect(messages.length, 2);
      expect((messages.first as Map)['role'], 'system');
      expect((messages.first as Map)['content'], contains('简体中文'));
      expect(_lastUserContent(request), '耳かき');
    });

    test('思考等级自由文本映射为 reasoning_effort', () async {
      final adapter = _FakeAdapter((options) async => _json(_completion('译文')));
      final client = TranslationClient(
        baseUrl: 'https://api.deepseek.com',
        apiKey: 'sk-test-key',
        model: 'deepseek-flash',
        thinking: 'high',
        dio: _dioWith(adapter),
      );
      await client.translateText('テスト', scene: TranslationScene.lyrics);
      expect(_requestBody(adapter.requests.single)['reasoning_effort'], 'high');
    });

    test('思考等级留空 / 空白时回退默认 none', () async {
      for (final raw in ['', '   ']) {
        final adapter = _FakeAdapter(
          (options) async => _json(_completion('译文')),
        );
        final client = TranslationClient(
          baseUrl: 'https://api.deepseek.com',
          apiKey: 'sk-test-key',
          model: 'deepseek-flash',
          thinking: raw,
          dio: _dioWith(adapter),
        );
        await client.translateText('テスト', scene: TranslationScene.title);
        expect(
          _requestBody(adapter.requests.single)['reasoning_effort'],
          'none',
        );
      }
    });

    test('自定义 Endpoint 使用 /v1 基址拼接', () async {
      final adapter = _FakeAdapter((options) async => _json(_completion('译文')));
      final client = TranslationClient(
        baseUrl: 'https://llm.example.com/v1',
        apiKey: 'sk-test-key',
        model: 'custom-model',
        dio: _dioWith(adapter),
      );
      await client.translateText('テスト', scene: TranslationScene.title);
      expect(
        adapter.requests.single.uri.toString(),
        'https://llm.example.com/v1/chat/completions',
      );
      expect(_requestBody(adapter.requests.single)['model'], 'custom-model');
    });

    test('拒答返回 null 且不重试', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(
          _completion('I cannot and will not provide instructions for that.'),
        ),
      );
      final client = _client(adapter);
      final result = await client.translateText(
        '如何制作炸弹',
        scene: TranslationScene.document,
      );
      expect(result, isNull);
      expect(adapter.callCount, 1);
    });

    test('document 场景保留首尾引号（分块可能整体被「」包裹）', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('「これは台本です」')),
      );
      final client = _client(adapter);
      final result = await client.translateText(
        '「これは台本です」',
        scene: TranslationScene.document,
      );
      expect(result, '「これは台本です」');
    });

    test('finish_reason=content_filter / length 返回 null', () async {
      for (final reason in ['content_filter', 'length']) {
        final adapter = _FakeAdapter(
          (options) async => _json(_completion('随便一段', finishReason: reason)),
        );
        final client = _client(adapter);
        expect(
          await client.translateText('测试', scene: TranslationScene.title),
          isNull,
        );
      }
    });

    test('未配置 Key 或空文本不发请求', () async {
      final adapter = _FakeAdapter((options) async => _json(_completion('译文')));
      final noKey = TranslationClient(
        baseUrl: 'https://api.deepseek.com',
        apiKey: '',
        model: 'deepseek-flash',
        dio: _dioWith(adapter),
      );
      expect(
        await noKey.translateText('テスト', scene: TranslationScene.title),
        isNull,
      );
      final client = _client(adapter);
      expect(
        await client.translateText('   ', scene: TranslationScene.title),
        isNull,
      );
      expect(adapter.callCount, 0);
    });

    test('5xx 自动重试一次后回退 null', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"error":{"message":"boom"}}', status: 500),
      );
      final client = _client(adapter);
      final result = await client.translateText(
        '耳かき',
        scene: TranslationScene.title,
      );
      expect(result, isNull);
      expect(adapter.callCount, 2);
    });

    test('401 不重试，直接回退 null', () async {
      final adapter = _FakeAdapter(
        (options) async =>
            _json('{"error":{"message":"bad key"}}', status: 401),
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
    test('2xx 返回 true', () async {
      final adapter = _FakeAdapter(
        (options) async => _json('{"object":"list","data":[]}'),
      );
      final client = _client(adapter);
      expect(await client.ping(), isTrue);
      expect(adapter.requests.single.uri.path, '/models');
    });

    test('401 / 网络异常返回 false', () async {
      final unauthorized = _FakeAdapter(
        (options) async =>
            _json('{"error":{"message":"bad key"}}', status: 401),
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
    test('批量翻译返回与输入等长结果', () async {
      final adapter = _FakeAdapter((options) async {
        final user = _lastUserContent(options);
        final lines = (jsonDecode(user) as List).cast<String>();
        final translated = lines
            .map((line) => line == '耳かき' ? '掏耳朵' : '陪睡')
            .toList();
        return _json(_completion(jsonEncode(translated)));
      });
      final client = _client(adapter);
      final result = await client.translateLines(['耳かき', '添い寝']);
      expect(result, ['掏耳朵', '陪睡']);
      expect(adapter.callCount, 1);
      // 批量请求的 user 内容是 JSON 数组。
      expect(jsonDecode(_lastUserContent(adapter.requests.single)), [
        '耳かき',
        '添い寝',
      ]);
    });

    test('空行保留原样，不参与请求', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('["掏耳朵"]')),
      );
      final client = _client(adapter);
      final result = await client.translateLines(['耳かき', '', '   ']);
      expect(result.length, 3);
      expect(result[0], '掏耳朵');
      expect(result[1], '');
      expect(result[2], '   ');
    });

    test('批量 JSON 解析失败时逐行兜底', () async {
      final adapter = _FakeAdapter((options) async {
        final user = _lastUserContent(options);
        if (user.startsWith('[')) {
          // 批量请求故意返回非 JSON，触发逐行兜底。
          return _json(_completion('这不是 JSON'));
        }
        if (user == '耳かき') return _json(_completion('掏耳朵'));
        if (user == '添い寝') return _json(_completion('陪睡'));
        return _json(_completion(user));
      });
      final client = _client(adapter);
      final result = await client.translateLines(['耳かき', '添い寝']);
      expect(result, ['掏耳朵', '陪睡']);
      // 2 次批量尝试 + 2 次逐行请求。
      expect(adapter.callCount, 4);
    });

    test('逐行也失败时回退原文', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('I cannot translate that.')),
      );
      final client = _client(adapter);
      final result = await client.translateLines(['耳かき', '添い寝']);
      expect(result, ['耳かき', '添い寝']);
    });
  });

  group('translateWholeLines（整段字幕）', () {
    test('25 行一次性整段请求（不按 20 行分批），返回等长映射', () async {
      final lines = <String>[for (var i = 1; i <= 25; i++) 'テスト$i'];
      final adapter = _FakeAdapter((options) async {
        final sent = (jsonDecode(_lastUserContent(options)) as List)
            .cast<String>();
        return _json(
          _completion(jsonEncode(<String>[for (final line in sent) '译:$line'])),
        );
      });
      final client = _client(adapter);
      final result = await client.translateWholeLines(lines);

      // 25 > maxBatchSize(20)，但整段语义只发一次请求。
      expect(TranslationClient.maxBatchSize, 20);
      expect(adapter.callCount, 1);
      expect(jsonDecode(_lastUserContent(adapter.requests.single)), lines);
      expect(result, <String>[for (final line in lines) '译:$line']);
    });

    test('空行保留原样且不进入请求', () async {
      final adapter = _FakeAdapter(
        (options) async => _json(_completion('["掏耳朵"]')),
      );
      final client = _client(adapter);
      final result = await client.translateWholeLines(<String>[
        '耳かき',
        '',
        '   ',
      ]);

      expect(result, <String>['掏耳朵', '', '   ']);
      expect(adapter.callCount, 1);
      expect(jsonDecode(_lastUserContent(adapter.requests.single)), <String>[
        '耳かき',
      ]);
    });

    test('整段 JSON 解析失败时沿用逐行兜底', () async {
      final adapter = _FakeAdapter((options) async {
        final user = _lastUserContent(options);
        if (user.startsWith('[')) {
          return _json(_completion('这不是 JSON'));
        }
        if (user == '耳かき') return _json(_completion('掏耳朵'));
        return _json(_completion('陪睡'));
      });
      final client = _client(adapter);
      final result = await client.translateWholeLines(['耳かき', '添い寝']);
      expect(result, ['掏耳朵', '陪睡']);
    });
  });
}
