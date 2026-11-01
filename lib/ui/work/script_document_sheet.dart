import 'dart:convert';

import 'package:charset_converter/charset_converter.dart';
import 'package:dio/dio.dart' show Options, ResponseType;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../data/models/track.dart';
import '../../services/translation/translation_language_detector.dart';
import '../../services/translation/translation_models.dart';
import '../common/states.dart';
import '../translation/translation_scope.dart';

/// 打开台本文档查看器（编码自动检测 / 手动切换编码 / 手动翻译）。
///
/// - 不自动翻译：点击右上角「翻译」才翻译（若原文已是目标语言则提示跳过）；
/// - 编码自动检测：UTF-8 BOM / 严格 UTF-8，失败后尝试 GBK / Shift-JIS；
/// - 「编码」菜单可手动切换 UTF-8 / GBK / Shift-JIS / UTF-16LE / UTF-16BE；
/// - 支持译文/原文切换与复制。
Future<void> showScriptDocumentSheet(
  BuildContext context, {
  required TrackNode node,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: _ScriptDocumentViewer(node: node),
    ),
  );
}

/// 可手动选择的编码。
const Map<String, String> _encodingOptions = <String, String>{
  '自动检测': '自动检测',
  'UTF-8': 'UTF-8',
  'GBK': 'GBK',
  'Shift-JIS': 'Shift_JIS',
  'UTF-16LE': 'UTF-16LE',
  'UTF-16BE': 'UTF-16BE',
};

class _ScriptDocumentViewer extends StatefulWidget {
  const _ScriptDocumentViewer({required this.node});

  final TrackNode node;

  @override
  State<_ScriptDocumentViewer> createState() => _ScriptDocumentViewerState();
}

class _ScriptDocumentViewerState extends State<_ScriptDocumentViewer> {
  Uint8List? _bytes;
  String? _text;
  String _encodingLabel = '自动检测';
  bool _loading = true;
  String? _error;

  String? _translated;
  bool _translating = false;
  bool _showTranslated = false;

