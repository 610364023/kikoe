import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'translation_client.dart'
    show
        ImageTranslationApi,
        TranslationApi,
        TranslationClient,
        TranslationErrorKind,
        TranslationException;
import 'translation_image.dart';
import 'translation_models.dart';

/// 哔哩哔哩 Index-Translate 免费公开接口客户端。
///
/// 官方文档（`https://github.com/bilibili/Index-Translate`）：
/// - Base URL：`https://index-translate.bilibili.com/v1`，OpenAI Chat Completions 兼容；
/// - **免费、无需鉴权**，不需要 `Authorization` 头；
/// - 请求必须带 `User-Agent: Index-Translate-Client/1.0`（网关 WAF 要求）；
/// - 模型可选 `Index-Translate-2B / -9B / -35B-A3B`（三档尺寸）；
/// - 必须带 `chat_template_kwargs: {"enable_thinking": false}`，否则模型可能输出
///   思维链而不是译文；`temperature` 固定 0.0；
/// - 图片翻译使用 OpenAI 多模态 `image_url`（base64 data URL）格式，无外部 OCR。
///
/// 提示词按官方 `call_api.py` 构造（单条 user 消息，无 system 角色）：
/// - 文本：`请将以下文本翻译为<目标语言>，直接输出翻译结果，不要进行任何解释。`
/// - 批量：把 JSON 字符串数组整体交给模型，要求返回等长 JSON 数组；
/// - 图片：`请将图片中的文本翻译为<目标语言>，直接输出翻译结果，不要进行任何解释。`
///
/// 失败策略与其他渠道一致：任何异常 / 非 2xx / 解析失败都回退原文，不向 UI 抛错。
class BilibiliTranslationClient implements TranslationApi, ImageTranslationApi {
  BilibiliTranslationClient({
    String baseUrl = defaultBaseUrl,
    this.modelSize = BilibiliModelSize.defaultSize,
    this.targetLanguage = TranslationLanguage.zhCN,
    Dio? dio,
    this.requestTimeout = defaultTimeout,
    this.imageTimeout = defaultImageTimeout,
    int maxBatchLines = defaultBatchSize,
  }) : baseUrl = _normalizeBase(baseUrl),
       _ownsDio = dio == null,
       _dio = dio ?? _createDio(requestTimeout),
       maxBatchLines = maxBatchLines <= 0 ? defaultBatchSize : maxBatchLines;

  /// 官方公开接口 Base URL（已含 `/v1`）。
  static const String defaultBaseUrl =
      'https://index-translate.bilibili.com/v1';

  /// 网关 WAF 要求的 User-Agent。
  static const String userAgent = 'Index-Translate-Client/1.0';

  /// 文本请求超时。
  static const Duration defaultTimeout = Duration(seconds: 30);

  /// 图片请求超时（视觉编码 + 长文本输出更慢）。
  static const Duration defaultImageTimeout = Duration(seconds: 60);

  /// 每批最多翻译条数（与其它渠道一致）。
  static const int defaultBatchSize = 20;

  /// 模型输出 token 上限（公开接口翻译模型上限 4096）。
  static const int maxOutputTokens = 4096;

  final String baseUrl;
  final BilibiliModelSize modelSize;
  final TranslationLanguage targetLanguage;
  final Duration requestTimeout;
  final Duration imageTimeout;
  final int maxBatchLines;

  final Dio _dio;
  final bool _ownsDio;
  bool _disposed = false;

  // ---------------------------------------------------------------------------
  // 端点 / 提示词（纯函数，便于单测）
  // ---------------------------------------------------------------------------

  /// 拼接 chat completions 端点。
  static String chatEndpoint(String baseUrl) {
    final value = _normalizeBase(baseUrl);
    if (value.isEmpty) return '';
    if (value.toLowerCase().endsWith('/chat/completions')) return value;
    return '$value/chat/completions';
  }

  /// 拼接 models 端点（测试连通性）。
  static String modelsEndpoint(String baseUrl) {
    var value = _normalizeBase(baseUrl);
    if (value.isEmpty) return '';
    const completionsSuffix = '/chat/completions';
    if (value.toLowerCase().endsWith(completionsSuffix)) {
      value = value.substring(0, value.length - completionsSuffix.length);
      value = _stripTrailingSlashes(value);
    }
    if (value.toLowerCase().endsWith('/models')) return value;
    return '$value/models';
  }

