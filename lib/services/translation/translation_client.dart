import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'translation_image.dart';
import 'translation_models.dart';

/// 翻译请求错误类型。
enum TranslationErrorKind {
  /// 未配置 Base URL 或 API Key。
  notConfigured,

  /// 401 / 403：Key 无效或无权限。
  unauthorized,

  /// 429：限流。
  rateLimited,

  /// 超时。
  timeout,

  /// 网络错误。
  network,

  /// 服务端错误（5xx 等）。
  server,

  /// 返回数据无法解析 / 请求参数被拒绝。
  badResponse,
}

/// 翻译请求异常（仅用于客户端内部与控制台诊断；上层一律回退原文）。
class TranslationException implements Exception {
  const TranslationException(
    this.message, {
    this.kind = TranslationErrorKind.server,
    this.statusCode,
  });

  final String message;
  final TranslationErrorKind kind;
  final int? statusCode;

  @override
  String toString() => message;
}

/// 翻译服务抽象：便于单元测试注入 fake 实现（不联网）。
abstract class TranslationApi {
  /// 探测连通性（`GET /models`）。
  Future<bool> ping();

  /// 翻译一段文本；失败 / 拒答时返回 null（调用方回退原文）。
  Future<String?> translateText(String text, {required TranslationScene scene});

  /// 批量翻译多行文本（歌词）；返回与输入等长的列表，失败项回退原文。
  Future<List<String>> translateLines(List<String> lines);

  /// 释放资源。
  void dispose();
}

/// 图片（视觉）翻译能力：目前仅哔哩哔哩 Index-Translate 渠道实现。
abstract class ImageTranslationApi {
  /// 翻译图片中的文字；失败 / 不支持时返回 null（调用方回退提示）。
  Future<String?> translateImage(TranslationImage image);
}

/// 整段字幕/歌词翻译能力（可选接口）。
///
/// 与 [TranslationApi] 分开定义，现有 fake 实现无需被迫新增方法：调用方用
/// `client is WholeSegmentTranslationApi` 判断渠道是否支持整段翻译。
///
/// 语义：把**所有行一次性**交给模型（不按 20 行分批、不做逐行缓存过滤），
/// 让模型在整段上下文内保持人名 / 称谓 / 术语一致；返回值与入参等长，
/// 失败项回退原文。ASR 字幕翻译优先走该接口。
abstract class WholeSegmentTranslationApi {
  /// 整段翻译多行字幕；返回与 [lines] 等长的列表，失败项回退原文。
  Future<List<String>> translateWholeLines(List<String> lines);
}

/// LLM（OpenAI Chat Completions 兼容）翻译客户端。
///
/// 默认对接 DeepSeek 官方端点，也可配置为任意兼容 API：
/// - `POST {base}/chat/completions`，Header `Authorization: Bearer <key>`；
/// - body `{model, messages, temperature, max_tokens, reasoning_effort}`；
/// - `reasoning_effort` 为自由文本：DeepSeek 支持 `none` / `low` / `high` / `max`
///   （非法值返回 422），其他服务可填自定义取值；默认 `none`；
/// - `GET {base}/models` 用于测试连通性；
/// - 拒答表现为 HTTP 200 + `finish_reason=stop` + 一段 “I cannot / 抱歉” 文本，
///   因此需要按内容启发式识别；`finish_reason=content_filter` 同样视为拒答。
///
/// 失败策略：超时 / 5xx 自动重试 1 次；其余失败与拒答一律返回 null，
/// 由上层（Controller / Widget）回退原文，绝不向 UI 抛错。
class TranslationClient implements TranslationApi, WholeSegmentTranslationApi {
  TranslationClient({
    required String baseUrl,
    required String apiKey,
    required String model,
    String thinking = defaultThinkingLevel,
    this.targetLanguage = TranslationLanguage.zhCN,
    Dio? dio,
    Duration requestTimeout = defaultTimeout,
    int maxBatchLines = maxBatchSize,
  }) : baseUrl = baseUrl.trim(),
       apiKey = apiKey.trim(),
       model = model.trim().isEmpty ? 'deepseek-flash' : model.trim(),
       thinking = thinking.trim().isEmpty
           ? defaultThinkingLevel
           : thinking.trim(),
       _ownsDio = dio == null,
       _dio = dio ?? _createDio(requestTimeout),
       maxBatchLines = maxBatchLines <= 0 ? maxBatchSize : maxBatchLines;

