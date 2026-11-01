import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/work.dart';
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/playback_list_state.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../downloads/downloads_page.dart';
import '../navigation/app_routes.dart';
import 'history_tile.dart';
import 'library_work_grid.dart';
import 'playlist_picker_sheet.dart';

enum _FavoriteAction {
  open,
  addToCollection,
  removeFromCollection,
  removeFavorite,
}

enum _PersistentAction { play, remove }

enum _HistoryAction { open, continueListening, remove }

/// 收藏夹菜单里的固定操作值（其余为 LocalPlaylist.id）。
const String _kAllCollections = '__all_collections__';
const String _kNewCollection = '__new_collection__';
const String _kRenameCollection = '__rename_collection__';
const String _kDeleteCollection = '__delete_collection__';

/// 资料库：收藏（收藏夹）/ 播放列表 / 历史 三个 Tab。
class CollectionPage extends StatefulWidget {
  const CollectionPage({super.key});

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _index = 0;

  /// 当前选中的收藏夹；为 null 表示「全部收藏」。
  String? _selectedPlaylistId;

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
          // 收藏 Tab：云端收藏同步入口（未登录时隐藏，不做登录提示）。
          if (_index == 0) const _FavoritesSyncButton(),
          // 下载管理二级入口（带进行中数量角标）。
          const _DownloadsEntryButton(),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '收藏'),
            Tab(text: '播放列表'),
            Tab(text: '历史'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildFavoritesTab(context),
          const _PersistentPlaylistTab(),
          const _HistoryTab(),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 收藏（收藏夹）
  // ---------------------------------------------------------------------------

  LocalPlaylist? _selectedPlaylist(List<LocalPlaylist> playlists) {
    final id = _selectedPlaylistId;
    if (id == null) return null;
    for (final playlist in playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  Widget _buildFavoritesTab(BuildContext context) {
    final collection = context.watch<CollectionState>();
    final playlists = collection.playlists;
    final selected = _selectedPlaylist(playlists);
    final works = selected == null
        ? [for (final entry in collection.favorites) entry.work]
        : selected.works;
    return Column(
      children: [
        _FavoritesHeader(
          title: selected?.name ?? '全部收藏',
          count: works.length,
          playlists: playlists,
          selected: selected,
          onAction: (value) => _handleFolderAction(context, value),
        ),
        Expanded(
          child: LibraryWorkGrid(
            works: works,
            onTapWork: (work) => AppRoutes.openWork(context, work),
            onLongPressWork: (work) =>
                _showFavoriteActions(context, work, selected),
            onRefresh: collection.canSyncFavorites
                ? () => _syncFavorites(context)
                : null,
            emptyState: EmptyState(
              title: selected == null ? '还没有收藏' : '收藏夹还是空的',
              subtitle: selected == null
                  ? '在作品详情页点击 ♥ 收藏，作品会出现在这里；也可用标题菜单新建收藏夹整理'
                  : '在作品详情页把作品加入「${selected.name}」，就会出现在这里',
              icon: Icons.favorite_border_rounded,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _handleFolderAction(BuildContext context, String value) async {
    final collection = context.read<CollectionState>();
    switch (value) {
      case _kAllCollections:
        setState(() => _selectedPlaylistId = null);
      case _kNewCollection:
        final name = await showPlaylistNameDialog(
          context,
          title: '新建收藏夹',
          confirmLabel: '创建',
          hint: '给收藏夹起个名字',
        );
        if (name == null || !context.mounted) return;
        final playlist = await context.read<CollectionState>().createPlaylist(
          name,
        );
        if (!context.mounted) return;
        setState(() => _selectedPlaylistId = playlist.id);
        showSnack(context, '已创建收藏夹「${playlist.name}」');
      case _kRenameCollection:
        final playlist = _selectedPlaylist(collection.playlists);
        if (playlist == null) return;
        final name = await showPlaylistNameDialog(
          context,
          title: '重命名收藏夹',
          confirmLabel: '保存',
          initialName: playlist.name,
        );
        if (name == null || !context.mounted) return;
        await context.read<CollectionState>().renamePlaylist(playlist.id, name);
        if (!context.mounted) return;
        showSnack(context, '已重命名为「$name」');
      case _kDeleteCollection:
        final playlist = _selectedPlaylist(collection.playlists);
        if (playlist == null) return;
        final confirmed = await _confirmDeleteCollection(context, playlist);
        if (confirmed != true || !context.mounted) return;
        await context.read<CollectionState>().deletePlaylist(playlist.id);
        if (!context.mounted) return;
        setState(() => _selectedPlaylistId = null);
        showSnack(context, '已删除收藏夹「${playlist.name}」');
      default:
        setState(() => _selectedPlaylistId = value);
    }
  }

  Future<bool?> _confirmDeleteCollection(
    BuildContext context,
    LocalPlaylist playlist,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除收藏夹'),
        content: Text('确定删除收藏夹「${playlist.name}」吗？收藏夹内的作品不会从收藏中移除。'),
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

  Future<void> _syncFavorites(BuildContext context) async {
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

  Future<void> _showFavoriteActions(
    BuildContext context,
    Work work,
    LocalPlaylist? folder,
  ) async {
    final collection = context.read<CollectionState>();
    FavoriteEntry? entry;
    for (final favorite in collection.favorites) {
      if (favorite.work.id == work.id) {
        entry = favorite;
        break;
      }
    }
    final inFolder =
        folder != null && folder.works.any((item) => item.id == work.id);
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
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('添加到收藏夹'),
              onTap: () => Navigator.of(
                sheetContext,
              ).pop(_FavoriteAction.addToCollection),
            ),
            if (inFolder)
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: Text(
                  '从「${folder.name}」移除',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(
                  sheetContext,
                ).pop(_FavoriteAction.removeFromCollection),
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
              onTap: () => Navigator.of(
                sheetContext,
              ).pop(_FavoriteAction.removeFavorite),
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
      case _FavoriteAction.addToCollection:
        await showAddToPlaylistSheet(context, work);
      case _FavoriteAction.removeFromCollection:
        if (folder == null) return;
        await context.read<CollectionState>().removeFromPlaylist(
          folder.id,
          work.id,
        );
        if (!context.mounted) return;
        showSnack(context, '已从「${folder.name}」移除');
      case _FavoriteAction.removeFavorite:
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
}

/// 收藏 Tab 顶部：当前收藏夹标题 + 倒三角菜单（切换 / 新建 / 重命名 / 删除）。
class _FavoritesHeader extends StatelessWidget {
  const _FavoritesHeader({
    required this.title,
    required this.count,
    required this.playlists,
    required this.selected,
    required this.onAction,
  });

  final String title;
  final int count;
  final List<LocalPlaylist> playlists;
  final LocalPlaylist? selected;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 16, 0),
      child: Row(
        children: [
          Flexible(
            child: PopupMenuButton<String>(
              tooltip: '收藏夹',
              onSelected: onAction,
              itemBuilder: (context) => [
                CheckedPopupMenuItem<String>(
                  value: _kAllCollections,
                  checked: selected == null,
                  child: const Text('全部收藏'),
                ),
                for (final playlist in playlists)
                  CheckedPopupMenuItem<String>(
                    value: playlist.id,
                    checked: selected?.id == playlist.id,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: _kNewCollection,
                  child: _MenuRow(
                    icon: Icons.create_new_folder_outlined,
                    label: '新建收藏夹',
                  ),
                ),
                PopupMenuItem<String>(
                  value: _kRenameCollection,
                  enabled: selected != null,
                  child: const _MenuRow(
                    icon: Icons.edit_rounded,
                    label: '重命名收藏夹',
                  ),
                ),
                PopupMenuItem<String>(
                  value: _kDeleteCollection,
                  enabled: selected != null,
                  child: _MenuRow(
                    icon: Icons.delete_outline_rounded,
                    label: '删除收藏夹',
                    color: scheme.error,
                  ),
                ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Icon(
                      Icons.arrow_drop_down_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Spacer(),
          Text(
            '$count 个作品',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effective = color ?? Theme.of(context).colorScheme.onSurface;
    return Row(
      children: [
        Icon(icon, size: 20, color: effective),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: effective)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 播放列表 Tab（持久化播放记录）
// ---------------------------------------------------------------------------

class _PersistentPlaylistTab extends StatelessWidget {
  const _PersistentPlaylistTab();

  @override
  Widget build(BuildContext context) {
    final list = context.watch<PlaybackListState>();
    final tracks = list.tracks;
    if (tracks.isEmpty) {
      return const EmptyState(
        title: '播放列表为空',
        subtitle: '播放过的文件会自动出现在这里',
        icon: Icons.queue_music_rounded,
      );
    }
    return Column(
      children: [
        SectionHeader(
          title: '播放列表',
          subtitle: '共 ${tracks.length} 条 · 与播放页队列同构',
          actionLabel: '清空',
          onAction: () => _confirmClear(context, list),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return _PersistentTrackTile(
                track: track,
                onTap: () => _playFrom(context, tracks, index),
                onLongPress: () => _showTrackActions(context, track),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _playFrom(
    BuildContext context,
    List<PlaybackTrack> tracks,
    int index,
  ) async {
    final playback = context.read<PlaybackController>();
    await playback.playPersistentTracks(
      List<PlaybackTrack>.of(tracks),
      startIndex: index,
    );
  }

  Future<void> _showTrackActions(
    BuildContext context,
    PlaybackTrack track,
  ) async {
    final action = await showModalBottomSheet<_PersistentAction>(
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
                    track.trackTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track.workTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
              leading: const Icon(Icons.play_arrow_rounded),
              title: const Text('播放'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PersistentAction.play),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                '从播放列表移除',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PersistentAction.remove),
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _PersistentAction.play:
        final list = context.read<PlaybackListState>();
        final index = list.tracks.indexWhere(
          (item) => item.trackKey == track.trackKey,
        );
        if (index >= 0) await _playFrom(context, list.tracks, index);
      case _PersistentAction.remove:
        await context.read<PlaybackListState>().remove(track.trackKey);
        if (!context.mounted) return;
        showSnack(context, '已从播放列表移除');
    }
  }

  Future<void> _confirmClear(
    BuildContext context,
    PlaybackListState list,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空播放列表'),
        content: const Text('确定清空全部播放记录吗？此操作不可撤销。'),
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
    if (confirmed != true) return;
    await list.clear();
  }
}

/// 单条持久播放记录：曲目名 / 作品名 / 时长 / 下载状态。
class _PersistentTrackTile extends StatelessWidget {
  const _PersistentTrackTile({
    required this.track,
    required this.onTap,
    required this.onLongPress,
  });

  final PlaybackTrack track;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final downloaded = track.localPath != null && track.localPath!.isNotEmpty;
    final duration = track.effectiveDuration;
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          Icons.play_arrow_rounded,
          size: 22,
          color: scheme.onSurfaceVariant,
        ),
      ),
      title: Text(
        track.trackTitle.isEmpty ? track.workTitle : track.trackTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        track.workTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: downloaded ? '已下载，可离线播放' : '在线播放',
            child: Icon(
              downloaded ? Icons.download_done_rounded : Icons.cloud_outlined,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            FormatUtils.duration(duration),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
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
// 云端收藏同步 / 下载管理入口
// ---------------------------------------------------------------------------

/// AppBar 里的云端收藏同步按钮（未登录时隐藏，不做登录提示）。
class _FavoritesSyncButton extends StatelessWidget {
  const _FavoritesSyncButton();

  @override
  Widget build(BuildContext context) {
    final canSync = context.select<CollectionState, bool>(
      (state) => state.canSyncFavorites,
    );
    if (!canSync) return const SizedBox.shrink();
    final syncing = context.select<CollectionState, bool>(
      (state) => state.isSyncingFavorites,
    );
    return IconButton(
      tooltip: syncing ? '正在同步收藏' : '同步收藏',
      onPressed: syncing ? null : () => _sync(context),
      icon: syncing
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : const Icon(Icons.sync_rounded),
    );
  }

  Future<void> _sync(BuildContext context) async {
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
