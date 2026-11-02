// 阿里云百炼（DashScope）ASR 单元测试：请求体构造 / 响应解析 / 错误映射 /
// provider 选择。全部不联网；测试中的 Key 均为假字符串。
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/core/storage/secure_store.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/services/asr/asr_client.dart';
import 'package:kikoe/services/asr/asr_provider.dart';
import 'package:kikoe/services/asr/asr_service.dart';
import 'package:kikoe/services/asr/dashscope_client.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/asr_state.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// path_provider 测试替身：把应用目录指向临时目录。
class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.rootPath);

  final String rootPath;

  String _ensure(String name) {
    final dir = Directory('$rootPath${Platform.pathSeparator}$name');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getApplicationSupportPath() async => _ensure('support');

  @override
  Future<String?> getTemporaryPath() async => _ensure('tmp');

  @override
  Future<String?> getApplicationCachePath() async => _ensure('cache');

  @override
  Future<String?> getApplicationDocumentsPath() async => _ensure('documents');
}

/// 假 HttpClientAdapter：记录请求并返回预设响应，不联网。
class _FakeDashscopeAdapter implements HttpClientAdapter {
  _FakeDashscopeAdapter({required this.statusCode, required this.body});

  final int statusCode;
  final Map<String, dynamic> body;

  int calls = 0;
  String? authHeader;
  String? requestedUri;
  Map<String, dynamic>? requestBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls += 1;
    authHeader = options.headers['Authorization']?.toString();
    requestedUri = options.uri.toString();
    final data = options.data;
    if (data is Map) {
      requestBody = Map<String, dynamic>.from(data);
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

SubtitleDocument _document(List<String> lines) {
  return SubtitleDocument(
    cues: <SubtitleCue>[
      for (var i = 0; i < lines.length; i++)
        SubtitleCue(
          start: Duration(seconds: i * 2),
          end: Duration(seconds: i * 2 + 1),
          text: lines[i],
        ),
    ],
    format: SubtitleFormat.lrc,
    sourceLabel: 'ASR 生成',
  );
}

void main() {
  // ---------------------------------------------------------------------------
  // provider / 默认值 / 音频格式
  // ---------------------------------------------------------------------------

  group('AsrProvider', () {
    test('fromId：未知/空回退 OpenAI，dashscope 正确识别', () {
      expect(AsrProvider.fromId(null), AsrProvider.openai);
      expect(AsrProvider.fromId(''), AsrProvider.openai);
      expect(AsrProvider.fromId('openai'), AsrProvider.openai);
      expect(AsrProvider.fromId('dashscope'), AsrProvider.dashscope);
      expect(AsrProvider.fromId('DASHSCOPE'), AsrProvider.dashscope);
      expect(AsrProvider.fromId('unknown'), AsrProvider.openai);
    });

    test('默认值与安全存储键按 provider 分离', () {
      expect(
        AsrProviderDefaults.defaultBaseUrlFor(AsrProvider.openai),
        AsrProviderDefaults.openaiBaseUrl,
      );
      expect(
        AsrProviderDefaults.defaultBaseUrlFor(AsrProvider.dashscope),
        AsrProviderDefaults.dashscopeBaseUrl,
      );
      expect(
        AsrProviderDefaults.defaultModelFor(AsrProvider.dashscope),
        'qwen-audio-3.1-asr-flash',
      );
      expect(
        AsrProviderDefaults.secureKeyFor(AsrProvider.dashscope),
        isNot(AsrProviderDefaults.secureKeyFor(AsrProvider.openai)),
      );
      expect(
        AsrProviderDefaults.dashscopeEndpointPath,
        '/api/v1/services/aigc/multimodal-generation/generation',
      );
    });
  });

  group('AsrAudioFormat', () {
    test('扩展名 → format / mime', () {
      expect(AsrAudioFormat.formatForPath('a/b/Track.MP3'), 'mp3');
      expect(AsrAudioFormat.formatForPath('track.m4a'), 'm4a');
      expect(AsrAudioFormat.formatForPath('track.wav'), 'wav');
      expect(AsrAudioFormat.formatForPath('track.flac'), 'flac');
      expect(AsrAudioFormat.formatForPath('noext'), 'mp3');
      expect(AsrAudioFormat.formatForPath('weird.xyz'), 'mp3');
      expect(AsrAudioFormat.formatForPath(null), 'mp3');
      expect(AsrAudioFormat.mimeForFormat('mp3'), 'audio/mp3');
      expect(AsrAudioFormat.mimeForFormat('m4a'), 'audio/mp4');
      expect(AsrAudioFormat.mimeForFormat('unknown'), 'audio/mp3');
      expect(AsrAudioFormat.mimeForPath('track.wav'), 'audio/wav');
    });
  });

  // ---------------------------------------------------------------------------
  // DashScope 客户端（纯函数部分）
  // ---------------------------------------------------------------------------

  group('AsrConfig', () {
    test('默认 provider 为 OpenAI，copyWith 可切换 provider', () {
      const config = AsrConfig(
        baseUrl: 'https://example.com/v1',
        apiKey: 'sk-test-dummy',
        model: 'whisper-1',
        language: 'ja',
        chunkSeconds: 600,
        concurrency: 2,
      );
      expect(config.provider, AsrProvider.openai);
      expect(config.isConfigured, isTrue);
      final dashscope = config.copyWith(
        provider: AsrProvider.dashscope,
        baseUrl: AsrProviderDefaults.dashscopeBaseUrl,
        model: AsrProviderDefaults.dashscopeModel,
      );
      expect(dashscope.provider, AsrProvider.dashscope);
      expect(dashscope.baseUrl, AsrProviderDefaults.dashscopeBaseUrl);
      expect(dashscope.model, 'qwen-audio-3.1-asr-flash');
      expect(dashscope.apiKey, 'sk-test-dummy');
    });
  });

  group('DashScopeClient.endpointFor', () {
    test('支持 base / api/v1 / 完整端点 / 空值', () {
      expect(
        DashScopeClient.endpointFor('https://dashscope.aliyuncs.com'),
        'https://dashscope.aliyuncs.com/api/v1/services/aigc/'
        'multimodal-generation/generation',
      );
      expect(
        DashScopeClient.endpointFor('https://dashscope.aliyuncs.com/'),
        'https://dashscope.aliyuncs.com/api/v1/services/aigc/'
        'multimodal-generation/generation',
      );
      expect(
        DashScopeClient.endpointFor('https://dashscope.aliyuncs.com/api/v1'),
        'https://dashscope.aliyuncs.com/api/v1/services/aigc/'
        'multimodal-generation/generation',
      );
      const full =
          'https://dashscope-intl.aliyuncs.com/api/v1/services/aigc/'
          'multimodal-generation/generation';
      expect(DashScopeClient.endpointFor(full), full);
      expect(DashScopeClient.endpointFor('  '), '');
    });
  });

  group('DashScopeClient.buildRequestBody', () {
    test('按实测结构构造，format 必填、audio 为 data URI', () {
      final body = DashScopeClient.buildRequestBody(
        model: 'qwen-audio-3.1-asr-flash',
        base64Audio: 'QUJD',
        mime: 'audio/mp3',
        format: 'mp3',
      );
      expect(body['model'], 'qwen-audio-3.1-asr-flash');
      final input = body['input'] as Map<String, dynamic>;
      final messages = input['messages'] as List<dynamic>;
      expect(messages.length, 1);
      final message = messages.single as Map<String, dynamic>;
      expect(message['role'], 'user');
      final content = message['content'] as List<dynamic>;
      final audio = (content.single as Map<String, dynamic>)['audio'];
      expect(audio, 'data:audio/mp3;base64,QUJD');
      final parameters = body['parameters'] as Map<String, dynamic>;
      expect(parameters['format'], 'mp3');
    });

    test('不同 mime/format 正确传递', () {
      final body = DashScopeClient.buildRequestBody(
        model: 'qwen-audio-asr',
        base64Audio: 'QUJD',
        mime: 'audio/wav',
        format: 'wav',
      );
      expect(body['model'], 'qwen-audio-asr');
      expect((body['parameters'] as Map<String, dynamic>)['format'], 'wav');
      final audio =
          ((((body['input'] as Map<String, dynamic>)['messages']
                              as List<dynamic>)
                          .single
                      as Map<String, dynamic>)['content']
                  as List<dynamic>)
              .single;
      expect(
        (audio as Map<String, dynamic>)['audio'],
        'data:audio/wav;base64,QUJD',
      );
    });
  });

  group('DashScopeClient.parse', () {
    test('output.output.text + sentence（毫秒）→ segments（秒）', () {
      final transcript = DashScopeClient.parse(<String, dynamic>{
        'output': <String, dynamic>{
          'output': <String, dynamic>{
            'text': '你好，世界',
            'sentence': <dynamic>[
              <String, dynamic>{
                'begin_time': 0,
                'end_time': 1200,
                'text': '你好，',
              },
              <String, dynamic>{
                'begin_time': 1200,
                'end_time': 2600,
                'text': '世界',
              },
            ],
          },
        },
        'request_id': 'test-request',
      });
      expect(transcript.text, '你好，世界');
      expect(transcript.isPlainText, isFalse);
      expect(transcript.segments.length, 2);
      expect(transcript.segments[0].start, 0);
      expect(transcript.segments[0].end, closeTo(1.2, 1e-6));
      expect(transcript.segments[1].start, closeTo(1.2, 1e-6));
      expect(transcript.segments[1].end, closeTo(2.6, 1e-6));
    });

    test('兼容 output.text 与 start/end（秒）字段', () {
      final transcript = DashScopeClient.parse(<String, dynamic>{
        'output': <String, dynamic>{
          'text': 'hello world',
          'sentence': <dynamic>[
            <String, dynamic>{'start': 1.5, 'end': 3.0, 'text': 'hello'},
          ],
        },
      });
      expect(transcript.text, 'hello world');
      expect(transcript.segments.single.start, closeTo(1.5, 1e-6));
      expect(transcript.segments.single.end, closeTo(3.0, 1e-6));
    });

    test('只有 words 时按间隔合并成句', () {
      final transcript = DashScopeClient.parse(<String, dynamic>{
        'output': <String, dynamic>{
          'output': <String, dynamic>{
            'words': <dynamic>[
              <String, dynamic>{'begin_time': 0, 'end_time': 400, 'text': '你'},
              <String, dynamic>{
                'begin_time': 400,
                'end_time': 800,
                'text': '好',
              },
              <String, dynamic>{
                'begin_time': 3000,
                'end_time': 3400,
                'text': '世界',
              },
            ],
          },
        },
      });
      expect(transcript.segments.length, 2);
      expect(transcript.segments[0].text, '你好');
      expect(transcript.segments[0].end, closeTo(0.8, 1e-6));
      expect(transcript.segments[1].text, '世界');
      expect(transcript.text, contains('你好'));
    });

    test('choices.message.content 兜底文本', () {
      final transcript = DashScopeClient.parse(<String, dynamic>{
        'output': <String, dynamic>{
          'choices': <dynamic>[
            <String, dynamic>{
              'message': <String, dynamic>{
                'content': <dynamic>[
                  <String, dynamic>{'text': '兜底文本'},
                ],
              },
            },
          ],
        },
      });
      expect(transcript.text, '兜底文本');
      expect(transcript.isPlainText, isTrue);
    });

    test('JSON 字符串输入可解析', () {
      final transcript = DashScopeClient.parse(
        jsonEncode(<String, dynamic>{
          'output': <String, dynamic>{'text': 'json text'},
        }),
      );
      expect(transcript.text, 'json text');
    });

    test('业务错误码（HTTP 200）→ 抛 AsrException 并映射类型', () {
      try {
        DashScopeClient.parse(<String, dynamic>{
          'code': 'InvalidApiKey',
          'message': 'Invalid API-key provided.',
          'request_id': 'r1',
        });
        fail('应抛出 AsrException');
      } on AsrException catch (error) {
        expect(error.kind, AsrErrorKind.unauthorized);
        expect(error.message, contains('InvalidApiKey'));
      }
    });

    test('空响应 → 抛 badResponse', () {
      expect(
        () => DashScopeClient.parse(<String, dynamic>{
          'output': <String, dynamic>{},
        }),
        throwsA(
          isA<AsrException>().having(
            (error) => error.kind,
            'kind',
            AsrErrorKind.badResponse,
          ),
        ),
      );
    });

    test('非 JSON 字符串 → 抛 badResponse', () {
      expect(
        () => DashScopeClient.parse('not-json'),
        throwsA(isA<AsrException>()),
      );
    });
  });

  group('DashScopeClient 错误映射', () {
    test('HTTP 状态码映射中文提示与类型', () {
      expect(
        DashScopeClient.mapHttpError(401, null).kind,
        AsrErrorKind.unauthorized,
      );
      expect(
        DashScopeClient.mapHttpError(404, null).kind,
        AsrErrorKind.notFound,
      );
      expect(
        DashScopeClient.mapHttpError(413, null).kind,
        AsrErrorKind.payloadTooLarge,
      );
      expect(
        DashScopeClient.mapHttpError(429, null).kind,
        AsrErrorKind.rateLimited,
      );
      expect(DashScopeClient.mapHttpError(500, null).kind, AsrErrorKind.server);
      final bad = DashScopeClient.mapHttpError(400, <String, dynamic>{
        'code': 'InvalidParameter',
        'message': 'format is required',
      });
      expect(bad.kind, AsrErrorKind.badResponse);
      expect(bad.message, contains('format is required'));
      expect(bad.statusCode, 400);
    });

    test('Dio 超时/连接错误映射', () {
      final options = RequestOptions(path: '/');
      AsrException map(DioExceptionType type) => DashScopeClient.mapDioError(
        DioException(requestOptions: options, type: type),
      );
      expect(
        map(DioExceptionType.connectionTimeout).kind,
        AsrErrorKind.timeout,
      );
      expect(map(DioExceptionType.receiveTimeout).kind, AsrErrorKind.timeout);
      expect(map(DioExceptionType.connectionError).kind, AsrErrorKind.network);
      expect(map(DioExceptionType.cancel).kind, AsrErrorKind.canceled);
    });
  });

  // ---------------------------------------------------------------------------
  // 请求链路（注入假 HttpClientAdapter，不联网）
  // ---------------------------------------------------------------------------

  group('DashScopeClient 请求链路', () {
    test('发送 Authorization / JSON body / data URI，并解析响应', () async {
      final adapter = _FakeDashscopeAdapter(
        statusCode: 200,
        body: <String, dynamic>{
          'output': <String, dynamic>{
            'output': <String, dynamic>{
              'text': '测试文本',
              'sentence': <dynamic>[
                <String, dynamic>{
                  'begin_time': 0,
                  'end_time': 900,
                  'text': '测试文本',
                },
              ],
            },
          },
          'request_id': 'req-test',
        },
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final client = DashScopeClient(
        baseUrl: 'https://dashscope.aliyuncs.com',
        apiKey: 'sk-test-dummy',
        model: 'qwen-audio-3.1-asr-flash',
        dio: dio,
      );

      final transcript = await client.transcribeBytes(
        Uint8List.fromList(<int>[1, 2, 3]),
        format: 'mp3',
        filename: 'chunk.mp3',
      );

      expect(adapter.authHeader, 'Bearer sk-test-dummy');
      expect(adapter.requestedUri, contains('/api/v1/services/aigc/'));
      expect(
        adapter.requestedUri,
        endsWith('/multimodal-generation/generation'),
      );
      final body = adapter.requestBody!;
      expect(body['model'], 'qwen-audio-3.1-asr-flash');
      final audio =
          ((((body['input'] as Map<String, dynamic>)['messages']
                                  as List<dynamic>)
                              .single
                          as Map<String, dynamic>)['content']
                      as List<dynamic>)
                  .single
              as Map<String, dynamic>;
      expect(
        audio['audio'],
        'data:audio/mp3;base64,${base64Encode(<int>[1, 2, 3])}',
      );
      expect((body['parameters'] as Map<String, dynamic>)['format'], 'mp3');
      expect(transcript.text, '测试文本');
      expect(transcript.segments.single.end, closeTo(0.9, 1e-6));
    });

    test('HTTP 401 → AsrException(unauthorized)，携带业务错误信息', () async {
      final adapter = _FakeDashscopeAdapter(
        statusCode: 401,
        body: <String, dynamic>{
          'code': 'InvalidApiKey',
          'message': 'Invalid API-key provided.',
          'request_id': 'req-test',
        },
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final client = DashScopeClient(
        baseUrl: 'https://dashscope.aliyuncs.com',
        apiKey: 'sk-test-dummy',
        model: 'qwen-audio-3.1-asr-flash',
        dio: dio,
      );
      try {
        await client.transcribeBytes(
          Uint8List.fromList(<int>[1, 2, 3]),
          format: 'mp3',
        );
        fail('应抛出 AsrException');
      } on AsrException catch (error) {
        expect(error.kind, AsrErrorKind.unauthorized);
        expect(error.statusCode, 401);
        expect(error.message, contains('API Key 无效或无权限'));
      }
    });

    test('未配置 Key / 空音频在发请求前直接失败', () async {
      final adapter = _FakeDashscopeAdapter(
        statusCode: 200,
        body: <String, dynamic>{
          'output': <String, dynamic>{'text': 'x'},
        },
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final client = DashScopeClient(
        baseUrl: 'https://dashscope.aliyuncs.com',
        apiKey: '   ',
        model: 'qwen-audio-3.1-asr-flash',
        dio: dio,
      );
      expect(
        () =>
            client.transcribeBytes(Uint8List.fromList(<int>[1]), format: 'mp3'),
        throwsA(
          isA<AsrException>().having(
            (error) => error.kind,
            'kind',
            AsrErrorKind.notConfigured,
          ),
        ),
      );
      expect(adapter.calls, 0);
    });
  });

  // ---------------------------------------------------------------------------
  // AsrState：provider 选择 / 独立 Key / 翻译预热
  // ---------------------------------------------------------------------------

  group('AsrState provider 与 Key', () {
    late Directory root;
    late AppServices services;
    late AsrState state;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      root = Directory.systemTemp.createTempSync('kikoe_asr_dash_');
      PathProviderPlatform.instance = _TestPathProvider(root.path);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await AppPaths.init();
    });

    tearDownAll(() async {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    setUp(() async {
      await SecureStore.instance.deleteAll();
      final settings = await AppSettings.load();
      final api = KikoeruApi();
      final cache = LyricCache();
      services = AppServices(
        settings: settings,
        auth: AuthState(api: api, settings: settings),
        api: api,
        lyricCache: cache,
        subtitles: SubtitleRepository(api: api, cache: cache),
        tagCatalog: TagCatalog(api: api),
        markerStore: MarkerStore(),
        persistentPlaylist: PersistentPlaylistStore(),
        dedicatedPlaylists: DedicatedPlaylistStore(),
      );
      state = AsrState(services);
      await state.initialize();
    });

    tearDown(() {
      state.dispose();
    });

    test('默认 OpenAI 兼容；切到百炼使用预设 baseUrl/model', () {
      expect(state.provider, AsrProvider.openai);
      expect(state.baseUrl, AsrProviderDefaults.openaiBaseUrl);
      expect(state.model, AsrProviderDefaults.openaiModel);
      expect(state.configured, isFalse);

      state.setProvider(AsrProvider.dashscope);
      expect(state.provider, AsrProvider.dashscope);
      expect(state.baseUrl, AsrProviderDefaults.dashscopeBaseUrl);
      expect(state.model, 'qwen-audio-3.1-asr-flash');
      expect(state.config.provider, AsrProvider.dashscope);
    });

    test('两个 provider 的 Key 独立保存、切换不互相覆盖', () async {
      await state.setAsrApiKey('sk-test-openai-dummy');
      expect(state.configured, isTrue);
      expect(state.maskedApiKey, contains('••••'));
      expect(services.settings.hasAsrApiKey, isTrue);

      state.setProvider(AsrProvider.dashscope);
      expect(state.configured, isFalse, reason: '百炼 Key 尚未设置');
      await state.setAsrApiKey('sk-test-dashscope-dummy');
      expect(state.configured, isTrue);
      expect(
        await SecureStore.instance.read(AsrProviderDefaults.dashscopeSecureKey),
        'sk-test-dashscope-dummy',
      );

      state.setProvider(AsrProvider.openai);
      expect(state.configured, isTrue, reason: 'OpenAI Key 应保留');
      expect(
        await SecureStore.instance.read(AsrProviderDefaults.openaiSecureKey),
        'sk-test-openai-dummy',
      );

      // 清除当前（OpenAI）Key 不影响百炼 Key。
      await state.clearAsrApiKey();
      expect(state.configured, isFalse);
      expect(services.settings.hasAsrApiKey, isFalse);
      state.setProvider(AsrProvider.dashscope);
      expect(state.configured, isTrue);
      expect(
        await SecureStore.instance.read(AsrProviderDefaults.dashscopeSecureKey),
        'sk-test-dashscope-dummy',
      );
    });

    test('provider 的 baseUrl/model 分别保存', () {
      state.setProvider(AsrProvider.dashscope);
      state.setBaseUrl('https://dashscope-intl.aliyuncs.com');
      state.setModel('qwen-audio-asr');
      expect(state.baseUrl, 'https://dashscope-intl.aliyuncs.com');
      expect(state.model, 'qwen-audio-asr');

      state.setProvider(AsrProvider.openai);
      expect(state.baseUrl, AsrProviderDefaults.openaiBaseUrl);
      expect(state.model, AsrProviderDefaults.openaiModel);

      state.setProvider(AsrProvider.dashscope);
      expect(state.baseUrl, 'https://dashscope-intl.aliyuncs.com');
      expect(state.model, 'qwen-audio-asr');
    });

    test('翻译预热回调：传入歌词行，失败被忽略', () async {
      final captured = <List<String>>[];
      state.lyricsTranslationWarmer = (lines) async {
        captured.add(lines);
      };
      await state.warmLyricsTranslation(_document(['第一行', '第二行']));
      expect(captured.single, <String>['第一行', '第二行']);

      state.lyricsTranslationWarmer = (lines) async {
        throw StateError('translation unavailable');
      };
      // 不应抛出。
      await state.warmLyricsTranslation(_document(['第三行']));

      // 未注入回调时直接返回。
      state.lyricsTranslationWarmer = null;
      await state.warmLyricsTranslation(_document(['第四行']));
    });
  });
}
