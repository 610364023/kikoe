import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/download.dart';
import '../../data/models/track.dart';
import '../../services/translation/translation_models.dart';
import '../../services/work/work_file_plan.dart';
import '../../state/downloads_state.dart';
import '../common/app_icons.dart';
import '../translation/translated_text.dart';

/// 原始模式文件列表：完整文件树、统一行样式。
///
/// - 文件名/文件夹名默认显示译文（[TranslationScene.fileName]），可切原文；
/// - 默认只展开「偏好版本目录」（[WorkFilePlan.preferredPath]）路径上的文件夹；
/// - 文件间有细分隔线；每层缩进处画纵向目录树引导线；
/// - 每项灰字元信息行：类型 SVG 图标 + 文件大小 + 时长（音频）+ 下载状态；
/// - 文件夹行只有展开/收起箭头；音频行可点击播放、长按多选，文档行点击打开查看器。
class OriginalFileList extends StatefulWidget {
  const OriginalFileList({
    super.key,
    required this.plan,
    required this.showOriginalNames,
    required this.selectionMode,
    required this.selectedKeys,
    required this.onToggleSelection,
    required this.onPlayTrack,
    required this.onOpenDocument,
    required this.onOpenImage,
  });

  final WorkFilePlan plan;
  final bool showOriginalNames;
  final bool selectionMode;
  final Set<String> selectedKeys;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<PlayableTrack> onPlayTrack;
  final ValueChanged<TrackNode> onOpenDocument;
  final ValueChanged<TrackNode> onOpenImage;

  @override
  State<OriginalFileList> createState() => _OriginalFileListState();
}

class _OriginalFileListState extends State<OriginalFileList> {
  final Set<String> _expanded = <String>{};
  bool _initialized = false;
  String _preferredSignature = '';

  @override
  void didUpdateWidget(covariant OriginalFileList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final signature = widget.plan.preferredPath.join('\u0000');
    if (_initialized && signature != _preferredSignature) {
      _initialized = false;
    }
  }

  void _ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    _preferredSignature = widget.plan.preferredPath.join('\u0000');
    _expanded
      ..clear()
      ..addAll(_prefixPaths(widget.plan.preferredPath));
  }

  /// 偏好目录路径的所有前缀（用于默认展开）。
  static List<String> _prefixPaths(List<String> path) {
    final result = <String>[];
    final current = <String>[];
    for (final part in path) {
      current.add(part);
      result.add(current.join('\u0000'));
    }
    return result;
  }

  void _toggleFolder(String key) {
    setState(() {
      if (!_expanded.remove(key)) _expanded.add(key);
    });
  }

  @override
  Widget build(BuildContext context) {
    _ensureInitialized();
    final rows = <_OriginalRow>[];
    _flatten(widget.plan.nodes, depth: 0, path: const <String>[], rows: rows);
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) => switch (rows[index]) {
        _OriginalFolderRow row => _FolderRow(
          rowKey: row.key,
          title: row.title,
          depth: row.depth,
          expanded: _expanded.contains(row.key),
          showOriginalNames: widget.showOriginalNames,
          onTap: () => _toggleFolder(row.key),
        ),
        _OriginalFileRow row => _FileRow(
          node: row.node,
          track: widget.plan.tracksByKey[row.node.key],
          depth: row.depth,
          showOriginalNames: widget.showOriginalNames,
          selectionMode: widget.selectionMode,
          selected: widget.selectedKeys.contains(row.node.key),
          onToggleSelection: widget.onToggleSelection,
          onPlayTrack: widget.onPlayTrack,
          onOpenDocument: widget.onOpenDocument,
          onOpenImage: widget.onOpenImage,
        ),
      },
    );
  }

  void _flatten(
    List<TrackNode> nodes, {
    required int depth,
    required List<String> path,
    required List<_OriginalRow> rows,
  }) {
    for (final node in nodes) {
      if (node.isFolder) {
        final folderPath = [...path, node.title];
        final key = folderPath.join('\u0000');
        rows.add(_OriginalFolderRow(key: key, title: node.title, depth: depth));
        if (_expanded.contains(key)) {
          _flatten(
            node.children,
            depth: depth + 1,
            path: folderPath,
            rows: rows,
          );
        }
      } else {
        rows.add(_OriginalFileRow(node: node, depth: depth));
      }
    }
  }
}

sealed class _OriginalRow {
  const _OriginalRow({required this.depth});