  void _onTranslatePressed() {
    if (_translated != null) {
      setState(() => _showTranslated = !_showTranslated);
      return;
    }
    _translate();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ---------------------------------------------------------------------------
  // 加载与解码
  // ---------------------------------------------------------------------------

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bytes = await _fetchBytes();
      final decoded = await _autoDecode(bytes);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _text = decoded.text;
        _encodingLabel = decoded.encoding;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '读取文档失败：$error';
      });
    }
  }

  Future<Uint8List> _fetchBytes() async {
    final api = context.read<AppServices>().api;
    final raw =
        widget.node.mediaStreamUrl ?? widget.node.mediaDownloadUrl ?? '';
    if (raw.isEmpty) throw StateError('该文档没有可访问的地址');
    final target = api.resolveMediaUrl(raw);
    final response = await api.dio.get<List<int>>(
      target,
      options: Options(
        responseType: ResponseType.bytes,
        headers: api.authHeaders,
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    final status = response.statusCode ?? 0;
    if (status >= 400) throw StateError('HTTP $status');
    return Uint8List.fromList(response.data ?? const <int>[]);
  }

  Future<({String text, String encoding})> _autoDecode(Uint8List bytes) async {
    if (bytes.isEmpty) return (text: '', encoding: 'UTF-8');
    // UTF-8 BOM
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return (
        text: utf8.decode(bytes.sublist(3), allowMalformed: true),
        encoding: 'UTF-8',
      );
    }
    // UTF-16 BOM
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return (
        text: await _decodeWith('UTF-16LE', bytes.sublist(2)),
        encoding: 'UTF-16LE',
      );
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return (
        text: await _decodeWith('UTF-16BE', bytes.sublist(2)),
        encoding: 'UTF-16BE',
      );
    }
    // 严格 UTF-8（无非法字节则直接采用）
    try {
      final text = utf8.decode(bytes, allowMalformed: false);
      return (text: text, encoding: 'UTF-8');
    } on FormatException {
      // 继续尝试其他编码。
    }
    // 无 BOM 的 UTF-16 常见特征：大量 NUL 字节。
    final zeros = bytes.where((byte) => byte == 0).length;
    if (bytes.length >= 4 && zeros / bytes.length > 0.2) {
      var evenZeros = 0;
      var oddZeros = 0;
      for (var i = 0; i < bytes.length; i++) {
        if (bytes[i] == 0) {
          if (i.isEven) {
            evenZeros++;
          } else {
            oddZeros++;
          }
        }
      }
      final encoding = evenZeros >= oddZeros ? 'UTF-16BE' : 'UTF-16LE';
      return (text: await _decodeWith(encoding, bytes), encoding: encoding);
    }
    // 依次尝试 GBK / Shift-JIS，用文本评分选择更可信的结果。
    final candidates = <({String encoding, String text, int score})>[];
    for (final charset in const ['GBK', 'Shift_JIS']) {
      final text = await _tryDecode(charset, bytes);
      if (text == null || text.isEmpty) continue;
      candidates.add((
        encoding: charset == 'Shift_JIS' ? 'Shift-JIS' : charset,
        text: text,
        score: _scoreText(text),
      ));
    }
    if (candidates.isEmpty) {
      return (
        text: utf8.decode(bytes, allowMalformed: true),
        encoding: 'UTF-8',
      );
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return (text: candidates.first.text, encoding: candidates.first.encoding);
  }

  Future<String?> _tryDecode(String charset, Uint8List bytes) async {
    try {
      final text = await CharsetConverter.decode(charset, bytes);
      if (text.contains('\uFFFD')) return null;
      return text;
    } catch (_) {
      return null;
    }
  }

  Future<String> _decodeWith(String charset, Uint8List bytes) async {
    if (charset == 'UTF-8') {
      return utf8.decode(bytes, allowMalformed: true);
    }
    final decoded = await _tryDecode(charset, bytes);
    return decoded ?? utf8.decode(bytes, allowMalformed: true);
  }

  /// 简单文本可信度评分：中文常用字 / 日文假名加分，替换符与控制字符大幅减分，
  /// 半角片假名（GBK 字节被误读的典型产物）扣分。
  int _scoreText(String text) {
    const commonChinese = {
      '的', '一', '是', '我', '了', '你', '他', '这', '那', '不', '没', '有', //
      '在', '中', '人', '个', '上', '大', '来', '去', '说', '会', '到', '时', '要', '就',
    };
    var score = 0;
    var cjk = 0;
    var kana = 0;
    var halfwidthKana = 0;
    var bad = 0;
    var control = 0;
    for (final rune in text.runes) {
      if (rune == 0xFFFD) bad++;
      if (rune < 0x20 && rune != 0x0A && rune != 0x0D && rune != 0x09) {
        control++;
      }
      if (rune >= 0x3040 && rune <= 0x30FF) kana++;
      if (rune >= 0xFF66 && rune <= 0xFF9F) halfwidthKana++;
      if (rune >= 0x4E00 && rune <= 0x9FFF) cjk++;
      if (commonChinese.contains(String.fromCharCode(rune))) score += 3;
    }
    return score + kana * 2 + cjk - halfwidthKana * 2 - bad * 20 - control * 8;
  }

  Future<void> _switchEncoding(String label) async {
    final bytes = _bytes;
    if (bytes == null) return;
    try {
      final decoded = label == '自动检测'
          ? await _autoDecode(bytes)
          : (
              text: await _decodeWith(_encodingOptions[label]!, bytes),
              encoding: label,
            );
      if (!mounted) return;
      setState(() {
        _text = decoded.text;
        _encodingLabel = decoded.encoding;
        // 原文变化后旧译文不再可靠，清空并切回原文。
        _translated = null;
        _showTranslated = false;
      });
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '切换编码失败：$error', error: true);
    }
  }

  // ---------------------------------------------------------------------------
  // 翻译
  // ---------------------------------------------------------------------------

  Future<void> _translate() async {
    final text = _text;
    if (text == null || text.trim().isEmpty) return;
    final controller = maybeTranslationController(context, listen: false);
    if (controller == null ||
        !controller.canTranslate ||
        !controller.isSceneEnabled(TranslationScene.document)) {
      showSnack(context, '翻译服务未配置或已关闭（可在「设置 → 翻译」中配置）');
      return;
    }
    final language = controller.targetLanguage;
    if (TranslationLanguageDetector.isTargetLanguage(text, language)) {
      showSnack(context, '原文已是${language.label}，无需翻译');
      return;
    }
    final cached = controller.cached(text, TranslationScene.document);
    if (cached != null &&
        cached.trim().isNotEmpty &&
        cached.trim() != text.trim()) {
      setState(() {
        _translated = cached.trim();
        _showTranslated = true;
      });
      return;
    }
    setState(() => _translating = true);
    try {
      final result = await controller.translate(
        text,
        TranslationScene.document,
      );
      if (!mounted) return;
      final trimmed = result?.trim();
      if (trimmed == null || trimmed.isEmpty || trimmed == text.trim()) {
        showSnack(context, '翻译失败或译文与原文一致', error: true);
      } else {
        setState(() {
          _translated = trimmed;
          _showTranslated = true;
        });
      }
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '翻译失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
          child: Row(
            children: [
              Icon(
                Icons.menu_book_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.node.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      '台本 / 文本文档 · 编码：$_encodingLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: _translating
                    ? '翻译中…'
                    : (_translated == null
                          ? '翻译'
                          : (_showTranslated ? '显示原文' : '显示译文')),
                onPressed: _translating || _loading
                    ? null
                    : _onTranslatePressed,
                icon: _translating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.translate_rounded,
                        color: _showTranslated
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
              ),
              PopupMenuButton<String>(
                tooltip: '文本编码（当前 $_encodingLabel）',
                icon: const Icon(Icons.code_rounded),
                onSelected: _switchEncoding,
                itemBuilder: (context) => [
                  for (final label in _encodingOptions.keys)
                    PopupMenuItem<String>(
                      value: label,
                      child: Row(
                        children: [
                          Icon(
                            label == _encodingLabel
                                ? Icons.check_rounded
                                : Icons.circle_outlined,
                            size: 16,
                            color: label == _encodingLabel
                                ? theme.colorScheme.primary
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Text(label),
                        ],
                      ),
                    ),
                ],
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _buildBody(theme)),
      ],
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('读取中…'),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final showingTranslation = _showTranslated && _translated != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SelectableText(
        showingTranslation ? _translated! : (_text ?? ''),
        style: theme.textTheme.bodyMedium?.copyWith(height: 1.65),
      ),
    );
  }
}
