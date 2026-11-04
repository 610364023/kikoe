import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/playback_source_state.dart';
import '../../state/playlist_state.dart';
import '../common/states.dart';
import '../library/playlist_picker_sheet.dart';
import '../translation/translated_text.dart';
import 'work_actions.dart';

/// 专辑模式：默认曲目列表（置顶）+ 当前作品的专门播放列表卡片。
///
/// - [defaultTracks]（= 播放全部按钮使用的主曲目列表）始终先在顶部以编号
///   条目展示，无标题行/数量/播放全部/更多菜单；点击从该条播放默认列表。
/// - [playlists] 每个列表：名称 + 整列表播放 + 更多菜单（重命名/删除）；
///   条目有序号、译文名（playlistTrack 场景，可切原文）、右侧小灰字时长，
///   点击从该条开始播放。
class AlbumPlaylistList extends StatelessWidget {
  const AlbumPlaylistList({
    super.key,
    required this.work,
    required this.defaultTracks,
    required this.playlists,
    required this.showOriginalNames,
  });

  final Work work;
  final List<PlayableTrack> defaultTracks;
  final List<DedicatedPlaylist> playlists;
  final bool showOriginalNames;

  @override
  Widget build(BuildContext context) {
    if (defaultTracks.isEmpty && playlists.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: EmptyState(
          title: '暂无播放列表',
          subtitle: '长按原始文件多选，即可新建该作品的播放列表',
          icon: Icons.queue_music_rounded,
          compact: true,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (defaultTracks.isNotEmpty)
          _DefaultTrackList(
            work: work,
            tracks: defaultTracks,
            showOriginalNames: showOriginalNames,
          ),
        for (final playlist in playlists)
          _PlaylistCard(
            key: ValueKey<String>('album-playlist-${playlist.id}'),
            workId: work.id,
            workTitle: work.title,
            playlist: playlist,
            showOriginalNames: showOriginalNames,
          ),
      ],
    );
  }
}

/// 置顶的默认曲目列表：只有编号条目，没有标题/操作行。
class _DefaultTrackList extends StatelessWidget {
  const _DefaultTrackList({
    required this.work,
    required this.tracks,
    required this.showOriginalNames,
  });

  final Work work;
  final List<PlayableTrack> tracks;
  final bool showOriginalNames;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tracks.length; i++) ...[
            if (i > 0)
              Divider(
                height: 0.6,
                thickness: 0.6,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            _NumberedTrackRow(
              key: ValueKey<String>('album-default-track-$i'),
              title: tracks[i].title,
              duration: tracks[i].duration,
              index: i,
              showOriginalNames: showOriginalNames,
              onTap: () => _playDefault(context, i),
            ),
          ],
        ],
      ),
    );
  }

  void _playDefault(BuildContext context, int index) {
    // 默认列表不是命名播放列表：清除播放来源列表名，
    // 再按「播放全部」相同的方式播放主曲目列表。
    context.read<PlaybackSourceState>().setPlaylistName(null);
    unawaited(playTrackAt(context, work, tracks, index));
  }
}

