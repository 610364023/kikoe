import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/download.dart';
import '../../data/models/track.dart';
import '../../services/translation/translation_models.dart';
import '../../services/work/work_file_plan.dart';
import '../../state/downloads_state.dart';
import '../translation/translated_text.dart';

/// 原始模式文件列表：完整文件树、统一行样式（不区分文件类型图标/说明）。
///
/// - 文件名/文件夹名默认显示译文（[TranslationScene.fileName]），可切原文；
/// - 默认只展开「偏好版本目录」（[WorkFilePlan.preferredPath]）路径上的文件夹；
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

double _indent(int depth) => 12 + depth * 16;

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

/// 文件夹行：只有展开/收起箭头 + 名称。
class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.title,
    required this.depth,
    required this.expanded,
    required this.showOriginalNames,
    required this.onTap,
  });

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
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(_indent(depth), 8, 12, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              expanded
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_right_rounded,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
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
    );
  }
}

/// 文件行：统一样式（不区分类型图标/说明），完整文件名可多行显示。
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
      fontWeight: selectionMode && selected ? FontWeight.w600 : null,
    );
    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
          : Colors.transparent,
      child: InkWell(
        key: ValueKey<String>('detail-file-row-${node.key}'),
        onTap: () => _handleTap(context),
        onLongPress: _selectable ? () => onToggleSelection(node.key) : null,
        child: Padding(
          padding: EdgeInsets.fromLTRB(_indent(depth), 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectionMode && _selectable) ...[
                Icon(
                  selected
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 19,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _TranslatedName(
                  text: node.title,
                  showOriginal: showOriginalNames,
                  style: style,
                ),
              ),
              if (track != null) ...[
                const SizedBox(width: 8),
                _TrackDownloadIndicator(track: track!),
              ],
            ],
          ),
        ),
      ),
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

/// 行尾下载状态（已下载/下载中/失败），仅在音频行显示。
class _TrackDownloadIndicator extends StatelessWidget {
  const _TrackDownloadIndicator({required this.track});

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
              size: 17,
              color: theme.colorScheme.primary,
            ),
          );
        }
        if (task != null && task.status.isActive) {
          return SizedBox(
            width: 18,
            height: 18,
            child: Tooltip(
              message: '下载中',
              child: CircularProgressIndicator(
                value: task.totalBytes > 0
                    ? task.progress.clamp(0.0, 1.0)
                    : null,
                strokeWidth: 2.2,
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
              size: 17,
              color: theme.colorScheme.error,
            ),
          );
        }
        return const SizedBox(width: 18);
      },
    );
  }
}
