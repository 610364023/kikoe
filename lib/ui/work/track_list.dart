import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/download.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import '../translation/translated_text.dart';
import 'script_document_sheet.dart';
import 'work_actions.dart';

/// 详情页曲目列表（按文件夹分组、可折叠，曲目行独立刷新）。
class TrackListSection extends StatefulWidget {
  const TrackListSection({
    super.key,
    required this.work,
    required this.tracks,
    this.scripts = const <TrackNode>[],
  });

  final Work work;
  final List<PlayableTrack> tracks;

  /// 台本/文本文档节点（.txt/.md 等），以「文档」小节展示并提供翻译入口。
  final List<TrackNode> scripts;

  @override
  State<TrackListSection> createState() => _TrackListSectionState();
}

class _TrackListSectionState extends State<TrackListSection> {
  final Set<String> _collapsed = <String>{};

  /// 台本文档默认折叠（部分作品有几十个 .txt），点击小节标题展开。
  bool _docsExpanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.tracks.isEmpty && widget.scripts.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: EmptyState(
            title: '暂无可播放曲目',
            subtitle: '该作品可能只有图片或文本文件',
            icon: Icons.music_off_rounded,
            compact: true,
          ),
        ),
      );
    }
    final entries = _buildEntries();
    final groups = <String>{
      for (final track in widget.tracks)
        if (track.groupLabel.isNotEmpty) track.groupLabel,
    };
    final hasFolders = entries.any((entry) => entry is _FolderRow);
    final anyCollapsed = groups.any(_collapsed.contains);
    final total = widget.tracks.fold<Duration>(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );

    return SliverMainAxisGroup(
      slivers: [
        if (widget.tracks.isNotEmpty)
          SliverToBoxAdapter(
            child: SectionHeader(
              title: '曲目',
              subtitle: total > Duration.zero
                  ? '共 ${widget.tracks.length} 首 · ${FormatUtils.durationShort(total.inSeconds)}'
                  : '共 ${widget.tracks.length} 首',
              actionLabel: !hasFolders
                  ? null
                  : (anyCollapsed ? '全部展开' : '全部折叠'),
              onAction: !hasFolders
                  ? null
                  : () => setState(() {
                      if (anyCollapsed) {
                        _collapsed.clear();
                      } else {
                        _collapsed.addAll(groups);
                      }
                    }),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 24),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return switch (entry) {
                _FolderRow row => _FolderHeaderTile(
                  entry: row,
                  onToggle: () => _toggle(row.groupKey),
                ),
                _TrackRow row => TrackRow(
                  work: widget.work,
                  tracks: widget.tracks,
                  track: row.track,
                  showGroupLabel: row.showGroupLabel,
                ),
                _DocumentHeader row => _DocumentHeaderTile(
                  entry: row,
                  onToggle: () =>
                      setState(() => _docsExpanded = !_docsExpanded),
                ),
                _ScriptNodeRow row => ScriptRow(node: row.node),
              };
            },
          ),
        ),
      ],
    );
  }

  void _toggle(String groupKey) {
    setState(() {
      if (!_collapsed.remove(groupKey)) {
        _collapsed.add(groupKey);
      }
    });
  }

  List<_TrackEntry> _buildEntries() {
    final tracks = widget.tracks;
    final entries = <_TrackEntry>[];
    final groupLabels = <String>{
      for (final track in tracks)
        if (track.groupLabel.isNotEmpty) track.groupLabel,
    };
    if (tracks.isNotEmpty) {
      // 去重后通常只剩一个语言/格式目录：直接扁平展示，避免多余的分组标题。
      if (groupLabels.length == 1 &&
          tracks.every((track) => track.groupLabel == groupLabels.first)) {
        for (final track in tracks) {
          entries.add(_TrackRow(track, showGroupLabel: true));
        }
      } else {
        final counts = <String, int>{};
        for (final track in tracks) {
          final label = track.groupLabel;
          counts[label] = (counts[label] ?? 0) + 1;
        }
        String? lastGroup;
        for (final track in tracks) {
          final label = track.groupLabel;
          if (label.isNotEmpty && label != lastGroup) {
            final path = track.groupPath;
            entries.add(
              _FolderRow(
                groupKey: label,
                title: path.isNotEmpty ? path.last : label,
                subtitle: path.length > 1
                    ? path.sublist(0, path.length - 1).join(' / ')
                    : '',
                count: counts[label] ?? 0,
                collapsed: _collapsed.contains(label),
              ),
            );
            lastGroup = label;
          } else if (label.isEmpty) {
            lastGroup = null;
          }
          if (label.isEmpty || !_collapsed.contains(label)) {
            entries.add(_TrackRow(track));
          }
        }
      }
    }
    // 台本文档（.txt/.md 等）附在曲目之后，默认折叠，点击标题展开。
    if (widget.scripts.isNotEmpty) {
      entries.add(
        _DocumentHeader(count: widget.scripts.length, expanded: _docsExpanded),
      );
      if (_docsExpanded) {
        for (final node in widget.scripts) {
          entries.add(_ScriptNodeRow(node));
        }
      }
    }
    return entries;
  }
}

