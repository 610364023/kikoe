import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../services/asr/asr_client.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';

/// ASR 原始返回数据查看 / 编辑页。
///
/// - 「应用」：把修改后的 JSON 重新解析、按字级时间戳与标点拆分，返回新的
///   [SubtitleDocument] 给编辑页（不直接保存，需编辑页再点保存）；
/// - 「仅保存」：只更新 `.asr.raw.json.gz`，不改变当前字幕行。
class AsrRawDataPage extends StatefulWidget {
  const AsrRawDataPage({
    super.key,
    required this.workId,
    required this.lyricKey,
    required this.trackTitle,
  });

  final int workId;
  final String lyricKey;
  final String trackTitle;

  @override
  State<AsrRawDataPage> createState() => _AsrRawDataPageState();
}

class _AsrRawDataPageState extends State<AsrRawDataPage> {
  final TextEditingController _controller = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;

  AsrState get _asr => context.read<AsrState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final text = await _asr.readRawDataText(widget.workId, widget.lyricKey);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _controller.text = text ?? '';
        _error = text == null ? '没有保留原始数据（导入的字幕或旧版本生成没有该文件）' : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '读取原始数据失败：$error';
      });
    }
  }

  Map<String, dynamic>? _parseJson() {
    try {
      final decoded = jsonDecode(_controller.text);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      if (decoded is String) {
        final again = jsonDecode(decoded);
        if (again is Map) return Map<String, dynamic>.from(again);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _apply() async {
    if (_busy) return;
    final raw = _parseJson();
    if (raw == null) {
      showSnack(context, '不是有效的 JSON 对象', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final document = _asr.buildDocumentFromRaw(
        raw,
        trackTitle: widget.trackTitle,
      );
      if (!mounted) return;
      Navigator.of(context).pop(document);
    } on AsrException catch (error) {
      if (!mounted) return;
      showSnack(context, error.message, error: true);
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '解析失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveOnly() async {
    if (_busy) return;
    final raw = _parseJson();
    if (raw == null) {
      showSnack(context, '不是有效的 JSON 对象', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final ok = await _asr.saveRawData(widget.workId, widget.lyricKey, raw);
      if (!mounted) return;
      showSnack(context, ok ? '原始数据已保存' : '保存失败', error: !ok);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canEdit = !_loading && _error == null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('原始数据'),
        actions: [
          IconButton(
            key: const ValueKey<String>('asr-raw-save'),
            tooltip: '仅保存原始数据',
            onPressed: canEdit && !_busy ? _saveOnly : null,
            icon: const Icon(Icons.save_outlined),
          ),
          IconButton(
            key: const ValueKey<String>('asr-raw-apply'),
            tooltip: '应用并重新拆分',
            onPressed: canEdit && !_busy ? _apply : null,
            icon: const Icon(Icons.check_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '这是 ASR 接口返回的原始 JSON（已保留字级时间戳）。修改后点右上角「应用」会重新拆分字幕行；'
                      '「仅保存」只更新原始数据，不改动当前字幕。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('asr-raw-text'),
                        controller: _controller,
                        expands: true,
                        maxLines: null,
                        minLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          height: 1.4,
                        ),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: scheme.surfaceContainerHighest.withValues(
                            alpha: 0.4,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: AppRadius.radiusMd,
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.all(12),
                        ),
                      ),
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 10),
                      const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