  /// 构造单条文本翻译提示词（官方 `build_prompt` 的默认模板）。
  ///
  /// 文件名 / 曲目名场景带格式约束，使用官方 instTrans 约束模板，
  /// 让模型保留编号、扩展名与结构。
  static String buildTextPrompt(
    String text, {
    required TranslationLanguage target,
    required TranslationScene scene,
  }) {
    final trimmed = text.trim();
    final targetName = target.chineseName;
    if (scene == TranslationScene.fileName ||
        scene == TranslationScene.playlistTrack) {
      return '请将以下文本翻译为$targetName，并且严格遵循所有约束要求。\n\n'
          '【源文】\n$trimmed\n\n'
          '【约束要求】\n1. 【注意】${scene.promptHint}\n\n'
          '只输出译文，不要有任何额外说明。';
    }
    return '请将以下文本翻译为$targetName，直接输出翻译结果，不要进行任何解释。\n\n$trimmed';
  }

  /// 构造批量（歌词 / 字幕）提示词：输入输出均为 JSON 字符串数组。
  static String buildBatchPrompt(
    List<String> lines, {
    required TranslationLanguage target,
  }) {
    return '将下方 JSON 字符串数组中的每一项翻译为${target.chineseName}：\n'
        '1. 只输出一个 JSON 字符串数组，元素数量与顺序必须与输入完全一致；\n'
        '2. 每个元素只放译文，不要解释、不要使用 Markdown 代码块；\n'
        '3. 空字符串返回空字符串，原文已是目标语言时原样返回。\n\n'
        '${jsonEncode(lines)}';
  }

  /// 构造图片翻译提示词（官方 `call_api.py --image` 模板 + 只翻译文字的严格约束）。
  ///
  /// 实测：若不限制「只输出文字译文」，视觉模型会对插画输出画面描述，
  /// 甚至对成人向插画直接拒答；加上逐行/不要描述/无文字标记后，
  /// 纯文字截图只返回译文，无文字图片稳定返回 [noTextSentinel]。
  static String buildImagePrompt({required TranslationLanguage target}) =>
      '请识别图片中的所有文字并翻译为${target.chineseName}。\n'
      '要求：\n'
      '1. 只输出文字译文，按原文阅读顺序逐行输出，不要描述画面、不要解释；\n'
      '2. 保留数字、符号与专有名词的常见译法；\n'
      '3. 相同或相似的内容只输出一次，不要重复；\n'
      '4. 如果图片中没有可识别的文字，只输出：$noTextSentinel。';

  /// 图片中没有可识别文字时，模型约定输出的标记。
  static const String noTextSentinel = 'NO_TEXT';

  /// 模型输出是否为「图片中没有文字」标记。
  static bool isNoTextResult(String raw) {
    final normalized = raw
        .trim()
        .replaceAll(RegExp(r'''[`"'.。！!]'''), '')
        .trim()
        .toUpperCase();
    return normalized == noTextSentinel || normalized == '未检测到文字';
  }

  /// 去掉模型可能输出的思维链（`<think>...</think>`）包裹。
  static String stripThinking(String raw) {
    var text = raw;
    final end = text.indexOf('</think>');
    if (end >= 0) text = text.substring(end + '</think>'.length);
    text = text.replaceFirst(RegExp(r'^\s*<think>'), '');
    return text.trim();
  }

  /// 估算单条文本请求的 max_tokens。
  static int estimateTextMaxTokens(int inputLength) =>
      (inputLength * 3 + 512).clamp(1024, maxOutputTokens);

  /// 估算批量请求的 max_tokens。
  static int estimateBatchMaxTokens(int totalInputLength) =>
      (totalInputLength * 3 + 1024).clamp(1024, maxOutputTokens);

  // ---------------------------------------------------------------------------
  // TranslationApi
  // ---------------------------------------------------------------------------

