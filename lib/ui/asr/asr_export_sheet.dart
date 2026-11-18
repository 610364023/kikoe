import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/files/file_transfer.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';

/// 导出 ASR 歌词为文件（LRC / SRT / 原始数据）。
///
/// 仅供「已完成任务列表」「字幕文件管理」「字幕编辑页」调用；播放页不提供。
Future<void> exportAsrLyrics(
  BuildContext context, {
  required int workId,
  required String lyricKey,
  required String trackTitle,
  bool hasRaw = true,
}) async {
  final asr = context.read<AsrState>();
  final format = await showModalBottomSheet<AsrExportFormat>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) =>
        _AsrExportSheet(hasRaw: hasRaw, songTitle: trackTitle),
  );
  if (format == null || !context.mounted) return;
  final data = await asr.buildExportData(
    workId: workId,
    lyricKey: lyricKey,
    trackTitle: trackTitle,
    format: format,
  );
  if (!context.mounted) return;
  if (data == null) {
    showSnack(
      context,
      format == AsrExportFormat.raw ? '没有可导出的原始数据' : '没有可导出的字幕文件',
      error: true,
    );
    return;
  }
  try {
    final saved = await const FileTransfer().saveText(
      suggestedName: data.fileName,
      content: data.content,
      mimeType: data.mimeType,
    );
    if (!context.mounted) return;
    if (saved == null) return;
    showSnack(context, '已导出 ${saved.name}');
  } on FileTransferException catch (error) {
    if (!context.mounted) return;
    showSnack(context, error.message, error: true);
  } catch (error) {
    if (!context.mounted) return;
    showSnack(context, '导出失败：$error', error: true);
  }
}

class _AsrExportSheet extends StatelessWidget {
  const _AsrExportSheet({required this.hasRaw, required this.songTitle});

  final bool hasRaw;
  final String songTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '导出歌词',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              songTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            _FormatTile(
              key: const ValueKey<String>('asr-export-lrc'),
              icon: Icons.lyrics_outlined,
              title: 'LRC 歌词',
              subtitle: '带时间轴，播放器/音乐 App 通用',
              onTap: () => Navigator.of(context).pop(AsrExportFormat.lrc),
            ),
            _FormatTile(
              key: const ValueKey<String>('asr-export-srt'),
              icon: Icons.subtitles_outlined,
              title: 'SRT 字幕',
              subtitle: '带开头结尾时间，视频播放器通用',
              onTap: () => Navigator.of(context).pop(AsrExportFormat.srt),
            ),
            _FormatTile(
              key: const ValueKey<String>('asr-export-raw'),
              icon: Icons.data_object_rounded,
              title: 'ASR 原始数据（JSON）',
              subtitle: hasRaw
                  ? '保留字级时间戳，可再次导入或自行微调'
                  : '当前字幕没有保留原始数据（导入的字幕或旧版本生成）',
              enabled: hasRaw,
              onTap: () => Navigator.of(context).pop(AsrExportFormat.raw),
            ),
          ],
        ),
      ),
    );
  }
}

class _FormatTile extends StatelessWidget {
  const _FormatTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = enabled ? scheme.onSurface : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          enabled: enabled,
          onTap: enabled ? onTap : null,
          leading: Icon(
            icon,
            color: enabled ? scheme.primary : scheme.onSurfaceVariant,
          ),
          title: Text(
            title,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          trailing: enabled
              ? Icon(
                  Icons.chevron_right_rounded,
                  color: scheme.onSurfaceVariant,
                )
              : null,
        ),
      ),
    );
  }
}
