import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../state/downloads_state.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../downloads/downloads_page.dart';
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
        title: const Text('资料库'),
        actions: [
          // 收藏 Tab：云端收藏同步入口（带同步中刷新态）。
          if (_index == 0) const _FavoritesSyncButton(),
          // 下载管理二级入口（带进行中数量角标）。
          const _DownloadsEntryButton(),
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
        final canSync = context.select<CollectionState, bool>(
          (state) => state.canSyncFavorites,
        );
        return Column(
          children: [
            const _FavoritesSyncStatusBar(),
            Expanded(
              child: LibraryWorkGrid(
                works: [for (final entry in favorites) entry.work],
                onTapWork: (work) => AppRoutes.openWork(context, work),
                onLongPressWork: (work) => _showFavoriteActions(context, work),
                onRefresh: canSync ? () => _refreshFavorites(context) : null,
                emptyState: const EmptyState(
                  title: '还没有收藏',
                  subtitle: '在作品详情页点击右上角的 ♥ 收藏喜欢的作品，就会出现在这里',
                  icon: Icons.favorite_border_rounded,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// 下拉刷新：已登录时先双向同步云端收藏，再展示最新本地列表。
  Future<void> _refreshFavorites(BuildContext context) async {
    final state = context.read<CollectionState>();
    if (!state.canSyncFavorites) return;
    await state.syncFavorites();
    if (!context.mounted) return;
    final error = state.favoritesSyncError;
    if (error != null && error.isNotEmpty) {
      showSnack(context, error, error: true);
    } else {
      showSnack(context, '云端收藏已同步');
    }
  }

  Future<void> _showFavoriteActions(BuildContext context, Work work) async {
    FavoriteEntry? entry;
    for (final favorite in context.read<CollectionState>().favorites) {
      if (favorite.work.id == work.id) {
        entry = favorite;
        break;
      }
    }
    final action = await showModalBottomSheet<_FavoriteAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(
              work: work,
              cloudRating: entry?.cloudRating,
              cloudProgress: entry?.cloudProgress,
            ),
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
  const _SheetHeader({
    required this.work,
    this.subtitle,
    this.cloudRating,
    this.cloudProgress,
  });

  final Work work;
  final String? subtitle;

  /// 云端收藏评分（`/api/review` 返回），可选展示。
  final int? cloudRating;

  /// 云端收藏进度枚举（marked/listening/listened/replay/postponed）。
  final String? cloudProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cloudLabel = _cloudProgressLabel(cloudProgress);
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
          if (cloudRating != null || cloudLabel != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  Icons.cloud_done_rounded,
                  size: 13,
                  color: theme.colorScheme.primary,
                ),
                if (cloudRating != null)
                  _CloudBadge(
                    text: '★$cloudRating',
                    background: Colors.amber.withValues(alpha: 0.18),
                    foreground: Colors.amber.shade800,
                  ),
                if (cloudLabel != null)
                  _CloudBadge(
                    text: cloudLabel,
                    background: theme.colorScheme.primaryContainer,
                    foreground: theme.colorScheme.onPrimaryContainer,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 云端收藏进度枚举 → 中文小标签。
String? _cloudProgressLabel(String? progress) {
  switch ((progress ?? '').trim().toLowerCase()) {
    case 'marked':
      return '想听';
    case 'listening':
      return '在听';
    case 'listened':
      return '听过';
    case 'replay':
      return '重听';
    case 'postponed':
      return '搁置';
    default:
      return null;
  }
}

class _CloudBadge extends StatelessWidget {
  const _CloudBadge({
    required this.text,
    required this.background,
    required this.foreground,
  });

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.2,
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 云端收藏同步
// ---------------------------------------------------------------------------

/// AppBar 里的云端收藏同步按钮：同步中显示刷新态，未登录时提示登录。
class _FavoritesSyncButton extends StatelessWidget {
  const _FavoritesSyncButton();

  @override
  Widget build(BuildContext context) {
    final syncing = context.select<CollectionState, bool>(
      (state) => state.isSyncingFavorites,
    );
    final canSync = context.select<CollectionState, bool>(
      (state) => state.canSyncFavorites,
    );
    return IconButton(
      tooltip: syncing ? '正在同步云端收藏' : (canSync ? '同步云端收藏' : '登录后可同步云端收藏'),
      onPressed: syncing ? null : () => _sync(context, canSync),
      icon: syncing
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : const Icon(Icons.sync_rounded),
    );
  }

  Future<void> _sync(BuildContext context, bool canSync) async {
    if (!canSync) {
      showSnack(context, '登录后可同步云端收藏');
      return;
    }
    final state = context.read<CollectionState>();
    await state.syncFavorites();
    if (!context.mounted) return;
    final error = state.favoritesSyncError;
    if (error != null && error.isNotEmpty) {
      showSnack(context, error, error: true);
    } else {
      showSnack(context, '云端收藏已同步');
    }
  }
}

/// 收藏 Tab 顶部的同步状态条：未登录提示 / 同步中 / 上次同步时间 / 失败重试。
class _FavoritesSyncStatusBar extends StatelessWidget {
  const _FavoritesSyncStatusBar();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canSync = context.select<CollectionState, bool>(
      (state) => state.canSyncFavorites,
    );
    final syncing = context.select<CollectionState, bool>(
      (state) => state.isSyncingFavorites,
    );
    final error = context.select<CollectionState, String?>(
      (state) => state.favoritesSyncError,
    );
    final lastSynced = context.select<CollectionState, DateTime?>(
      (state) => state.lastFavoritesSyncedAt,
    );

    late final Widget content;
    late final Color background;
    late final Color foreground;
    if (!canSync) {
      background = theme.colorScheme.surfaceContainerLow;
      foreground = theme.colorScheme.onSurfaceVariant;
      content = Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 15, color: foreground),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '登录后可同步云端收藏',
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
        ],
      );
    } else if (error != null && error.isNotEmpty) {
      background = theme.colorScheme.errorContainer;
      foreground = theme.colorScheme.onErrorContainer;
      content = Row(
        children: [
          Icon(Icons.sync_problem_rounded, size: 15, color: foreground),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
          TextButton(
            onPressed: () => _retrySync(context),
            style: TextButton.styleFrom(
              foregroundColor: foreground,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('重试'),
          ),
        ],
      );
    } else if (syncing) {
      background = theme.colorScheme.surfaceContainerLow;
      foreground = theme.colorScheme.onSurfaceVariant;
      content = Row(
        children: [
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(
            '正在同步云端收藏…',
            style: theme.textTheme.bodySmall?.copyWith(color: foreground),
          ),
        ],
      );
    } else if (lastSynced != null) {
      background = theme.colorScheme.surfaceContainerLow;
      foreground = theme.colorScheme.onSurfaceVariant;
      content = Row(
        children: [
          Icon(Icons.cloud_done_rounded, size: 15, color: foreground),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '云端已同步 · ${FormatUtils.date(lastSynced.toIso8601String(), pattern: 'MM-dd HH:mm')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
          TextButton(
            onPressed: () => _retrySync(context),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('同步'),
          ),
        ],
      );
    } else {
      background = theme.colorScheme.surfaceContainerLow;
      foreground = theme.colorScheme.onSurfaceVariant;
      content = Row(
        children: [
          Icon(Icons.cloud_queue_rounded, size: 15, color: foreground),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '尚未同步云端收藏',
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
          TextButton(
            onPressed: () => _retrySync(context),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('同步'),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: content,
        ),
      ),
    );
  }

  Future<void> _retrySync(BuildContext context) async {
    final state = context.read<CollectionState>();
    await state.syncFavorites();
    if (!context.mounted) return;
    final error = state.favoritesSyncError;
    if (error != null && error.isNotEmpty) {
      showSnack(context, error, error: true);
    } else {
      showSnack(context, '云端收藏已同步');
    }
  }
}

// ---------------------------------------------------------------------------
// 下载管理入口
// ---------------------------------------------------------------------------

/// AppBar 下载管理二级入口：进行中任务数量以角标显示。
class _DownloadsEntryButton extends StatelessWidget {
  const _DownloadsEntryButton();

  @override
  Widget build(BuildContext context) {
    final active = context.select<DownloadsState, int>(
      (state) => state.activeTasks.length,
    );
    return IconButton(
      tooltip: '下载管理',
      onPressed: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const DownloadsPage())),
      icon: Badge(
        isLabelVisible: active > 0,
        label: Text(active > 99 ? '99+' : '$active'),
        child: const Icon(Icons.download_rounded),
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