  @override
  Future<bool> ping() async {
    try {
      final response = await _dio.get<dynamic>(
        modelsEndpoint(baseUrl),
        options: Options(
          headers: _headers,
          responseType: ResponseType.json,
          receiveTimeout: requestTimeout,
          sendTimeout: requestTimeout,
        ),
      );
      final status = response.statusCode ?? 0;
      return status >= 200 && status < 300;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _disposed) return null;
    try {
      final content = await _requestContent(
        <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'content': buildTextPrompt(
              trimmed,
              target: targetLanguage,
              scene: scene,
            ),
          },
        ],
        maxTokens: estimateTextMaxTokens(trimmed.length),
        timeout: requestTimeout,
      );
      if (content == null) return null;
      final cleaned = TranslationClient.cleanTranslation(
        stripThinking(content),
        stripQuotes: scene != TranslationScene.document,
      );
      if (cleaned.isEmpty) return null;
      return cleaned;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<String>> translateLines(List<String> lines) async {
    final result = List<String>.from(lines);
    if (_disposed) return result;
    final indices = <int>[];
    final texts = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      indices.add(i);
      texts.add(trimmed);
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

  /// 批量翻译一组歌词行；JSON 解析失败逐行兜底，仍失败保留原文。
  Future<List<String>> _translateBatch(List<String> batch) async {
    if (batch.isEmpty) return const <String>[];
    final totalLength = batch.fold<int>(0, (sum, line) => sum + line.length);
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final content = await _requestContent(
          <Map<String, dynamic>>[
            <String, dynamic>{
              'role': 'user',
              'content': buildBatchPrompt(batch, target: targetLanguage),
            },
          ],
          maxTokens: estimateBatchMaxTokens(totalLength),
          timeout: requestTimeout,
        );
        if (content == null) continue;
        final parsed = TranslationClient.parseJsonStringArray(
          stripThinking(content),
        );
        if (parsed == null || parsed.length != batch.length) continue;
        final cleaned = <String>[];
        for (var i = 0; i < batch.length; i++) {
          final value = TranslationClient.cleanTranslation(parsed[i]);
          cleaned.add(value.isEmpty ? batch[i] : value);
        }
        return cleaned;
      } catch (_) {
        // 解析失败 / 网络失败：重试一次后逐行兜底。
      }
    }
    final perLine = <String>[];
    for (final line in batch) {
      final single = await translateText(line, scene: TranslationScene.lyrics);
      final value = (single ?? '').trim();
      perLine.add(value.isEmpty ? line : value);
    }
    return perLine;
  }

  // ---------------------------------------------------------------------------
  // ImageTranslationApi
  // ---------------------------------------------------------------------------

  @override
  Future<String?> translateImage(TranslationImage image) async {
    if (_disposed || image.bytes.isEmpty) return null;
    try {
      final content = await _requestContent(
        <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'content': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'text',
                'text': buildImagePrompt(target: targetLanguage),
              },
              <String, dynamic>{
                'type': 'image_url',
                'image_url': <String, dynamic>{'url': image.dataUrl},
              },
            ],
          },
        ],
        maxTokens: 2048,
        timeout: imageTimeout,
      );
      if (content == null) return null;
      final cleaned = stripThinking(content).trim();
      return cleaned.isEmpty ? null : cleaned;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // HTTP
  // ---------------------------------------------------------------------------

  Map<String, String> get _headers => <String, String>{
    'User-Agent': userAgent,
    'Accept': 'application/json',
  };

  /// 发起一次 chat completions 请求并提取文本；失败 / 拒答返回 null。
  Future<String?> _requestContent(
    List<Map<String, dynamic>> messages, {
    required int maxTokens,
    required Duration timeout,
  }) async {
    final body = <String, dynamic>{
      'model': modelSize.id,
      'messages': messages,
      // 官方默认贪心解码；关闭思考，避免思维链替代译文。
      'temperature': 0.0,
      'max_tokens': maxTokens,
      'stream': false,
      'chat_template_kwargs': <String, dynamic>{'enable_thinking': false},
    };
    final response = await _post(body, timeout);
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) return null;
    dynamic data = response.data;
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.isEmpty) return null;
      try {
        data = jsonDecode(trimmed);
      } catch (_) {
        return null;
      }
    }
    final finish = TranslationClient.finishReason(data);
    if (finish == 'content_filter' || finish == 'length') return null;
    return TranslationClient.messageContent(data);
  }

  /// POST chat/completions；超时、429 与 5xx 自动重试 1 次。
  Future<Response<dynamic>> _post(
    Map<String, dynamic> body,
    Duration timeout,
  ) async {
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
            receiveTimeout: timeout,
            sendTimeout: timeout,
          ),
        );
        final status = response.statusCode ?? 0;
        if ((status >= 500 || status == 429) && attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          continue;
        }
        return response;
      } on DioException catch (error) {
        lastError = error;
        if (_isRetryableDio(error) && attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          continue;
        }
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
        final status = error.response?.statusCode ?? 0;
        return status >= 500 || status == 429;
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
    return '网络请求失败';
  }

  static String _normalizeBase(String input) {
    var value = input.trim();
    if (value.isEmpty) return defaultBaseUrl;
    if (!value.contains('://')) value = 'https://$value';
    value = _stripTrailingSlashes(value);
    const completionsSuffix = '/chat/completions';
    if (value.toLowerCase().endsWith(completionsSuffix)) {
      value = _stripTrailingSlashes(
        value.substring(0, value.length - completionsSuffix.length),
      );
    }
    return value.isEmpty ? defaultBaseUrl : value;
  }

  static String _stripTrailingSlashes(String value) {
    var result = value;
    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  static Dio _createDio(Duration timeout) => Dio(
    BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
      responseType: ResponseType.json,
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