  final int depth;
}

class _OriginalFolderRow extends _OriginalRow {
  const _OriginalFolderRow({
    required this.key,
    required this.title,
    required super.depth,
  });

  final String key;
  final String title;
}

class _OriginalFileRow extends _OriginalRow {
  const _OriginalFileRow({required this.node, required super.depth});

  final TrackNode node;
}

const double _indentStep = 16;
const double _arrowSlot = 24;

double _indent(int depth) => 12 + depth * _indentStep;

/// 行外壳：层级纵向引导线 + 行内容 + 低对比度分割线。
class _TreeRowShell extends StatelessWidget {
  const _TreeRowShell({
    required this.depth,
    required this.child,
    this.dividerKey,
  });

  final int depth;
  final Widget child;
  final Key? dividerKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guideColor = theme.colorScheme.outlineVariant.withValues(alpha: 0.55);
    final dividerColor = theme.colorScheme.outlineVariant.withValues(
      alpha: 0.35,
    );
    return Stack(
      children: [
        // 每层缩进处一条竖线，连续贯穿该行（含分割线），形成目录树引导线。
        for (var level = 1; level <= depth; level++)
          Positioned(
            key: ValueKey<String>('detail-tree-guide-$level'),
            left: 12 + (level - 1) * _indentStep + 9,
            top: 0,
            bottom: 0,
            width: 1,
            child: ColoredBox(color: guideColor),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            child,
            Divider(
              key: dividerKey,
              height: 0.6,
              thickness: 0.6,
              color: dividerColor,
            ),
          ],
        ),
      ],
    );
  }
}

/// 文件名/文件夹名：默认译文（fileName 场景），可切原文；不截断。
class _TranslatedName extends StatelessWidget {
  const _TranslatedName({
    required this.text,
    required this.showOriginal,
    this.style,
  });

  final String text;
  final bool showOriginal;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (showOriginal || text.trim().isEmpty) {
      return Text(text, softWrap: true, style: style);
    }
    return AutoTranslatedText(
      text: text,
      scene: TranslationScene.fileName,
      style: style,
      showOriginal: false,
    );
  }
}