sealed class _TrackEntry {
  const _TrackEntry();
}

class _FolderRow extends _TrackEntry {
  const _FolderRow({
    required this.groupKey,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.collapsed,
  });

  final String groupKey;
  final String title;
  final String subtitle;
  final int count;
  final bool collapsed;
}

class _TrackRow extends _TrackEntry {
  const _TrackRow(this.track, {this.showGroupLabel = false});

  final PlayableTrack track;

  /// 扁平展示时在行内补充「所属目录」小字。
  final bool showGroupLabel;
}

/// 「文档 / 台本」小节标题。
class _DocumentHeader extends _TrackEntry {
  const _DocumentHeader({required this.count, required this.expanded});

  final int count;
  final bool expanded;
}

/// 单个台本文档节点行。
class _ScriptNodeRow extends _TrackEntry {
  const _ScriptNodeRow(this.node);

  final TrackNode node;
}

class _FolderHeaderTile extends StatelessWidget {
  const _FolderHeaderTile({required this.entry, required this.onToggle});

  final _FolderRow entry;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(
          children: [
            Icon(
              entry.collapsed
                  ? Icons.folder_rounded
                  : Icons.folder_open_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  if (entry.subtitle.isNotEmpty)
                    Text(
                      entry.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              '${entry.count} 首',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              entry.collapsed
                  ? Icons.expand_more_rounded
                  : Icons.expand_less_rounded,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// 「文档 / 台本」小节标题。
class _DocumentHeaderTile extends StatelessWidget {
  const _DocumentHeaderTile({required this.entry, required this.onToggle});

  final _DocumentHeader entry;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Row(
          children: [
            Icon(
              Icons.description_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text('文档 / 台本', style: theme.textTheme.titleSmall)),
            Text(
              '共 ${entry.count} 个',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              entry.expanded
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// 台本文档行：点击或长按可「查看/翻译文档」。
class ScriptRow extends StatelessWidget {
  const ScriptRow({super.key, required this.node});

  final TrackNode node;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void open() => showScriptDocumentSheet(context, node: node);
    final size = node.sizeBytes;
    return InkWell(
      onTap: open,
      onLongPress: () => showScriptActionsSheet(context, node: node),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Icon(
                Icons.article_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    node.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      '台本 / 文本文档',
                      if (size != null && size > 0) FormatUtils.bytes(size),
                    ].join(' · '),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '查看/翻译文档',
              onPressed: open,
              icon: const Icon(Icons.translate_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}

/// 台本文档操作面板：查看/翻译文档、复制文件名。
Future<void> showScriptActionsSheet(
  BuildContext context, {
  required TrackNode node,
}) async {
  final pageContext = context;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      void close() => Navigator.of(sheetContext).pop();
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    node.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '台本 / 文本文档',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.translate_rounded),
              title: const Text('查看/翻译文档'),
              subtitle: const Text('查看原文，或生成/查看译文'),
              onTap: () {
                close();
                showScriptDocumentSheet(pageContext, node: node);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('复制文件名'),
              onTap: () async {
                close();
                await Clipboard.setData(ClipboardData(text: node.title));
                if (!pageContext.mounted) return;
                showSnack(pageContext, '已复制文件名');
              },
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      );
    },
  );
}

/// 单个曲目行：序号 / 标题 / 时长 / 字幕徽章 / 下载状态 / 播放按钮。
///
/// 仅依赖 Selector 刷新「当前播放」与「下载状态」，不触发整个详情页重建。
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.work,
    required this.tracks,
    required this.track,
    this.showGroupLabel = false,
  });

  final Work work;
  final List<PlayableTrack> tracks;
  final PlayableTrack track;

  /// 扁平展示时在行内显示所属目录小字。
  final bool showGroupLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<PlaybackController, bool>(
      selector: (_, controller) => controller.current?.trackKey == track.key,
      builder: (context, isCurrent, _) {
        return InkWell(
          onTap: () => playTrackAt(context, work, tracks, track.index),
          onLongPress: () => showTrackActionsSheet(
            context,
            work: work,
            tracks: tracks,
            track: track,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                SizedBox(
                  width: 34,
                  child: Center(
                    child: isCurrent
                        ? Icon(
                            Icons.graphic_eq_rounded,
                            size: 18,
                            color: theme.colorScheme.primary,
                          )
                        : Text(
                            '${track.index + 1}'.padLeft(2, '0'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AutoTranslatedText(
                        text: track.title,
                        scene: TranslationScene.fileName,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: isCurrent ? theme.colorScheme.primary : null,
                        ),
                        originalStyle: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: isCurrent ? theme.colorScheme.primary : null,
                        ),
                        showOriginal: true,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          if (track.durationSeconds > 0)
                            Text(
                              FormatUtils.duration(track.duration),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          if (track.hasSubtitle) ...[
                            const SizedBox(width: 8),
                            const _SubtitleTag(),
                          ],
                          if (isCurrent) ...[
                            const SizedBox(width: 8),
                            Text(
                              '播放中',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                          if (showGroupLabel &&
                              track.groupLabel.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                track.groupLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.75),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                _TrackDownloadIndicator(track: track),
                IconButton(
                  tooltip: '播放',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      playTrackAt(context, work, tracks, track.index),
                  icon: Icon(
                    Icons.play_arrow_rounded,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SubtitleTag extends StatelessWidget {
  const _SubtitleTag();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '字幕',
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onPrimaryContainer,
          fontSize: 10,
          fontWeight: FontWeight.w700,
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
              size: 18,
              color: theme.colorScheme.primary,
            ),
          );
        }
        if (task != null && task.status.isActive) {
          return SizedBox(
            width: 20,
            height: 20,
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
              size: 18,
              color: theme.colorScheme.error,
            ),
          );
        }
        return const SizedBox(width: 20);
      },
    );
  }
}

/// 曲目操作面板：长按曲目或点击行尾按钮时打开。
Future<void> showTrackActionsSheet(
  BuildContext context, {
  required Work work,
  required List<PlayableTrack> tracks,
  required PlayableTrack track,
}) async {
  final pageContext = context;
  final playback = pageContext.read<PlaybackController>();
  final downloads = pageContext.read<DownloadsState>();
  final settings = pageContext.read<AppServices>().settings;
  final task = downloads.taskFor(track.key);
  final downloaded = downloads.isTrackDownloaded(track.key);
  final isActive = task?.status.isActive ?? false;
  final isCompleted = downloaded || task?.status == DownloadStatus.completed;

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      void close() => Navigator.of(sheetContext).pop();
      Widget item({
        required IconData icon,
        required String label,
        Color? color,
        required Future<void> Function() onTap,
      }) {
        return ListTile(
          leading: Icon(icon, color: color),
          title: Text(
            label,
            style: color == null ? null : TextStyle(color: color),
          ),
          onTap: () {
            close();
            unawaited(onTap());
          },
        );
      }

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(sheetContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (track.durationSeconds > 0)
                          FormatUtils.duration(track.duration),
                        '第 ${track.index + 1} 首',
                        if (track.hasSubtitle) '有字幕',
                        if (track.groupLabel.isNotEmpty) track.groupLabel,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(sheetContext).textTheme.bodySmall
                          ?.copyWith(
                            color: Theme.of(
                              sheetContext,
                            ).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              item(
                icon: Icons.play_arrow_rounded,
                label: '立即播放',
                onTap: () =>
                    playTrackAt(pageContext, work, tracks, track.index),
              ),
              item(
                icon: Icons.skip_next_rounded,
                label: '下一首播放',
                onTap: () async {
                  await playback.addNext(
                    buildPlaybackTrack(
                      work: work,
                      playableTrack: track,
                      trackCount: tracks.length,
                      coverUrl: work.coverUrl,
                    ),
                  );
                  if (!pageContext.mounted) return;
                  showSnack(pageContext, '已插入到下一首播放');
                },
              ),
              item(
                icon: Icons.playlist_add_rounded,
                label: '加入播放队列',
                onTap: () async {
                  await playback.addToQueue(
                    buildPlaybackTrack(
                      work: work,
                      playableTrack: track,
                      trackCount: tracks.length,
                      coverUrl: work.coverUrl,
                    ),
                  );
                  if (!pageContext.mounted) return;
                  showSnack(pageContext, '已加入播放队列');
                },
              ),
              if (isActive)
                item(
                  icon: Icons.stop_circle_outlined,
                  label: '取消下载',
                  color: Theme.of(pageContext).colorScheme.error,
                  onTap: () async {
                    if (task != null) await downloads.cancelTask(task.id);
                    if (!pageContext.mounted) return;
                    showSnack(pageContext, '已取消下载');
                  },
                )
              else if (isCompleted)
                item(
                  icon: Icons.delete_outline_rounded,
                  label: '删除下载',
                  color: Theme.of(pageContext).colorScheme.error,
                  onTap: () async {
                    await downloads.deleteTrack(track.key);
                    if (!pageContext.mounted) return;
                    showSnack(pageContext, '已删除下载');
                  },
                )
              else
                item(
                  icon: Icons.download_rounded,
                  label: '下载此曲',
                  onTap: () async {
                    await downloads.downloadTrack(
                      work,
                      track,
                      includeSubtitle: settings.downloadSubtitles,
                    );
                    if (!pageContext.mounted) return;
                    showSnack(pageContext, '已加入下载队列');
                  },
                ),
              item(
                icon: Icons.auto_awesome_rounded,
                label: '生成 ASR 歌词',
                onTap: () =>
                    showAsrSheet(pageContext, work: work, track: track),
              ),
              item(
                icon: Icons.copy_rounded,
                label: '复制曲目名',
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: track.rawTitle));
                  if (!pageContext.mounted) return;
                  showSnack(pageContext, '已复制曲目名');
                },
              ),
              SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
            ],
          ),
        ),
      );
    },
  );
}
