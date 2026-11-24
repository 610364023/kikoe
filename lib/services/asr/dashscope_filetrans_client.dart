import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/utils/subtitle_parser.dart';
import 'asr_client.dart';
import 'asr_line_splitter.dart';

/// 百炼临时存储上传凭证（`GET /api/v1/uploads?action=getPolicy` 的 `data`）。
class AsrUploadPolicy {
  const AsrUploadPolicy({
    required this.policy,
    required this.signature,
    required this.uploadDir,
    required this.uploadHost,
    required this.ossAccessKeyId,
    required this.xOssObjectAcl,
    required this.xOssForbidOverwrite,
    this.expireInSeconds,
  });

  final String policy;
  final String signature;
  final String uploadDir;
  final String uploadHost;
  final String ossAccessKeyId;
  final String xOssObjectAcl;
  final String xOssForbidOverwrite;

  /// 凭证有效期（秒），默认 300。
  final int? expireInSeconds;
}

/// 字/词级时间戳（时间戳单位：毫秒）。
class AsrFiletransWord {
  const AsrFiletransWord({
    required this.beginMs,
    required this.endMs,
    required this.text,
  });

  final int beginMs;
  final int endMs;
  final String text;

  int get durationMs => endMs > beginMs ? endMs - beginMs : 0;

  @override
  String toString() => 'AsrFiletransWord($beginMs-$endMs: $text)';
}

/// 句级识别结果（时间戳单位：毫秒）。
class AsrFiletransSentence {
  const AsrFiletransSentence({
    required this.beginMs,
    required this.endMs,
    required this.text,
    this.sentenceId,
    this.speakerId,
    this.words = const <AsrFiletransWord>[],
  });

  final int beginMs;
  final int endMs;
  final String text;
  final int? sentenceId;
  final int? speakerId;

  /// 字/词级时间戳（API 未返回时为空）。
  final List<AsrFiletransWord> words;

  int get durationMs => endMs > beginMs ? endMs - beginMs : 0;

  @override
  String toString() => 'AsrFiletransSentence($beginMs-$endMs: $text)';
}

/// 识别结果 JSON（`transcription_url` 下载）的解析结果。
class AsrFiletransTranscriptResult {
  const AsrFiletransTranscriptResult({
    required this.sentences,
    required this.text,
    this.originalDurationMs,
    this.channelId,
    this.audioFormat,
  });

  final List<AsrFiletransSentence> sentences;
  final String text;

  /// 原始音频时长（毫秒），来自 `properties.original_duration_in_milliseconds`。
  final int? originalDurationMs;
  final int? channelId;
  final String? audioFormat;

  bool get isEmpty => sentences.isEmpty && text.trim().isEmpty;
}

/// 提交任务响应。
class AsrSubmitResult {
  const AsrSubmitResult({required this.taskId, required this.taskStatus});

  final String taskId;
  final String taskStatus;
}

/// 任务查询快照（PENDING / RUNNING / SUCCEEDED / FAILED / CANCELED）。
class AsrTaskSnapshot {
  const AsrTaskSnapshot({
    required this.taskId,
    required this.status,
    this.transcriptionUrl,
    this.errorCode,
    this.errorMessage,
    this.audioDurationSeconds,
    this.subtaskStatus,
  });

  final String taskId;
  final String status;
  final String? transcriptionUrl;
  final String? errorCode;
  final String? errorMessage;

  /// `usage.duration`（音频秒数，可能为 null）。
  final int? audioDurationSeconds;
  final String? subtaskStatus;

  bool get isSucceeded => status == 'SUCCEEDED';
  bool get isFailed => status == 'FAILED';
  bool get isCanceled => status == 'CANCELED';
  bool get isPending => status == 'PENDING';
  bool get isRunning => status == 'RUNNING';
  bool get isTerminal => isSucceeded || isFailed || isCanceled;

  /// 可直接展示的中文错误（失败时）。
  String get failureMessage {
    final code = errorCode?.trim() ?? '';
    final message = errorMessage?.trim() ?? '';
    if (code.isEmpty && message.isEmpty) return '识别任务失败（无错误详情）';
    if (code.isEmpty) return '识别任务失败：$message';
    if (message.isEmpty || message == code) return '识别任务失败：$code';
    return '识别任务失败：$code（$message）';
  }
}