enum _PlaylistAction { rename, delete }

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    super.key,
    required this.workId,
    required this.workTitle,
    required this.playlist,
    required this.showOriginalNames,
  });

  final int workId;
  final String workTitle;
  final DedicatedPlaylist playlist;
  final bool showOriginalNames;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final countLabel = playlist.entries.isEmpty
        ? '0 项'
        : '${playlist.entries.length} 项 · ${FormatUtils.duration(playlist.totalDuration)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      softWrap: true,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      countLabel,
                      softWrap: true,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 13.5,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '播放列表',
                visualDensity: VisualDensity.compact,
                onPressed: playlist.entries.isEmpty
                    ? null
                    : () => _playFrom(context, 0),
                icon: const Icon(Icons.play_circle_fill_rounded, size: 28),
              ),
              PopupMenuButton<_PlaylistAction>(
                tooltip: '列表操作',
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                onSelected: (action) => _onAction(context, action),
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: _PlaylistAction.rename,
                    child: Row(
                      children: [
                        Icon(Icons.edit_rounded, size: 20),
                        SizedBox(width: 12),
                        Text('重命名'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: _PlaylistAction.delete,
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline_rounded, size: 20),
                        SizedBox(width: 12),
                        Text('删除'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (playlist.entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '空列表',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var i = 0; i < playlist.entries.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 0.6,
                  thickness: 0.6,
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.35,
                  ),
                ),
              _NumberedTrackRow(
                key: ValueKey<String>('album-track-${playlist.id}-$i'),
                title: playlist.entries[i].trackTitle,
                duration: playlist.entries[i].duration,
                index: i,
                showOriginalNames: showOriginalNames,
                onTap: () => _playFrom(context, i),
              ),
            ],
        ],
      ),
    );
  }

  void _playFrom(BuildContext context, int startIndex) {
    if (playlist.entries.isEmpty) return;
    // 记录播放来源列表名（播放页顶栏 / 迷你播放器显示列表名）。
    context.read<PlaybackSourceState>().setPlaylistName(playlist.name);
    final playback = context.read<PlaybackController>();
    final tracks = <PlaybackTrack>[
      for (var i = 0; i < playlist.entries.length; i++)
        playlist.entries[i].toPlaybackTrack(index: i),
    ];
    playback.playQueue(tracks, startIndex: startIndex);
  }

  Future<void> _onAction(BuildContext context, _PlaylistAction action) async {
    final pageContext = context;
    final state = pageContext.read<PlaylistState>();
    switch (action) {
      case _PlaylistAction.rename:
        final name = await showPlaylistNameDialog(
          pageContext,
          title: '重命名播放列表',
          confirmLabel: '保存',
          hint: '输入列表名称',
          initialName: playlist.name,
        );
        if (name == null || !pageContext.mounted) return;
        await state.renamePlaylist(playlist.id, name);
        if (!pageContext.mounted) return;
        showSnack(pageContext, '已重命名');
      case _PlaylistAction.delete:
        final confirmed = await showDialog<bool>(
          context: pageContext,
          builder: (dialogContext) => AlertDialog(
            title: const Text('删除播放列表'),
            content: Text('确定删除「${playlist.name}」吗？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('删除'),
              ),
            ],
          ),
        );
        if (confirmed != true || !pageContext.mounted) return;
        await state.deletePlaylist(playlist.id);
        if (!pageContext.mounted) return;
        showSnack(pageContext, '已删除播放列表');
    }
  }
}

/// 编号 + 曲目名 + 时长行（默认列表与命名列表共用）。
///
/// 编号字号 15、灰色 onSurfaceVariant、固定宽 34 右对齐；编号/名称/时长
/// 均以基线对齐，避免编号相对标题偏高。
class _NumberedTrackRow extends StatelessWidget {
  const _NumberedTrackRow({
    super.key,
    required this.title,
    required this.duration,
    required this.index,
    required this.showOriginalNames,
    required this.onTap,
  });

  final String title;
  final Duration duration;
  final int index;
  final bool showOriginalNames;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.35);
    final numberStyle = baseStyle?.copyWith(
      fontSize: 15,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final durationStyle = baseStyle?.copyWith(
      fontSize: 12.5,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            SizedBox(
              width: 34,
              child: Text(
                '${index + 1}.',
                textAlign: TextAlign.right,
                softWrap: false,
                style: numberStyle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: showOriginalNames
                  ? Text(title, softWrap: true, style: baseStyle)
                  : AutoTranslatedText(
                      text: title,
                      scene: TranslationScene.playlistTrack,
                      style: baseStyle,
                      showOriginal: false,
                    ),
            ),
            const SizedBox(width: 12),
            Text(
              FormatUtils.duration(duration),
              softWrap: false,
              style: durationStyle,
            ),
          ],
        ),
      ),
    );
  }
}
