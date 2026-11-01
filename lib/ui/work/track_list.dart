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
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import '../translation/translated_file_name.dart';
import 'script_document_sheet.dart';
import 'work_actions.dart';

/// 详情页内容列表：普通目录树。
///
/// - 文件夹行可折叠（缩进 + 图标 + 名称 + 数量）；
/// - 音频文件为普通列表行（序号/标题/时长/字幕徽章/下载状态，点击播放、长按菜单）；
/// - 字幕 / 歌词文件（.vtt/.lrc/.srt/.ass/.ssa 等）不显示、不可点开；
/// - 文本台本（.txt/.md 等）显示为文档行，点击打开文档查看器。
class TrackListSection extends StatefulWidget {
  const TrackListSection({
    super.key,
    required this.work,
    required this.tracks,
    required this.nodes,
  });

  final Work work;
  final List<PlayableTrack> tracks;

  /// `/tracks` 返回的原始文件树（含文件夹、音频、字幕、台本、图片）。
  final List<TrackNode> nodes;

  @override
  State<TrackListSection> createState() => _TrackListSectionState();
}

class _TrackListSectionState extends State<TrackListSection> {
  /// 已折叠的文件夹（以「a/b」式路径为 key，避免同名文件夹串味）。
  final Set<String> _collapsedFolders = <String>{};

  Map<String, PlayableTrack> get _tracksByKey => <String, PlayableTrack>{
    for (final track in widget.tracks) track.key: track,
  };

  _TreeBuildResult _buildTree(Map<String, PlayableTrack> tracksByKey) {
    final entries = <_TreeEntry>[];
    final folderKeys = <String>[];

    bool hasVisible(TrackNode node) {
      if (node.isFolder) return node.children.any(hasVisible);
      if (node.isAudio) return tracksByKey.containsKey(node.key);
      if (node.isScriptFile) return true;
      // 字幕/歌词/图片等不显示。
      return false;
    }

    int countAudio(TrackNode node) {
      if (node.isAudio) return 1;
      if (node.isFolder) {
        return node.children.fold<int>(0, (sum, c) => sum + countAudio(c));
      }
      return 0;
    }

    int countDocs(TrackNode node) {
      if (node.isScriptFile) return 1;
      if (node.isFolder) {
        return node.children.fold<int>(0, (sum, c) => sum + countDocs(c));
      }
      return 0;
    }

    void visit(List<TrackNode> siblings, List<String> path, int depth) {
      for (final node in siblings) {
        if (node.isFolder) {
          if (!hasVisible(node)) continue;
          final folderPath = [...path, node.title];
          final key = folderPath.join('/');
          folderKeys.add(key);
          final collapsed = _collapsedFolders.contains(key);
          entries.add(
            _FolderEntry(
              key: key,
              title: node.title,
              depth: depth,
              audioCount: countAudio(node),
              docCount: countDocs(node),
              collapsed: collapsed,
            ),
          );
          if (!collapsed) visit(node.children, folderPath, depth + 1);
        } else if (node.isAudio) {
          final track = tracksByKey[node.key];
          if (track != null) {
            entries.add(_AudioEntry(track: track, depth: depth));
          }
        } else if (node.isScriptFile) {
          entries.add(_DocumentEntry(node: node, depth: depth));
        }
      }
    }

    visit(widget.nodes, const <String>[], 0);
    return _TreeBuildResult(entries: entries, folderKeys: folderKeys);
  }

  void _toggleFolder(String key) {
    setState(() {
      if (!_collapsedFolders.remove(key)) _collapsedFolders.add(key);
    });
  }

