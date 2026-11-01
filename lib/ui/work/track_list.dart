import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/download.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../services/work/work_file_plan.dart';
import '../../state/downloads_state.dart';
import '../common/states.dart';
import '../translation/translated_text.dart';
import 'script_document_sheet.dart';
import 'work_actions.dart';
import 'work_image_rail.dart';

/// 详情页文件列表（专辑 / 原始双模式）。
///
/// - 专辑模式：主列表平铺（整行点击播放/打开），其余计划外内容以可折叠目录树展示；
/// - 原始模式：完整原始目录树（含字幕/图片、显示扩展名、不翻译）；
/// - 支持译文/原文切换（专辑模式）、长按多选、行尾下载状态图标。
class TrackListSection extends StatefulWidget {
  const TrackListSection({
    super.key,
    required this.work,
    required this.plan,
    required this.allTracks,
    required this.images,
    required this.mode,
    required this.showOriginalNames,
    required this.onModeChanged,
    required this.onToggleNames,
    required this.selectionMode,
    required this.selectedKeys,
    required this.onToggleSelection,
  });

  final Work work;
  final WorkFilePlan plan;

  /// 全部可播放曲目（原始模式整行点击播放时使用，index 与列表一致）。
  final List<PlayableTrack> allTracks;

  /// 全部图片节点（图集/图片行使用）。
  final List<TrackNode> images;

  final DetailFileMode mode;

  /// true = 显示原文名；false = 显示译文名（默认）。
  final bool showOriginalNames;

  final ValueChanged<DetailFileMode> onModeChanged;
  final VoidCallback onToggleNames;

  /// 是否处于多选状态。
  final bool selectionMode;

  /// 已选节点 key。
  final Set<String> selectedKeys;

  /// 切换某个文件（音频/台本文档）的选中状态。
  final ValueChanged<String> onToggleSelection;

  @override
  State<TrackListSection> createState() => _TrackListSectionState();
}

class _TrackListSectionState extends State<TrackListSection> {
  /// 已折叠的文件夹（路径 key）。
  final Set<String> _collapsed = <String>{};

  bool get _albumMode => widget.mode == DetailFileMode.album;

