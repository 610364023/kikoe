import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_language_detector.dart';
import '../../services/translation/translation_models.dart';
import '../common/states.dart';
import 'translation_scope.dart';

/// 打开台本 / 长文翻译全屏 Sheet。
///
/// ```dart
/// showDocumentTranslationSheet(
///   context,
///   title: '台本译文',
///   loadText: () => api.fetchText(track.scriptUrl),
/// );
/// ```
///
/// - [loadText] 在打开后异步读取原文（读取失败时展示错误，不抛错）；
/// - [autoTranslate] 为 true 时自动翻译；
/// - **整篇一次请求**：正文不做任何截断，完整交给翻译渠道；哔哩哔哩渠道使用
///   `Index-Nailong-2B` 长文档模型（262144 token 上下文），整本小说 / 台本
///   一次译完；
/// - 本地检测到文本已是目标语言时**不请求**，提示「已是简体中文，无需翻译」；
/// - 未配置渠道、翻译失败或模型拒答时回退原文，并给出提示；
/// - 支持「翻译 / 重新翻译」「显示原文 / 显示译文」「复制」。
Future<void> showDocumentTranslationSheet(
  BuildContext context, {
  required String title,
  required Future<String> Function() loadText,
  bool autoTranslate = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => FractionallySizedBox(
      heightFactor: 0.94,
      child: DocumentTranslationSheet(
        title: title,
        loadText: loadText,
        autoTranslate: autoTranslate,
      ),
    ),
  );
}

/// 台本翻译全屏 Sheet 内容（整篇翻译，不截断、不分块）。
class DocumentTranslationSheet extends StatefulWidget {
  const DocumentTranslationSheet({
    super.key,
    required this.title,
    required this.loadText,
    this.autoTranslate = true,
  });

  /// 标题（例如「台本译文」）。
  final String title;

  /// 读取原文的回调（可以是网络请求或本地文件读取）。
  final Future<String> Function() loadText;

  /// 打开后是否自动开始翻译。
  final bool autoTranslate;

  @override
  State<DocumentTranslationSheet> createState() =>
      _DocumentTranslationSheetState();
}

class _DocumentTranslationSheetState extends State<DocumentTranslationSheet> {
  String? _original;
  String? _translated;
  String? _loadError;
  String? _notice;
  bool _translating = false;
  bool _started = false;
  bool _failed = false;
  bool _showOriginal = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  // ---------------------------------------------------------------------------
  // 数据加载与翻译
  // ---------------------------------------------------------------------------