/// 文件夹行：只有展开/收起箭头 + 名称（与文件行同缩进规则）。
class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.rowKey,
    required this.title,
    required this.depth,
    required this.expanded,
    required this.showOriginalNames,
    required this.onTap,
  });

  final String rowKey;
  final String title;
  final int depth;
  final bool expanded;
  final bool showOriginalNames;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
      height: 1.35,
    );
    return _TreeRowShell(
      depth: depth,
      dividerKey: ValueKey<String>('detail-row-divider-$rowKey'),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(_indent(depth), 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _arrowSlot,
                child: Icon(
                  expanded
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.keyboard_arrow_right_rounded,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: _TranslatedName(
                  text: title,
                  showOriginal: showOriginalNames,
                  style: style,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 文件行：名称 + 灰字元信息行（类型图标/大小/时长/下载状态）。
class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.node,
    required this.track,
    required this.depth,
    required this.showOriginalNames,
    required this.selectionMode,
    required this.selected,
    required this.onToggleSelection,
    required this.onPlayTrack,
    required this.onOpenDocument,
    required this.onOpenImage,
  });

  final TrackNode node;
  final PlayableTrack? track;
  final int depth;
  final bool showOriginalNames;
  final bool selectionMode;
  final bool selected;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<PlayableTrack> onPlayTrack;
  final ValueChanged<TrackNode> onOpenDocument;
  final ValueChanged<TrackNode> onOpenImage;

  bool get _selectable => track != null || node.isScriptFile;

  void _handleTap(BuildContext context) {
    if (selectionMode) {
      if (_selectable) onToggleSelection(node.key);
      return;
    }
    if (track != null) {
      onPlayTrack(track!);
    } else if (node.isScriptFile) {
      onOpenDocument(node);
    } else if (node.isImage) {
      onOpenImage(node);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      height: 1.35,
      fontWeight: selectionMode && selected ? FontWeight.w600 : null,
    );
    return _TreeRowShell(
      depth: depth,
      dividerKey: ValueKey<String>('detail-row-divider-${node.key}'),
      child: Material(
        color: selected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
            : Colors.transparent,
        child: InkWell(
          key: ValueKey<String>('detail-file-row-${node.key}'),
          onTap: () => _handleTap(context),
          onLongPress: _selectable ? () => onToggleSelection(node.key) : null,
          child: Padding(
            padding: EdgeInsets.fromLTRB(_indent(depth), 10, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _arrowSlot,
                  child: selectionMode && _selectable
                      ? Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            selected
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 19,
                            color: selected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      : null,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _TranslatedName(
                        text: node.title,
                        showOriginal: showOriginalNames,
                        style: style,
                      ),
                      const SizedBox(height: 4),
                      _FileMetaLine(
                        key: ValueKey<String>('detail-file-meta-${node.key}'),
                        node: node,
                        track: track,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 文件灰字元信息行：类型 SVG 图标 + 大小 + 时长（音频）+ 下载状态。
class _FileMetaLine extends StatelessWidget {
  const _FileMetaLine({super.key, required this.node, required this.track});

  final TrackNode node;
  final PlayableTrack? track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final sizeBytes = node.sizeBytes;
    final sizeLabel = sizeBytes != null && sizeBytes > 0
        ? FormatUtils.bytes(sizeBytes)
        : '—';
    final duration = track?.duration ?? Duration.zero;
    final parts = <String>[
      sizeLabel,
      if (duration.inSeconds > 0) FormatUtils.duration(duration),
    ];
    return Row(
      children: [
        AppSvgIcon(
          data: _fileTypeIcon(node),
          size: 12,
          color: color.withValues(alpha: 0.8),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            parts.join(' · '),
            softWrap: true,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontSize: 11,
              height: 1.2,
            ),
          ),
        ),
        if (track != null) ...[
          const SizedBox(width: 6),
          _MetaDownloadStatus(track: track!),
        ],
      ],
    );
  }
}

String _fileTypeIcon(TrackNode node) {
  final lower = node.title.toLowerCase();
  const audioExt = ['.mp3', '.wav', '.flac', '.m4a', '.ogg', '.opus', '.aac'];
  const videoExt = ['.mp4', '.mkv', '.webm', '.avi', '.mov', '.m4v'];
  const imageExt = ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'];
  const subtitleExt = ['.vtt', '.lrc', '.srt', '.ass', '.ssa'];
  const textExt = ['.txt', '.md', '.rtf', '.html', '.htm', '.json'];
  bool has(List<String> exts) => exts.any(lower.endsWith);
  if (node.isAudio || has(audioExt)) return AppSvg.audio;
  if (node.type == 'video' || has(videoExt)) return AppSvg.video;
  if (node.isImage || has(imageExt)) return AppSvg.image;
  if (node.isSubtitleFile || has(subtitleExt)) return AppSvg.subtitle;
  if (node.isText || has(textExt)) return AppSvg.text;
  return AppSvg.file;
}

/// 灰字行里的下载状态小图标（已下载 / 下载中 / 失败；未下载不显示）。
class _MetaDownloadStatus extends StatelessWidget {
  const _MetaDownloadStatus({required this.track});

  final PlayableTrack track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<DownloadsState, _TrackDownloadState>(
      selector: (_, state) => _TrackDownloadState(
        task: state.taskFor(track.key),
        downloaded: state.isTrackDownloaded(track.key),
      ),
      builder: (context, state, _) {
        final task = state.task;
        if (state.downloaded) {
          return Tooltip(
            message: '已下载',
            child: Icon(
              Icons.download_done_rounded,
              size: 13,
              color: theme.colorScheme.primary,
            ),
          );
        }
        if (task != null && task.status.isActive) {
          return SizedBox(
            width: 12,
            height: 12,
            child: Tooltip(
              message: '下载中',
              child: CircularProgressIndicator(
                value: task.totalBytes > 0
                    ? task.progress.clamp(0.0, 1.0)
                    : null,
                strokeWidth: 1.8,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          );
        }
        if (task != null && task.status == DownloadStatus.failed) {
          return Tooltip(
            message: task.error ?? '下载失败',
            child: Icon(
              Icons.error_outline_rounded,
              size: 13,
              color: theme.colorScheme.error,
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }
}

class _TrackDownloadState {
  const _TrackDownloadState({required this.task, required this.downloaded});

  final DownloadTask? task;
  final bool downloaded;

  @override
  bool operator ==(Object other) =>
      other is _TrackDownloadState &&
      identical(other.task, task) &&
      other.downloaded == downloaded;

  @override
  int get hashCode => Object.hash(identityHashCode(task), downloaded);
}
