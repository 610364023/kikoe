import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_models.dart';
import '../../state/app_settings.dart';
import '../common/marquee_text.dart';
import '../translation/translated_text.dart';
import '../translation/translation_scope.dart';

/// 播放页标题/作品名的「译文优先」文本。
///
/// - 曲目名使用 [TranslationScene.fileName]，作品名使用 [TranslationScene.title]；
/// - 设置 [AppSettings.playerTitleTranslation] 关闭时始终显示原文；
/// - 翻译未就绪 / 未配置 Key / 场景关闭时显示原文，就绪后由
///   [AutoTranslatedText] 的监听自动更新为译文；翻译失败回退原文；
/// - [marquee] 为 true 时用单行横向滚动展示（用于顶栏等固定高度场景）。
class PlayerTranslatedText extends StatefulWidget {
  const PlayerTranslatedText({
    super.key,
    required this.text,
    required this.scene,
    this.style,
    this.textAlign = TextAlign.center,
    this.marquee = false,
  });

  final String text;
  final TranslationScene scene;
  final TextStyle? style;
  final TextAlign textAlign;
  final bool marquee;

  @override
  State<PlayerTranslatedText> createState() => _PlayerTranslatedTextState();
}

class _PlayerTranslatedTextState extends State<PlayerTranslatedText> {
  String? _resolved;
  String? _requestedKey;

  void _scheduleTranslation(TranslationController translation, String key) {
    if (_requestedKey == key) return;
    _requestedKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final value = await translation.translate(widget.text, widget.scene);
        if (!mounted) return;
        final trimmed = value?.trim();
        if (trimmed != null && trimmed.isNotEmpty) {
          setState(() => _resolved = trimmed);
        }
      } catch (_) {
        // 失败回退原文。
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = context.watch<AppSettings>().playerTitleTranslation;
    final translation = maybeTranslationController(context);
    final usable =
        enabled &&
        translation != null &&
        translation.ready &&
        translation.enabled &&
        translation.configured &&
        translation.isSceneEnabled(widget.scene);

    if (!widget.marquee) {
      if (!usable) {
        return Text(
          widget.text,
          style: widget.style,
          textAlign: widget.textAlign,
          overflow: TextOverflow.visible,
          softWrap: true,
        );
      }
      return AutoTranslatedText(
        text: widget.text,
        scene: widget.scene,
        style: widget.style,
        textAlign: widget.textAlign,
        overflow: TextOverflow.visible,
      );
    }

    var display = widget.text;
    if (usable) {
      final key =
          '${widget.scene.value}|${translation.targetLanguage.code}|${widget.text}';
      final cached = translation.cached(widget.text, widget.scene)?.trim();
      final value = (cached == null || cached.isEmpty ? _resolved : cached)
          ?.trim();
      if (value != null && value.isNotEmpty && value != widget.text) {
        display = value;
      } else if ((cached == null || cached.isEmpty) && _requestedKey != key) {
        _scheduleTranslation(translation, key);
      }
    }
    return MarqueeText(
      text: display,
      style: widget.style,
      textAlign: widget.textAlign,
    );
  }
}