  Future<void> _load() async {
    try {
      final text = await widget.loadText();
      if (!mounted) return;
      setState(() {
        _original = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
        _loadError = null;
        _notice = null;
      });
      if (widget.autoTranslate) await _startTranslate();
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = '加载文本失败：$error');
    }
  }

  /// 实际参与翻译的原文：始终为完整文本，不做截断。
  String get _sourceForTranslate => _original ?? '';

  Future<void> _startTranslate() async {
    if (_translating) return;
    final controller = maybeTranslationController(context, listen: false);
    if (controller == null) {
      setState(() => _notice = '翻译服务尚未初始化，仅显示原文');
      return;
    }
    await controller.initialize();
    if (!mounted) return;
    if (!controller.enabled) {
      setState(() => _notice = 'AI 翻译已关闭，仅显示原文');
      return;
    }
    if (!controller.isSceneEnabled(TranslationScene.document)) {
      setState(() => _notice = '「台本正文」场景翻译已关闭，仅显示原文');
      return;
    }
    if (!controller.isSceneAvailable(TranslationScene.document)) {
      setState(
        () => _notice =
            '「台本正文」当前渠道不可用（LLM 未配置 API Key），'
            '可在「设置 → 翻译」中切换为 Bing 免费渠道',
      );
      return;
    }
    final target = controller.targetLanguage;
    final source = _sourceForTranslate;
    if (source.trim().isEmpty) {
      setState(() => _notice = '文本内容为空');
      return;
    }
    // 已经是目标语言：不请求，SnackBar 提示。
    if (TranslationLanguageDetector.isTargetLanguage(source, target)) {
      setState(() {
        _notice = target.alreadyTargetMessage;
        _failed = false;
      });
      showSnack(context, target.alreadyTargetMessage);
      return;
    }
    setState(() {
      _translating = true;
      _started = true;
      _failed = false;
      _notice = null;
    });
    String? translated;
    try {
      translated = await controller.translate(
        source,
        TranslationScene.document,
        forceRefresh: true,
      );
    } catch (_) {
      translated = null;
    }
    if (!mounted) return;
    final failed = translated == null || translated.trim().isEmpty;
    setState(() {
      _translating = false;
      _translated = failed ? null : translated;
      _failed = failed;
      _showOriginal = failed;
      _notice = failed ? '翻译失败或模型拒答，已显示原文' : null;
    });
  }

  /// 当前正在展示的完整文本（用于复制）。
  String _currentText() {
    if (!_started || _showOriginal || _translated == null) {
      return _original ?? '';
    }
    return _translated!;
  }

  Future<void> _copy() async {
    final text = _currentText();
    if (text.trim().isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      if (!mounted) return;
      showSnack(context, '复制失败', error: true);
      return;
    }
    if (!mounted) return;
    showSnack(context, '已复制到剪贴板');
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = maybeTranslationController(context);
    final hasTranslation = _translated != null;
    return SafeArea(
      top: false,
      child: Column(
        children: [
          _buildHeader(context, controller),
          if (_translating) const LinearProgressIndicator(minHeight: 3),
          if (_notice != null)
            _buildBanner(
              context,
              _notice!,
              icon: _failed
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline_rounded,
              color: _failed
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
            ),
          const Divider(height: 1),
          Expanded(child: _buildContent(context)),
          const Divider(height: 1),
          _buildActions(context, hasTranslation: hasTranslation),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, TranslationController? controller) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final language = controller?.targetLanguage ?? TranslationLanguage.zhCN;
    final provider =
        controller?.providerFor(TranslationScene.document) ??
        TranslationProvider.deepseek;
    final length = _original?.length ?? 0;
    final subtitle = _loadError != null
        ? '读取失败'
        : _original == null
        ? '正在读取…'
        : _translating
        ? '正在翻译…（整篇一次请求）'
        : '共 $length 字符 · ${language.label} · ${provider.label}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
      child: Row(
        children: [
          Icon(Icons.article_outlined, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  softWrap: true,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  softWrap: true,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildBanner(
    BuildContext context,
    String message, {
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      color: color.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = _loadError;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 40, color: scheme.error),
              const SizedBox(height: 12),
              Text(
                error,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _loadError = null;
                    _original = null;
                  });
                  unawaited(_load());
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final original = _original;
    if (original == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            SizedBox(height: 12),
            Text('正在读取台本…'),
          ],
        ),
      );
    }
    if (original.trim().isEmpty) {
      return Center(
        child: Text(
          '文本内容为空',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final showOriginal = !_started || _showOriginal || _translated == null;
    final display = showOriginal ? original : _translated!;
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.75);
    return SelectionArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Text(display, style: bodyStyle),
      ),
    );
  }

  Widget _buildActions(BuildContext context, {required bool hasTranslation}) {
    final translating = _translating;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: translating || _original == null
                  ? null
                  : () => unawaited(_startTranslate()),
              icon: translating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      hasTranslation
                          ? Icons.refresh_rounded
                          : Icons.translate_rounded,
                      size: 18,
                    ),
              label: Text(
                translating
                    ? '翻译中…'
                    : hasTranslation
                    ? '重新翻译'
                    : '翻译',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _original == null || !hasTranslation
                  ? null
                  : () => setState(() => _showOriginal = !_showOriginal),
              icon: Icon(
                _showOriginal ? Icons.translate_rounded : Icons.subject_rounded,
                size: 18,
              ),
              label: Text(_showOriginal ? '显示译文' : '显示原文'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: _original == null ? null : () => unawaited(_copy()),
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('复制'),
            ),
          ),
        ],
      ),
    );
  }
}
