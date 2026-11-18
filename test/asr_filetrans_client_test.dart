// 百炼非实时文件转写客户端单元测试：纯函数（policy/body/query/结果 JSON）+
// 假 HttpClientAdapter 请求链路，全部不联网。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/services/asr/asr_client.dart';
import 'package:kikoe/services/asr/asr_line_splitter.dart';
import 'package:kikoe/services/asr/asr_filetrans_models.dart';
import 'package:kikoe/services/asr/asr_filetrans_service.dart';
import 'package:kikoe/services/asr/asr_job.dart';
import 'package:kikoe/services/asr/dashscope_filetrans_client.dart';

/// 假 HttpClientAdapter：按请求路由返回预设响应并记录请求。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    // 消费请求体：让 dio 真正触发上传进度回调（模拟真实发送）。
    if (requestStream != null) {
      try {
        await requestStream.drain<void>();
      } catch (_) {}
    }
    return handler(options);
  }

  @override
  void close({bool force = false}) {}

  static ResponseBody json(Object data, {int status = 200}) {
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }
}

Map<String, dynamic> _uploadPolicyData() => <String, dynamic>{
  'request_id': 'req-policy',
  'data': <String, dynamic>{
    'policy': 'policy-value',
    'signature': 'signature-value',
    'upload_dir': 'dashscope-instant/abc/2026-11-02/xyz',
    'upload_host': 'https://dashscope-file-test.oss-cn-beijing.aliyuncs.com',
    'expire_in_seconds': 300,
    'max_file_size_mb': 2000,
    'capacity_limit_mb': 999999999,
    'oss_access_key_id': 'LTA-test',
    'x_oss_object_acl': 'private',
    'x_oss_forbid_overwrite': 'true',
  },
};

/// 真实响应（已脱敏）：查询响应为 `output.output.results` 嵌套。
Map<String, dynamic> _queryResponseNested() => <String, dynamic>{
  'request_id': 'req-query',
  'output': <String, dynamic>{
    'task_id': 'task-1',
    'task_status': 'SUCCEEDED',
    'submit_time': '2026-11-02 19:16:57.897',
    'scheduled_time': '2026-11-02 19:16:57.952',
    'end_time': '2026-11-02 19:17:07.348',
    'output': <String, dynamic>{
      'file_url': 'https://example.com/audio.mp3',
      'results': <dynamic>[
        <String, dynamic>{
          'file_url': 'https://example.com/audio.mp3',
          'results': <dynamic>[],
          'transcription_url': 'https://example.com/result.json',
          'subtask_status': 'SUCCEEDED',
        },
      ],
    },
  },
  'usage': <String, dynamic>{'duration': 516},
};

/// 带字/词级时间戳的识别结果（长句 + 标点独立字段）。
Map<String, dynamic> _wordsTranscriptionJson() => <String, dynamic>{
  'properties': <String, dynamic>{
    'audio_format': 'mp3',
    'original_duration_in_milliseconds': 4200,
  },
  'transcripts': <dynamic>[
    <String, dynamic>{
      'channel_id': 0,
      'text': '你好，今天天气很好。',
      'sentences': <dynamic>[
        <String, dynamic>{
          'begin_time': 100,
          'end_time': 4000,
          'text': '你好，今天天气很好。',
          'words': <dynamic>[
            <String, dynamic>{'begin_time': 100, 'end_time': 600, 'text': '你好'},
            <String, dynamic>{
              'begin_time': 700,
              'end_time': 1100,
              'text': '今天',
              'punctuation': '，',
            },
            <String, dynamic>{'begin_time': 1200, 'end_time': 1800, 'text': '天气'},
            <String, dynamic>{'begin_time': 1900, 'end_time': 2600, 'text': '很'},
            <String, dynamic>{
              'begin_time': 2700,
              'end_time': 3300,
              'text': '好',
              'punctuation': '。',
            },
          ],
        },
      ],
    },
  ],
};

