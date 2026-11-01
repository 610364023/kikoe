import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_language_detector.dart';
import '../../services/translation/translation_models.dart';
import 'translation_scope.dart';

/// 自动翻译文本组件。
///
/// 使用方式（作品标题 / 曲目文件名 / 歌词行等）：
/// ```dart
/// AutoTranslatedText(
///   text: work.title,
///   scene: TranslationScene.title,
///   style: Theme.of(context).textTheme.titleMedium,
///   maxLines: 2,
/// );
/// ```
///
/// 行为：
/// - `context.watch` [TranslationController]：启用且已配置时异步翻译；
/// - 防抖 200ms、同文本去重（同一文本只发一次请求）、缓存命中同步显示；
/// - 有译文显示译文（[showOriginal] 为 true 时原文 + 译文双行），否则显示原文；
/// - 任何异常 / 模型拒答都回退原文，绝不抛错；
/// - Provider 未接入时（[maybeTranslationController] 返回 null）只显示原文。
class AutoTranslatedText extends StatefulWidget {
  const AutoTranslatedText({
    super.key,
    required this.text,
    required this.scene,
    this.style,
    this.textAlign,
    this.maxLines,
    this.showOriginal = false,
    this.originalStyle,
    this.overflow = TextOverflow.ellipsis,
    this.retryCooldown = const Duration(seconds: 30),
  });

  /// 原文。
  final String text;

  /// 翻译场景（决定提示词、缓存隔离与场景开关）。
  final TranslationScene scene;

  /// 译文样式（不传则继承外层 DefaultTextStyle）。
  final TextStyle? style;

  /// 对齐方式。
  final TextAlign? textAlign;

  /// 最大行数（同时应用于译文与原文）。
  final int? maxLines;

  /// 是否同时显示原文（原文在上、译文在下）。
  final bool showOriginal;

  /// [showOriginal] 为 true 时原文的样式（默认使用弱化色）。
  final TextStyle? originalStyle;

  /// 溢出策略。
  final TextOverflow overflow;

  /// 翻译失败后的重试冷却时间，避免频繁请求。
  final Duration retryCooldown;

  @override
  State<AutoTranslatedText> createState() => _AutoTranslatedTextState();
}

class _AutoTranslatedTextState extends State<AutoTranslatedText> {
  String? _translated;
  String? _resolvedKey;

  String? _scheduledKey;
  Timer? _debounce;
  DateTime? _lastAttempt;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// 当前文本 + 配置的签名：文本 / 场景 / 语言 / 模型变化时重新翻译。
  String _signature(TranslationController controller) =>
      '${widget.scene.value}|${controller.targetLanguage.code}|'
      '${controller.model}|${controller.baseUrl}|${widget.text}';

  void _schedule(TranslationController controller, String signature) {
    if (_scheduledKey == signature) return;
    final last = _lastAttempt;
    if (last != null &&
        DateTime.now().difference(last) < widget.retryCooldown) {
      return;
    }
    _scheduledKey = signature;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      unawaited(_resolve(controller, signature));
    });
  }

  Future<void> _resolve(
    TranslationController controller,
    String signature,
  ) async {
    if (!mounted) return;
    _lastAttempt = DateTime.now();
    String? value;
    try {
      value = await controller.translate(widget.text, widget.scene);
    } catch (_) {
      value = null;
    }
    if (!mounted) return;
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      // 失败：允许后续 rebuild 在冷却后重试。
      if (_scheduledKey == signature) _scheduledKey = null;
      return;
    }
    setState(() {
      _translated = trimmed;
      _resolvedKey = signature;
    });
  }

  /// 未指定 [AutoTranslatedText.maxLines] 时使用可见溢出：长标题完整换行、
  /// 不加省略号（Flutter 在 overflow=ellipsis 且 maxLines=null 时仍可能
  /// 在宽度不足时画省略号）。指定了 maxLines 时保留调用方的溢出策略。
  TextOverflow get _effectiveOverflow =>
      widget.maxLines == null ? TextOverflow.visible : widget.overflow;

  @override
  Widget build(BuildContext context) {
    final controller = maybeTranslationController(context);

    final text = widget.text;
    // 已经是目标语言的文本不翻译（本地检测，不发起请求），直接显示原文。
    final alreadyTarget =
        controller != null &&
        TranslationLanguageDetector.isTargetLanguage(
          text,
          controller.targetLanguage,
        );
    final active =
        controller != null &&
        !alreadyTarget &&
        controller.isSceneAvailable(widget.scene) &&
        text.trim().isNotEmpty;

    String? translated;
    if (active) {
      final signature = _signature(controller);
      final cached = controller.cached(text, widget.scene);
      if (cached != null && cached.trim().isNotEmpty) {
        translated = cached.trim();
      } else if (_resolvedKey == signature && _translated != null) {
        translated = _translated;
      } else {
        _schedule(controller, signature);
      }
    }

    final effective = (translated ?? '').trim();
    final hasTranslation = effective.isNotEmpty && effective != text;
    if (!hasTranslation) {
      return Text(
        text,
        style: widget.style,
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        softWrap: true,
        overflow: _effectiveOverflow,
      );
    }
    if (!widget.showOriginal) {
      return Text(
        effective,
        style: widget.style,
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        softWrap: true,
        overflow: _effectiveOverflow,
      );
    }

    final theme = Theme.of(context);
    final originalStyle =
        widget.originalStyle ??
        widget.style?.copyWith(color: theme.colorScheme.onSurfaceVariant) ??
        theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
    final alignment = switch (widget.textAlign) {
      TextAlign.center => CrossAxisAlignment.center,
      TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.start,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment,
      children: [
        Text(
          text,
          style: originalStyle,
          textAlign: widget.textAlign,
          maxLines: widget.maxLines,
          softWrap: true,
          overflow: _effectiveOverflow,
        ),
        const SizedBox(height: 2),
        Text(
          effective,
          style: widget.style,
          textAlign: widget.textAlign,
          maxLines: widget.maxLines,
          softWrap: true,
          overflow: _effectiveOverflow,
        ),
      ],
    );
  }
}