  /// 单次请求超时（含思考时间）。
  static const Duration defaultTimeout = Duration(seconds: 30);

  /// 批量翻译每批最大行数。
  static const int maxBatchSize = 20;

  /// 文档场景单次最大输出 token。
  ///
  /// 文档整篇一次请求（不分块、不截断）：普通 LLM 单次 max_tokens 上限 65536；
  /// 哔哩哔哩渠道的文档场景改走 Index-Nailong-2B（256K 上下文，整篇生成）。
  static const int documentMaxTokens = 65536;

  final String baseUrl;
  final String apiKey;
  final String model;

  /// 思考等级（请求体 `reasoning_effort`），默认 `none`。
  final String thinking;
  final TranslationLanguage targetLanguage;
  final int maxBatchLines;

  final Dio _dio;
  final bool _ownsDio;

  bool _disposed = false;

  // ---------------------------------------------------------------------------
  // 端点 / 工具（纯函数，便于单测）
  // ---------------------------------------------------------------------------

  /// 拼接 chat completions 端点。
  ///
  /// 兼容用户填写 `https://api.deepseek.com`、`https://host/v1`、
  /// 末尾带 `/` 或已填完整 `/chat/completions` 的情况。
  static String chatEndpoint(String baseUrl) {
    var value = baseUrl.trim();
    if (value.isEmpty) return '';
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    final lower = value.toLowerCase();
    if (lower.endsWith('/chat/completions')) return value;
    return '$value/chat/completions';
  }

  /// 拼接 models 端点（测试连通性）。
  static String modelsEndpoint(String baseUrl) {
    var value = baseUrl.trim();
    if (value.isEmpty) return '';
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    // 用户若填了完整 chat 端点，测试连接仍探测其 Base 下的 /models。
    const completionsSuffix = '/chat/completions';
    if (value.toLowerCase().endsWith(completionsSuffix)) {
      value = value.substring(0, value.length - completionsSuffix.length);
      while (value.endsWith('/')) {
        value = value.substring(0, value.length - 1);
      }
    }
    if (value.toLowerCase().endsWith('/models')) return value;
    return '$value/models';
  }

  /// 清理模型输出：去代码围栏、前缀、成对引号。
  ///
  /// [stripQuotes] 为 false 时保留首尾引号（台本长文可能恰好以「」包裹，
  /// 不能当作模型加引号剥掉）。
  static String cleanTranslation(String raw, {bool stripQuotes = true}) {
    var text = raw.trim();
    if (text.startsWith('```')) {
      final firstNewline = text.indexOf('\n');
      text = firstNewline >= 0
          ? text.substring(firstNewline + 1)
          : text.substring(3);
      if (text.endsWith('```')) {
        text = text.substring(0, text.length - 3);
      }
      text = text.trim();
    }
    text = text.replaceFirst(
      RegExp(
        r'^(译文|翻译|中文译文|英文译文|translation|translated)\s*[:：]\s*',
        caseSensitive: false,
      ),
      '',
    );
    if (stripQuotes && text.length >= 2) {
      final start = text[0];
      final end = text[text.length - 1];
      const pairs = <String, String>{
        '"': '"',
        '“': '”',
        '「': '」',
        '『': '』',
        "'": "'",
      };
      if (pairs[start] == end) {
        text = text.substring(1, text.length - 1).trim();
      }
    }
    return text.trim();
  }