Map<String, dynamic> _transcriptionJson() => <String, dynamic>{
  'file_url': 'https://example.com/audio.mp3',
  'properties': <String, dynamic>{
    'audio_format': 'mp3',
    'channels': <int>[0, 1],
    'original_sampling_rate': 48000,
    'original_duration_in_milliseconds': 516331,
  },
  'transcripts': <dynamic>[
    <String, dynamic>{
      'channel_id': 0,
      'content_duration_in_milliseconds': 416000,
      'text': '頭領、夜分に失礼します。失礼します。',
      'sentences': <dynamic>[
        <String, dynamic>{
          'begin_time': 7880,
          'end_time': 10360,
          'text': '頭領、夜分に失礼します。',
          'sentence_id': 1,
          'words': <dynamic>[
            <String, dynamic>{
              'begin_time': 7880,
              'end_time': 8080,
              'text': '頭',
              'punctuation': '',
              'confidence': 1.0,
            },
          ],
        },
        <String, dynamic>{
          'begin_time': 10360,
          'end_time': 10360,
          'text': '失礼します。',
          'sentence_id': 2,
        },
        <String, dynamic>{
          'begin_time': 9000,
          'end_time': 14000,
          'text': '重叠句',
          'sentence_id': 3,
        },
      ],
    },
    <String, dynamic>{
      'channel_id': 1,
      'text': '第二声道',
      'sentences': <dynamic>[
        <String, dynamic>{'begin_time': 0, 'end_time': 100, 'text': '第二声道'},
      ],
    },
  ],
  'usage': <String, dynamic>{'input_tokens': 5380, 'output_tokens': 848},
};

