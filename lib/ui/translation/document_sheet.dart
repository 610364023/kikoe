import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/translation/translation_controller.dart';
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
/// - [autoTranslate] 为 true 时自动分块翻译（每块约 3000 字符），逐块渲染进度；
/// - 未配置翻译服务、翻译失败或模型拒答时逐块回退原文，并给出提示；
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

/// 台本翻译全屏 Sheet 内容。
class DocumentTranslationSheet extends StatefulWidget {
  const DocumentTranslationSheet({
    super.key,
    required this.title,
    required this.loadText,
    this.autoTranslate = true,
    this.chunkSize = 3000,
  });

  /// 标题（例如「台本译文」）。
  final String title;

  /// 读取原文的回调（可以是网络请求或本地文件读取）。
  final Future<String> Function() loadText;

  /// 打开后是否自动开始翻译。
  final bool autoTranslate;

  /// 分块大小（字符数），约 3000 便于逐块展示进度与降低超时概率。
  final int chunkSize;

  /// 按行聚合把长文切成约 [chunkSize] 字符的块（不会切断代理对）。
  ///
  /// `chunks.join('')` 与输入文本完全一致，保证翻译与复制不丢字符。
  static List<String> splitChunks(String text, {int chunkSize = 3000}) {
    if (text.isEmpty) return <String>[];
    final size = chunkSize <= 0 ? 3000 : chunkSize;
    final chunks = <String>[];
    final buffer = StringBuffer();
    final lines = text.split('\n');
    for (var index = 0; index < lines.length; index++) {
      // 换行作为「前一行的后缀」拼回，保证 chunks.join('') == text。
      var piece = index == 0 ? lines[index] : '\n${lines[index]}';
      if (piece.length > size) {
        // 极端超长行：硬切，避免切断 UTF-16 代理对。
        if (buffer.isNotEmpty) {
          chunks.add(buffer.toString());
          buffer.clear();
        }
        while (piece.length > size) {
          final cut = _safeCut(piece, size);
          chunks.add(piece.substring(0, cut));
          piece = piece.substring(cut);
        }
        if (piece.isNotEmpty) buffer.write(piece);
        continue;
      }
      if (buffer.length + piece.length > size && buffer.isNotEmpty) {
        chunks.add(buffer.toString());
        buffer.clear();
      }
      buffer.write(piece);
    }
    if (buffer.isNotEmpty) chunks.add(buffer.toString());
    if (chunks.isEmpty) chunks.add(text);
    return chunks;
  }

  static int _safeCut(String value, int index) {
    if (index <= 0) return 1;
    if (index >= value.length) return value.length;
    final unit = value.codeUnitAt(index - 1);
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      return index + 1 <= value.length ? index + 1 : value.length;
    }
    return index;
  }

  @override
  State<DocumentTranslationSheet> createState() =>
      _DocumentTranslationSheetState();
}

class _DocumentTranslationSheetState extends State<DocumentTranslationSheet> {
  String? _original;
  String? _loadError;
  List<String> _chunks = <String>[];
  List<String?> _translations = <String?>[];
  bool _translating = false;
  bool _started = false;
  bool _failed = false;
  bool _showOriginal = false;
  int _completed = 0;
  String? _notice;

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
      final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      final chunks = DocumentTranslationSheet.splitChunks(
        normalized,
        chunkSize: widget.chunkSize,
      );
      setState(() {
        _original = normalized;
        _chunks = chunks;
        _translations = List<String?>.filled(chunks.length, null);
        _loadError = null;
      });
      if (widget.autoTranslate) await _startTranslate();
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = '加载文本失败：$error');
    }
  }

  Future<void> _startTranslate() async {
    if (_translating || _chunks.isEmpty) return;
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
    if (!controller.configured) {
      setState(() => _notice = '尚未配置 API Key，仅显示原文（可在「设置 → 翻译」中配置）');
      return;
    }
    setState(() {
      _translating = true;
      _started = true;
      _failed = false;
      _completed = 0;
      _notice = null;
    });
    for (var index = 0; index < _chunks.length; index++) {
      if (!mounted) return;
      String? translated;
      try {
        translated = await controller.translate(
          _chunks[index],
          TranslationScene.document,
        );
      } catch (_) {
        translated = null;
      }
      if (!mounted) return;
      setState(() {
        _translations = List<String?>.from(_translations);
        _translations[index] = translated;
        _completed = index + 1;
        if (translated == null) _failed = true;
      });
    }
    if (!mounted) return;
    setState(() {
      _translating = false;
      _showOriginal = false;
    });
  }

  /// 当前正在展示的完整文本（用于复制）。
  String _currentText() {
    if (_showOriginal || !_started) return _original ?? '';
    final buffer = StringBuffer();
    for (var index = 0; index < _chunks.length; index++) {
      final translated = index < _translations.length
          ? _translations[index]
          : null;
      final value = translated ?? _chunks[index];
      buffer.write(value);
      if (!value.endsWith('\n')) buffer.write('\n');
    }
    return buffer.toString();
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
    final hasTranslation = _translations.any(
      (value) => value != null && value.trim().isNotEmpty,
    );
    final total = _chunks.length;
    return SafeArea(
      top: false,
      child: Column(
        children: [
          _buildHeader(context, controller),
          if (_translating)
            LinearProgressIndicator(
              value: total == 0 ? null : _completed / total,
              minHeight: 3,
            ),
          if (_notice != null)
            _buildBanner(
              context,
              _notice!,
              icon: Icons.info_outline_rounded,
              color: theme.colorScheme.primary,
            ),
          if (_failed)
            _buildBanner(
              context,
              '部分内容翻译失败，已回退显示原文',
              icon: Icons.warning_amber_rounded,
              color: theme.colorScheme.error,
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
    final subtitle = _loadError != null
        ? '读取失败'
        : _original == null
        ? '正在读取…'
        : _translating
        ? '正在翻译 $_completed/${_chunks.length} 块…'
        : _started && _translations.any((value) => value != null)
        ? '已翻译 ${_translations.where((value) => value != null).length}'
              '/${_chunks.length} 块 · ${language.label}'
        : '共 ${_chunks.length} 块 · 目标语言 ${language.label}';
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.75);
    return SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        itemCount: _chunks.length,
        itemBuilder: (context, index) {
          final translated = index < _translations.length
              ? _translations[index]
              : null;
          final showOriginal = _showOriginal || !_started;
          final text = showOriginal
              ? _chunks[index]
              : (translated ?? _chunks[index]);
          final pending = !showOriginal && translated == null && _translating;
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Opacity(
              opacity: pending ? 0.55 : 1,
              child: Text(text, style: bodyStyle),
            ),
          );
        },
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
              onPressed: translating || _chunks.isEmpty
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
              onPressed: _original == null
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
