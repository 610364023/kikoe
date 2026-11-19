import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../services/asr/asr_line_splitter.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';
import 'asr_export_sheet.dart';
import 'asr_import_sheet.dart';
import 'asr_raw_data_page.dart';

/// 字幕编辑页：手动微调行文本 / 起止时间，重新拆分，恢复原始识别结果。
///
/// 保存后写回 `.asr.lrc` / `.asr.<code>.srt` / meta（标记 editedAt），
/// 原始返回数据（`.asr.raw.json.gz`）始终保留，可随时从原始数据重新生成。
class AsrSubtitleEditorPage extends StatefulWidget {
  const AsrSubtitleEditorPage({
    super.key,
    required this.workId,
    required this.lyricKey,
    required this.trackTitle,
    required this.workTitle,
  });

  final int workId;
  final String lyricKey;
  final String trackTitle;
  final String workTitle;

  @override
  State<AsrSubtitleEditorPage> createState() => _AsrSubtitleEditorPageState();
}

enum _EditorAction { export, resplit, restore, raw, importReplace }

class _EditableCue {
  _EditableCue({required this.start, required this.end, required String text})
    : controller = TextEditingController(text: text);

  Duration start;
  Duration end;
  final TextEditingController controller;

  void dispose() => controller.dispose();
}

class _AsrSubtitleEditorPageState extends State<AsrSubtitleEditorPage> {
  final List<_EditableCue> _cues = <_EditableCue>[];
  AsrSubtitleEntry? _entry;