  /// 原始模式永远显示原名；专辑模式按用户切换（默认译文名）。
  bool get _effectiveShowOriginal => !_albumMode || widget.showOriginalNames;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final main = _albumMode ? plan.main : null;
    final rows = _albumMode
        ? _flatten(plan.extras, depth: 0, path: const <String>[])
        : _flatten(plan.original, depth: 0, path: const <String>[]);
    final hasContent = _albumMode
        ? (main != null && main.tracks.isNotEmpty) || rows.isNotEmpty
        : rows.isNotEmpty;

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _buildControls(context)),
        if (!hasContent)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: EmptyState(
                title: '暂无可播放内容',
                subtitle: '该作品可能只有图片或字幕文件',
                icon: Icons.music_off_rounded,
                compact: true,
              ),
            ),
          )
        else ...[
          if (_albumMode && main != null && main.tracks.isNotEmpty) ...[
            SliverToBoxAdapter(child: _buildMainHeader(context, main)),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 4),
              sliver: SliverList.builder(
                itemCount: main.tracks.length,
                itemBuilder: (context, index) {
                  final track = main.tracks[index];
                  return _AudioFileRow(
                    track: track,
                    name: track.title,
                    showOriginalName: widget.showOriginalNames,
                    selectionMode: widget.selectionMode,
                    selected: widget.selectedKeys.contains(track.key),
                    onTap: () => _playMain(track),
                    onLongPress: () => _toggleSelect(track.key),
                  );
                },
              ),
            ),
          ],
          if (_albumMode && rows.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeader(
                title: '其他内容',
                subtitle: '特典 / 其他格式 / 台本 / 图片等',
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) =>
                    _buildRow(context, rows[index]),
              ),
            ),
          ],
          if (!_albumMode && rows.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeader(
                title: '全部文件',
                subtitle: '共 ${_countFiles(plan.original)} 个 · 原始目录结构',
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) =>
                    _buildRow(context, rows[index]),
              ),
            ),
          ],
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 控制区
  // ---------------------------------------------------------------------------

  Widget _buildControls(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          SegmentedButton<DetailFileMode>(
            segments: const [
              ButtonSegment<DetailFileMode>(
                value: DetailFileMode.album,
                label: Text('专辑'),
              ),
              ButtonSegment<DetailFileMode>(
                value: DetailFileMode.original,
                label: Text('原始'),
              ),
            ],
            selected: {widget.mode},
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            onSelectionChanged: (selection) =>
                widget.onModeChanged(selection.first),
          ),
          const Spacer(),
          if (_albumMode)
            TextButton.icon(
              key: const ValueKey<String>('detail-name-toggle'),
              onPressed: widget.onToggleNames,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: theme.colorScheme.onSurfaceVariant,
              ),
              icon: const Icon(Icons.translate_rounded, size: 16),
              label: Text(widget.showOriginalNames ? '原文名' : '译文名'),
            ),
        ],
      ),
    );
  }

  Widget _buildMainHeader(BuildContext context, WorkMainList main) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Row(
        children: [
          Icon(
            Icons.queue_music_rounded,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Text('曲目', style: theme.textTheme.titleSmall),
          const SizedBox(width: 8),
          Flexible(
            child: _TranslatedPath(
              path: main.pathLabel,
              showOriginal: widget.showOriginalNames,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const Spacer(),
          Text(
            '共 ${main.tracks.length} 首',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 目录树展开
  // ---------------------------------------------------------------------------

  List<_TreeRow> _flatten(
    List<WorkFileNode> nodes, {
    required int depth,
    required List<String> path,
  }) {
    final rows = <_TreeRow>[];
    for (final node in nodes) {
      if (node.isFolder) {
        final folderPath = [...path, node.title];
        final key = folderPath.join('\u0000');
        final collapsed = _collapsed.contains(key);
        rows.add(
          _FolderRowData(
            node: node,
            key: key,
            depth: depth,
            collapsed: collapsed,
          ),
        );
        if (!collapsed) {
          rows.addAll(
            _flatten(node.children, depth: depth + 1, path: folderPath),
          );
        }
      } else {
        rows.add(_FileRowData(node: node, depth: depth));
      }
    }
    return rows;
  }

  int _countFiles(List<WorkFileNode> nodes) {
    var total = 0;
    for (final node in nodes) {
      total += node.fileCount;
    }
    return total;
  }

  Widget _buildRow(BuildContext context, _TreeRow row) {
    return switch (row) {
      _FolderRowData data => _FolderTile(
        title: data.node.title,
        depth: data.depth,
        collapsed: data.collapsed,
        count: data.node.fileCount,
        showOriginalName: _effectiveShowOriginal,
        onToggle: () => setState(() {
          final key = data.key;
          if (!_collapsed.remove(key)) _collapsed.add(key);
        }),
      ),
      _FileRowData data => _buildFileRow(context, data),
    };
  }

  Widget _buildFileRow(BuildContext context, _FileRowData data) {
    final node = data.node;
    switch (node.kind) {
      case WorkFileKind.audio:
        final track = node.track!;
        return _AudioFileRow(
          track: track,
          name: track.title,
          depth: data.depth,
          showOriginalName: _effectiveShowOriginal,
          selectionMode: widget.selectionMode,
          selected: widget.selectedKeys.contains(track.key),
          onTap: () => _albumMode ? _playExtra(track) : _playOriginal(track),
          onLongPress: () => _toggleSelect(track.key),
        );
      case WorkFileKind.document:
        return _DocumentFileRow(
          node: node.node!,
          depth: data.depth,
          showOriginalName: _effectiveShowOriginal,
          selectionMode: widget.selectionMode,
          selected: widget.selectedKeys.contains(node.key),
          onTap: () => _openDocument(node.node!),
          onLongPress: () => _toggleSelect(node.key),
        );
      case WorkFileKind.subtitle:
        return _PlainFileRow(
          node: node.node!,
          depth: data.depth,
          icon: Icons.subtitles_rounded,
          subtitle: '字幕 / 歌词',
        );
      case WorkFileKind.image:
        return _ImageFileRow(
          node: node.node!,
          depth: data.depth,
          onTap: () => _openImage(node.node!),
        );
      case null:
        return const SizedBox.shrink();
    }
  }

  // ---------------------------------------------------------------------------
  // 交互
  // ---------------------------------------------------------------------------

  void _playMain(PlayableTrack track) {
    if (widget.selectionMode) return;
    playTrackAt(context, widget.work, widget.plan.mainTracks, track.index);
  }

  void _playExtra(PlayableTrack track) {
    if (widget.selectionMode) return;
    final single = PlayableTrack(
      work: track.work,
      audio: track.audio,
      subtitle: track.subtitle,
      groupPath: track.groupPath,
      index: 0,
    );
    playTrackAt(context, widget.work, [single], 0);
  }

  /// 原始模式：在完整曲目列表内播放（index 与全量列表一致）。
  void _playOriginal(PlayableTrack track) {
    if (widget.selectionMode) return;
    playTrackAt(context, widget.work, widget.allTracks, track.index);
  }

  void _openDocument(TrackNode node) {
    if (widget.selectionMode) return;
    showScriptDocumentSheet(context, node: node);
  }

  void _openImage(TrackNode node) {
    if (widget.selectionMode) return;
    final images = widget.images;
    final index = images.indexOf(node);
    showWorkImageGallery(
      context,
      images: images,
      initialIndex: index < 0 ? 0 : index,
    );
  }

  void _toggleSelect(String key) {
    widget.onToggleSelection(key);
  }
}

// ---------------------------------------------------------------------------
// 行数据
// ---------------------------------------------------------------------------

sealed class _TreeRow {
  const _TreeRow({required this.depth});

  final int depth;
}

class _FolderRowData extends _TreeRow {
  const _FolderRowData({
    required this.node,
    required this.key,
    required super.depth,
    required this.collapsed,
  });

  final WorkFileNode node;
  final String key;
  final bool collapsed;
}

class _FileRowData extends _TreeRow {
  const _FileRowData({required this.node, required super.depth});

  final WorkFileNode node;
}

// ---------------------------------------------------------------------------
// 行组件
// ---------------------------------------------------------------------------

double _indent(int depth) => 12 + depth * 16;

/// 文件名：专辑模式默认显示译文（AutoTranslatedText，fileName 场景），原始模式显示原名。
class _DisplayName extends StatelessWidget {
  const _DisplayName({
    required this.name,
    required this.showOriginalName,
    this.style,
    this.maxLines = 2,
  });

  final String name;
  final bool showOriginalName;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final text = name.trim().isEmpty ? '未命名' : name;
    if (showOriginalName) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return AutoTranslatedText(
      text: text,
      scene: TranslationScene.fileName,
      style: style,
      showOriginal: false,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// 目录路径（`mp3 / 无SE`）：按段翻译，段间用 / 连接。
class _TranslatedPath extends StatelessWidget {
  const _TranslatedPath({
    required this.path,
    required this.showOriginal,
    this.style,
  });

  final String path;
  final bool showOriginal;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (path.trim().isEmpty) return const SizedBox.shrink();
    final parts = path.split(' / ');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) Text(' / ', style: style),
          Flexible(
            child: _DisplayName(
              name: parts[i],
              showOriginalName: showOriginal,
              style: style,
              maxLines: 1,
            ),
          ),
        ],
      ],
    );
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({
    required this.title,
    required this.depth,
    required this.collapsed,
    required this.count,
    required this.showOriginalName,
    required this.onToggle,
  });

  final String title;
  final int depth;
  final bool collapsed;
  final int count;
  final bool showOriginalName;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: EdgeInsets.fromLTRB(_indent(depth), 9, 12, 5),
        child: Row(
          children: [
            Icon(
              collapsed ? Icons.folder_rounded : Icons.folder_open_rounded,
              size: 19,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: _TranslatedPath(
                path: title,
                showOriginal: showOriginalName,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$count 项',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Icon(
              collapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded,
              size: 19,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// 音频文件行：整行点击播放（无序号、无播放按钮），行尾显示下载状态。
class _AudioFileRow extends StatelessWidget {
  const _AudioFileRow({
    required this.track,
    required this.name,
    required this.showOriginalName,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.depth = 0,
  });

  final PlayableTrack track;
  final String name;
  final bool showOriginalName;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _SelectableRow(
      depth: depth,
      selected: selected,
      onTap: selectionMode ? onLongPress : onTap,
      onLongPress: onLongPress,
      leading: selectionMode
          ? _SelectBox(selected: selected)
          : const Icon(Icons.audiotrack_rounded, size: 18),
      title: _DisplayName(
        name: name,
        showOriginalName: showOriginalName,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: selectionMode ? FontWeight.w500 : FontWeight.w400,
        ),
      ),
      subtitleParts: [
        if (track.durationSeconds > 0) FormatUtils.duration(track.duration),
        if (track.hasSubtitle) '字幕',
      ],
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [_TrackDownloadIndicator(track: track)],
      ),
    );
  }
}

/// 台本文档行：点击打开文档查看器。
class _DocumentFileRow extends StatelessWidget {
  const _DocumentFileRow({
    required this.node,
    required this.depth,
    required this.showOriginalName,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final TrackNode node;
  final int depth;
  final bool showOriginalName;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = node.title;
    final size = node.sizeBytes;
    return _SelectableRow(
      depth: depth,
      selected: selected,
      onTap: selectionMode ? onLongPress : onTap,
      onLongPress: onLongPress,
      leading: selectionMode
          ? _SelectBox(selected: selected)
          : const Icon(Icons.article_outlined, size: 18),
      title: _DisplayName(
        name: name,
        showOriginalName: showOriginalName,
        style: theme.textTheme.bodyMedium,
      ),
      subtitleParts: [
        '台本 / 文本文档',
        if (size != null && size > 0) FormatUtils.bytes(size),
      ],
      trailing: const SizedBox.shrink(),
    );
  }
}

/// 原始模式下的普通文件行（字幕/歌词等）。
class _PlainFileRow extends StatelessWidget {
  const _PlainFileRow({
    required this.node,
    required this.depth,
    required this.icon,
    required this.subtitle,
  });

  final TrackNode node;
  final int depth;
  final IconData icon;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(_indent(depth), 7, 12, 7),
      child: Row(
        children: [
          Icon(icon, size: 17, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  subtitle,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.8,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageFileRow extends StatelessWidget {
  const _ImageFileRow({
    required this.node,
    required this.depth,
    required this.onTap,
  });

  final TrackNode node;
  final int depth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(_indent(depth), 7, 12, 7),
        child: Row(
          children: [
            Icon(
              Icons.image_outlined,
              size: 17,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                node.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            Icon(
              Icons.open_in_full_rounded,
              size: 15,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectableRow extends StatelessWidget {
  const _SelectableRow({
    required this.depth,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.leading,
    required this.title,
    required this.subtitleParts,
    required this.trailing,
  });

  final int depth;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Widget leading;
  final Widget title;
  final List<String> subtitleParts;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = subtitleParts.where((part) => part.isNotEmpty).join(' · ');
    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.32)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsets.fromLTRB(_indent(depth), 7, 10, 7),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Center(
                  child: IconTheme(
                    data: IconThemeData(
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    child: leading,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectBox extends StatelessWidget {
  const _SelectBox({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Icon(
      selected
          ? Icons.check_box_rounded
          : Icons.check_box_outline_blank_rounded,
      size: 19,
      color: selected
          ? theme.colorScheme.primary
          : theme.colorScheme.onSurfaceVariant,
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

/// 行尾下载状态小图标（已下载 / 下载中 / 失败）。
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

/// 文件列表加载骨架（无缓存时的列表区域占位）。
class TrackListSkeleton extends StatelessWidget {
  const TrackListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.surfaceContainerHighest;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          children: [
            for (var i = 0; i < 8; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 12,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Container(
                            height: 9,
                            width: 90,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