void main() {
  group('AsrFiletransModel / AsrLanguageOptions', () {
    test('默认模型与模型清单', () {
      expect(AsrFiletransModel.defaultId, 'qwen-audio-3.1-asr-flash-filetrans');
      expect(AsrFiletransModel.byId(null).id, AsrFiletransModel.defaultId);
      expect(AsrFiletransModel.byId('unknown').id, AsrFiletransModel.defaultId);
      expect(AsrFiletransModel.isKnown('fun-asr'), isTrue);
      expect(AsrFiletransModel.isKnown('nope'), isFalse);
      expect(AsrFiletransModel.all.length, 4);
      // qwen3-asr-flash-filetrans 通用域名不可用：不在可选列表，isKnown=false。
      expect(AsrFiletransModel.isKnown('qwen3-asr-flash-filetrans'), isFalse);
      expect(
        AsrFiletransModel.byId('qwen3-asr-flash-filetrans').id,
        AsrFiletransModel.defaultId,
      );
      expect(AsrFiletransModel.byId('fun-asr').speedFactor, 20);
      expect(AsrFiletransModel.byId('paraformer-v2').speedFactor, 20);
      expect(AsrFiletransModel.byId('fun-asr').maxAudioHours, 12);
      expect(
        AsrFiletransModel.byId(
          'qwen-audio-3.1-asr-flash-filetrans',
        ).supportsSensitiveWordFilter,
        isTrue,
      );
    });

    test('语言选项与默认语言', () {
      expect(AsrLanguageOptions.defaultCode, 'ja');
      expect(AsrLanguageOptions.all.first.code, 'ja');
      expect(AsrLanguageOptions.labelFor('ja'), '日语');
      expect(AsrLanguageOptions.labelFor('auto'), '自动');
      expect(AsrLanguageOptions.labelFor('xx'), 'xx');
    });
  });

  group('URL / 上传凭证 / 对象 key / 表单字段', () {
    test('normalizeBase 不重复拼接 /api/v1', () {
      expect(
        DashScopeFileTranscriptionClient.normalizeBase(
          'https://dashscope.aliyuncs.com/',
        ),
        'https://dashscope.aliyuncs.com',
      );
      expect(
        DashScopeFileTranscriptionClient.normalizeBase(
          'https://dashscope.aliyuncs.com/api/v1',
        ),
        'https://dashscope.aliyuncs.com',
      );
      expect(
        DashScopeFileTranscriptionClient.normalizeBase(
          'https://ws.cn-beijing.maas.aliyuncs.com/api/v1/',
        ),
        'https://ws.cn-beijing.maas.aliyuncs.com',
      );
      final client = DashScopeFileTranscriptionClient(
        baseUrl: 'https://dashscope.aliyuncs.com/api/v1',
        apiKey: 'sk-test-dummy',
        modelId: AsrFiletransModel.defaultId,
      );
      expect(
        client.uploadsUrl,
        'https://dashscope.aliyuncs.com/api/v1/uploads',
      );
      expect(
        client.submitUrl,
        'https://dashscope.aliyuncs.com/api/v1/services/audio/asr/'
        'transcription',
      );
      expect(
        client.taskUrl('task-1'),
        'https://dashscope.aliyuncs.com/api/v1/tasks/task-1',
      );
      expect(
        client.cancelUrl('task-1'),
        'https://dashscope.aliyuncs.com/api/v1/tasks/task-1/cancel',
      );
    });

    test('parseUploadPolicy 解析必要字段并可识别缺失', () {
      final policy = DashScopeFileTranscriptionClient.parseUploadPolicy(
        _uploadPolicyData(),
      );
      expect(policy.uploadDir, 'dashscope-instant/abc/2026-11-02/xyz');
      expect(
        policy.uploadHost,
        'https://dashscope-file-test.oss-cn-beijing.aliyuncs.com',
      );
      expect(policy.ossAccessKeyId, 'LTA-test');
      expect(policy.xOssObjectAcl, 'private');
      expect(policy.xOssForbidOverwrite, 'true');
      expect(policy.expireInSeconds, 300);

      expect(
        () => DashScopeFileTranscriptionClient.parseUploadPolicy(
          <String, dynamic>{
            'data': <String, dynamic>{'policy': 'x'},
          },
        ),
        throwsA(isA<AsrException>()),
      );
    });

    test('buildObjectKey：目录 + 安全字符 + 唯一时间戳 + 扩展名', () {
      final policy = DashScopeFileTranscriptionClient.parseUploadPolicy(
        _uploadPolicyData(),
      );
      final key = DashScopeFileTranscriptionClient.buildObjectKey(
        policy: policy,
        workId: '1727560',
        trackKey: '本編mp3/01.導入パート.mp3',
        extension: '.mp3',
        now: DateTime.fromMillisecondsSinceEpoch(1762000000000),
      );
      expect(key, startsWith('dashscope-instant/abc/2026-11-02/xyz/asr_'));
      expect(key, endsWith('.mp3'));
      expect(RegExp(r'^[A-Za-z0-9._/-]+$').hasMatch(key), isTrue);
      expect(key, isNot(contains('導入')));
      expect(
        DashScopeFileTranscriptionClient.buildObjectKey(
          policy: policy,
          workId: '1',
          trackKey: 'a',
          extension: '.mp3',
          now: DateTime.fromMillisecondsSinceEpoch(1),
        ),
        isNot(key),
      );
      expect(
        DashScopeFileTranscriptionClient.buildObjectKey(
          policy: policy,
          workId: '1',
          trackKey: 'a',
          extension: '.xyz',
          now: DateTime.fromMillisecondsSinceEpoch(1),
        ),
        endsWith('.xyz'),
      );
      expect(DashScopeFileTranscriptionClient.buildOssUrl(key), 'oss://$key');
    });

    test('buildUploadFields 包含全部必需表单字段', () {
      final policy = DashScopeFileTranscriptionClient.parseUploadPolicy(
        _uploadPolicyData(),
      );
      final fields = DashScopeFileTranscriptionClient.buildUploadFields(
        policy,
        'dir/file.mp3',
      );
      expect(fields['OSSAccessKeyId'], 'LTA-test');
      expect(fields['Signature'], 'signature-value');
      expect(fields['policy'], 'policy-value');
      expect(fields['x-oss-object-acl'], 'private');
      expect(fields['x-oss-forbid-overwrite'], 'true');
      expect(fields['key'], 'dir/file.mp3');
      expect(fields['success_action_status'], '200');
    });
  });

  group('提交任务 body / 响应 / 查询响应', () {
    test('buildSubmitBody：language_hints / 敏感词过滤 / channel_id', () {
      final body = DashScopeFileTranscriptionClient.buildSubmitBody(
        modelId: 'qwen-audio-3.1-asr-flash-filetrans',
        ossUrl: 'oss://dir/file.mp3',
        languageHints: <String>['JA', ' zh ', 'auto', 'en', 'ko', 'extra'],
        systemReservedFilter: false,
      );
      expect(body['model'], 'qwen-audio-3.1-asr-flash-filetrans');
      final input = body['input'] as Map<String, dynamic>;
      expect(
        (input['file_urls'] as List<dynamic>).single,
        'oss://dir/file.mp3',
      );
      final parameters = body['parameters'] as Map<String, dynamic>;
      expect((parameters['channel_id'] as List<dynamic>).single, 0);
      // 最多 4 个、去 auto、转小写。
      expect(parameters['language_hints'], <String>['ja', 'zh', 'en', 'ko']);
      final filter = parameters['special_word_filter'] as Map<String, dynamic>;
      expect(filter['system_reserved_filter'], isFalse);

      final autoBody = DashScopeFileTranscriptionClient.buildSubmitBody(
        modelId: 'fun-asr',
        ossUrl: 'oss://dir/file.mp3',
        languageHints: <String>['auto'],
        systemReservedFilter: true,
      );
      final autoParameters = autoBody['parameters'] as Map<String, dynamic>;
      expect(autoParameters.containsKey('language_hints'), isFalse);
      expect(
        (autoParameters['special_word_filter']
            as Map<String, dynamic>)['system_reserved_filter'],
        isTrue,
      );
    });

    test('parseSubmitResponse 正常与缺 task_id', () {
      final submit = DashScopeFileTranscriptionClient.parseSubmitResponse(
        <String, dynamic>{
          'output': <String, dynamic>{
            'task_id': 'task-abc',
            'task_status': 'PENDING',
          },
          'request_id': 'req',
        },
      );
      expect(submit.taskId, 'task-abc');
      expect(submit.taskStatus, 'PENDING');
      expect(
        () => DashScopeFileTranscriptionClient.parseSubmitResponse(
          <String, dynamic>{'code': 'InvalidApiKey', 'message': 'bad key'},
        ),
        throwsA(
          isA<AsrException>().having(
            (error) => error.message,
            'message',
            contains('InvalidApiKey'),
          ),
        ),
      );
    });

    test('parseQueryResponse：兼容 output.output.results 嵌套', () {
      final snapshot = DashScopeFileTranscriptionClient.parseQueryResponse(
        _queryResponseNested(),
      );
      expect(snapshot.taskId, 'task-1');
      expect(snapshot.status, 'SUCCEEDED');
      expect(snapshot.isSucceeded, isTrue);
      expect(snapshot.transcriptionUrl, 'https://example.com/result.json');
      expect(snapshot.audioDurationSeconds, 516);
    });

    test('parseQueryResponse：扁平 output.results 与失败/排队', () {
      final flat = DashScopeFileTranscriptionClient.parseQueryResponse(
        <String, dynamic>{
          'output': <String, dynamic>{
            'task_id': 'task-2',
            'task_status': 'RUNNING',
            'results': <dynamic>[
              <String, dynamic>{'subtask_status': 'RUNNING'},
            ],
          },
        },
      );
      expect(flat.status, 'RUNNING');
      expect(flat.isRunning, isTrue);
      expect(flat.transcriptionUrl, isNull);

      final failed = DashScopeFileTranscriptionClient.parseQueryResponse(
        <String, dynamic>{
          'output': <String, dynamic>{
            'task_id': 'task-3',
            'task_status': 'SUCCEEDED',
            'results': <dynamic>[
              <String, dynamic>{
                'code': 'FILE_DOWNLOAD_FAILED',
                'message': 'FILE_DOWNLOAD_FAILED',
                'subtask_status': 'FAILED',
              },
            ],
          },
        },
      );
      expect(failed.errorCode, 'FILE_DOWNLOAD_FAILED');
      expect(failed.failureMessage, contains('FILE_DOWNLOAD_FAILED'));

      final pending = DashScopeFileTranscriptionClient.parseQueryResponse(
        <String, dynamic>{
          'output': <String, dynamic>{
            'task_id': 'task-4',
            'task_status': 'PENDING',
          },
        },
      );
      expect(pending.isPending, isTrue);
      expect(pending.isTerminal, isFalse);
    });
  });

  group('识别结果解析 → cues / LRC / SRT', () {
    test('句级毫秒、多声道取 0、非法与重叠时间轴修正', () {
      final result = DashScopeFileTranscriptionClient.parseTranscriptionResult(
        _transcriptionJson(),
      );
      expect(result.originalDurationMs, 516331);
      expect(result.channelId, 0);
      expect(result.text, contains('頭領'));
      expect(result.sentences.length, 3);
      // 第 1 句正常。
      expect(result.sentences[0].beginMs, 7880);
      expect(result.sentences[0].endMs, 10360);
      expect(result.sentences[0].text, '頭領、夜分に失礼します。');
      // 第 2 句 end<=begin → +400ms。
      expect(result.sentences[1].beginMs, 10360);
      expect(result.sentences[1].endMs, 10760);
      // 第 3 句与第 2 句重叠：前一句 end 收到后一句 begin（不合并）。
      expect(result.sentences[2].beginMs, 9000);
      expect(result.sentences[2].endMs, 14000);

      final cues = DashScopeFileTranscriptionClient.buildCues(result);
      expect(cues.length, 3);
      expect(cues.first.start, const Duration(milliseconds: 7880));
      expect(cues.first.end, const Duration(milliseconds: 10360));

      final document = DashScopeFileTranscriptionClient.buildDocument(
        result,
        title: '01.導入パート.mp3',
      );
      expect(document.cues.length, 3);
      final lrc = document.toLrc();
      expect(lrc, contains('[0:07.88]頭領、夜分に失礼します。'));
      final srt = document.toSrt();
      expect(srt, contains('1\n00:00:07,880 --> 00:00:10,360'));
      expect(srt, contains('頭領、夜分に失礼します。'));
      // SRT 可被解析回 cues。
      expect(SubtitleDocument.parse(srt).cues.length, 3);
    });

    test('解析句内字/词级时间戳（words，含 punctuation）', () {
      final result = DashScopeFileTranscriptionClient.parseTranscriptionResult(
        _wordsTranscriptionJson(),
      );
      final sentence = result.sentences.single;
      expect(sentence.text, '你好，今天天气很好。');
      expect(sentence.words.length, 5);
      expect(sentence.words.first.text, '你好');
      expect(sentence.words.first.beginMs, 100);
      expect(sentence.words[1].text, '今天，');
      expect(sentence.words.last.text, '好。');
      expect(sentence.words.last.endMs, 3300);
      // words 与句级时间不完全一致时以 words 为准，但不超过句尾。
      expect(
        sentence.words.every(
          (word) => word.beginMs >= 0 && word.endMs <= sentence.endMs,
        ),
        isTrue,
      );
    });

    test('buildSplitDocument：长句按字级时间戳与标点自动拆行', () {
      final result = DashScopeFileTranscriptionClient.parseTranscriptionResult(
        _wordsTranscriptionJson(),
      );
      final split = DashScopeFileTranscriptionClient.buildSplitDocument(
        result,
        title: '01 长句',
        options: const AsrSplitOptions(maxLineUnits: 8),
      );
      expect(split.cues.length, greaterThan(1));
      expect(
        split.cues.map((cue) => cue.text).join(),
        contains('今天天气很好'),
      );
      // 时间单调不重叠。
      for (var i = 1; i < split.cues.length; i++) {
        expect(
          split.cues[i].start >= split.cues[i - 1].end,
          isTrue,
          reason: '第 $i 条与上一条重叠',
        );
      }
      // 关闭拆分时保持句级边界。
      final plain = DashScopeFileTranscriptionClient.buildSplitDocument(
        result,
        split: false,
      );
      expect(plain.cues.length, 1);
    });

    test('空文本句跳过；缺少 transcripts 抛错', () {
      final json = _transcriptionJson();
      final transcripts =
          (json['transcripts'] as List<dynamic>).first as Map<String, dynamic>;
      (transcripts['sentences'] as List<dynamic>).add(<String, dynamic>{
        'begin_time': 1,
        'end_time': 2,
        'text': '   ',
      });
      final result = DashScopeFileTranscriptionClient.parseTranscriptionResult(
        json,
      );
      expect(result.sentences.length, 3);
      expect(
        () => DashScopeFileTranscriptionClient.parseTranscriptionResult(
          <String, dynamic>{'properties': <String, dynamic>{}},
        ),
        throwsA(isA<AsrException>()),
      );
    });

    test('subtitle_parser：toSrt 格式与 LRC 时间戳', () {
      final document = SubtitleDocument(
        cues: <SubtitleCue>[
          SubtitleCue(
            start: Duration.zero,
            end: const Duration(seconds: 2, milliseconds: 500),
            text: '第一句',
          ),
          SubtitleCue(
            start: const Duration(hours: 1, minutes: 2, seconds: 3),
            end: const Duration(
              hours: 1,
              minutes: 2,
              seconds: 5,
              milliseconds: 250,
            ),
            text: '第二句',
          ),
        ],
        format: SubtitleFormat.lrc,
      );
      final srt = document.toSrt();
      expect(srt, contains('1\n00:00:00,000 --> 00:00:02,500\n第一句'));
      expect(srt, contains('2\n01:02:03,000 --> 01:02:05,250\n第二句'));
      expect(document.toLrc(), contains('[0:00.00]第一句'));
    });
  });

  group('错误映射', () {
    test('HTTP 状态码 → 中文 AsrException', () {
      expect(
        DashScopeFileTranscriptionClient.mapHttpError(401, null).kind,
        AsrErrorKind.unauthorized,
      );
      expect(
        DashScopeFileTranscriptionClient.mapHttpError(404, null).kind,
        AsrErrorKind.notFound,
      );
      expect(
        DashScopeFileTranscriptionClient.mapHttpError(413, null).kind,
        AsrErrorKind.payloadTooLarge,
      );
      expect(
        DashScopeFileTranscriptionClient.mapHttpError(429, null).kind,
        AsrErrorKind.rateLimited,
      );
      final server = DashScopeFileTranscriptionClient.mapHttpError(
        500,
        <String, dynamic>{'code': 'InternalError', 'message': 'boom'},
      );
      expect(server.kind, AsrErrorKind.server);
      expect(server.message, contains('500'));
      expect(server.message, contains('boom'));
    });

    test('Dio 超时 / 连接错误 / 取消映射', () {
      final options = RequestOptions(path: '/');
      AsrException map(DioExceptionType type) =>
          DashScopeFileTranscriptionClient.mapDioError(
            DioException(requestOptions: options, type: type),
          );
      expect(
        map(DioExceptionType.connectionTimeout).kind,
        AsrErrorKind.timeout,
      );
      expect(map(DioExceptionType.sendTimeout).kind, AsrErrorKind.timeout);
      expect(map(DioExceptionType.receiveTimeout).kind, AsrErrorKind.timeout);
      expect(map(DioExceptionType.connectionError).kind, AsrErrorKind.network);
      expect(map(DioExceptionType.cancel).kind, AsrErrorKind.canceled);
    });

    test('进度估算单调且封顶 0.90', () {
      final expected = const Duration(seconds: 17);
      final values = <double>[
        for (var i = 0; i <= 20; i++)
          AsrFiletransService.recognizeProgress(
            Duration(milliseconds: i * 1000),
            expected,
          ),
      ];
      for (var i = 1; i < values.length; i++) {
        expect(values[i], greaterThanOrEqualTo(values[i - 1]));
      }
      expect(values.first, closeTo(0.47, 1e-9));
      expect(values.last, closeTo(0.90, 1e-9));
      expect(
        AsrFiletransService.recognizeProgress(
          const Duration(hours: 2),
          expected,
        ),
        0.90,
      );
      expect(
        AsrFiletransService.recognizeProgress(
          const Duration(seconds: 1),
          Duration.zero,
        ),
        0.47,
      );
    });

    test('轮询退避：指数增长并封顶 60 秒', () {
      expect(AsrFiletransService.pollBackoff(const Duration(seconds: 2), 1),
          const Duration(seconds: 2));
      expect(AsrFiletransService.pollBackoff(const Duration(seconds: 2), 2),
          const Duration(seconds: 4));
      expect(AsrFiletransService.pollBackoff(const Duration(seconds: 2), 3),
          const Duration(seconds: 8));
      expect(AsrFiletransService.pollBackoff(const Duration(seconds: 2), 10),
          const Duration(seconds: 60));
      expect(AsrFiletransService.pollBackoff(Duration.zero, 1),
          const Duration(seconds: 2));
    });

    test('轮询错误分类：网络/超时/5xx/限流可重试，鉴权与参数错误不重试', () {
      expect(
        AsrFiletransService.isRetryablePollError(
          const AsrException('x', kind: AsrErrorKind.network),
        ),
        isTrue,
      );
      expect(
        AsrFiletransService.isRetryablePollError(
          const AsrException('x', kind: AsrErrorKind.timeout),
        ),
        isTrue,
      );
      expect(
        AsrFiletransService.isRetryablePollError(
          const AsrException('x', kind: AsrErrorKind.server),
        ),
        isTrue,
      );
      expect(
        AsrFiletransService.isRetryablePollError(
          const AsrException('x', kind: AsrErrorKind.rateLimited),
        ),
        isTrue,
      );
      for (final kind in [
        AsrErrorKind.unauthorized,
        AsrErrorKind.notFound,
        AsrErrorKind.payloadTooLarge,
        AsrErrorKind.badResponse,
      ]) {
        expect(
          AsrFiletransService.isRetryablePollError(
            AsrException('x', kind: kind),
          ),
          isFalse,
          reason: '$kind 不应重试',
        );
      }
    });

    test('文件转写配置默认有轮询总超时与连续错误上限', () {
      const config = AsrFiletransConfig(
        baseUrl: 'https://dashscope.aliyuncs.com',
        apiKey: 'k',
        modelId: 'm',
      );
      expect(config.maxPollDuration, const Duration(hours: 6));
      expect(config.maxConsecutivePollErrors, 5);
      expect(config.autoSave, isTrue);
      expect(config.isConfigured, isTrue);
    });
  });

  group('请求链路（假 HttpClientAdapter，不联网）', () {
    test('getPolicy → 流式 multipart 上传 → 提交（请求头/body）→ 查询 → 取消', () async {
      final submitted = <Map<String, dynamic>>[];
      final adapter = _FakeAdapter((options) async {
        final path = options.uri.path;
        if (options.method == 'GET' && path.endsWith('/api/v1/uploads')) {
          return _FakeAdapter.json(_uploadPolicyData());
        }
        if (options.method == 'POST' &&
            options.uri.host.contains('dashscope-file-test')) {
          return ResponseBody.fromString('', 200);
        }
        if (options.method == 'POST' &&
            path.endsWith('/services/audio/asr/transcription')) {
          final data = options.data;
          if (data is Map) {
            submitted.add(Map<String, dynamic>.from(data));
          }
          return _FakeAdapter.json(<String, dynamic>{
            'output': <String, dynamic>{
              'task_id': 'task-chain',
              'task_status': 'PENDING',
            },
            'request_id': 'req-submit',
          });
        }
        if (options.method == 'GET' && path.contains('/api/v1/tasks/')) {
          return _FakeAdapter.json(_queryResponseNested());
        }
        if (options.method == 'POST' && path.endsWith('/cancel')) {
          return _FakeAdapter.json(<String, dynamic>{'request_id': 'req'});
        }
        if (options.method == 'GET' &&
            options.uri.host == 'example.com' &&
            path.endsWith('.json')) {
          return _FakeAdapter.json(_transcriptionJson());
        }
        return _FakeAdapter.json(<String, dynamic>{
          'code': 'NotFound',
          'message': path,
        }, status: 404);
      });
      final dio = Dio()..httpClientAdapter = adapter;
      final client = DashScopeFileTranscriptionClient(
        baseUrl: 'https://dashscope.aliyuncs.com/api/v1',
        apiKey: 'sk-test-dummy',
        modelId: AsrFiletransModel.defaultId,
        dio: dio,
      );

      final policy = await client.getUploadPolicy();
      expect(policy.uploadHost, contains('dashscope-file-test'));
      final uploadRequest = adapter.requests.firstWhere(
        (request) => request.method == 'GET',
      );
      expect(
        uploadRequest.uri.toString(),
        contains('/api/v1/uploads?action=getPolicy&model='),
      );
      expect(uploadRequest.headers['Authorization'], 'Bearer sk-test-dummy');

      final dir = Directory.systemTemp.createTempSync('kikoe_asr_client_');
      try {
        final file = File('${dir.path}/chunk.mp3')
          ..writeAsBytesSync(List<int>.filled(2048, 7));
        final progress = <int>[];
        final ossUrl = await client.uploadAudio(
          file,
          workId: '1727560',
          trackKey: '本編mp3/01.導入パート.mp3',
          onSendProgress: (sent, total) => progress.add(sent),
        );
        expect(ossUrl, startsWith('oss://dashscope-instant/abc/'));
        expect(ossUrl, endsWith('.mp3'));
        final postUpload = adapter.requests.lastWhere(
          (request) =>
              request.method == 'POST' && request.uri.host.contains('oss'),
        );
        final formData = postUpload.data;
        expect(formData, isA<FormData>());
        final fields = <String, String>{
          for (final field in (formData as FormData).fields)
            field.key: field.value,
        };
        expect(fields['OSSAccessKeyId'], 'LTA-test');
        expect(fields['key'], startsWith('dashscope-instant/abc/'));
        expect(fields['success_action_status'], '200');
        expect(formData.files.single.key, 'file');
        expect(formData.files.single.value.filename, endsWith('.mp3'));
        expect(progress, isNotEmpty);

        final submit = await client.submitTask(
          ossUrl,
          languageHints: <String>['ja'],
          systemReservedFilter: false,
        );
        expect(submit.taskId, 'task-chain');
        final submitRequest = adapter.requests.lastWhere(
          (request) => request.uri.path.endsWith('/transcription'),
        );
        expect(submitRequest.headers['X-DashScope-Async'], 'enable');
        expect(
          submitRequest.headers['X-DashScope-OssResourceResolve'],
          'enable',
        );
        expect(submitted.single['model'], AsrFiletransModel.defaultId);
        expect(
          (submitted.single['parameters']
              as Map<String, dynamic>)['special_word_filter'],
          <String, dynamic>{'system_reserved_filter': false},
        );

        final snapshot = await client.queryTask('task-chain');
        expect(snapshot.isSucceeded, isTrue);
        expect(snapshot.transcriptionUrl, 'https://example.com/result.json');
        final queryRequest = adapter.requests.lastWhere(
          (request) =>
              request.method == 'GET' &&
              request.uri.path.contains('/tasks/task-chain'),
        );
        expect(queryRequest.headers['Authorization'], 'Bearer sk-test-dummy');

        final json = await client.downloadTranscription(
          snapshot.transcriptionUrl!,
        );
        expect(json['transcripts'], isA<List<dynamic>>());

        expect(await client.cancelTask('task-chain'), isTrue);
        expect(
          adapter.requests.any(
            (request) => request.uri.path.endsWith('/task-chain/cancel'),
          ),
          isTrue,
        );
      } finally {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('HTTP 401 → AsrException(unauthorized)', () async {
      final adapter = _FakeAdapter(
        (options) async => _FakeAdapter.json(<String, dynamic>{
          'code': 'InvalidApiKey',
          'message': 'Invalid API-key provided.',
        }, status: 401),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final client = DashScopeFileTranscriptionClient(
        baseUrl: 'https://dashscope.aliyuncs.com',
        apiKey: 'sk-test-dummy',
        modelId: AsrFiletransModel.defaultId,
        dio: dio,
      );
      try {
        await client.getUploadPolicy();
        fail('应抛出 AsrException');
      } on AsrException catch (error) {
        expect(error.kind, AsrErrorKind.unauthorized);
        expect(error.statusCode, 401);
      }
    });
  });

  group('AsrJob 进度/文案', () {
    AsrJob buildJob({
      AsrJobStatus status = AsrJobStatus.recognizing,
      double progress = 0.5,
      Duration? elapsed,
    }) => AsrJob(
      workId: 1,
      workTitle: '作品',
      trackKey: '1/1',
      trackTitle: '曲目',
      model: AsrFiletransModel.defaultId,
      audioDurationMs: 516331,
      createdAt: DateTime(2026, 11, 2),
      status: status,
      progress: progress,
      elapsed: elapsed,
    );

    test('percent / statusLabel / stageMessage 含已用时与预计剩余', () {
      final job = buildJob(elapsed: const Duration(seconds: 10));
      expect(job.percent, 50);
      expect(job.statusLabel, '识别中');
      expect(job.stageMessage, contains('识别中'));
      expect(job.stageMessage, contains('已用时 00:10'));
      expect(job.stageMessage, contains('预计剩余 00:10'));
      expect(job.isRunning, isTrue);
      expect(job.estimatedRemaining, const Duration(seconds: 10));

      job.progress = 1;
      job.status = AsrJobStatus.done;
      job.sentenceCount = 52;
      job.saved = true;
      expect(job.percent, 100);
      expect(job.isDone, isTrue);
      expect(job.stageMessage, contains('共 52 句'));
    });

    test('toJson/fromJson round-trip（不含 document）', () {
      final job = AsrJob(
        workId: 1,
        workTitle: '作品',
        trackKey: '1/1',
        trackTitle: '曲目',
        model: AsrFiletransModel.defaultId,
        audioDurationMs: 516331,
        createdAt: DateTime(2026, 11, 2),
        status: AsrJobStatus.recognizing,
        progress: 0.5,
        elapsed: const Duration(seconds: 3),
        workJson: <String, dynamic>{'id': 1, 'title': '作品'},
      );
      job
        ..taskId = 'task-1'
        ..sentenceCount = 52
        ..saved = true
        ..lrcPath = 'a.asr.lrc'
        ..srtPath = 'a.asr.srt';
      final json = job.toJson();
      expect(json.containsKey('document'), isFalse);
      final restored = AsrJob.fromJson(json);
      expect(restored.workId, 1);
      expect(restored.trackKey, '1/1');
      expect(restored.status, AsrJobStatus.recognizing);
      expect(restored.taskId, 'task-1');
      expect(restored.sentenceCount, 52);
      expect(restored.saved, isTrue);
      expect(restored.lrcPath, 'a.asr.lrc');
      expect(restored.srtPath, 'a.asr.srt');
      expect(restored.elapsed, const Duration(seconds: 3));
      expect(restored.workJson?['title'], '作品');
    });
  });
}