  /// 最近一次重新拆分使用的单行长度（保存时写回 meta）。
  int? _maxLineUnits;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  AsrState get _asr => context.read<AsrState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final cue in _cues) {
      cue.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final document = await _asr.loadSubtitleDocument(
        widget.workId,
        widget.lyricKey,
      );
      final entry = await _asr.subtitleEntryFor(
        widget.workId,
        widget.lyricKey,
      );
      if (!mounted) return;
      _replaceCues(document?.cues ?? const <SubtitleCue>[]);
      setState(() {
        _entry = entry;
        _loading = false;
        _loadError = document == null || document.cues.isEmpty
            ? '没有找到字幕内容，可能已被删除'
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '读取字幕失败：$error';
      });
    }
  }

  void _replaceCues(List<SubtitleCue> cues) {
    for (final cue in _cues) {
      cue.dispose();
    }
    _cues
      ..clear()
      ..addAll(
        cues.map(
          (cue) => _EditableCue(
            start: cue.start,
            end: cue.end,
            text: cue.text,
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('编辑字幕'),
            Text(
              widget.trackTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey<String>('asr-editor-save'),
            tooltip: '保存字幕',
            onPressed: _loading || _saving || _loadError != null
                ? null
                : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded),
          ),
          PopupMenuButton<_EditorAction>(
            key: const ValueKey<String>('asr-editor-menu'),
            tooltip: '更多操作',
            onSelected: _handleMenu,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: _EditorAction.export,
                child: Text('导出歌词'),
              ),
              const PopupMenuItem(
                value: _EditorAction.resplit,
                child: Text('重新拆分当前字幕'),
              ),
              PopupMenuItem(
                value: _EditorAction.restore,
                enabled: _entry?.hasRaw == true,
                child: const Text('恢复 ASR 原始结果'),
              ),
              PopupMenuItem(
                value: _EditorAction.raw,
                enabled: _entry?.hasRaw == true,
                child: const Text('查看 / 编辑原始数据'),
              ),
              const PopupMenuItem(
                value: _EditorAction.importReplace,
                child: Text('导入替换'),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _loadError!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 96),
                itemCount: _cues.length + 1,
                itemBuilder: (context, index) {
                  if (index == _cues.length) return _buildFooter(context);
                  return _buildCueCard(context, index);
                },
              ),
      ),
      floatingActionButton: _loadError == null
          ? FloatingActionButton.extended(
              key: const ValueKey<String>('asr-editor-add'),
              onPressed: _addCue,
              icon: const Icon(Icons.add_rounded),
              label: const Text('添加一行'),
            )
          : null,
    );
  }

  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
      child: Text(
        '共 ${_cues.length} 行 · 起止时间单位为秒（可带小数）。'
        '${_entry?.hasRaw == true ? '原始识别数据已保留，可在右上角菜单恢复。' : '该字幕没有保留原始识别数据。'}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.45,
        ),
      ),
    );
  }

  Widget _buildCueCard(BuildContext context, int index) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cue = _cues[index];
    return Card(
      key: ValueKey<String>('asr-editor-cue-$index'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                TextButton(
                  key: ValueKey<String>('asr-editor-time-$index'),
                  onPressed: () => _editTime(index),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: Text(
                    '${_stamp(cue.start)} → ${_stamp(cue.end)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const Spacer(),
                PopupMenuButton<String>(
                  key: ValueKey<String>('asr-editor-row-menu-$index'),
                  tooltip: '行操作',
                  icon: const Icon(Icons.more_horiz_rounded, size: 20),
                  onSelected: (value) => _handleRowAction(index, value),
                  itemBuilder: (context) => [
                    if (index + 1 < _cues.length)
                      const PopupMenuItem(
                        value: 'merge',
                        child: Text('与下一行合并'),
                      ),
                    const PopupMenuItem(value: 'delete', child: Text('删除这一行')),
                  ],
                ),
              ],
            ),
            TextField(
              key: ValueKey<String>('asr-editor-text-$index'),
              controller: cue.controller,
              maxLines: null,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              decoration: InputDecoration(
                hintText: '这一行的歌词',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: AppRadius.radiusSm,
                  borderSide: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: AppRadius.radiusSm,
                  borderSide: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 编辑操作
  // ---------------------------------------------------------------------------

  void _addCue() {
    final last = _cues.isEmpty ? null : _cues.last;
    final start = last?.end ?? Duration.zero;
    setState(() {
      _cues.add(
        _EditableCue(
          start: start,
          end: start + const Duration(seconds: 2),
          text: '',
        ),
      );
    });
  }

  Future<void> _editTime(int index) async {
    final cue = _cues[index];
    final startController = TextEditingController(
      text: _secondsText(cue.start),
    );
    final endController = TextEditingController(text: _secondsText(cue.end));
    final applied = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('调整时间'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey<String>('asr-editor-start-field'),
              controller: startController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '开始（秒）',
                hintText: '例如 12.345',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('asr-editor-end-field'),
              controller: endController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '结束（秒）',
                hintText: '例如 15.6',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('asr-editor-time-apply'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (applied == true && mounted) {
      final start = _parseSeconds(startController.text);
      final end = _parseSeconds(endController.text);
      if (start == null || end == null || end <= start) {
        startController.dispose();
        endController.dispose();
        showSnack(context, '时间格式不正确：结束需大于开始', error: true);
        return;
      }
      setState(() {
        cue.start = start;
        cue.end = end;
      });
    }
    startController.dispose();
    endController.dispose();
  }

  void _handleRowAction(int index, String action) {
    if (index < 0 || index >= _cues.length) return;
    if (action == 'delete') {
      final cue = _cues.removeAt(index);
      cue.dispose();
      setState(() {});
      return;
    }
    if (action == 'merge' && index + 1 < _cues.length) {
      final current = _cues[index];
      final next = _cues.removeAt(index + 1);
      setState(() {
        current
          ..end = next.end
          ..controller.text = '${current.controller.text}${next.controller.text}';
      });
      next.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // 保存 / 菜单
  // ---------------------------------------------------------------------------

  Future<void> _save() async {
    if (_saving) return;
    final cues = <SubtitleCue>[];
    for (final cue in _cues) {
      final text = cue.controller.text.trim();
      if (text.isEmpty) continue;
      cues.add(SubtitleCue(start: cue.start, end: cue.end, text: text));
    }
    if (cues.isEmpty) {
      showSnack(context, '字幕不能为空', error: true);
      return;
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    final normalized = <SubtitleCue>[];
    for (var i = 0; i < cues.length; i++) {
      var cue = cues[i];
      if (cue.end <= cue.start) {
        cue = cue.copyWith(end: cue.start + const Duration(milliseconds: 300));
      }
      if (i + 1 < cues.length && cue.end > cues[i + 1].start) {
        cue = cue.copyWith(end: cues[i + 1].start);
      }
      if (cue.end <= cue.start) {
        cue = cue.copyWith(end: cue.start + const Duration(milliseconds: 100));
      }
      normalized.add(cue);
    }
    setState(() => _saving = true);
    try {
      final ok = await _asr.saveEditedLyrics(
        workId: widget.workId,
        workTitle: widget.workTitle,
        trackTitle: widget.trackTitle,
        document: SubtitleDocument(
          cues: normalized,
          format: SubtitleFormat.lrc,
          title: widget.trackTitle,
          sourceLabel: 'ASR 生成',
        ),
        maxLineUnits: _maxLineUnits ?? _entry?.maxLineUnits,
        sourceCode: _entry?.sourceLanguageCode,
      );
      if (!mounted) return;
      if (!ok) {
        showSnack(context, '保存失败，请重试', error: true);
        return;
      }
      showSnack(context, '字幕已保存 · ${normalized.length} 行');
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _handleMenu(_EditorAction action) async {
    switch (action) {
      case _EditorAction.export:
        await exportAsrLyrics(
          context,
          workId: widget.workId,
          lyricKey: widget.lyricKey,
          trackTitle: widget.trackTitle,
          hasRaw: _entry?.hasRaw ?? false,
        );
      case _EditorAction.resplit:
        await _resplitCurrent();
      case _EditorAction.restore:
        await _restoreFromRaw();
      case _EditorAction.raw:
        await _openRawData();
      case _EditorAction.importReplace:
        await _importReplace();
    }
  }

  Future<void> _resplitCurrent() async {
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('重新拆分当前字幕'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              '按现有行的文本重新断句（保留手动修改），选择单行最大长度：',
              style: TextStyle(height: 1.4),
            ),
          ),
          for (final units in const <int>[32, 40, 48, 56, 64, 72])
            SimpleDialogOption(
              key: ValueKey<String>('asr-editor-resplit-$units'),
              onPressed: () => Navigator.of(dialogContext).pop(units),
              child: Text(
                '$units 个单位'
                '${units == (_entry?.maxLineUnits ?? _asr.maxLineChars) ? '（当前）' : ''}',
              ),
            ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    final document = await _asr.resplitCurrent(
      widget.workId,
      widget.lyricKey,
      options: AsrSplitOptions(maxLineUnits: value),
    );
    if (!mounted) return;
    if (document == null) {
      showSnack(context, '没有可拆分的字幕内容', error: true);
      return;
    }
    setState(() {
      _maxLineUnits = value;
      _replaceCues(document.cues);
    });
    showSnack(context, '已重新拆分为 ${document.cues.length} 行，保存后生效');
  }

  Future<void> _restoreFromRaw() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('恢复 ASR 原始结果'),
        content: const Text('将按原始识别数据重新生成字幕行，当前手动修改的文本与时间会被替换。确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('asr-editor-restore-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final document = await _asr.resplitFromRaw(
      widget.workId,
      widget.lyricKey,
      options: AsrSplitOptions(
        maxLineUnits: _entry?.maxLineUnits ?? _asr.maxLineChars,
      ),
    );
    if (!mounted) return;
    if (document == null) {
      showSnack(context, '没有保留原始数据，无法恢复', error: true);
      return;
    }
    setState(() => _replaceCues(document.cues));
    showSnack(context, '已恢复原始结果 · ${document.cues.length} 行，保存后生效');
  }

  Future<void> _openRawData() async {
    final document = await Navigator.of(context).push<SubtitleDocument>(
      MaterialPageRoute<SubtitleDocument>(
        builder: (_) => AsrRawDataPage(
          workId: widget.workId,
          lyricKey: widget.lyricKey,
          trackTitle: widget.trackTitle,
        ),
      ),
    );
    if (document == null || !mounted) return;
    setState(() => _replaceCues(document.cues));
    showSnack(context, '已按原始数据生成 ${document.cues.length} 行，保存后生效');
  }

  Future<void> _importReplace() async {
    final imported = await showAsrImportSheet(
      context,
      asr: _asr,
      workId: widget.workId,
      workTitle: widget.workTitle,
      trackTitle: widget.trackTitle,
      lyricKey: widget.lyricKey,
      hasExisting: true,
    );
    if (!imported || !mounted) return;
    await _load();
  }

  // ---------------------------------------------------------------------------
  // 时间格式
  // ---------------------------------------------------------------------------

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _stamp(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes % 60;
    final seconds = value.inSeconds % 60;
    final millis = value.inMilliseconds % 1000;
    final base = '${_two(minutes)}:${_two(seconds)}.'
        '${millis.toString().padLeft(3, '0')}';
    return hours > 0 ? '$hours:$base' : base;
  }

  static String _secondsText(Duration value) {
    final seconds = value.inMilliseconds / 1000.0;
    final text = seconds.toStringAsFixed(3);
    return text.endsWith('.000')
        ? text.substring(0, text.length - 4)
        : text;
  }

  static Duration? _parseSeconds(String raw) {
    final value = double.tryParse(raw.trim().replaceAll(',', '.'));
    if (value == null || value < 0) return null;
    return Duration(milliseconds: (value * 1000).round());
  }
}
