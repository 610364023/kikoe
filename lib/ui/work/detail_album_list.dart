import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../services/translation/translation_models.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/playback_source_state.dart';
import '../../state/playlist_state.dart';
import '../common/states.dart';
import '../../data/models/playback_track.dart';
import '../library/playlist_picker_sheet.dart';
import '../translation/translated_text.dart';

/// 专辑模式：纵向排列当前作品的专门播放列表。
///
/// 每个列表：名称 + 整列表播放 + 更多菜单（重命名/删除）；条目有序号、
/// 译文名（playlistTrack 场景，可切原文）、右侧小灰字时长，点击从该条开始播放。
class AlbumPlaylistList extends StatelessWidget {
  const AlbumPlaylistList({
    super.key,
    required this.workId,
    required this.workTitle,
    required this.playlists,
    required this.showOriginalNames,
  });

  final int workId;
  final String workTitle;
  final List<DedicatedPlaylist> playlists;
  final bool showOriginalNames;

  @override
  Widget build(BuildContext context) {
    if (playlists.isEmpty) {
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
        for (final playlist in playlists)
          _PlaylistCard(
            key: ValueKey<String>('album-playlist-${playlist.id}'),
            workId: workId,
            workTitle: workTitle,
            playlist: playlist,
            showOriginalNames: showOriginalNames,
          ),
      ],
    );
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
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
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${playlist.entries.length} 个文件',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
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
                icon: const Icon(Icons.play_circle_fill_rounded, size: 26),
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
          const SizedBox(height: 4),
          if (playlist.entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '空列表',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var i = 0; i < playlist.entries.length; i++)
              _TrackRow(
                key: ValueKey<String>('album-track-${playlist.id}-$i'),
                entry: playlist.entries[i],
                index: i,
                showOriginalNames: showOriginalNames,
                onTap: () => _playFrom(context, i),
              ),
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

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    super.key,
    required this.entry,
    required this.index,
    required this.showOriginalNames,
    required this.onTap,
  });

  final PlaylistEntry entry;
  final int index;
  final bool showOriginalNames;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nameStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.35);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '${index + 1}.',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: showOriginalNames
                  ? Text(entry.trackTitle, softWrap: true, style: nameStyle)
                  : AutoTranslatedText(
                      text: entry.trackTitle,
                      scene: TranslationScene.playlistTrack,
                      style: nameStyle,
                      showOriginal: false,
                    ),
            ),
            const SizedBox(width: 10),
            Text(
              FormatUtils.duration(entry.duration),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
