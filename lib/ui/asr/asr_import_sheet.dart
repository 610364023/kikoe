import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../services/asr/asr_client.dart';
import '../../services/asr/asr_filetrans_models.dart';
import '../../services/files/file_transfer.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';

/// 打开「导入歌词」面板。
///
/// 三种来源：
/// - 同作品内已有的 ASR 歌词（同主文件名变种/其它曲目）；
/// - 本地字幕文件（LRC / SRT / VTT / TXT）或 ASR 原始数据 JSON；
/// - 剪贴板文本 / JSON。
///
/// 导入成功后返回 true，并更新全局 [AsrState]（任务列表与字幕管理同步出现）。
Future<bool> showAsrImportSheet(
  BuildContext context, {
  required AsrState asr,
  required int workId,
  required String workTitle,
  required String trackTitle,
  required String lyricKey,
  Map<String, dynamic>? workJson,
  String? sourceTrackKey,
  bool hasExisting = false,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AsrImportSheet(
      asr: asr,
      workId: workId,
      workTitle: workTitle,
      trackTitle: trackTitle,
      lyricKey: lyricKey,
      workJson: workJson,
      sourceTrackKey: sourceTrackKey,
      hasExisting: hasExisting,
    ),
  );
  return result == true;
}

class _AsrImportSheet extends StatefulWidget {
  const _AsrImportSheet({
    required this.asr,
    required this.workId,
    required this.workTitle,
    required this.trackTitle,
    required this.lyricKey,
    this.workJson,
    this.sourceTrackKey,
    this.hasExisting = false,
  });

  final AsrState asr;
  final int workId;
  final String workTitle;
  final String trackTitle;
  final String lyricKey;
  final Map<String, dynamic>? workJson;
  final String? sourceTrackKey;
  final bool hasExisting;

  @override
  State<_AsrImportSheet> createState() => _AsrImportSheetState();
}

