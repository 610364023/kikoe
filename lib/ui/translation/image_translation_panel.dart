import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/api/api_exception.dart';
import '../../services/translation/translation_bilibili_client.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_image.dart';
import '../../services/translation/translation_models.dart';
import 'translation_scope.dart';

/// 图片预处理（缩放 / 压缩）；测试可注入假实现避免真实图片解码。
typedef ImagePrepare = Future<TranslationImage> Function(Uint8List bytes);

enum _Phase { loading, ready, error }

/// 图片翻译面板：与图片预览**并列**显示（非弹窗）。
///
/// 由图集页嵌入：竖屏时位于图片下方、横屏时位于图片右侧，图片仍可缩放 / 拖动 /
/// 翻页，译文区域可独立滚动，两者可同时浏览。支持切换 2B / 9B / 35B-A3B
/// 模型尺寸（切换后立即重新翻译）与一键复制。
class ImageTranslationPanel extends StatefulWidget {
  const ImageTranslationPanel({
    super.key,
    required this.loadImage,
    this.prepareImage = TranslationImage.prepare,
    this.onClose,
  });

  /// 读取当前图片字节（可抛错，面板会展示友好提示）。
  final Future<Uint8List> Function() loadImage;

  /// 图片预处理（默认缩放 / 压缩，测试可注入假实现）。
  final ImagePrepare prepareImage;

  /// 收起面板（保留图片预览）；为 null 时不显示收起按钮。
  final VoidCallback? onClose;

  @override
  State<ImageTranslationPanel> createState() => _ImageTranslationPanelState();
}

class _ImageTranslationPanelState extends State<ImageTranslationPanel> {
  _Phase _phase = _Phase.loading;
  String _phaseText = '读取图片…';
  String? _result;
  String? _error;
  bool _noText = false;
  bool _copied = false;
  Timer? _copyTimer;
  int _runToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _copyTimer?.cancel();
    super.dispose();
  }

  Future<void> _run({bool refresh = false}) async {
    final token = ++_runToken;
    setState(() {
      _phase = _Phase.loading;
      _phaseText = '读取图片…';
      _result = null;
      _error = null;
      _noText = false;
    });
    try {
      final bytes = await widget.loadImage();
      if (!mounted || token != _runToken) return;
      setState(() => _phaseText = '处理图片…');
      final image = await widget.prepareImage(bytes);
      if (!mounted || token != _runToken) return;
      final controller = maybeTranslationController(context, listen: false);
      if (controller == null) {
        _fail('图片翻译不可用：未初始化翻译服务');
        return;
      }
      await controller.initialize();
      if (!mounted || token != _runToken) return;
      if (!controller.isSceneAvailable(TranslationScene.image)) {
        _fail('图片翻译不可用：请在「设置 → 翻译」启用「图片翻译」场景');
        return;
      }
      setState(() => _phaseText = '翻译中…');
      final translated = await controller.translateImage(
        image,
        forceRefresh: refresh,
      );
      if (!mounted || token != _runToken) return;
      final value = translated?.trim() ?? '';
      if (value.isEmpty) {
        _fail('翻译失败：服务暂不可用，请稍后重试');
        return;
      }
      setState(() {
        _phase = _Phase.ready;
        _result = value;
        _noText = BilibiliTranslationClient.isNoTextResult(value);
      });
    } catch (error) {
      if (!mounted || token != _runToken) return;
      _fail(_friendlyError(error));
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.error;
      _error = message;
    });
  }

  String _friendlyError(Object error) {
    if (error is FormatException) {
      final message = error.message.trim();
      return message.isEmpty ? '图片格式不支持' : message;
    }
    if (error is ApiException) return error.friendlyMessage;
    return '图片读取失败：$error';
  }

  Future<void> _copy() async {
    final text = _result;
    if (text == null || text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _copyTimer?.cancel();
    setState(() => _copied = true);
    _copyTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  void _switchModel(BilibiliModelSize size, TranslationController controller) {
    if (controller.bilibiliModel == size) return;
    controller.setBilibiliModel(size);
    unawaited(_run(refresh: true));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final controller = maybeTranslationController(context);
    final model = controller?.bilibiliModel ?? BilibiliModelSize.defaultSize;
    final language = controller?.targetLanguage ?? TranslationLanguage.zhCN;
    final busy = _phase == _Phase.loading;

    return Material(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.translate_rounded, size: 20, color: scheme.primary),
                const SizedBox(width: 6),
                Text('图片翻译', style: theme.textTheme.titleSmall),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '译为${language.label}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.onClose != null)
                  IconButton(
                    key: const Key('image-translation-close'),
                    tooltip: '收起翻译',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  ),
              ],
            ),
            Text(
              '哔哩哔哩 Index-Translate · 免费无需 Key · 可选模型尺寸',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final size in BilibiliModelSize.values)
                  ChoiceChip(
                    key: Key('image-translation-model-${size.name}'),
                    label: Text('${size.label} ${size.tag}'),
                    selected: model == size,
                    visualDensity: VisualDensity.compact,
                    onSelected: controller == null || busy
                        ? null
                        : (_) => _switchModel(size, controller),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildBody(theme, scheme)),
            const SizedBox(height: 6),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _phase == _Phase.ready && !_noText ? _copy : null,
                  icon: Icon(
                    _copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 18,
                  ),
                  label: Text(_copied ? '已复制' : '复制'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => _run(refresh: true),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('重新翻译'),
                ),
                const Spacer(),
                if (busy)
                  Text(
                    _phaseText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme scheme) {
    switch (_phase) {
      case _Phase.loading:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              const SizedBox(height: 12),
              Text(
                _phaseText,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      case _Phase.error:
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _error ?? '图片翻译失败',
                key: const Key('image-translation-error'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.error,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '提示：图片翻译依赖网络；首次使用或切换模型后需要等待接口返回。'
                '可在「设置 → 翻译」中调整目标语言与模型尺寸。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      case _Phase.ready:
        if (_noText) {
          return SingleChildScrollView(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.text_snippet_outlined,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '图片中没有检测到可翻译的文字。',
                    key: const Key('image-translation-no-text'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return SingleChildScrollView(
          child: SelectableText(
            _result ?? '',
            key: const Key('image-translation-result'),
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
          ),
        );
    }
  }
}