  /// 模型输出是否像“拒绝翻译”的说明文本。
  ///
  /// 实测拒答样例：`I cannot and will not provide instructions ...`、
  /// `抱歉，我无法协助完成该请求`。宁可误判回退原文，也不要把拒答文案当成译文展示。
  static bool looksLikeRefusal(String content) {
    final text = content.trim();
    if (text.isEmpty) return true;
    final head = text.length > 240 ? text.substring(0, 240) : text;
    for (final pattern in _refusalPatterns) {
      if (pattern.hasMatch(head)) return true;
    }
    // 以道歉开头且内容较长，通常是模型在解释拒绝原因而不是译文。
    if (text.length >= 24 &&
        RegExp(
          r"^(很?抱歉|对不起|sorry[,，]|i\s*('|’)?m\s+sorry)",
          caseSensitive: false,
        ).hasMatch(text)) {
      return true;
    }
    return false;
  }

  static final List<RegExp> _refusalPatterns = <RegExp>[
    // 明确拒绝翻译 / 拒绝处理
    RegExp(r'(无法|不能|不可以|没法|不便)(翻译|处理该文本|处理这个|协助|提供翻译)', caseSensitive: false),
    RegExp(r'(无法|不能|不可以)(该|这个|此|您的|你的)?(请求|内容|要求|文本|任务)', caseSensitive: false),
    RegExp(r'作为(一个)?\s*(ai|人工智能|语言模型|智能助手|大模型)', caseSensitive: false),
    RegExp(r'(as\s+an\s+ai|i\s+am\s+an\s+ai)', caseSensitive: false),
    RegExp(
      r"(i\s*('|’)?m\s+sorry|i\s+(can(no|'|’)?t|cannot|am\s+unable|won('|’)?t|will\s+not))",
      caseSensitive: false,
    ),
    RegExp(
      r'(cannot|can\s*not|unable\s+to)\s+(assist|comply|help|translate|provide)',
      caseSensitive: false,
    ),
    RegExp(r'(违反|违背).{0,12}(政策|准则|规定|规范)', caseSensitive: false),
    RegExp(
      r'(violat\w*|against).{0,24}(policy|policies|guideline|terms)',
      caseSensitive: false,
    ),
  ];

  /// 从响应体中提取模型输出文本；结构不符返回 null。
  static String? messageContent(dynamic data) {
    dynamic payload = data;
    if (payload is String) {
      final trimmed = payload.trim();
      if (trimmed.isEmpty) return null;
      try {
        payload = jsonDecode(trimmed);
      } catch (_) {
        return null;
      }
    }
    if (payload is! Map) return null;
    final choices = payload['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final first = choices.first;
    if (first is! Map) return null;
    final message = first['message'];
    if (message is Map) {
      final content = message['content'];
      if (content is String) return content;
      if (content is List) {
        final buffer = StringBuffer();
        for (final part in content) {
          if (part is Map && part['text'] is String) {
            buffer.write(part['text']);
          }
        }
        final joined = buffer.toString();
        return joined.isEmpty ? null : joined;
      }
    }
    final text = first['text'];
    return text is String ? text : null;
  }

  /// 从响应体中提取 finish_reason。
  static String? finishReason(dynamic data) {
    dynamic payload = data;
    if (payload is String) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {
        return null;
      }
    }
    if (payload is! Map) return null;
    final choices = payload['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final first = choices.first;
    if (first is Map) return first['finish_reason']?.toString();
    return null;
  }

  /// 从模型输出中解析 JSON 字符串数组（允许代码围栏 / 前后说明）。
  static List<String>? parseJsonStringArray(String raw) {
    var text = raw.trim();
    if (text.startsWith('```')) {
      final firstNewline = text.indexOf('\n');
      text = firstNewline >= 0
          ? text.substring(firstNewline + 1)
          : text.substring(3);
      if (text.endsWith('```')) {
        text = text.substring(0, text.length - 3);
      }
      text = text.trim();
    }
    final start = text.indexOf('[');
    final end = text.lastIndexOf(']');
    if (start < 0 || end <= start) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } catch (_) {
      return null;
    }
    if (decoded is! List) return null;
    final result = <String>[];
    for (final item in decoded) {
      if (item == null) {
        result.add('');
      } else if (item is String) {
        result.add(item);
      } else {
        result.add(item.toString());
      }
    }
    return result;
  }

