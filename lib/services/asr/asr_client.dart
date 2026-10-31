import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

/// ASR 错误类型。
enum AsrErrorKind {
  /// 未配置服务地址 / API Key。
  notConfigured,

  /// 401 / 403：Key 无效或无权限。
  unauthorized,

  /// 404：接口地址错误。
  notFound,

  /// 413：分段过大。
  payloadTooLarge,

  /// 429：限流。
  rateLimited,

  /// 超时。
  timeout,

  /// 网络错误。
  network,

  /// 返回数据无法解析。
  badResponse,

  /// 服务端错误。
  server,

  /// 用户取消。
  canceled,
}

/// ASR 相关异常（message 为可直接展示给用户的中文提示）。
class AsrException implements Exception {
  const AsrException(
    this.message, {
    this.kind = AsrErrorKind.server,
    this.statusCode,
  });

  final String message;
  final AsrErrorKind kind;
  final int? statusCode;

  @override
  String toString() => message;
}

/// 单条识别结果（时间相对于所属分段起点，单位：秒）。
class AsrSegment {
  const AsrSegment({
    required this.start,
    required this.end,
    required this.text,
  });

  final double start;
  final double end;
  final String text;

  @override
  String toString() => 'AsrSegment($start-$end: $text)';
}

/// 一次转写接口返回。
class AsrTranscript {
  const AsrTranscript({
    required this.text,
    this.segments = const <AsrSegment>[],
    this.durationSeconds,
    this.language,
    this.isPlainText = false,
  });

  final String text;
  final List<AsrSegment> segments;
  final double? durationSeconds;
  final String? language;

  /// 服务端只返回纯文本（没有时间轴），只能整段作为一条字幕。
  final bool isPlainText;

  bool get isEmpty => text.trim().isEmpty && segments.isEmpty;

  @override
  String toString() =>
      'AsrTranscript(segments: ${segments.length}, plain: $isPlainText)';
}

