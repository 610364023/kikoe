import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';
import 'library_work_grid.dart';
import 'playlist_picker_sheet.dart';

enum _PlaylistAction { rename, delete }

enum _PlaylistWorkAction { open, addToPlaylist, remove }

/// 歌单详情页：网格展示歌单内作品，支持重命名 / 删除歌单、移除作品。
///
/// 歌单只是收藏的组织方式，点击作品进入作品详情页播放。
class PlaylistDetailPage extends StatelessWidget {
  const PlaylistDetailPage({super.key, required this.playlistId});

  final String playlistId;

  LocalPlaylist? _findPlaylist(List<LocalPlaylist> playlists) {
    for (final playlist in playlists) {
      if (playlist.id == playlistId) return playlist;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<CollectionState, LocalPlaylist?>(
      selector: (_, state) => _findPlaylist(state.playlists),
      builder: (context, playlist, _) {
        if (playlist == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('歌单')),
            body: const EmptyState(
              title: '歌单不存在',
              subtitle: '它可能已经被删除了',
              icon: Icons.playlist_remove_rounded,
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: WorkLayoutToggle(dense: true),
              ),
              PopupMenuButton<_PlaylistAction>(
                tooltip: '歌单操作',
                onSelected: (action) => _onAction(context, playlist, action),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _PlaylistAction.rename,
                    child: _MenuRow(icon: Icons.edit_rounded, label: '重命名歌单'),
                  ),
                  PopupMenuItem(
                    value: _PlaylistAction.delete,
                    child: _MenuRow(
                      icon: Icons.delete_outline_rounded,
                      label: '删除歌单',
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: playlist.works.isEmpty
              ? EmptyState(
                  title: '歌单还是空的',
                  subtitle: '在作品详情页点击「添加到歌单」即可放入作品',
                  icon: Icons.queue_music_rounded,
                  actionLabel: '去收藏看看',
                  onAction: () => Navigator.of(context).maybePop(),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Row(
                        children: [
                          Text(
                            '${playlist.length} 个作品',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '更新于 ${FormatUtils.relative(playlist.updatedAt.toIso8601String())}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: LibraryWorkGrid(
                        works: playlist.works,
                        onTapWork: (work) => AppRoutes.openWork(context, work),
                        onLongPressWork: (work) =>
                            _showWorkActions(context, playlist, work),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Future<void> _onAction(
    BuildContext context,
    LocalPlaylist playlist,
    _PlaylistAction action,
  ) async {
    switch (action) {
      case _PlaylistAction.rename:
        final name = await showPlaylistNameDialog(
          context,
          title: '重命名歌单',
          confirmLabel: '保存',
          initialName: playlist.name,
        );
        if (name == null || !context.mounted) return;
        await context.read<CollectionState>().renamePlaylist(playlist.id, name);
        if (!context.mounted) return;
        showSnack(context, '已重命名为「$name」');
      case _PlaylistAction.delete:
        await _confirmDelete(context, playlist);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    LocalPlaylist playlist,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除歌单'),
        content: Text('确定删除歌单「${playlist.name}」吗？歌单内的作品不会从收藏中移除。'),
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
    if (confirmed != true || !context.mounted) return;
    await context.read<CollectionState>().deletePlaylist(playlist.id);
    if (!context.mounted) return;
    Navigator.of(context).maybePop();
  }

  Future<void> _showWorkActions(
    BuildContext context,
    LocalPlaylist playlist,
    Work work,
  ) async {
    final action = await showModalBottomSheet<_PlaylistWorkAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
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
                    work.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  if (work.displayCircle.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      work.displayCircle,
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
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('查看详情'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PlaylistWorkAction.open),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('添加到其他歌单'),
              onTap: () => Navigator.of(
                sheetContext,
              ).pop(_PlaylistWorkAction.addToPlaylist),
            ),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline_rounded),
              title: const Text('从歌单移除'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PlaylistWorkAction.remove),
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _PlaylistWorkAction.open:
        await AppRoutes.openWork(context, work);
      case _PlaylistWorkAction.addToPlaylist:
        await showAddToPlaylistSheet(context, work);
      case _PlaylistWorkAction.remove:
        await _confirmRemove(context, playlist, work);
    }
  }

  Future<void> _confirmRemove(
    BuildContext context,
    LocalPlaylist playlist,
    Work work,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('从歌单移除'),
        content: Text('确定将「${work.title}」从歌单「${playlist.name}」中移除吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await context.read<CollectionState>().removeFromPlaylist(
      playlist.id,
      work.id,
    );
    if (!context.mounted) return;
    showSnack(context, '已从歌单移除');
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
    );
  }
}