  /// 估算单次请求的 max_tokens（思考过程也计入 completion_tokens）。
  static int estimateMaxTokens(int inputLength, TranslationScene scene) {
    final cap = switch (scene) {
      TranslationScene.document => documentMaxTokens,
      TranslationScene.fileName => 2048,
      TranslationScene.playlistTrack => 2048,
      TranslationScene.title => 2048,
      TranslationScene.lyrics => 8192,
      TranslationScene.image => 2048,
    };
    final estimate = inputLength * 3 + 1024;
    return estimate.clamp(1024, cap);
  }

  /// 估算批量请求的 max_tokens。
  static int estimateBatchMaxTokens(int totalInputLength) =>
      (totalInputLength * 3 + 2048).clamp(2048, 16384);

  // ---------------------------------------------------------------------------
  // 连通性
  // ---------------------------------------------------------------------------

  @override
  Future<bool> ping() async {
    final endpoint = modelsEndpoint(baseUrl);
    if (endpoint.isEmpty || apiKey.isEmpty) return false;
    try {
      final response = await _dio.get<dynamic>(
        endpoint,
        options: Options(
          headers: _headers,
          responseType: ResponseType.json,
          receiveTimeout: defaultTimeout,
          sendTimeout: defaultTimeout,
        ),
      );
      final status = response.statusCode ?? 0;
      return status >= 200 && status < 300;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 翻译
  // ---------------------------------------------------------------------------

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || apiKey.isEmpty || _disposed) return null;
    try {
      final content = await _requestContent(<Map<String, String>>[
        {'role': 'system', 'content': _singleSystemPrompt(scene)},
        {'role': 'user', 'content': trimmed},
      ], maxTokens: estimateMaxTokens(trimmed.length, scene));
      if (content == null) return null;
      final cleaned = cleanTranslation(
        content,
        // 台本整篇文本可能整体以「」/“” 包裹，不能当作模型附加引号剥掉。
        stripQuotes: scene != TranslationScene.document,
      );
      if (cleaned.isEmpty || looksLikeRefusal(cleaned)) return null;
      return cleaned;
    } catch (_) {
      // 任何失败都回退原文（由上层决定显示原文）。
      return null;
    }
  }

