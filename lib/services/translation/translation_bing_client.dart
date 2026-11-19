import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'translation_client.dart'
    show TranslationApi, WholeSegmentTranslationApi;
import 'translation_models.dart';

/// Bing（微软 Edge）免费翻译渠道客户端。
///
/// 已实测端点（无需 API Key、无需登录）：
/// - `POST https://edge.microsoft.com/translate/translatetext?from=&to=<lang>&isEnterpriseClient=false`
/// - `Content-Type: application/json`
/// - 请求体为**裸 JSON 字符串数组**，例如 `["こんにちは","おはよう"]`；
/// - 响应为与输入等长的数组（**只有 1 条时返回单个对象**），
///   每条形如 `{"detectedLanguage":{...},"translations":[{"text":"你好"}]}`；
/// - 语言码：`zh-Hans` / `zh-Hant` / `en` / `ja`；`from` 留空自动检测；
/// - 空数组会返回 400，非法语言码返回 400，因此空行在客户端过滤、语言码固定枚举。
///
/// 失败策略：任何异常 / 非 2xx / 解析失败都回退原文（不抛错、不重试）。
class BingTranslationClient
    implements TranslationApi, WholeSegmentTranslationApi {
  BingTranslationClient({
    String baseUrl = defaultBaseUrl,
    this.targetLanguage = TranslationLanguage.zhCN,
    Dio? dio,
    this.requestTimeout = defaultTimeout,
    int maxBatchLines = defaultBatchSize,
  }) : baseUrl = _normalizeBase(baseUrl),
       _ownsDio = dio == null,
       _dio = dio ?? _createDio(requestTimeout),
       maxBatchLines = maxBatchLines <= 0 ? defaultBatchSize : maxBatchLines;

  /// 默认服务地址（微软 Edge 翻译网关）。
  static const String defaultBaseUrl = 'https://edge.microsoft.com';

  /// 单次请求超时（免费通道，失败直接回退原文）。
  static const Duration defaultTimeout = Duration(seconds: 20);

  /// 每批最多翻译条数（实测 30 条也可用，取 20 与其它渠道一致）。
  static const int defaultBatchSize = 20;

  final String baseUrl;
  final TranslationLanguage targetLanguage;
  final Duration requestTimeout;
  final int maxBatchLines;

  final Dio _dio;
  final bool _ownsDio;
  bool _disposed = false;

  /// 拼接完整请求地址。
  static String endpointFor(String baseUrl, TranslationLanguage language) =>
      '${_normalizeBase(baseUrl)}/translate/translatetext'
      '?from=&to=${language.bingCode}&isEnterpriseClient=false';

  /// 解析响应：兼容「数组」与「单条对象」两种形态。
  ///
  /// 返回与 [expected] 等长的字符串列表；长度不匹配 / 结构异常返回 null。
  static List<String>? parseTranslations(dynamic data, int expected) {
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
    if (payload is Map) {
      payload = <dynamic>[payload];
    }
    if (payload is! List) return null;
    if (payload.length != expected) return null;
    final result = <String>[];
    for (final item in payload) {
      if (item is! Map) return null;
      final translations = item['translations'];
      if (translations is! List || translations.isEmpty) return null;
      final first = translations.first;
      if (first is! Map) return null;
      final text = first['text'];
      if (text is! String) return null;
      result.add(text);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // TranslationApi
  // ---------------------------------------------------------------------------

  @override
  Future<bool> ping() async {
    try {
      final response = await _post(<String>['hello']);
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) return false;
      final parsed = parseTranslations(response.data, 1);
      return parsed != null && parsed.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> translateText(
    String text, {
    required TranslationScene scene,
  }) async {
    // Bing 是纯文本翻译接口，没有提示词，场景仅用于上层缓存隔离。
    final trimmed = text.trim();
    if (trimmed.isEmpty || _disposed) return null;
    final translated = await translateLines(<String>[trimmed]);
    final value = translated.isEmpty ? '' : translated.first.trim();
    if (value.isEmpty || value == trimmed) return null;
    return value;
  }

  @override
  Future<List<String>> translateLines(List<String> lines) async {
    final result = List<String>.from(lines);
    if (_disposed) return result;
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
      try {
        final response = await _post(batch);
        final status = response.statusCode ?? 0;
        if (status < 200 || status >= 300) continue;
        final parsed = parseTranslations(response.data, batch.length);
        if (parsed == null) continue;
        for (var i = 0; i < batch.length; i++) {
          final value = parsed[i].trim();
          if (value.isNotEmpty) {
            result[indices[offset + i]] = value;
          }
        }
      } catch (_) {
        // 整批失败：该批保留原文。
        continue;
      }
    }
    return result;
  }

  /// 整段字幕翻译：所有非空行一次 POST（不分批）；失败 / 解析异常时回退到
  /// 现有 [translateLines]（20 行一批）并返回其原文兜底结果。
  @override
  Future<List<String>> translateWholeLines(List<String> lines) async {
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
    try {
      final response = await _post(texts);
      final status = response.statusCode ?? 0;
      if (status >= 200 && status < 300) {
        final parsed = parseTranslations(response.data, texts.length);
        if (parsed != null) {
          for (var i = 0; i < texts.length; i++) {
            final value = parsed[i].trim();
            if (value.isNotEmpty) result[indices[i]] = value;
          }
          return result;
        }
      }
    } catch (_) {
      // 整段失败：回退现有分批行为。
    }
    return translateLines(lines);
  }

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

  // ---------------------------------------------------------------------------
  // HTTP
  // ---------------------------------------------------------------------------

  Future<Response<dynamic>> _post(List<String> texts) => _dio.post<dynamic>(
    endpointFor(baseUrl, targetLanguage),
    data: jsonEncode(texts),
    options: Options(
      headers: <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        // Edge 翻译网关对 UA 不强制，但带上浏览器 UA 更稳定。
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
      },
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
      receiveTimeout: requestTimeout,
      sendTimeout: requestTimeout,
    ),
  );

  static Dio _createDio(Duration timeout) => Dio(
    BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
      responseType: ResponseType.json,
      validateStatus: (status) => status != null && status < 600,
    ),
  );

  static String _normalizeBase(String input) {
    var value = input.trim();
    if (value.isEmpty) return defaultBaseUrl;
    if (!value.contains('://')) value = 'https://$value';
    final index = value.indexOf('/translate/');
    if (index >= 0) value = value.substring(0, index);
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value.isEmpty ? defaultBaseUrl : value;
  }
}