class _AsrImportSheetState extends State<_AsrImportSheet> {
  final FileTransfer _files = const FileTransfer();
  List<AsrImportCandidate> _candidates = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadCandidates();
  }

  Future<void> _loadCandidates() async {
    try {
      final list = await widget.asr.importCandidates(
        widget.workId,
        excludeKey: widget.lyricKey,
      );
      if (!mounted) return;
      setState(() {
        _candidates = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '导入歌词',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '目标：${widget.trackTitle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (widget.hasExisting) ...[
                const SizedBox(height: 8),
                _notice(
                  ctx: context,
                  text: '该曲目已有歌词，导入会覆盖现有字幕（原始数据会按来源保留或清除）',
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  _sourceTile(
                    key: const ValueKey<String>('asr-import-file'),
                    icon: Icons.folder_open_rounded,
                    title: '本地文件',
                    subtitle: 'LRC / SRT / VTT / TXT，或 ASR 原始数据 JSON',
                    onTap: _busy ? null : _importFromFile,
                  ),
                  const SizedBox(width: 8),
                  _sourceTile(
                    key: const ValueKey<String>('asr-import-clipboard'),
                    icon: Icons.content_paste_rounded,
                    title: '剪贴板',
                    subtitle: '粘贴字幕文本或原始 JSON',
                    onTap: _busy ? null : _importFromClipboard,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    Icons.movie_filter_outlined,
                    size: 16,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '同作品已有字幕',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (_loading)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (!_loading && _candidates.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    '这个作品还没有其它 ASR 字幕',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final candidate in _candidates)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    key: ValueKey<String>(
                      'asr-import-candidate-${candidate.lyricKey}',
                    ),
                    dense: true,
                    enabled: !_busy,
                    leading: Icon(
                      Icons.subtitles_rounded,
                      color: scheme.primary,
                    ),
                    title: Text(
                      candidate.trackTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${candidate.sentenceCount} 句'
                      '${candidate.languageLabel.isEmpty ? '' : ' · ${candidate.languageLabel}'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: const Icon(Icons.download_rounded, size: 20),
                    onTap: _busy ? null : () => _importCandidate(candidate),
                  ),
                ),
              if (_busy) ...[
                const SizedBox(height: 10),
                const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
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

  Widget _notice({required BuildContext ctx, required String text}) {
    final theme = Theme.of(ctx);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.6),
        borderRadius: AppRadius.radiusSm,
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onTertiaryContainer,
          height: 1.4,
        ),
      ),
    );
  }

  Widget _sourceTile({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Expanded(
      child: Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          key: key,
          borderRadius: AppRadius.radiusMd,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 22, color: scheme.primary),
                const SizedBox(height: 6),
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 导入操作
  // ---------------------------------------------------------------------------

  Future<bool> _confirmOverwrite() async {
    if (!widget.hasExisting) return true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('覆盖现有歌词'),
        content: const Text('导入会覆盖该曲目当前的字幕文件，确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('asr-import-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('覆盖导入'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _importCandidate(AsrImportCandidate candidate) async {
    if (_busy) return;
    final confirmed = await _confirmOverwrite();
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final document = await widget.asr.loadImportCandidate(
        widget.workId,
        candidate.lyricKey,
      );
      if (!mounted) return;
      if (document == null || document.cues.isEmpty) {
        showSnack(context, '该字幕没有可读取的内容', error: true);
        return;
      }
      await _finishImport(
        document: document,
        languageCode: null,
        importedFrom: '同作品字幕 · ${candidate.trackTitle}',
        modelName: '同作品字幕',
      );
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '导入失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await _files.pickTextFile();
      if (!mounted) return;
      if (picked == null) return;
      await _importContent(
        picked.content,
        picked.name,
        '文件 ${picked.name}',
      );
    } on FileTransferException catch (error) {
      if (!mounted) return;
      showSnack(context, error.message, error: true);
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '导入失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromClipboard() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text ?? '';
      if (!mounted) return;
      if (text.trim().isEmpty) {
        showSnack(context, '剪贴板为空', error: true);
        return;
      }
      await _importContent(text, 'clipboard.txt', '剪贴板');
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '导入失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importContent(
    String content,
    String fileName,
    String importedFrom,
  ) async {
    final parsed = _files.parseImportedContent(content, fileName);
    if (parsed == null) {
      if (!mounted) return;
      showSnack(context, '文件内容为空', error: true);
      return;
    }
    SubtitleDocument? document;
    Map<String, dynamic>? rawJson;
    if (parsed.rawJson != null) {
      rawJson = parsed.rawJson;
      try {
        document = widget.asr.buildDocumentFromRaw(
          rawJson!,
          trackTitle: widget.trackTitle,
        );
      } on AsrException catch (error) {
        if (!mounted) return;
        showSnack(context, error.message, error: true);
        return;
      }
      importedFrom = '$importedFrom（ASR 原始数据）';
    } else {
      final text = parsed.subtitleText ?? '';
      document = SubtitleDocument.parse(text, sourceLabel: '导入歌词');
      if (document.cues.isEmpty) {
        if (!mounted) return;
        showSnack(context, '没有解析到字幕行，请确认文件格式', error: true);
        return;
      }
    }
    final doc = document;
    if (doc.cues.isEmpty) {
      if (!mounted) return;
      showSnack(context, '没有解析到字幕行', error: true);
      return;
    }
    final confirmed = await _confirmOverwrite();
    if (!confirmed || !mounted) return;
    await _finishImport(
      document: doc,
      languageCode: null,
      importedFrom: importedFrom,
      modelName: rawJson != null ? 'ASR 原始数据' : '导入文件',
      rawJson: rawJson,
    );
  }

  Future<void> _finishImport({
    required SubtitleDocument document,
    required String importedFrom,
    String? languageCode,
    String? modelName,
    Map<String, dynamic>? rawJson,
  }) async {
    final job = await widget.asr.importLyrics(
      workId: widget.workId,
      workTitle: widget.workTitle,
      trackTitle: widget.trackTitle,
      document: document,
      languageCode: languageCode,
      importedFrom: importedFrom,
      rawJson: rawJson,
      workJson: widget.workJson,
      sourceTrackKey: widget.sourceTrackKey,
      modelName: modelName,
    );
    if (!mounted) return;
    if (job == null) {
      showSnack(context, '导入失败，请重试', error: true);
      return;
    }
    final label = document.cues.length == 1
        ? '1 行'
        : '${document.cues.length} 行';
    showSnack(
      context,
      '已导入歌词 · $label · ${AsrLanguageOptions.labelFor(job.sourceLanguageCode)}',
    );
    Navigator.of(context).pop(true);
  }
}