/// OpenAI 兼容语音识别客户端。
///
/// 请求 `POST {base}/audio/transcriptions`（multipart form-data）：
/// - `file`：音频文件；
/// - `model`：如 `whisper-1`；
/// - `language`：可选，`auto` 表示不传；
/// - `response_format`：默认 `verbose_json`（带时间轴 segments）。
class AsrClient {
  AsrClient({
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

  /// 拼接转写端点：`{base}/audio/transcriptions`。
  ///
  /// 允许用户填写 `https://host`、`https://host/v1`、末尾带 `/`、
  /// 甚至已经填了完整 `/audio/transcriptions` 的情况。
  static String endpointFor(String baseUrl) {
    var value = baseUrl.trim();
    if (value.isEmpty) return '';
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value.toLowerCase().endsWith('/audio/transcriptions')) {
      return value;
    }
    return '$value/audio/transcriptions';
  }

  /// 上传单个音频分段并返回转写结果。
  Future<AsrTranscript> transcribeFile(
    File file, {
    String? language,
    String responseFormat = 'verbose_json',
    CancelToken? cancelToken,
    String? filename,
  }) async {
    final endpoint = endpointFor(baseUrl);
    if (endpoint.isEmpty) {
      throw const AsrException(
        '尚未配置 ASR 服务地址',
        kind: AsrErrorKind.notConfigured,
      );
    }
    if (apiKey.trim().isEmpty) {
      throw const AsrException(
        '尚未配置 ASR API Key',
        kind: AsrErrorKind.notConfigured,
      );
    }
    bool exists;
    int length;
    try {
      exists = await file.exists();
      length = exists ? await file.length() : 0;
    } catch (_) {
      throw const AsrException('读取音频文件失败', kind: AsrErrorKind.badResponse);
    }
    if (!exists || length <= 0) {
      throw const AsrException('音频片段为空，无法转写', kind: AsrErrorKind.badResponse);
    }

    FormData form;
    try {
      final name = filename ?? file.uri.pathSegments.last;
      form = FormData.fromMap(<String, dynamic>{
        'file': await MultipartFile.fromFile(file.path, filename: name),
        'model': model,
        if (language != null &&
            language.trim().isNotEmpty &&
            language.trim().toLowerCase() != 'auto')
          'language': language.trim(),
        'response_format': responseFormat,
      });
    } catch (error) {
      throw AsrException('读取音频文件失败：$error', kind: AsrErrorKind.badResponse);
    }

    Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        endpoint,
        data: form,
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $apiKey',
            'Accept': 'application/json',
          },
          responseType: ResponseType.json,
          receiveTimeout: const Duration(minutes: 10),
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }

    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw _mapStatus(status, response.data);
    }
    try {
      return parse(response.data);
    } on AsrException {
      rethrow;
    } catch (error) {
      throw AsrException('ASR 返回数据无法解析：$error', kind: AsrErrorKind.badResponse);
    }
  }

  // ---------------------------------------------------------------------------
  // 响应解析（纯函数，便于单测）
  // ---------------------------------------------------------------------------

  /// 解析转写接口响应，兼容：
  /// - `verbose_json`：`{text, segments:[{start,end,text}], language, duration}`；
  /// - `json`：`{text}`（无时间轴）；
  /// - `text`：纯文本（Dio 可能返回 String，或 JSON 字符串）；
  /// - 少数兼容实现返回 `{result: {...}}` 或直接返回 segments 数组。
  static AsrTranscript parse(dynamic data) {
    var payload = data;
    if (payload is String) {
      final trimmed = payload.trim();
      if (trimmed.isEmpty) {
        throw const AsrException('ASR 返回内容为空', kind: AsrErrorKind.badResponse);
      }
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          payload = jsonDecode(trimmed);
        } catch (_) {
          // 保留原字符串，按纯文本处理
        }
      }
      if (payload is String) {
        return AsrTranscript(text: payload.trim(), isPlainText: true);
      }
    }

    if (payload is List) {
      final segments = parseSegments(payload);
      if (segments.isEmpty) {
        throw const AsrException(
          'ASR 返回的 segments 为空',
          kind: AsrErrorKind.badResponse,
        );
      }
      return AsrTranscript(
        text: segments.map((segment) => segment.text).join(' '),
        segments: segments,
      );
    }

    if (payload is Map) {
      final map = Map<String, dynamic>.from(payload);
      // 部分兼容服务把结果包在 result / data 中
      final nested = map['result'] ?? map['data'];
      if (nested is Map && !map.containsKey('segments')) {
        return parse(nested);
      }
      final text = (map['text'] ?? '').toString().trim();
      final segments = parseSegments(map['segments']);
      final duration = _asDouble(map['duration']);
      final language = map['language']?.toString();
      if (segments.isEmpty && text.isEmpty) {
        throw const AsrException(
          'ASR 返回内容为空（既没有 text 也没有 segments）',
          kind: AsrErrorKind.badResponse,
        );
      }
      return AsrTranscript(
        text: text.isNotEmpty
            ? text
            : segments.map((segment) => segment.text).join(' '),
        segments: segments,
        durationSeconds: duration,
        language: language,
        isPlainText: segments.isEmpty,
      );
    }

    throw AsrException(
      'ASR 返回数据格式不支持：${payload.runtimeType}',
      kind: AsrErrorKind.badResponse,
    );
  }

  /// 解析 segments 数组，过滤空文本与非法时间戳，保证 `end >= start`。
  static List<AsrSegment> parseSegments(dynamic raw) {
    if (raw is! List) return const <AsrSegment>[];
    final result = <AsrSegment>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final text = (map['text'] ?? map['content'] ?? '').toString().trim();
      if (text.isEmpty) continue;
      final start = _asDouble(map['start'] ?? map['begin'] ?? map['from']);
      final end = _asDouble(map['end'] ?? map['finish'] ?? map['to']);
      if (start == null || end == null) continue;
      final safeStart = start < 0 ? 0.0 : start;
      final safeEnd = end <= safeStart ? safeStart + 0.5 : end;
      result.add(AsrSegment(start: safeStart, end: safeEnd, text: text));
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // 错误映射
  // ---------------------------------------------------------------------------

  AsrException _mapDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return const AsrException(
          '连接 ASR 服务超时，请检查网络与服务地址',
          kind: AsrErrorKind.timeout,
        );
      case DioExceptionType.sendTimeout:
        return const AsrException(
          '上传音频超时（网络较慢或分段过大），可尝试减小分段秒数',
          kind: AsrErrorKind.timeout,
        );
      case DioExceptionType.receiveTimeout:
        return const AsrException(
          '等待 ASR 结果超时，可尝试减小分段秒数或降低并发数',
          kind: AsrErrorKind.timeout,
        );
      case DioExceptionType.transformTimeout:
        return const AsrException(
          '处理 ASR 响应超时，请稍后重试',
          kind: AsrErrorKind.timeout,
        );
      case DioExceptionType.badCertificate:
        return const AsrException(
          'ASR 服务证书校验失败，请确认服务地址可信',
          kind: AsrErrorKind.network,
        );
      case DioExceptionType.cancel:
        return const AsrException('已取消转写', kind: AsrErrorKind.canceled);
      case DioExceptionType.connectionError:
        return const AsrException(
          '无法连接 ASR 服务，请检查网络与服务地址',
          kind: AsrErrorKind.network,
        );
      case DioExceptionType.badResponse:
        return _mapStatus(
          error.response?.statusCode ?? 0,
          error.response?.data,
        );
      case DioExceptionType.unknown:
        final message = error.message?.trim() ?? '';
        return AsrException(
          'ASR 请求失败：${message.isEmpty ? '未知网络错误' : message}',
          kind: AsrErrorKind.network,
        );
    }
  }

  AsrException _mapStatus(int status, dynamic data) {
    final detail = _errorDetail(data);
    switch (status) {
      case 400:
        return AsrException(
          '识别请求被拒绝（400）${detail.isEmpty ? '，请检查模型名与音频格式' : '：$detail'}',
          kind: AsrErrorKind.badResponse,
          statusCode: status,
        );
      case 401:
      case 403:
        return AsrException(
          'API Key 无效或无权限（$status），请检查 Key 是否正确',
          kind: AsrErrorKind.unauthorized,
          statusCode: status,
        );
      case 404:
        return AsrException(
          'ASR 接口不存在（404），请检查服务地址是否为 OpenAI 兼容的 /v1 基址',
          kind: AsrErrorKind.notFound,
          statusCode: status,
        );
      case 413:
        return AsrException(
          '音频分段过大被拒绝（413），请减小「分段秒数」后重试',
          kind: AsrErrorKind.payloadTooLarge,
          statusCode: status,
        );
      case 429:
        return AsrException(
          '请求过于频繁（429），请降低并发数或稍后重试',
          kind: AsrErrorKind.rateLimited,
          statusCode: status,
        );
      default:
        if (status >= 500) {
          return AsrException(
            'ASR 服务异常（$status），请稍后重试',
            kind: AsrErrorKind.server,
            statusCode: status,
          );
        }
        return AsrException(
          'ASR 请求失败（$status）${detail.isEmpty ? '' : '：$detail'}',
          kind: AsrErrorKind.server,
          statusCode: status,
        );
    }
  }

  static String _errorDetail(dynamic data) {
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      final error = map['error'];
      if (error is String && error.trim().isNotEmpty) {
        return _truncate(error.trim());
      }
      if (error is Map) {
        final message = error['message'] ?? error['msg'];
        if (message != null && message.toString().trim().isNotEmpty) {
          return _truncate(message.toString().trim());
        }
      }
      for (final key in ['message', 'msg', 'detail']) {
        final value = map[key];
        if (value != null && value.toString().trim().isNotEmpty) {
          return _truncate(value.toString().trim());
        }
      }
      return '';
    }
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.isEmpty) return '';
      return _truncate(trimmed);
    }
    return '';
  }

  static String _truncate(String value) {
    final oneLine = value.replaceAll(RegExp(r'\s+'), ' ');
    if (oneLine.length <= 120) return oneLine;
    return '${oneLine.substring(0, 120)}…';
  }

  static double? _asDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }
}
