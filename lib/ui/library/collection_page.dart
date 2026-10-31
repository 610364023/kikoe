import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';
import 'history_tile.dart';
import 'library_work_grid.dart';
import 'playlist_cover.dart';
import 'playlist_detail_page.dart';
import 'playlist_picker_sheet.dart';

enum _FavoriteAction { open, addToPlaylist, remove }

enum _PlaylistAction { rename, delete }

enum _HistoryAction { open, continueListening, remove }

/// 收藏页：收藏 / 歌单 / 历史 三个 Tab。
class CollectionPage extends StatefulWidget {
  const CollectionPage({super.key});

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_handleTabChange);
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_handleTabChange)
      ..dispose();
    super.dispose();
  }

  void _handleTabChange() {
    if (_tabController.index != _index) {
      setState(() => _index = _tabController.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('收藏'),
        actions: [
          // 收藏 / 歌单两个 Tab 提供卡片流 / 列表布局切换；历史固定为列表行。
          if (_index != 2)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: WorkLayoutToggle(dense: true),
            ),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '收藏'),
            Tab(text: '歌单'),
            Tab(text: '历史'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [_FavoritesTab(), _PlaylistsTab(), _HistoryTab()],
      ),
      floatingActionButton: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: _index == 1
            ? FloatingActionButton.extended(
                key: const ValueKey<String>('new-playlist'),
                onPressed: () => _createPlaylist(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('新建歌单'),
              )
            : const SizedBox.shrink(key: ValueKey<String>('no-fab')),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 收藏 Tab
// ---------------------------------------------------------------------------

class _FavoritesTab extends StatelessWidget {
  const _FavoritesTab();

  @override
  Widget build(BuildContext context) {
    return Selector<CollectionState, List<FavoriteEntry>>(
      selector: (_, state) => state.favorites,
      builder: (context, favorites, _) {
        if (favorites.isEmpty) {
          return const EmptyState(
            title: '还没有收藏',
            subtitle: '在作品详情页点击右上角的 ♥ 收藏喜欢的作品，就会出现在这里',
            icon: Icons.favorite_border_rounded,
          );
        }
        return LibraryWorkGrid(
          works: [for (final entry in favorites) entry.work],
          onTapWork: (work) => AppRoutes.openWork(context, work),
          onLongPressWork: (work) => _showFavoriteActions(context, work),
        );
      },
    );
  }

  Future<void> _showFavoriteActions(BuildContext context, Work work) async {
    final action = await showModalBottomSheet<_FavoriteAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(work: work),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('查看详情'),
              onTap: () => Navigator.of(sheetContext).pop(_FavoriteAction.open),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('添加到歌单'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_FavoriteAction.addToPlaylist),
            ),
            ListTile(
              leading: Icon(
                Icons.favorite_border_rounded,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                '取消收藏',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_FavoriteAction.remove),
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _FavoriteAction.open:
        await AppRoutes.openWork(context, work);
      case _FavoriteAction.addToPlaylist:
        await showAddToPlaylistSheet(context, work);
      case _FavoriteAction.remove:
        await _confirmRemoveFavorite(context, work);
    }
  }

  Future<void> _confirmRemoveFavorite(BuildContext context, Work work) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('取消收藏'),
        content: Text('确定将「${work.title}」从收藏中移除吗？'),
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
    await context.read<CollectionState>().removeFavorite(work.id);
    if (!context.mounted) return;
    showSnack(context, '已取消收藏');
  }
}

// ---------------------------------------------------------------------------
// 歌单 Tab
// ---------------------------------------------------------------------------

class _PlaylistsTab extends StatelessWidget {
  const _PlaylistsTab();

  @override
  Widget build(BuildContext context) {
    return Selector<CollectionState, List<LocalPlaylist>>(
      selector: (_, state) => state.playlists,
      builder: (context, playlists, _) {
        if (playlists.isEmpty) {
          return EmptyState(
            title: '还没有歌单',
            subtitle: '点击右下角「新建歌单」，把收藏的作品分类整理',
            icon: Icons.queue_music_rounded,
            actionLabel: '新建歌单',
            onAction: () => _createPlaylist(context),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          itemCount: playlists.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final playlist = playlists[index];
            return _PlaylistTile(
              playlist: playlist,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlaylistDetailPage(playlistId: playlist.id),
                ),
              ),
              onMenu: () => _showPlaylistActions(context, playlist),
            );
          },
        );
      },
    );
  }

  Future<void> _showPlaylistActions(
    BuildContext context,
    LocalPlaylist playlist,
  ) async {
    final action = await showModalBottomSheet<_PlaylistAction>(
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
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${playlist.length} 个作品 · 更新于 ${FormatUtils.relative(playlist.updatedAt.toIso8601String())}',
                    style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color: Theme.of(
                        sheetContext,
                      ).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('重命名歌单'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PlaylistAction.rename),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                '删除歌单',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PlaylistAction.delete),
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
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
        await _confirmDeletePlaylist(context, playlist);
    }
  }

  Future<void> _confirmDeletePlaylist(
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
    showSnack(context, '已删除歌单「${playlist.name}」');
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.playlist,
    required this.onTap,
    required this.onMenu,
  });

  final LocalPlaylist playlist;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMenu,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              PlaylistCover(playlist: playlist, size: 64, borderRadius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${playlist.length} 个作品 · 更新于 ${FormatUtils.relative(playlist.updatedAt.toIso8601String())}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '歌单操作',
                onPressed: onMenu,
                icon: const Icon(Icons.more_horiz_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 历史 Tab
// ---------------------------------------------------------------------------

class _HistoryTab extends StatelessWidget {
  const _HistoryTab();

  @override
  Widget build(BuildContext context) {
    return Selector<CollectionState, List<HistoryEntry>>(
      selector: (_, state) => state.history,
      builder: (context, history, _) {
        if (history.isEmpty) {
          return const EmptyState(
            title: '暂无播放记录',
            subtitle: '播放过的作品会出现在这里，方便下次继续收听',
            icon: Icons.history_rounded,
          );
        }
        return Column(
          children: [
            SectionHeader(
              title: '最近播放',
              subtitle: '共 ${history.length} 条',
              actionLabel: '清空',
              onAction: () => _confirmClearHistory(context),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: history.length,
                itemBuilder: (context, index) {
                  final entry = history[index];
                  return HistoryTile(
                    entry: entry,
                    onTap: () => AppRoutes.openWork(context, entry.work),
                    onContinue: () => AppRoutes.openWork(context, entry.work),
                    onLongPress: () => _showHistoryActions(context, entry),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showHistoryActions(
    BuildContext context,
    HistoryEntry entry,
  ) async {
    final action = await showModalBottomSheet<_HistoryAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(work: entry.work, subtitle: entry.trackTitle),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('查看详情'),
              onTap: () => Navigator.of(sheetContext).pop(_HistoryAction.open),
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline_rounded),
              title: const Text('继续收听'),
              onTap: () => Navigator.of(
                sheetContext,
              ).pop(_HistoryAction.continueListening),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                '从历史中移除',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_HistoryAction.remove),
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _HistoryAction.open:
      case _HistoryAction.continueListening:
        await AppRoutes.openWork(context, entry.work);
      case _HistoryAction.remove:
        await context.read<CollectionState>().removeHistory(entry.work.id);
        if (!context.mounted) return;
        showSnack(context, '已从历史中移除');
    }
  }

  Future<void> _confirmClearHistory(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空播放历史'),
        content: const Text('确定清空全部播放历史吗？此操作不可撤销。'),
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
    await context.read<CollectionState>().clearHistory();
    if (!context.mounted) return;
    showSnack(context, '播放历史已清空');
  }
}

// ---------------------------------------------------------------------------
// 公共组件
// ---------------------------------------------------------------------------

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.work, this.subtitle});

  final Work work;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            work.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 3),
          Text(
            subtitle != null && subtitle!.isNotEmpty
                ? subtitle!
                : (work.displayCircle.isEmpty
                      ? work.workNo
                      : work.displayCircle),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _createPlaylist(BuildContext context) async {
  final name = await showPlaylistNameDialog(context);
  if (name == null || !context.mounted) return;
  final playlist = await context.read<CollectionState>().createPlaylist(name);
  if (!context.mounted) return;
  showSnack(context, '已创建歌单「${playlist.name}」');
}
