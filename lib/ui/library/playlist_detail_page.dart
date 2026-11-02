import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/playback_source_state.dart';
import '../../state/playlist_state.dart';
import '../common/marquee_text.dart';
import '../common/states.dart';
import '../navigation/app_routes.dart';
import '../translation/translated_text.dart';
import 'playlist_picker_sheet.dart';

/// 专门播放列表详情页：命名的文件顺序表管理 + 从任意条目开始播放。
///
/// 与播放器的临时队列无关：此页展示的是用户持久维护的列表，
/// 增删/排序会立即写入 [PlaylistState] 持久化存储。
class PlaylistDetailPage extends StatefulWidget {
  const PlaylistDetailPage({super.key, required this.playlistId});

  final String playlistId;

  @override
  State<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

enum _DetailAction { rename, clear, delete }

enum _EntryAction { play, openWork, moveUp, moveDown, remove }

class _PlaylistDetailPageState extends State<PlaylistDetailPage> {
  /// 条目名是否显示原文（默认显示译文；无译文时自动回退原文）。
  bool _showOriginalNames = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PlaylistState>();
    final playlist = state.playlistById(widget.playlistId);
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('播放列表')),
        body: const EmptyState(
          title: '播放列表不存在',
          subtitle: '它可能已被删除',
          icon: Icons.queue_music_rounded,
        ),
      );
    }
    final entries = playlist.entries;
    return Scaffold(
      appBar: AppBar(
        title: const Text('播放列表'),
        actions: [
          IconButton(
            key: const ValueKey<String>('playlist-name-toggle'),
            tooltip: _showOriginalNames ? '显示译文名' : '显示原文名',
            onPressed: () =>
                setState(() => _showOriginalNames = !_showOriginalNames),
            icon: Icon(
              _showOriginalNames
                  ? Icons.translate_rounded
                  : Icons.subtitles_rounded,
            ),
          ),
          PopupMenuButton<_DetailAction>(
            key: const ValueKey<String>('playlist-detail-more'),
            tooltip: '列表操作',
            onSelected: (action) => _handleAction(context, playlist, action),
            itemBuilder: (context) => [
              const PopupMenuItem<_DetailAction>(
                key: ValueKey<String>('playlist-rename'),
                value: _DetailAction.rename,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.edit_rounded),
                  title: Text('重命名'),
                ),
              ),
              const PopupMenuItem<_DetailAction>(
                key: ValueKey<String>('playlist-clear'),
                value: _DetailAction.clear,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.playlist_remove_rounded),
                  title: Text('清空列表'),
                ),
              ),
              PopupMenuItem<_DetailAction>(
                key: const ValueKey<String>('playlist-delete'),
                value: _DetailAction.delete,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(
                    '删除列表',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context, playlist),
          Expanded(
            child: entries.isEmpty
                ? const EmptyState(
                    title: '播放列表还是空的',
                    subtitle: '在作品详情页勾选文件，选择或新建播放列表即可加入',
                    icon: Icons.queue_music_rounded,
                  )
                : _buildEntryList(context, playlist),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, DedicatedPlaylist playlist) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scopeLabel = playlist.isWorkScoped
        ? (playlist.workTitle.isEmpty ? '单作品' : playlist.workTitle)
        : '跨作品';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            playlist.name,
            softWrap: true,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              scopeLabel,
              '${playlist.length} 条',
              FormatUtils.duration(playlist.totalDuration),
            ].join(' · '),
            softWrap: true,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                key: const ValueKey<String>('playlist-play-all'),
                onPressed: playlist.entries.isEmpty
                    ? null
                    : () => _playFrom(context, playlist, 0),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text('播放全部'),
              ),
              OutlinedButton.icon(
                onPressed: playlist.entries.isEmpty
                    ? null
                    : () => _confirmClear(context, playlist),
                icon: const Icon(Icons.playlist_remove_rounded, size: 20),
                label: const Text('清空'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEntryList(BuildContext context, DedicatedPlaylist playlist) {
    final state = context.read<PlaylistState>();
    final entries = playlist.entries;
    return ReorderableListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      buildDefaultDragHandles: false,
      itemCount: entries.length,
      onReorder: (oldIndex, newIndex) =>
          state.reorderEntries(playlist.id, oldIndex, newIndex),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final row = _buildEntryTile(context, playlist, entry, index);
        return Dismissible(
          key: ValueKey<String>(
            'playlist-entry-dismiss-${entry.workId}-${entry.trackKey}',
          ),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            color: Theme.of(context).colorScheme.errorContainer,
            child: Icon(
              Icons.delete_outline_rounded,
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
          ),
          onDismissed: (_) async {
            await state.removeEntry(playlist.id, entry.trackKey);
            if (!context.mounted) return;
            showSnack(context, '已移除条目');
          },
          child: KeyedSubtree(
            key: ValueKey<String>('playlist-entry-$index'),
            child: row,
          ),
        );
      },
    );
  }

  Widget _buildEntryTile(
    BuildContext context,
    DedicatedPlaylist playlist,
    PlaylistEntry entry,
    int index,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final downloaded = entry.isDownloaded;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _playFrom(context, playlist, index),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: SizedBox(
                  width: 24,
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.only(top: 1, right: 4),
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_showOriginalNames)
                      Text(
                        entry.trackTitle,
                        softWrap: true,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      )
                    else
                      AutoTranslatedText(
                        text: entry.trackTitle,
                        scene: TranslationScene.playlistTrack,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    const SizedBox(height: 3),
                    // 单作品列表内不重复显示作品名（跨作品/混合时才显示）；
                    // 灰字作品名用单行横向滚动，避免撑高条目。
                    if (!playlist.isWorkScoped ||
                        entry.workId != playlist.workId) ...[
                      MarqueeText(
                        key: ValueKey<String>('playlist-entry-work-$index'),
                        text: entry.workTitle,
                        velocity: 18,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          FormatUtils.duration(entry.duration),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Icon(
                          downloaded
                              ? Icons.download_done_rounded
                              : Icons.cloud_outlined,
                          size: 14,
                          color: downloaded
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_EntryAction>(
                key: ValueKey<String>('playlist-entry-more-$index'),
                tooltip: '条目操作',
                onSelected: (action) =>
                    _handleEntryAction(context, playlist, entry, index, action),
                itemBuilder: (context) => [
                  const PopupMenuItem<_EntryAction>(
                    value: _EntryAction.play,
                    child: Text('从该条播放'),
                  ),
                  const PopupMenuItem<_EntryAction>(
                    value: _EntryAction.openWork,
                    child: Text('查看作品详情'),
                  ),
                  const PopupMenuItem<_EntryAction>(
                    value: _EntryAction.moveUp,
                    child: Text('上移'),
                  ),
                  const PopupMenuItem<_EntryAction>(
                    value: _EntryAction.moveDown,
                    child: Text('下移'),
                  ),
                  PopupMenuItem<_EntryAction>(
                    value: _EntryAction.remove,
                    child: Text('移除条目', style: TextStyle(color: scheme.error)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleEntryAction(
    BuildContext context,
    DedicatedPlaylist playlist,
    PlaylistEntry entry,
    int index,
    _EntryAction action,
  ) async {
    final state = context.read<PlaylistState>();
    switch (action) {
      case _EntryAction.play:
        await _playFrom(context, playlist, index);
      case _EntryAction.openWork:
        await AppRoutes.openWork(
          context,
          Work(
            id: entry.workId,
            title: entry.workTitle,
            sourceId: entry.workNo.isEmpty ? null : entry.workNo,
          ),
        );
      case _EntryAction.moveUp:
        await state.moveEntry(playlist.id, index, -1);
      case _EntryAction.moveDown:
        await state.moveEntry(playlist.id, index, 1);
      case _EntryAction.remove:
        await state.removeEntry(playlist.id, entry.trackKey);
        if (!context.mounted) return;
        showSnack(context, '已移除条目');
    }
  }

  Future<void> _playFrom(
    BuildContext context,
    DedicatedPlaylist playlist,
    int index,
  ) async {
    final entries = playlist.entries;
    if (entries.isEmpty) return;
    // 记录播放来源列表名（播放页顶栏 / 迷你播放器显示列表名）。
    context.read<PlaybackSourceState>().setPlaylistName(playlist.name);
    final queue = <PlaybackTrack>[];
    for (var i = 0; i < entries.length; i++) {
      queue.add(entries[i].toPlaybackTrack(index: i));
    }
    await context.read<PlaybackController>().playQueue(
      queue,
      startIndex: index.clamp(0, entries.length - 1),
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    DedicatedPlaylist playlist,
    _DetailAction action,
  ) async {
    final state = context.read<PlaylistState>();
    switch (action) {
      case _DetailAction.rename:
        final name = await showPlaylistNameDialog(
          context,
          title: '重命名播放列表',
          confirmLabel: '保存',
          hint: '给播放列表起个名字',
          initialName: playlist.name,
        );
        if (name == null || !context.mounted) return;
        await state.renamePlaylist(playlist.id, name);
      case _DetailAction.clear:
        await _confirmClear(context, playlist);
      case _DetailAction.delete:
        final confirmed = await _confirmDelete(context, playlist);
        if (confirmed != true || !context.mounted) return;
        await state.deletePlaylist(playlist.id);
        if (!context.mounted) return;
        Navigator.of(context).pop();
    }
  }

  Future<void> _confirmClear(
    BuildContext context,
    DedicatedPlaylist playlist,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空播放列表'),
        content: Text('确定清空「${playlist.name}」中的全部条目吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await context.read<PlaylistState>().clearEntries(playlist.id);
    if (!context.mounted) return;
    showSnack(context, '已清空「${playlist.name}」');
  }

  Future<bool?> _confirmDelete(
    BuildContext context,
    DedicatedPlaylist playlist,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除播放列表'),
        content: Text('确定删除「${playlist.name}」吗？列表内的文件不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }
}