/// 百炼「非实时语音识别（文件转写）」HTTP 客户端。
///
/// 流程：getPolicy → OSS 流式 multipart 上传 → `oss://` 临时 URL →
/// 提交异步任务（`X-DashScope-Async` + `X-DashScope-OssResourceResolve`）→
/// 轮询 `GET /api/v1/tasks/{id}` → 下载 `transcription_url` JSON。
///
/// 纯解析/构造逻辑均为静态方法，便于单测。
class DashScopeFileTranscriptionClient {
  DashScopeFileTranscriptionClient({
    required this.baseUrl,
    required this.apiKey,
    required this.modelId,
    Dio? dio,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 20),
               sendTimeout: uploadSendTimeout,
               receiveTimeout: taskReceiveTimeout,
               validateStatus: (status) => status != null && status < 600,
             ),
           );

  final String baseUrl;
  final String apiKey;
  final String modelId;
  final Dio _dio;

  /// 轮询间隔：2 秒（查询接口默认 20 QPS，不要更密）。
  static const Duration pollInterval = Duration(seconds: 2);

  /// 上传超时：大文件上传可能持续很久。
  static const Duration uploadSendTimeout = Duration(minutes: 30);

  /// 查询/下载结果超时。
  static const Duration taskReceiveTimeout = Duration(minutes: 10);

  /// 提交任务接口路径（相对 `/api/v1`）。
  static const String submitPath = '/services/audio/asr/transcription';

  // ---------------------------------------------------------------------------
  // URL 构造
  // ---------------------------------------------------------------------------

  /// 去掉末尾斜杠与可能重复的 `/api/v1`，得到服务根地址。
  static String normalizeBase(String baseUrl) {
    var value = baseUrl.trim();
    if (value.isEmpty) return '';
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    final lower = value.toLowerCase();
    if (lower.endsWith('/api/v1')) {
      value = value.substring(0, value.length - '/api/v1'.length);
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  String get apiV1Root {
    final root = normalizeBase(baseUrl);
    return root.isEmpty ? '' : '$root/api/v1';
  }

  String get uploadsUrl => '$apiV1Root/uploads';

  String get submitUrl => '$apiV1Root$submitPath';

  String taskUrl(String taskId) => '$apiV1Root/tasks/$taskId';

  String cancelUrl(String taskId) => '$apiV1Root/tasks/$taskId/cancel';

  Map<String, String> get _authHeaders => <String, String>{
    'Authorization': 'Bearer $apiKey',
  };

  // ---------------------------------------------------------------------------
  // 1. 上传凭证
  // ---------------------------------------------------------------------------

  /// 获取临时存储上传凭证。
  Future<AsrUploadPolicy> getUploadPolicy({CancelToken? cancelToken}) async {
    _ensureConfigured();
    final Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        uploadsUrl,
        queryParameters: <String, String>{
          'action': 'getPolicy',
          'model': modelId,
        },
        options: Options(
          headers: _authHeaders,
          responseType: ResponseType.json,
          receiveTimeout: taskReceiveTimeout,
          sendTimeout: uploadSendTimeout,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw mapDioError(error);
    }
    _throwIfHttpError(response, action: '获取上传凭证');
    return parseUploadPolicy(response.data);
  }

  /// 解析 getPolicy 响应（`{request_id, data:{...}}`）。
  static AsrUploadPolicy parseUploadPolicy(dynamic body) {
    if (body is String) {
      try {
        body = jsonDecode(body);
      } catch (_) {
        throw const AsrException(
          '上传凭证响应不是 JSON',
          kind: AsrErrorKind.badResponse,
        );
      }
    }
    if (body is! Map) {
      throw const AsrException('上传凭证响应格式不正确', kind: AsrErrorKind.badResponse);
    }
    final map = Map<String, dynamic>.from(body);
    final rawData = map['data'] ?? map['output'];
    final data = rawData is Map ? Map<String, dynamic>.from(rawData) : map;
    String read(String key) => data[key]?.toString().trim() ?? '';
    final policy = read('policy');
    final signature = read('signature');
    final uploadDir = read('upload_dir');
    final uploadHost = read('upload_host');
    final accessKeyId = read('oss_access_key_id');
    final acl = read('x_oss_object_acl');
    final forbid = read('x_oss_forbid_overwrite');
    if (policy.isEmpty ||
        signature.isEmpty ||
        uploadDir.isEmpty ||
        uploadHost.isEmpty) {
      throw const AsrException(
        '上传凭证缺少必要字段，请稍后重试',
        kind: AsrErrorKind.badResponse,
      );
    }
    final expire = data['expire_in_seconds'];
    return AsrUploadPolicy(
      policy: policy,
      signature: signature,
      uploadDir: uploadDir,
      uploadHost: uploadHost,
      ossAccessKeyId: accessKeyId,
      xOssObjectAcl: acl.isEmpty ? 'private' : acl,
      xOssForbidOverwrite: forbid.isEmpty ? 'true' : forbid,
      expireInSeconds: expire is num
          ? expire.round()
          : int.tryParse('${expire ?? ''}'),
    );
  }

  // ---------------------------------------------------------------------------
  // 2. OSS 流式上传
  // ---------------------------------------------------------------------------

  /// 生成 OSS 对象 key：`<upload_dir>/asr_<workId>_<sanitizedKey>_<ts>.<ext>`。
  static String buildObjectKey({
    required AsrUploadPolicy policy,
    required String workId,
    required String trackKey,
    required String extension,
    DateTime? now,
  }) {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final safeKey = _sanitizeObjectPart(trackKey);
    final safeExt = _normalizeExtension(extension);
    final fileName =
        'asr_${_sanitizeObjectPart(workId)}_${safeKey}_$timestamp$safeExt';
    return '${policy.uploadDir}/$fileName';
  }

  /// `oss://<key>`。
  static String buildOssUrl(String key) => 'oss://$key';

  /// OSS 表单字段（不含 file；file 必须最后）。
  static Map<String, String> buildUploadFields(
    AsrUploadPolicy policy,
    String key,
  ) => <String, String>{
    'OSSAccessKeyId': policy.ossAccessKeyId,
    'Signature': policy.signature,
    'policy': policy.policy,
    'x-oss-object-acl': policy.xOssObjectAcl,
    'x-oss-forbid-overwrite': policy.xOssForbidOverwrite,
    'key': key,
    'success_action_status': '200',
  };

  /// 流式 multipart 上传音频，返回 `oss://` 临时 URL。
  ///
  /// 进度来自 dio `onSendProgress`（真实发送字节数）。
  Future<String> uploadAudio(
    File file, {
    required String workId,
    required String trackKey,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    _ensureConfigured();
    final policy = await getUploadPolicy(cancelToken: cancelToken);
    final extension = _extensionOf(file.path);
    final key = buildObjectKey(
      policy: policy,
      workId: workId,
      trackKey: trackKey,
      extension: extension,
    );
    final fileName = key.split('/').last;

    final formData = FormData();
    buildUploadFields(policy, key).forEach((field, value) {
      formData.fields.add(MapEntry<String, String>(field, value));
    });
    try {
      formData.files.add(
        MapEntry<String, MultipartFile>(
          'file',
          await MultipartFile.fromFile(file.path, filename: fileName),
        ),
      );
    } catch (error) {
      throw AsrException('读取音频文件失败：$error', kind: AsrErrorKind.badResponse);
    }

    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        policy.uploadHost,
        data: formData,
        options: Options(
          headers: <String, String>{'Content-Type': 'multipart/form-data'},
          sendTimeout: uploadSendTimeout,
          receiveTimeout: taskReceiveTimeout,
          validateStatus: (status) => status != null && status < 600,
          responseType: ResponseType.plain,
        ),
        onSendProgress: onSendProgress,
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw mapDioError(error);
    }
    final status = response.statusCode ?? 0;
    if (status != 200 && status != 201 && status != 203 && status != 204) {
      throw AsrException(
        '上传音频到百炼临时存储失败（$status）：${_truncate('${response.data ?? ''}')}',
        kind: _kindForStatus(status),
        statusCode: status,
      );
    }
    return buildOssUrl(key);
  }

  // ---------------------------------------------------------------------------
  // 3. 提交异步任务
  // ---------------------------------------------------------------------------

  /// 提交文件转写任务，返回 task_id。
  Future<AsrSubmitResult> submitTask(
    String ossUrl, {
    required List<String> languageHints,
    required bool systemReservedFilter,
    CancelToken? cancelToken,
  }) async {
    _ensureConfigured();
    final body = buildSubmitBody(
      modelId: modelId,
      ossUrl: ossUrl,
      languageHints: languageHints,
      systemReservedFilter: systemReservedFilter,
    );
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        submitUrl,
        data: body,
        options: Options(
          headers: <String, String>{
            ..._authHeaders,
            'Content-Type': 'application/json',
            'X-DashScope-Async': 'enable',
            'X-DashScope-OssResourceResolve': 'enable',
          },
          responseType: ResponseType.json,
          sendTimeout: uploadSendTimeout,
          receiveTimeout: taskReceiveTimeout,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw mapDioError(error);
    }
    _throwIfHttpError(response, action: '提交识别任务');
    return parseSubmitResponse(response.data);
  }

  /// 构造提交任务请求体。
  static Map<String, dynamic> buildSubmitBody({
    required String modelId,
    required String ossUrl,
    required List<String> languageHints,
    required bool systemReservedFilter,
  }) {
    final hints = languageHints
        .map((hint) => hint.trim().toLowerCase())
        .where((hint) => hint.isNotEmpty && hint != 'auto')
        .take(4)
        .toList(growable: false);
    return <String, dynamic>{
      'model': modelId,
      'input': <String, dynamic>{
        'file_urls': <String>[ossUrl],
      },
      'parameters': <String, dynamic>{
        'channel_id': <int>[0],
        if (hints.isNotEmpty) 'language_hints': hints,
        'special_word_filter': <String, dynamic>{
          'system_reserved_filter': systemReservedFilter,
        },
      },
    };
  }

  /// 解析提交响应：`{"output":{"task_id":"...","task_status":"PENDING"}}`。
  static AsrSubmitResult parseSubmitResponse(dynamic body) {
    if (body is String) {
      try {
        body = jsonDecode(body);
      } catch (_) {
        throw const AsrException(
          '提交任务响应不是 JSON',
          kind: AsrErrorKind.badResponse,
        );
      }
    }
    if (body is! Map) {
      throw const AsrException('提交任务响应格式不正确', kind: AsrErrorKind.badResponse);
    }
    final map = Map<String, dynamic>.from(body);
    final output = map['output'];
    final outputMap = output is Map
        ? Map<String, dynamic>.from(output)
        : <String, dynamic>{};
    final taskId =
        (outputMap['task_id'] ?? map['task_id'])?.toString().trim() ?? '';
    if (taskId.isEmpty) {
      final detail = _errorDetail(body);
      throw AsrException(
        '提交识别任务失败${detail.isEmpty ? '' : '：$detail'}',
        kind: AsrErrorKind.server,
      );
    }
    final status =
        (outputMap['task_status'] ?? map['task_status'])?.toString() ??
        'PENDING';
    return AsrSubmitResult(taskId: taskId, taskStatus: status);
  }

  // ---------------------------------------------------------------------------
  // 4. 轮询 / 取消 / 下载
  // ---------------------------------------------------------------------------

  /// 查询任务状态（兼容 `output.results` 与 `output.output.results` 两种嵌套）。
  Future<AsrTaskSnapshot> queryTask(
    String taskId, {
    CancelToken? cancelToken,
  }) async {
    _ensureConfigured();
    final Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        taskUrl(taskId),
        options: Options(
          headers: <String, String>{
            ..._authHeaders,
            'X-DashScope-OssResourceResolve': 'enable',
          },
          responseType: ResponseType.json,
          receiveTimeout: taskReceiveTimeout,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw mapDioError(error);
    }
    _throwIfHttpError(response, action: '查询识别任务');
    return parseQueryResponse(response.data);
  }

  /// 解析查询响应。
  static AsrTaskSnapshot parseQueryResponse(dynamic body) {
    if (body is String) {
      try {
        body = jsonDecode(body);
      } catch (_) {
        throw const AsrException(
          '查询任务响应不是 JSON',
          kind: AsrErrorKind.badResponse,
        );
      }
    }
    if (body is! Map) {
      throw const AsrException('查询任务响应格式不正确', kind: AsrErrorKind.badResponse);
    }
    final map = Map<String, dynamic>.from(body);
    final outputRaw = map['output'];
    final output = outputRaw is Map
        ? Map<String, dynamic>.from(outputRaw)
        : <String, dynamic>{};
    // 实测存在 output.output 嵌套。
    final nestedRaw = output['output'];
    final nested = nestedRaw is Map
        ? Map<String, dynamic>.from(nestedRaw)
        : null;
    final status =
        (output['task_status'] ?? nested?['task_status'] ?? map['task_status'])
            ?.toString()
            .trim()
            .toUpperCase() ??
        '';
    final taskId =
        (output['task_id'] ?? nested?['task_id'] ?? map['task_id'])
            ?.toString()
            .trim() ??
        '';
    if (status.isEmpty) {
      final detail = _errorDetail(body);
      throw AsrException(
        '查询识别任务失败${detail.isEmpty ? '' : '：$detail'}',
        kind: AsrErrorKind.server,
      );
    }

    final resultMap = _firstResultMap(<dynamic>[
      nested?['results'],
      output['results'],
      nested?['result'],
      output['result'],
    ]);
    final transcriptionUrl = resultMap?['transcription_url']?.toString().trim();
    final code = resultMap?['code']?.toString().trim();
    final message = resultMap?['message']?.toString().trim();
    final subtaskStatus = resultMap?['subtask_status']?.toString().trim();
    final usage = map['usage'];
    int? durationSeconds;
    if (usage is Map) {
      final raw = usage['duration'] ?? usage['seconds'];
      if (raw is num) durationSeconds = raw.round();
    }
    return AsrTaskSnapshot(
      taskId: taskId,
      status: status,
      transcriptionUrl: (transcriptionUrl == null || transcriptionUrl.isEmpty)
          ? null
          : transcriptionUrl,
      errorCode: (code == null || code.isEmpty) ? null : code,
      errorMessage: (message == null || message.isEmpty) ? null : message,
      audioDurationSeconds: durationSeconds,
      subtaskStatus: (subtaskStatus == null || subtaskStatus.isEmpty)
          ? null
          : subtaskStatus,
    );
  }

  /// 取消 PENDING 任务；仅 PENDING 可取消，失败忽略并返回 false。
  Future<bool> cancelTask(String taskId) async {
    if (apiKey.trim().isEmpty || normalizeBase(baseUrl).isEmpty) return false;
    try {
      final response = await _dio.post<dynamic>(
        cancelUrl(taskId),
        options: Options(
          headers: _authHeaders,
          responseType: ResponseType.json,
          receiveTimeout: taskReceiveTimeout,
        ),
      );
      final status = response.statusCode ?? 0;
      return status >= 200 && status < 300;
    } catch (_) {
      return false;
    }
  }

  /// 下载识别结果 JSON。
  Future<Map<String, dynamic>> downloadTranscription(
    String url, {
    CancelToken? cancelToken,
  }) async {
    if (url.trim().isEmpty) {
      throw const AsrException('识别结果下载地址为空', kind: AsrErrorKind.badResponse);
    }
    final Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        url.trim(),
        options: Options(
          responseType: ResponseType.json,
          receiveTimeout: taskReceiveTimeout,
          headers: <String, String>{'Accept': 'application/json'},
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      throw mapDioError(error);
    }
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw AsrException(
        '下载识别结果失败（$status）',
        kind: _kindForStatus(status),
        statusCode: status,
      );
    }
    final data = response.data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    throw const AsrException('识别结果不是有效 JSON', kind: AsrErrorKind.badResponse);
  }

  /// 下载并解析识别结果。
  Future<AsrFiletransTranscriptResult> fetchTranscriptionResult(
    String url, {
    CancelToken? cancelToken,
  }) async {
    final json = await downloadTranscription(url, cancelToken: cancelToken);
    return parseTranscriptionResult(json);
  }

  // ---------------------------------------------------------------------------
  // 识别结果解析（纯函数）
  // ---------------------------------------------------------------------------

  /// 解析 `transcription_url` 的 JSON。
  ///
  /// - 句级时间戳单位毫秒；
  /// - `end_time <= begin_time` 时补 400ms；
  /// - 相邻句子重叠时，前一句 end 收到后一句 begin（不合并句子）；
  /// - 多声道只取 `channel_id == 0`（没有 0 时取第一条）。
  static AsrFiletransTranscriptResult parseTranscriptionResult(dynamic body) {
    if (body is String) {
      try {
        body = jsonDecode(body);
      } catch (_) {
        throw const AsrException(
          '识别结果不是有效 JSON',
          kind: AsrErrorKind.badResponse,
        );
      }
    }
    if (body is! Map) {
      throw const AsrException('识别结果格式不正确', kind: AsrErrorKind.badResponse);
    }
    final map = Map<String, dynamic>.from(body);
    final properties = map['properties'];
    final propertyMap = properties is Map
        ? Map<String, dynamic>.from(properties)
        : <String, dynamic>{};
    final durationRaw = propertyMap['original_duration_in_milliseconds'];
    final originalDurationMs = durationRaw is num
        ? durationRaw.round()
        : int.tryParse('${durationRaw ?? ''}');
    final audioFormat = propertyMap['audio_format']?.toString();

    final transcripts = map['transcripts'];
    final transcriptList = <Map<String, dynamic>>[];
    if (transcripts is List) {
      for (final item in transcripts) {
        if (item is Map) {
          transcriptList.add(Map<String, dynamic>.from(item));
        }
      }
    }
    if (transcriptList.isEmpty) {
      throw const AsrException(
        '识别结果中没有 transcripts',
        kind: AsrErrorKind.badResponse,
      );
    }
    Map<String, dynamic> transcript = transcriptList.first;
    for (final item in transcriptList) {
      final channel = _asInt(item['channel_id']);
      if (channel == 0) {
        transcript = item;
        break;
      }
    }
    final channelId = _asInt(transcript['channel_id']);
    final sentencesRaw = transcript['sentences'];
    final sentences = <AsrFiletransSentence>[];
    if (sentencesRaw is List) {
      for (final item in sentencesRaw) {
        if (item is! Map) continue;
        final sentence = Map<String, dynamic>.from(item);
        final text = (sentence['text'] ?? '')
            .toString()
            .replaceAll('\n', ' ')
            .trim();
        if (text.isEmpty) continue;
        var begin = _asInt(sentence['begin_time']) ?? 0;
        var end = _asInt(sentence['end_time']) ?? (begin + 400);
        if (begin < 0) begin = 0;
        if (end <= begin) end = begin + 400;
        sentences.add(
          AsrFiletransSentence(
            beginMs: begin,
            endMs: end,
            text: text,
            sentenceId: _asInt(sentence['sentence_id']),
            speakerId: _asInt(sentence['speaker_id']),
            words: _parseWords(
              sentence['words'],
              sentenceBegin: begin,
              sentenceEnd: end,
            ),
          ),
        );
      }
    }
    final normalized = _normalizeSentenceBounds(sentences);
    final fullText = (transcript['text'] ?? '').toString().trim();
    return AsrFiletransTranscriptResult(
      sentences: normalized,
      text: fullText,
      originalDurationMs: originalDurationMs,
      channelId: channelId,
      audioFormat: (audioFormat == null || audioFormat.isEmpty)
          ? null
          : audioFormat,
    );
  }

  /// 识别结果 → 字幕 cues（毫秒 → Duration）。
  static List<SubtitleCue> buildCues(AsrFiletransTranscriptResult result) {
    final cues = <SubtitleCue>[];
    for (final sentence in result.sentences) {
      final text = sentence.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      final begin = sentence.beginMs < 0 ? 0 : sentence.beginMs;
      var end = sentence.endMs;
      if (end <= begin) end = begin + 400;
      cues.add(
        SubtitleCue(
          start: Duration(milliseconds: begin),
          end: Duration(milliseconds: end),
          text: text,
        ),
      );
    }
    return cues;
  }

  /// 把识别结果转成 [SubtitleDocument]（LRC/SRT 均可导出）。
  static SubtitleDocument buildDocument(
    AsrFiletransTranscriptResult result, {
    String? title,
  }) {
    return SubtitleDocument(
      cues: buildCues(result),
      format: SubtitleFormat.lrc,
      title: title,
      sourceLabel: 'ASR 生成',
    );
  }

  /// 识别结果 → 长句拆分器输入（带字级时间戳）。
  static List<AsrTimedSentence> toTimedSentences(
    AsrFiletransTranscriptResult result,
  ) {
    return <AsrTimedSentence>[
      for (final sentence in result.sentences)
        AsrTimedSentence(
          text: sentence.text,
          beginMs: sentence.beginMs,
          endMs: sentence.endMs,
          words: <AsrTimedWord>[
            for (final word in sentence.words)
              AsrTimedWord(
                text: word.text,
                beginMs: word.beginMs,
                endMs: word.endMs,
              ),
          ],
        ),
    ];
  }

  /// 识别结果 → 自动拆行后的字幕文档。
  ///
  /// [split] 为 false（用户在设置里关闭自动拆行）时保持 API 返回的句级边界。
  static SubtitleDocument buildSplitDocument(
    AsrFiletransTranscriptResult result, {
    String? title,
    AsrSplitOptions options = const AsrSplitOptions(),
    bool split = true,
  }) {
    final cues = split
        ? AsrLineSplitter.split(toTimedSentences(result), options: options)
        : buildCues(result);
    // 拆分器遇到全空白/异常文本可能返回空：回退到句级边界，避免“开了拆分反而没歌词”。
    final resolved = cues.isEmpty ? buildCues(result) : cues;
    return SubtitleDocument(
      cues: resolved,
      format: SubtitleFormat.lrc,
      title: title,
      sourceLabel: 'ASR 生成',
    );
  }

  static List<AsrFiletransSentence> _normalizeSentenceBounds(
    List<AsrFiletransSentence> sentences,
  ) {
    if (sentences.length < 2) return sentences;
    final result = <AsrFiletransSentence>[];
    for (final sentence in sentences) {
      if (result.isEmpty) {
        result.add(sentence);
        continue;
      }
      final previous = result.last;
      // 重叠时把前一句 end 收到后一句 begin（不合并句子）。
      if (sentence.beginMs < previous.endMs) {
        if (sentence.beginMs > previous.beginMs) {
          result[result.length - 1] = AsrFiletransSentence(
            beginMs: previous.beginMs,
            endMs: sentence.beginMs,
            text: previous.text,
            sentenceId: previous.sentenceId,
            speakerId: previous.speakerId,
          );
        }
      }
      result.add(sentence);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // 错误映射
  // ---------------------------------------------------------------------------

  static AsrException mapHttpError(int status, dynamic body) {
    final detail = _errorDetail(body);
    final suffix = detail.isEmpty ? '' : '：$detail';
    switch (status) {
      case 400:
        return AsrException(
          '百炼请求参数错误（400）$suffix',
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
          '百炼接口不存在（404）$suffix',
          kind: AsrErrorKind.notFound,
          statusCode: status,
        );
      case 413:
        return AsrException(
          '音频过大被拒绝（413）$suffix',
          kind: AsrErrorKind.payloadTooLarge,
          statusCode: status,
        );
      case 429:
        return AsrException(
          '百炼请求过于频繁（429），请稍后重试$suffix',
          kind: AsrErrorKind.rateLimited,
          statusCode: status,
        );
      default:
        if (status >= 500) {
          return AsrException(
            '百炼服务异常（$status），请稍后重试$suffix',
            kind: AsrErrorKind.server,
            statusCode: status,
          );
        }
        return AsrException(
          '百炼请求失败（$status）$suffix',
          kind: AsrErrorKind.server,
          statusCode: status,
        );
    }
  }

  static AsrException mapDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return const AsrException('连接百炼服务超时，请检查网络', kind: AsrErrorKind.timeout);
      case DioExceptionType.sendTimeout:
        return const AsrException(
          '上传音频到百炼超时，请检查网络后重试',
          kind: AsrErrorKind.timeout,
        );
      case DioExceptionType.receiveTimeout:
        return const AsrException('等待百炼响应超时，请稍后重试', kind: AsrErrorKind.timeout);
      case DioExceptionType.transformTimeout:
        return const AsrException('处理百炼响应超时，请稍后重试', kind: AsrErrorKind.timeout);
      case DioExceptionType.badCertificate:
        return const AsrException('百炼服务证书校验失败', kind: AsrErrorKind.network);
      case DioExceptionType.cancel:
        return const AsrException('已取消', kind: AsrErrorKind.canceled);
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
  // 内部工具
  // ---------------------------------------------------------------------------

  void _ensureConfigured() {
    if (normalizeBase(baseUrl).isEmpty) {
      throw const AsrException('尚未配置百炼服务地址', kind: AsrErrorKind.notConfigured);
    }
    if (apiKey.trim().isEmpty) {
      throw const AsrException(
        '尚未配置百炼 API Key',
        kind: AsrErrorKind.notConfigured,
      );
    }
  }

  void _throwIfHttpError(Response<dynamic> response, {required String action}) {
    final status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) return;
    throw mapHttpError(status, response.data);
  }

  static Map<String, dynamic>? _firstResultMap(List<dynamic> candidates) {
    for (final candidate in candidates) {
      if (candidate is List) {
        for (final item in candidate) {
          if (item is Map) {
            return Map<String, dynamic>.from(item);
          }
        }
      } else if (candidate is Map) {
        return Map<String, dynamic>.from(candidate);
      }
    }
    return null;
  }

  static String _errorDetail(dynamic body) {
    if (body is String) return _truncate(body);
    if (body is! Map) return '';
    final map = Map<String, dynamic>.from(body);
    final code = (map['code'] ?? map['error_code'])?.toString().trim() ?? '';
    final message =
        (map['message'] ?? map['msg'] ?? map['error_message'])
            ?.toString()
            .trim() ??
        '';
    final requestId = map['request_id']?.toString().trim() ?? '';
    final parts = <String>[
      if (code.isNotEmpty) code,
      if (message.isNotEmpty) message,
      if (requestId.isNotEmpty) 'request_id=$requestId',
    ];
    if (parts.isEmpty) {
      final output = map['output'];
      if (output is Map) return _errorDetail(output);
    }
    return _truncate(parts.join(' / '));
  }

  static AsrErrorKind _kindForStatus(int status) {
    if (status == 401 || status == 403) return AsrErrorKind.unauthorized;
    if (status == 404) return AsrErrorKind.notFound;
    if (status == 413) return AsrErrorKind.payloadTooLarge;
    if (status == 429) return AsrErrorKind.rateLimited;
    if (status >= 500) return AsrErrorKind.server;
    return AsrErrorKind.badResponse;
  }

  static String _sanitizeObjectPart(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'x';
    final sanitized = trimmed.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    final collapsed = sanitized.replaceAll(RegExp(r'-{2,}'), '-');
    final withoutEdges = collapsed.replaceAll(RegExp(r'^-+|-+$'), '');
    final safe = withoutEdges.isEmpty ? 'x' : withoutEdges;
    return safe.length <= 60 ? safe : safe.substring(0, 60);
  }

  static String _normalizeExtension(String extension) {
    var value = extension.trim().toLowerCase();
    if (value.startsWith('.')) value = value.substring(1);
    if (!RegExp(r'^[a-z0-9]{1,5}$').hasMatch(value)) return '.mp3';
    return '.$value';
  }

  static String _extensionOf(String path) {
    final name = path.split('/').last.split(r'\').last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '.mp3';
    return _normalizeExtension(name.substring(dot + 1));
  }

  static String _truncate(String value) {
    final oneLine = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (oneLine.length <= 180) return oneLine;
    return '${oneLine.substring(0, 180)}…';
  }

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse('${value ?? ''}');
  }

  /// 解析句内的字/词级时间戳。
  ///
  /// 兼容 DashScope 不同返回格式：
  /// - `words` 数组元素包含 `text` / `begin_time` / `end_time`；
  /// - 部分模型把标点放在独立的 `punctuation` 字段（追加到词尾）；
  /// - 少量返回使用 `word` 代替 `text`；
  /// - 时间缺失/倒置时按句级区间做保守修正（丢给拆分器兜底）。
  static List<AsrFiletransWord> _parseWords(
    dynamic raw, {
    required int sentenceBegin,
    required int sentenceEnd,
  }) {
    if (raw is! List || raw.isEmpty) return const <AsrFiletransWord>[];
    final words = <AsrFiletransWord>[];
    var cursor = sentenceBegin < 0 ? 0 : sentenceBegin;
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      var text = (map['text'] ?? map['word'] ?? '').toString();
      final punctuation = map['punctuation']?.toString() ?? '';
      if (punctuation.isNotEmpty && !text.endsWith(punctuation)) {
        text = '$text$punctuation';
      }
      text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      var begin = _asInt(map['begin_time']) ?? cursor;
      var end = _asInt(map['end_time']) ?? (begin + 200);
      if (begin < 0) begin = 0;
      if (end <= begin) end = begin + 200;
      if (sentenceEnd > sentenceBegin && end > sentenceEnd) {
        end = sentenceEnd;
      }
      if (sentenceEnd > sentenceBegin && begin > sentenceEnd) {
        begin = sentenceEnd;
      }
      if (end <= begin) end = begin + 200;
      words.add(AsrFiletransWord(beginMs: begin, endMs: end, text: text));
      cursor = end;
    }
    return words;
  }
}
