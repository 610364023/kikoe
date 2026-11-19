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
        TranslationException,
        WholeSegmentTranslationApi;
import 'translation_image.dart';
import 'translation_language_detector.dart';
import 'translation_models.dart';

/// Index-Nailong 长文档模型支持的固定翻译方向。
///
/// 只有中文 / 英文 / 日文之间的四个方向有官方模板；其它语言（如韩文）或
/// 已是目标语言的文本返回 null，调用方回退通用 `Index-Translate-*` 模型。
enum NailongDirection {
  jaZh('ja-zh'),
  enZh('en-zh'),
  zhEn('zh-en'),
  zhJa('zh-ja');

  const NailongDirection(this.id);

  /// 官方方向标识（与 `inference/llm/prompts/nailong_<id>.txt` 对应）。
  final String id;
}

/// 哔哩哔哩 Index-Translate 免费公开接口客户端。
///
/// 官方文档（`https://github.com/bilibili/Index-Translate`）：
/// - Base URL：`https://index-translate.bilibili.com/v1`，OpenAI Chat Completions 兼容；
/// - **免费、无需鉴权**，不需要 `Authorization` 头；
/// - 请求必须带 `User-Agent: Index-Translate-Client/1.0`（网关 WAF 要求）；
/// - 短文本模型可选 `Index-Translate-2B / -9B / -35B-A3B`（三档尺寸）；
/// - 台本正文（[TranslationScene.document]）在方向受支持时改用
///   `Index-Nailong-2B` 长文档模型（262144 token 上下文，整篇一次译完），
///   提示词为官方固定方向模板，且**不传 `max_tokens`**（由服务端按剩余上下文
///   生成，不截断原文或译文）；
/// - 必须带 `chat_template_kwargs: {"enable_thinking": false}`，否则模型可能输出
///   思维链而不是译文；`temperature` 固定 0.0；
/// - 图片翻译使用 OpenAI 多模态 `image_url`（base64 data URL）格式，无外部 OCR。
///
/// 提示词按官方脚本构造（单条 user 消息，无 system 角色）：
/// - 文本：`请将以下文本翻译为<目标语言>，直接输出翻译结果，不要进行任何解释。`
/// - 批量：把 JSON 字符串数组整体交给模型，要求返回等长 JSON 数组；
/// - 图片：`请将图片中的文本翻译为<目标语言>，直接输出翻译结果，不要进行任何解释。`
/// - 长文档：`inference/llm/prompts/nailong_*.txt` 的四个固定方向模板。
///
/// 失败策略与其他渠道一致：任何异常 / 非 2xx / 解析失败都回退原文，不向 UI 抛错。
class BilibiliTranslationClient
    implements TranslationApi, ImageTranslationApi, WholeSegmentTranslationApi {
  BilibiliTranslationClient({
    String baseUrl = defaultBaseUrl,
    this.modelSize = BilibiliModelSize.defaultSize,
    this.targetLanguage = TranslationLanguage.zhCN,
    Dio? dio,
    this.requestTimeout = defaultTimeout,
    this.imageTimeout = defaultImageTimeout,
    this.documentTimeout = defaultDocumentTimeout,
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

  /// 长文档（Index-Nailong）请求超时：整篇一次生成，远慢于短文本请求。
  static const Duration defaultDocumentTimeout = Duration(minutes: 10);

  /// 每批最多翻译条数（与其它渠道一致）。
  static const int defaultBatchSize = 20;

  /// 模型输出 token 上限（公开接口翻译模型上限 4096）。
  static const int maxOutputTokens = 4096;

  /// 长文档模型标识：`Index-Nailong-2B`。
  ///
  /// 官方长文档页固定使用该模型（2B、262144 token 上下文），一次性译完整篇
  /// 小说 / 台本；不随设置里的短文本模型尺寸变化。
  static const String nailongModelId = 'Index-Nailong-2B';

  /// 长文档模型上下文窗口（262144 token）。
  static const int nailongContextTokens = 262144;

  final String baseUrl;
  final BilibiliModelSize modelSize;
  final TranslationLanguage targetLanguage;
  final Duration requestTimeout;
  final Duration imageTimeout;
  final Duration documentTimeout;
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

  /// 构造「整段字幕」提示词：所有行属于同一段音频 / 字幕，要求整段上下文
  /// 保持人名 / 称谓 / 术语一致，并原样返回等长 JSON 数组。
  ///
  /// 与 [buildBatchPrompt] 的区别：明确告知模型这些行不是互不相关的独立句子，
  /// 而是一段连续对话，不得合并 / 拆分 / 省略行，以保证译名统一。
  /// 提示词末尾直接附 `jsonEncode(lines)`，便于模型逐项对齐。
  static String buildWholeSegmentPrompt(
    List<String> lines, {
    required TranslationLanguage target,
  }) {
    return '以下 JSON 字符串数组中的每一行都属于同一段音频 / 字幕，来自一段连续的对话。\n'
        '请把每一项翻译为${target.chineseName}，并在整段范围内保持人名、称谓和术语一致。\n'
        '严格要求：\n'
        '1. 所有行属于同一段连续字幕，人名、称谓、术语必须前后一致，不要各行自行改译；\n'
        '2. 只输出一个 JSON 字符串数组，元素数量与顺序必须与输入完全一致；\n'
        '3. 每个元素只放对应那一行的译文，不要解释、不要使用 Markdown 代码块；\n'
        '4. 不要合并、拆分或省略任何一行；空字符串返回空字符串，原文已是目标语言时原样返回；\n'
        '5. 完整翻译所有内容，不要遗漏、概括或添加内容。\n'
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

  // ---------------------------------------------------------------------------
  // 长文档（Index-Nailong-2B）固定方向提示词
  // ---------------------------------------------------------------------------

  /// 官方长文档方向模板（`inference/llm/prompts/nailong_<direction>.txt`，逐字保留）。
  ///
  /// 模板末尾的「（在这里放入需要翻译的完整…原文）」标记行由
  /// [buildNailongPrompt] 替换为完整源文，`【源文】` 标题保留。
  static const Map<NailongDirection, String> nailongTemplates =
      <NailongDirection, String>{
        NailongDirection.jaZh:
            '请将以下日文小说翻译成中文，并且严格遵循所有约束要求。\n\n'
            '这是一段长篇连续文本，请完整处理全部内容，并在全文范围内保持译名和表达一致。\n\n'
            '【约束要求】\n\n'
            '1. 完整翻译所有内容，不要遗漏、概括、合并或添加内容。\n'
            '2. 保持人名、地名、称谓和术语在全文中一致。\n'
            '3. 保持原文的章节、段落和内容顺序。\n\n'
            '只输出译文，不要有任何额外说明。\n\n'
            '【源文】\n\n'
            '（在这里放入需要翻译的完整日文原文）',
        NailongDirection.enZh:
            '请将以下英文小说翻译成中文，并且严格遵循所有约束要求。\n\n'
            '这是一段长篇连续文本，请完整处理全部内容，并在全文范围内保持译名和表达一致。\n\n'
            '【约束要求】\n\n'
            '1. 完整翻译所有内容，不要遗漏、概括、合并或添加内容。\n'
            '2. 保持人名、地名、称谓和术语在全文中一致。\n'
            '3. 保持原文的章节、段落和内容顺序。\n\n'
            '只输出译文，不要有任何额外说明。\n\n'
            '【源文】\n\n'
            '（在这里放入需要翻译的完整英文原文）',
        NailongDirection.zhEn:
            '请将以下中文小说翻译成英语，并且严格遵循所有约束要求。\n\n'
            '这是一段长篇连续文本，请完整处理全部内容，并在全文范围内保持译名和表达一致。\n\n'
            '【约束要求】\n\n'
            '1. 完整翻译所有内容，不要遗漏、概括、合并或添加内容。\n'
            '2. 保持人名、地名、称谓和术语在全文中一致。\n'
            '3. 保持原文的章节、段落和内容顺序。\n\n'
            '只输出译文，不要有任何额外说明。\n\n'
            '【源文】\n\n'
            '（在这里放入需要翻译的完整中文原文）',
        NailongDirection.zhJa:
            '请将以下中文小说翻译成日语，并且严格遵循所有约束要求。\n\n'
            '这是一段长篇连续文本，请完整处理全部内容，并在全文范围内保持译名和表达一致。\n\n'
            '【约束要求】\n\n'
            '1. 完整翻译所有内容，不要遗漏、概括、合并或添加内容。\n'
            '2. 保持人名、地名、称谓和术语在全文中一致。\n'
            '3. 保持原文的章节、段落和内容顺序。\n\n'
            '只输出译文，不要有任何额外说明。\n\n'
            '【源文】\n\n'
            '（在这里放入需要翻译的完整中文原文）',
      };

  /// 各方向模板末尾的标记行，构造请求时替换为完整源文。
  static const Map<NailongDirection, String> _nailongMarkers =
      <NailongDirection, String>{
        NailongDirection.jaZh: '（在这里放入需要翻译的完整日文原文）',
        NailongDirection.enZh: '（在这里放入需要翻译的完整英文原文）',
        NailongDirection.zhEn: '（在这里放入需要翻译的完整中文原文）',
        NailongDirection.zhJa: '（在这里放入需要翻译的完整中文原文）',
      };

  /// 构造长文档提示词：官方固定方向模板，标记行替换为完整源文。
  static String buildNailongPrompt(
    String text, {
    required NailongDirection direction,
  }) {
    final template = nailongTemplates[direction]!;
    final marker = _nailongMarkers[direction]!;
    return template.replaceFirst(marker, text.trim());
  }

  /// 按文档正文与目标语言选择 Nailong 固定方向。
  ///
  /// 源语言完全本地判断（假名 → 日文，汉字 → 中文，ASCII 占比高 → 英文）：
  /// - 目标中文：日文 → `ja-zh`，英文 → `en-zh`；
  /// - 目标英文：中文 → `zh-en`；
  /// - 目标日文：中文 → `zh-ja`。
  ///
  /// 不支持的方向（如韩文 → 中文、原文已是目标语言）返回 null，
  /// 调用方回退通用模型与通用提示词。
  static NailongDirection? detectDocumentDirection(
    String text, {
    required TranslationLanguage target,
  }) {
    final value = text.trim();
    if (value.isEmpty) return null;
    final japanese = TranslationLanguageDetector.looksJapanese(value);
    final chinese = TranslationLanguageDetector.looksChinese(value);
    final english = TranslationLanguageDetector.looksEnglish(value);
    switch (target) {
      case TranslationLanguage.zhCN:
      case TranslationLanguage.zhTW:
        if (japanese) return NailongDirection.jaZh;
        if (english && !chinese) return NailongDirection.enZh;
        return null;
      case TranslationLanguage.en:
        return chinese && !japanese ? NailongDirection.zhEn : null;
      case TranslationLanguage.ja:
        return chinese && !japanese ? NailongDirection.zhJa : null;
    }
  }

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
    // 台本正文：方向受支持时走 Index-Nailong-2B 长文档模型（整篇一次请求）。
    final direction = scene == TranslationScene.document
        ? detectDocumentDirection(trimmed, target: targetLanguage)
        : null;
    if (direction != null) return _translateNailong(trimmed, direction);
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

  /// 长文档整篇翻译：官方固定方向模板 + 不传 `max_tokens`。
  ///
  /// Nailong 按剩余上下文生成整篇译文，因此既不截断输入也不限制输出；
  /// 失败（网络 / 非 2xx / 拒答）返回 null，由调用方回退原文。
  Future<String?> _translateNailong(
    String text,
    NailongDirection direction,
  ) async {
    try {
      final content = await _requestContent(
        <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'content': buildNailongPrompt(text, direction: direction),
          },
        ],
        model: nailongModelId,
        maxTokens: null,
        timeout: documentTimeout,
      );
      if (content == null) return null;
      final cleaned = TranslationClient.cleanTranslation(
        stripThinking(content),
        stripQuotes: false,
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

  /// 整段字幕翻译（ASR 字幕使用）：所有行**一次性**交给模型，不分批。
  ///
  /// 策略（优先保证人名 / 称谓一致）：
  /// 1. 空行保留原位、不参与请求；全部为空时直接返回副本；
  /// 2. 用整段文本本地判断 Nailong 固定方向：支持则用 `Index-Nailong-2B`
  ///    长文档模型 + 长超时（不传 `max_tokens`）请求一次，要求返回等长 JSON 数组；
  /// 3. Nailong 方向不支持 / 请求失败 / JSON 解析失败时，回退为**一次**
  ///    通用 `Index-Translate-*` 整段批量请求（同样不分 20 行批）；
  /// 4. 通用整段请求仍失败时沿用现有逐行兜底，失败项回退原文。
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

    List<String> translated;
    final direction = detectDocumentDirection(
      texts.join('\n'),
      target: targetLanguage,
    );
    final nailong = direction == null
        ? null
        : await _translateNailongLines(texts);
    translated = nailong ?? await _translateWholeGeneric(texts);
    for (var i = 0; i < texts.length; i++) {
      result[indices[i]] = i < translated.length ? translated[i] : texts[i];
    }
    return result;
  }

  /// 用 `Index-Nailong-2B` 整段翻译字幕行；任何失败 / 解析失败返回 null，
  /// 由调用方回退通用整段请求。
  Future<List<String>?> _translateNailongLines(List<String> texts) async {
    try {
      final content = await _requestContent(
        <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'content': buildWholeSegmentPrompt(texts, target: targetLanguage),
          },
        ],
        model: nailongModelId,
        // 长文档模型按剩余上下文整段生成，不限制 max_tokens 避免截断译文。
        maxTokens: null,
        timeout: documentTimeout,
      );
      if (content == null) return null;
      final parsed = TranslationClient.parseJsonStringArray(
        stripThinking(content),
      );
      if (parsed == null || parsed.length != texts.length) return null;
      final cleaned = <String>[];
      for (var i = 0; i < texts.length; i++) {
        final value = TranslationClient.cleanTranslation(parsed[i]);
        cleaned.add(value.isEmpty ? texts[i] : value);
      }
      return cleaned;
    } catch (_) {
      return null;
    }
  }

  /// 通用 `Index-Translate-*` 整段翻译：所有行一次请求（不分批），
  /// JSON 解析失败重试一次后逐行兜底。
  Future<List<String>> _translateWholeGeneric(List<String> batch) async {
    if (batch.isEmpty) return const <String>[];
    final totalLength = batch.fold<int>(0, (sum, line) => sum + line.length);
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final content = await _requestContent(
          <Map<String, dynamic>>[
            <String, dynamic>{
              'role': 'user',
              'content': buildWholeSegmentPrompt(batch, target: targetLanguage),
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
    return _translatePerLine(batch);
  }

  /// 逐行翻译兜底：仍失败的保留原文。
  Future<List<String>> _translatePerLine(List<String> batch) async {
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
    return _translatePerLine(batch);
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
  ///
  /// [model] 为空时使用设置里的短文本模型 [modelSize]；[maxTokens] 为 null
  /// 时请求体不包含 `max_tokens`（长文档 Nailong 场景，由服务端按剩余上下文
  /// 生成整篇译文）。
  Future<String?> _requestContent(
    List<Map<String, dynamic>> messages, {
    String? model,
    required int? maxTokens,
    required Duration timeout,
  }) async {
    final body = <String, dynamic>{
      'model': model ?? modelSize.id,
      'messages': messages,
      // 官方默认贪心解码；关闭思考，避免思维链替代译文。
      'temperature': 0.0,
      if (maxTokens != null) 'max_tokens': maxTokens,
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