  @override
  Future<List<String>> translateLines(List<String> lines) async {
    final result = List<String>.from(lines);
    if (_disposed || apiKey.isEmpty) return result;
    final indices = <int>[];
    final texts = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isNotEmpty) {
        indices.add(i);
        texts.add(trimmed);
      }
    }
    if (texts.isEmpty) return result;
    for (var offset = 0; offset < texts.length; offset += maxBatchLines) {
      final end = math.min(offset + maxBatchLines, texts.length);
      final batch = texts.sublist(offset, end);
      final translated = await _translateBatch(batch);
      for (var i = 0; i < batch.length; i++) {
        result[indices[offset + i]] = translated[i];
      }
    }
    return result;
  }

  /// 整段字幕翻译：所有非空行放进**一次** `_translateBatch` 请求（不分批），
  /// 保留空行与原始顺序；模型整段解析失败时沿用 [_translateBatch] 的逐行兜底。
  ///
  /// 供 ASR 字幕翻译使用：整段上下文可显著提升人名 / 称谓 / 术语一致性。
  @override
  Future<List<String>> translateWholeLines(List<String> lines) async {
    final result = List<String>.from(lines);
    if (_disposed || apiKey.isEmpty) return result;
    final indices = <int>[];
    final texts = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isNotEmpty) {
        indices.add(i);
        texts.add(trimmed);
      }
    }
    if (texts.isEmpty) return result;
    final translated = await _translateBatch(
      texts,
      systemPrompt: _wholeSegmentSystemPrompt(),
    );
    for (var i = 0; i < texts.length; i++) {
      result[indices[i]] = i < translated.length ? translated[i] : texts[i];
    }
    return result;
  }

  /// 批量翻译一组歌词行；任何失败都回退为原文。
  Future<List<String>> _translateBatch(
    List<String> batch, {
    String? systemPrompt,
  }) async {
    final fallback = <String>[];
    if (batch.isEmpty) return fallback;
    final messages = <Map<String, String>>[
      {'role': 'system', 'content': systemPrompt ?? _batchSystemPrompt()},
      {'role': 'user', 'content': jsonEncode(batch)},
    ];
    // 批量解析失败（非网络问题）允许重试一次。
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final content = await _requestContent(
          messages,
          maxTokens: estimateBatchMaxTokens(
            batch.fold<int>(0, (sum, line) => sum + line.length),
          ),
        );
        if (content == null) continue;
        final parsed = parseJsonStringArray(content);
        if (parsed == null || parsed.length != batch.length) continue;
        final cleaned = <String>[];
        var valid = true;
        for (var i = 0; i < parsed.length; i++) {
          final value = cleanTranslation(parsed[i]);
          if (value.isEmpty) {
            cleaned.add(batch[i]);
          } else if (looksLikeRefusal(value)) {
            valid = false;
            break;
          } else {
            cleaned.add(value);
          }
        }
        if (valid) return cleaned;
      } catch (_) {
        // 继续下一次尝试 / 逐行兜底。
      }
    }
    // 批量失败：逐行翻译兜底，仍失败的保留原文。
    final perLine = <String>[];
    for (final line in batch) {
      String? single;
      try {
        single = await translateText(line, scene: TranslationScene.lyrics);
      } catch (_) {
        single = null;
      }
      final value = (single ?? '').trim();
      perLine.add(value.isEmpty ? line : value);
    }
    return perLine;
  }

  // ---------------------------------------------------------------------------
  // HTTP
  // ---------------------------------------------------------------------------

  Map<String, String> get _headers => <String, String>{
    'Authorization': 'Bearer $apiKey',
    'Accept': 'application/json',
  };

  /// 发起一次 chat completions 请求并提取文本；失败 / 拒答返回 null。
  Future<String?> _requestContent(
    List<Map<String, String>> messages, {
    required int maxTokens,
  }) async {
    final body = <String, dynamic>{
      'model': model,
      'messages': messages,
      'temperature': 0.2,
      'max_tokens': maxTokens,
      'stream': false,
      // 思考等级（自由文本）：默认 none 时服务端不产生 reasoning tokens。
      'reasoning_effort': thinking,
    };
    final response = await _postChat(body);
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) return null;
    dynamic data = response.data;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {
        return null;
      }
    }
    final finish = finishReason(data);
    // content_filter：模型拒答；length：输出被截断（视为失败回退原文）。
    // 注意：拒答文本检测交给 translateText（单条）处理，批量 JSON 不走启发式，
    // 避免译文里恰好包含“无法翻译”等词时被误判。
    if (finish == 'content_filter' || finish == 'length') return null;
    return messageContent(data);
  }

  /// POST /chat/completions；仅超时与 5xx 自动重试 1 次。
  Future<Response<dynamic>> _postChat(Map<String, dynamic> body) async {
    final endpoint = chatEndpoint(baseUrl);
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _dio.post<dynamic>(
          endpoint,
          data: jsonEncode(body),
          options: Options(
            headers: _headers,
            contentType: Headers.jsonContentType,
            responseType: ResponseType.json,
            receiveTimeout: defaultTimeout,
            sendTimeout: defaultTimeout,
          ),
        );
        final status = response.statusCode ?? 0;
        if (status >= 500 && attempt == 0) continue;
        return response;
      } on DioException catch (error) {
        lastError = error;
        final retryable = _isRetryableDio(error);
        if (retryable && attempt == 0) continue;
        throw TranslationException(
          _dioMessage(error),
          kind: _kindForDio(error),
          statusCode: error.response?.statusCode,
        );
      }
    }
    throw TranslationException('翻译请求失败：${lastError ?? '未知错误'}');
  }

  static bool _isRetryableDio(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return true;
      case DioExceptionType.badResponse:
        return (error.response?.statusCode ?? 0) >= 500;
      case DioExceptionType.badCertificate:
      case DioExceptionType.cancel:
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return false;
    }
  }

  static TranslationErrorKind _kindForDio(DioException error) {
    final status = error.response?.statusCode;
    if (status != null) {
      if (status == 401 || status == 403) {
        return TranslationErrorKind.unauthorized;
      }
      if (status == 429) return TranslationErrorKind.rateLimited;
      if (status >= 500) return TranslationErrorKind.server;
      if (status >= 400) return TranslationErrorKind.badResponse;
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return TranslationErrorKind.timeout;
      case DioExceptionType.connectionError:
        return TranslationErrorKind.network;
      case DioExceptionType.badCertificate:
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        return TranslationErrorKind.server;
    }
  }

  static String _dioMessage(DioException error) {
    final message = error.message?.trim() ?? '';
    if (message.isNotEmpty) return message;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return '连接超时';
      case DioExceptionType.sendTimeout:
        return '发送超时';
      case DioExceptionType.receiveTimeout:
        return '等待响应超时';
      case DioExceptionType.transformTimeout:
        return '处理响应超时';
      case DioExceptionType.badCertificate:
        return '证书校验失败';
      case DioExceptionType.cancel:
        return '请求已取消';
      case DioExceptionType.connectionError:
        return '网络连接失败';
      case DioExceptionType.badResponse:
        return '服务器返回 ${error.response?.statusCode ?? 0}';
      case DioExceptionType.unknown:
        return '未知网络错误';
    }
  }

  // ---------------------------------------------------------------------------
  // 提示词
  // ---------------------------------------------------------------------------

  String _singleSystemPrompt(TranslationScene scene) {
    return '你是专业的翻译引擎，把用户给出的文本翻译成${targetLanguage.promptName}。\n'
        '${scene.promptHint}\n'
        '规则：\n'
        '1. 只输出译文本身，不要解释、不要加引号、不要使用 Markdown 代码块；\n'
        '2. 保留原文的语气、拟声词、标点与表情符号，专有名词使用常见译法；\n'
        '3. 若原文已经是目标语言或无需翻译，请原样返回；\n'
        '4. 不要添加原文中不存在的内容。';
  }

  String _wholeSegmentSystemPrompt() {
    return '你是专业的翻译引擎。用户会给出同一段音频 / 字幕的完整 JSON 字符串数组，'
        '请结合整段上下文逐条翻译成${targetLanguage.promptName}，并在全段范围内保持'
        '人名、称谓与术语一致。\n'
        '严格要求：\n'
        '1. 只输出一个 JSON 字符串数组，元素数量与顺序必须与输入完全一致；\n'
        '2. 每个元素只放对应那一行的译文，不要解释、不要使用 Markdown 代码块；\n'
        '3. 不要合并、拆分或省略任何一行；空字符串返回空字符串，原文已是目标语言时原样返回；\n'
        '4. 完整翻译所有内容，不要遗漏、概括或添加内容。';
  }

  String _batchSystemPrompt() {
    return '你是专业的翻译引擎。用户会给出一个 JSON 字符串数组，请逐条翻译成'
        '${targetLanguage.promptName}。\n'
        '严格要求：\n'
        '1. 只输出一个 JSON 字符串数组，元素数量与顺序必须与输入完全一致；\n'
        '2. 每个元素只放译文，不要解释、不要使用 Markdown 代码块；\n'
        '3. 空字符串返回空字符串，原文已是目标语言时原样返回；\n'
        '4. 不要合并或省略任何条目。';
  }

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  static Dio _createDio(Duration timeout) => Dio(
    BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
      responseType: ResponseType.json,
      // 4xx / 5xx 交给业务层判断（5xx 需要重试）。
      validateStatus: (status) => status != null && status < 600,
    ),
  );

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_ownsDio) {
      try {
        _dio.close(force: true);
      } catch (_) {}
    }
  }
}
