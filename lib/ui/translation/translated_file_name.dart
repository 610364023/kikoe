import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_language_detector.dart';
import '../../services/translation/translation_models.dart';
import 'translation_scope.dart';

/// 文件名：**原文（含扩展名）为主标题**，译文（不含扩展名）在下方小灰字。
///
/// - 只翻译 [TranslationScene.fileName] 场景；
/// - 译文已是目标语言 / 未启用 / 翻译失败时不显示第二行；
/// - 返回的译文会去掉扩展名（如 `.mp3`）；
/// - 默认完整显示、不截断（原文与译文都允许换行；仅当调用方显式传
///   [maxLines] 时才限制原文行数）。
class TranslatedFileName extends StatefulWidget {
  const TranslatedFileName({
    super.key,
    required this.name,
    this.style,
    this.maxLines,
    this.secondaryStyle,
  });

  /// 原始文件名（含扩展名）。
  final String name;

  /// 原文样式。
  final TextStyle? style;

  /// 原文最大行数；默认 null（完整换行显示，不省略）。
  final int? maxLines;

  /// 译文样式（默认由主题派生的小灰字）。
  final TextStyle? secondaryStyle;

  @override
  State<TranslatedFileName> createState() => _TranslatedFileNameState();
}

class _TranslatedFileNameState extends State<TranslatedFileName> {
  String? _translated;
  bool _requested = false;
  Timer? _retryTimer;

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  void _schedule(TranslationController controller) {
    if (_requested) return;
    _requested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final value = await controller.translate(
          widget.name,
          TranslationScene.fileName,
        );
        if (!mounted) return;
        final trimmed = value?.trim();
        if (trimmed != null && trimmed.isNotEmpty && trimmed != widget.name) {
          setState(() => _translated = _stripExtension(trimmed));
        }
      } catch (_) {
        // 失败忽略：只显示原文。
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = maybeTranslationController(context);
    var translated = _translated;
    if (controller != null &&
        controller.isSceneAvailable(TranslationScene.fileName)) {
      final alreadyTarget = TranslationLanguageDetector.isTargetLanguage(
        widget.name,
        controller.targetLanguage,
      );
      if (!alreadyTarget) {
        translated ??= controller
            .cached(widget.name, TranslationScene.fileName)
            ?.trim();
        if (translated != null && translated.isNotEmpty) {
          translated = _stripExtension(translated);
        }
        if ((translated == null || translated.isEmpty) && !_requested) {
          _schedule(controller);
        }
      } else {
        translated = null;
      }
    }
    final secondary =
        widget.secondaryStyle ??
        theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontSize: 11,
          height: 1.3,
        );
    // 未指定 maxLines 时完整换行显示，不画省略号。
    final originalOverflow = widget.maxLines == null
        ? TextOverflow.visible
        : TextOverflow.ellipsis;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.name,
          maxLines: widget.maxLines,
          softWrap: true,
          overflow: originalOverflow,
          style: widget.style,
        ),
        if (translated != null && translated.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            translated,
            softWrap: true,
            overflow: TextOverflow.visible,
            style: secondary,
          ),
        ],
      ],
    );
  }

  /// 去掉译文末尾的扩展名（如 `.mp3` / `.wav` / `.m4a`）。
  static String _stripExtension(String value) {
    final trimmed = value.trim();
    final match = RegExp(r'\.[A-Za-z0-9]{1,6}$').firstMatch(trimmed);
    if (match == null) return trimmed;
    final result = trimmed.substring(0, match.start).trim();
    return result.isEmpty ? trimmed : result;
  }
}
