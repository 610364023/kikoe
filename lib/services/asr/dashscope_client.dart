import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'asr_client.dart';
import 'asr_provider.dart';

/// 阿里云百炼（DashScope）qwen-audio 语音识别客户端。
///
/// 请求 `POST https://dashscope.aliyuncs.com/api/v1/services/aigc/
/// multimodal-generation/generation`，Header `Authorization: Bearer key`，
/// body 形如：
/// ```json
/// {
///   "model": "qwen-audio-3.1-asr-flash",
///   "input": {"messages": [{"role": "user", "content": [{"audio": "data:audio/mp3;base64,..."}]}]},
///   "parameters": {"format": "mp3"}
/// }
/// ```
/// 响应文本位于 `output.output.text`（兼容 `output.text`），时间轴位于
/// `output.output.sentence` / `output.output.words`（相对该段音频）。
class DashScopeClient {
  DashScopeClient({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    Dio? dio,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 20),
               sendTimeout: const Duration(minutes: 2),
               receiveTimeout: const Duration(minutes: 10),
               validateStatus: (status) => status != null && status < 600,
             ),
           );

  final String baseUrl;
  final String apiKey;
  final String model;
  final Dio _dio;

  static const String endpointPath = AsrProviderDefaults.dashscopeEndpointPath;

  /// 拼接百炼端点。支持用户填写：
  /// - `https://dashscope.aliyuncs.com`（默认）
  /// - `https://dashscope.aliyuncs.com/api/v1`
  /// - 完整端点（原样使用）
  static String endpointFor(String baseUrl) {
    var value = baseUrl.trim();
    if (value.isEmpty) return '';
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    final lower = value.toLowerCase();
    if (lower.endsWith(endpointPath.toLowerCase())) return value;
    if (lower.endsWith('/api/v1')) {
      return '$value/services/aigc/multimodal-generation/generation';
    }
    return '$value$endpointPath';
  }

  /// 构造请求体（纯函数，便于单测）。`format` 为百炼必填参数。
  static Map<String, dynamic> buildRequestBody({
    required String model,
    required String base64Audio,
    required String mime,
    required String format,
  }) {
    return <String, dynamic>{
      'model': model,
      'input': <String, dynamic>{
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'content': <Map<String, dynamic>>[
              <String, dynamic>{'audio': 'data:$mime;base64,$base64Audio'},
            ],
          },
        ],
      },
      'parameters': <String, dynamic>{'format': format},
    };
  }

  /// 发送整段音频（base64 data URI）并解析结果。
  Future<AsrTranscript> transcribeBytes(
    Uint8List bytes, {
    required String format,
    CancelToken? cancelToken,
    String? filename,
  }) async {
    final endpoint = endpointFor(baseUrl);
    if (endpoint.isEmpty) {
      throw const AsrException(
        '尚未配置阿里云百炼服务地址',
        kind: AsrErrorKind.notConfigured,
      );
    }
    if (apiKey.trim().isEmpty) {
      throw const AsrException(
        '尚未配置阿里云百炼 API Key',
        kind: AsrErrorKind.notConfigured,
      );
    }
    if (bytes.isEmpty) {
      throw const AsrException('音频片段为空，无法转写', kind: AsrErrorKind.badResponse);
    }
    final safeFormat = format.trim().isEmpty ? 'mp3' : format.trim();
    final body = buildRequestBody(
      model: model,
      base64Audio: base64Encode(bytes),
      mime: AsrAudioFormat.mimeForFormat(safeFormat),
      format: safeFormat,
    );

    Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        endpoint,
        data: body,
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          responseType: ResponseType.json,
          receiveTimeout: const Duration(minutes: 10),
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw mapDioError(error);
    }

    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw mapHttpError(status, response.data);
    }
    try {
      return parse(response.data);
    } on AsrException {
      rethrow;
    } catch (error) {
      throw AsrException('百炼返回数据无法解析：$error', kind: AsrErrorKind.badResponse);
    }
  }

  // ---------------------------------------------------------------------------
  // 响应解析（纯函数，便于单测）
  // ---------------------------------------------------------------------------

  /// 解析 DashScope 响应。
  ///
  /// 兼容：
  /// - `output.output.text` / `output.text`；
  /// - `output.output.sentence` / `output.sentence`（begin_time/end_time 毫秒）；
  /// - `output.output.words` / `output.words`（无 sentence 时按词合并成句）；
  /// - `output.choices[0].message.content` 兜底文本；
  /// - HTTP 200 但 body 为业务错误 `{code, message, request_id}`。
  static AsrTranscript parse(dynamic data) {
    var payload = data;
    if (payload is String) {
      final trimmed = payload.trim();
      if (trimmed.isEmpty) {
        throw const AsrException('百炼返回内容为空', kind: AsrErrorKind.badResponse);
      }
      try {
        payload = jsonDecode(trimmed);
      } catch (_) {
        throw AsrException(
          '百炼返回数据不是 JSON：${_truncate(trimmed)}',
          kind: AsrErrorKind.badResponse,
        );
      }
    }
    if (payload is! Map) {
      throw AsrException(
        '百炼返回数据格式不支持：${payload.runtimeType}',
        kind: AsrErrorKind.badResponse,
      );
    }
    final map = Map<String, dynamic>.from(payload);

    // 业务错误（HTTP 200 也可能返回 {code,message}）。
    final code = map['code']?.toString() ?? '';
    if (code.isNotEmpty &&
        code.toLowerCase() != 'success' &&
        !map.containsKey('output')) {
      throw AsrException(
        '百炼返回错误（$code）：${_errorMessage(map)}',
        kind: kindForCode(code),
      );
    }

    final outputRaw = map['output'];
    final output = outputRaw is Map
        ? Map<String, dynamic>.from(outputRaw)
        : <String, dynamic>{};
    // 兼容 output.output 嵌套。
    final nestedRaw = output['output'];
    final content = nestedRaw is Map
        ? Map<String, dynamic>.from(nestedRaw)
        : output;

    final text = _firstNonEmpty(<dynamic>[
      content['text'],
      output['text'],
      map['text'],
      _choiceText(output),
    ]);
    var segments = parseSentences(content['sentence'] ?? output['sentence']);
    if (segments.isEmpty) {
      segments = parseWordsAsSegments(content['words'] ?? output['words']);
    }
    if (text == null && segments.isEmpty) {
      throw const AsrException(
        '百炼返回内容为空（没有 text 或时间轴）',
        kind: AsrErrorKind.badResponse,
      );
    }
    final duration = _asDouble(content['duration'] ?? output['duration']);
    return AsrTranscript(
      text: text ?? segments.map((segment) => segment.text).join(''),
      segments: segments,
      durationSeconds: duration,
      isPlainText: segments.isEmpty,
    );
  }

  /// 解析句级时间轴（begin_time/end_time 为毫秒；start/end 为秒）。
  static List<AsrSegment> parseSentences(dynamic raw) {
    if (raw is! List) return const <AsrSegment>[];
    final result = <AsrSegment>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final text = (map['text'] ?? '').toString().trim();
      if (text.isEmpty) continue;
      final times = _timesOf(map);
      if (times == null) continue;
      result.add(AsrSegment(start: times.$1, end: times.$2, text: text));
    }
    return result;
  }

  /// 词级时间轴合并成句：相邻词间隔 ≤0.8s 且句长 ≤12s 时合并。
  static List<AsrSegment> parseWordsAsSegments(dynamic raw) {
    if (raw is! List) return const <AsrSegment>[];
    final words = <AsrSegment>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final text = (map['text'] ?? map['word'] ?? '').toString().trim();
      if (text.isEmpty) continue;
      final times = _timesOf(map);
      if (times == null) continue;
      words.add(AsrSegment(start: times.$1, end: times.$2, text: text));
    }
    if (words.isEmpty) return const <AsrSegment>[];
    final merged = <AsrSegment>[];
    AsrSegment? current;
    for (final word in words) {
      if (current == null) {
        current = word;
        continue;
      }
      final gap = word.start - current.end;
      final span = word.end - current.start;
      if (gap <= 0.8 && span <= 12) {
        current = AsrSegment(
          start: current.start,
          end: word.end,
          text: _joinText(current.text, word.text),
        );
      } else {
        merged.add(current);
        current = word;
      }
    }
    if (current != null) merged.add(current);
    return merged;
  }

  // ---------------------------------------------------------------------------
  // 错误映射
  // ---------------------------------------------------------------------------

  /// 按业务错误码映射错误类型。
  static AsrErrorKind kindForCode(String code) {
    final value = code.toLowerCase();
    if (value.contains('apikey') ||
        value.contains('unauthorized') ||
        value.contains('authentication')) {
      return AsrErrorKind.unauthorized;
    }
    if (value.contains('throttl') || value.contains('ratelimit')) {
      return AsrErrorKind.rateLimited;
    }
    if (value.contains('invalidparameter') ||
        value.contains('badrequest') ||
        value.contains('dataformat')) {
      return AsrErrorKind.badResponse;
    }
    return AsrErrorKind.server;
  }

  /// HTTP 状态码错误映射。
  static AsrException mapHttpError(int status, dynamic data) {
    final detail = _errorDetail(data);
    switch (status) {
      case 400:
        return AsrException(
          '百炼请求参数错误（400）${detail.isEmpty ? '' : '：$detail'}',
          kind: AsrErrorKind.badResponse,
          statusCode: status,
        );
      case 401:
      case 403:
        return AsrException(
          '百炼 API Key 无效或无权限（$status），请检查密钥与模型开通情况',
          kind: AsrErrorKind.unauthorized,
          statusCode: status,
        );
      case 404:
        return AsrException(
          '百炼接口不存在（404），请检查服务地址是否为 '
          'https://dashscope.aliyuncs.com',
          kind: AsrErrorKind.notFound,
          statusCode: status,
        );
      case 413:
        return AsrException(
          '音频过大被拒绝（413），请换用更短的音频或 OpenAI 兼容服务',
          kind: AsrErrorKind.payloadTooLarge,
          statusCode: status,
        );
      case 429:
        return AsrException(
          '百炼请求过于频繁（429），请稍后重试或降低并发数',
          kind: AsrErrorKind.rateLimited,
          statusCode: status,
        );
      default:
        if (status >= 500) {
          return AsrException(
            '百炼服务异常（$status），请稍后重试',
            kind: AsrErrorKind.server,
            statusCode: status,
          );
        }
        return AsrException(
          '百炼请求失败（$status）${detail.isEmpty ? '' : '：$detail'}',
          kind: AsrErrorKind.server,
          statusCode: status,
        );
    }
  }

  /// Dio 异常映射。
  static AsrException mapDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return const AsrException('连接百炼服务超时，请检查网络', kind: AsrErrorKind.timeout);
      case DioExceptionType.sendTimeout:
        return const AsrException(
          '上传音频到百炼超时，可尝试较短的音频',
          kind: AsrErrorKind.timeout,
        );
      case DioExceptionType.receiveTimeout:
        return const AsrException(
          '等待百炼识别结果超时，请稍后重试',
          kind: AsrErrorKind.timeout,
        );
      case DioExceptionType.transformTimeout:
        return const AsrException('处理百炼响应超时，请稍后重试', kind: AsrErrorKind.timeout);
      case DioExceptionType.badCertificate:
        return const AsrException('百炼服务证书校验失败', kind: AsrErrorKind.network);
      case DioExceptionType.cancel:
        return const AsrException('已取消转写', kind: AsrErrorKind.canceled);
      case DioExceptionType.connectionError:
        return const AsrException('无法连接百炼服务，请检查网络', kind: AsrErrorKind.network);
      case DioExceptionType.badResponse:
        return mapHttpError(
          error.response?.statusCode ?? 0,
          error.response?.data,
        );
      case DioExceptionType.unknown:
        final message = error.message?.trim() ?? '';
        return AsrException(
          '百炼请求失败：${message.isEmpty ? '未知网络错误' : message}',
          kind: AsrErrorKind.network,
        );
    }
  }

  // ---------------------------------------------------------------------------
  // 工具
  // ---------------------------------------------------------------------------

  /// 解析时间字段：begin_time/end_time 按毫秒，start/end 按秒。
  static (double, double)? _timesOf(Map<String, dynamic> map) {
    double? start;
    double? end;
    if (map.containsKey('begin_time') || map.containsKey('end_time')) {
      final begin = _asDouble(map['begin_time']);
      final finish = _asDouble(map['end_time']);
      if (begin == null && finish == null) return null;
      start = (begin ?? 0) / 1000.0;
      end = (finish ?? (begin ?? 0)) / 1000.0;
    } else {
      start = _asDouble(map['start']);
      end = _asDouble(map['end']);
    }
    if (start == null && end == null) return null;
    final safeStart = (start ?? 0) < 0 ? 0.0 : (start ?? 0);
    var safeEnd = end ?? safeStart + 0.5;
    if (safeEnd <= safeStart) safeEnd = safeStart + 0.5;
    return (safeStart, safeEnd);
  }

  static String? _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      if (value == null) continue;
      final text = value.toString().trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  static String? _choiceText(Map<String, dynamic> output) {
    final choices = output['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final first = choices.first;
    if (first is! Map) return null;
    final message = first['message'];
    if (message is! Map) return null;
    final content = message['content'];
    if (content is String && content.trim().isNotEmpty) return content.trim();
    if (content is List) {
      final buffer = StringBuffer();
      for (final item in content) {
        if (item is Map && item['text'] != null) {
          buffer.write(item['text'].toString());
        } else if (item is String) {
          buffer.write(item);
        }
      }
      final text = buffer.toString().trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }

  static String _errorDetail(dynamic data) {
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      final code = map['code']?.toString() ?? '';
      final message = _errorMessage(map);
      final parts = <String>[
        if (code.isNotEmpty) code,
        if (message.isNotEmpty) message,
      ];
      return _truncate(parts.join(' / '));
    }
    if (data is String) return _truncate(data.trim());
    return '';
  }

  static String _errorMessage(Map<String, dynamic> map) {
    final message = (map['message'] ?? map['msg'] ?? '').toString().trim();
    if (message.isNotEmpty) return message;
    final error = map['error'];
    if (error is String) return error.trim();
    if (error is Map) {
      return (error['message'] ?? error['msg'] ?? '').toString().trim();
    }
    return '';
  }

  static String _joinText(String left, String right) {
    if (left.isEmpty) return right;
    if (right.isEmpty) return left;
    final lastCode = left.codeUnitAt(left.length - 1);
    final firstCode = right.codeUnitAt(0);
    final leftCjk = _isCjk(lastCode);
    final rightCjk = _isCjk(firstCode);
    if (leftCjk && rightCjk) return '$left$right';
    return '$left $right';
  }

  static bool _isCjk(int code) =>
      (code >= 0x3040 && code <= 0x30FF) || // 日文假名
      (code >= 0x4E00 && code <= 0x9FFF) || // 中文
      (code >= 0x3400 && code <= 0x4DBF) ||
      (code >= 0xFF00 && code <= 0xFFEF);

  static String _truncate(String value) {
    final oneLine = value.replaceAll(RegExp(r'\s+'), ' ');
    if (oneLine.length <= 160) return oneLine;
    return '${oneLine.substring(0, 160)}…';
  }

  static double? _asDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }
}