  @override
  Widget build(BuildContext context) {
    final trees = _buildTree(_tracksByKey);
    final entries = trees.entries;
    final hasAudio = widget.tracks.isNotEmpty;
    final docs = entries.whereType<_DocumentEntry>().length;
    if (entries.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: EmptyState(
            title: '暂无可播放内容',
            subtitle: '该作品可能只有图片或字幕文件',
            icon: Icons.music_off_rounded,
            compact: true,
          ),
        ),
      );
    }
    final allCollapsed =
        trees.folderKeys.isNotEmpty &&
        trees.folderKeys.every(_collapsedFolders.contains);
    final total = widget.tracks.fold<Duration>(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
    final subtitleParts = [
      '共 ${widget.tracks.length} 首',
      if (total > Duration.zero) FormatUtils.durationShort(total.inSeconds),
      if (docs > 0) '$docs 个文档',
    ];

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: SectionHeader(
            title: hasAudio ? '曲目' : '文档',
            subtitle: subtitleParts.join(' · '),
            actionLabel: trees.folderKeys.isEmpty
                ? null
                : (allCollapsed ? '全部展开' : '全部折叠'),
            onAction: trees.folderKeys.isEmpty
                ? null
                : () => setState(() {
                    if (allCollapsed) {
                      _collapsedFolders.clear();
                    } else {
                      _collapsedFolders.addAll(trees.folderKeys);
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
                _FolderEntry row => _FolderTile(
                  entry: row,
                  onToggle: () => _toggleFolder(row.key),
                ),
                _AudioEntry row => TrackRow(
                  work: widget.work,
                  tracks: widget.tracks,
                  track: row.track,
                  depth: row.depth,
                ),
                _DocumentEntry row => ScriptRow(
                  node: row.node,
                  depth: row.depth,
                ),
              };
            },
          ),
        ),
      ],
    );
  }
}

class _TreeBuildResult {
  const _TreeBuildResult({required this.entries, required this.folderKeys});

  final List<_TreeEntry> entries;
  final List<String> folderKeys;
}

sealed class _TreeEntry {
  const _TreeEntry({required this.depth});

  final int depth;
}

class _FolderEntry extends _TreeEntry {
  const _FolderEntry({
    required this.key,
    required this.title,
    required super.depth,
    required this.audioCount,
    required this.docCount,
    required this.collapsed,
  });

  final String key;
  final String title;
  final int audioCount;
  final int docCount;
  final bool collapsed;
}

class _AudioEntry extends _TreeEntry {
  const _AudioEntry({required this.track, required super.depth});

  final PlayableTrack track;
}

class _DocumentEntry extends _TreeEntry {
  const _DocumentEntry({required this.node, required super.depth});

  final TrackNode node;
}

double _indentFor(int depth) => 12 + depth * 18;

/// 文件夹行：缩进 + 图标 + 名称 + 数量，点击折叠/展开。
class _FolderTile extends StatelessWidget {
  const _FolderTile({required this.entry, required this.onToggle});

  final _FolderEntry entry;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final countLabel = entry.audioCount > 0
        ? '${entry.audioCount} 首'
        : '${entry.docCount} 个';
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: EdgeInsets.fromLTRB(_indentFor(entry.depth), 10, 12, 6),
        child: Row(
          children: [
            Icon(
              entry.collapsed
                  ? Icons.folder_rounded
                  : Icons.folder_open_rounded,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              countLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 2),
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

/// 台本文档行：点击打开文档查看器，长按「查看/翻译文档 / 复制文件名」。
class ScriptRow extends StatelessWidget {
  const ScriptRow({super.key, required this.node, this.depth = 0});

  final TrackNode node;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void open() => showScriptDocumentSheet(context, node: node);
    final size = node.sizeBytes;
    return InkWell(
      onTap: open,
      onLongPress: () => showScriptActionsSheet(context, node: node),
      child: Padding(
        padding: EdgeInsets.fromLTRB(_indentFor(depth), 8, 4, 8),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Icon(
                Icons.article_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 6),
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
              icon: const Icon(Icons.menu_book_rounded, size: 20),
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
              leading: const Icon(Icons.menu_book_rounded),
              title: const Text('查看/翻译文档'),
              subtitle: const Text('查看原文，或按需翻译'),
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

/// 单个音频文件行：序号 / 标题 / 时长 / 字幕徽章 / 下载状态 / 播放按钮。
///
/// 仅依赖 Selector 刷新「当前播放」与「下载状态」，不触发整个详情页重建。
class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.work,
    required this.tracks,
    required this.track,
    this.depth = 0,
  });

  final Work work;
  final List<PlayableTrack> tracks;
  final PlayableTrack track;

  /// 目录树缩进层级。
  final int depth;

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
            padding: EdgeInsets.fromLTRB(_indentFor(depth), 8, 4, 8),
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
                      TranslatedFileName(
                        name: track.title,
                        maxLines: 2,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: isCurrent ? theme.colorScheme.primary : null,
                        ),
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


