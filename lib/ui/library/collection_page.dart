import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../data/models/work.dart';
import '../../state/downloads_state.dart';
import '../../state/playlist_state.dart';
import '../../state/search_state.dart';
import '../../state/user_reviews_state.dart';
import '../common/cloud_sync_status_icon.dart';
import '../common/pill_widgets.dart';
import '../common/states.dart';
import '../downloads/downloads_page.dart';
import '../navigation/app_routes.dart';
import 'library_work_grid.dart';
import 'playlist_cover.dart';
import 'review_list_view.dart';
import 'playlist_detail_page.dart';
import 'playlist_picker_sheet.dart';
import 'history_section.dart';

enum _FavoriteAction {
  open,
  addToCollection,
  removeFromCollection,
  removeFavorite,
}

enum _PlaylistMenuAction { rename, delete, moveUp, moveDown }

/// 收藏夹菜单里的固定操作值（其余为 LocalPlaylist.id）。
const String _kAllCollections = '__all_collections__';
const String _kNewCollection = '__new_collection__';
const String _kRenameCollection = '__rename_collection__';
const String _kDeleteCollection = '__delete_collection__';

/// 底部浮动 Tab 胶囊：距页面底部的外边距。
const double _kFloatingTabsMargin = 12;

/// 底部浮动 Tab 胶囊占用的高度（内边距 + 胶囊高 38）。
const double _kFloatingTabsHeight = 46;

/// 滚动列表 / 网格底部预留高度：**小于胶囊占用高度**，让滚动到底时最后一行
/// 也能部分位于胶囊之后（透过半透明玻璃可见），从而呈现「浮在内容上方」
/// 而不是底部固定条的效果。
const double _kFloatingTabsBottomPadding = _kFloatingTabsMargin + 22;

/// 非滚动内容（空态 / 历史区）底部预留，避免被浮动胶囊压住。
const double _kFloatingTabsBottomInset =
    _kFloatingTabsMargin + _kFloatingTabsHeight + 14;

/// 资料库：收藏（收藏夹）/ 播放列表 / 历史 三个 Tab。
///
/// 播放列表 Tab 为「专门播放列表」管理（命名的文件顺序表，可跨作品），
/// 与播放器临时队列、播放记录无关。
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

  /// 收藏 Tab 的列表范围；为 null 表示本地收藏，其余为服务端
  /// 「我的评价 / 我的进度」列表（`/api/review`，需登录）。
  ReviewListFilter? _reviewFilter;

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
          // 收藏 Tab：云端同步状态（仅离线/失败时显示图标，不提供显式同步）。
          if (_index == 0) const CloudSyncStatusIcon(),
          // 下载管理二级入口（带进行中数量角标）。
          const _DownloadsEntryButton(),
          const SizedBox(width: 4),
        ],
      ),
      // 三段式切换不再占用 AppBar bottom：改为悬浮在页面 body 底部
      // （迷你播放器 / 底部导航之上），始终可见、不随内容滚动。
      body: Stack(
        children: [
          Positioned.fill(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildFavoritesTab(context),
                const _DedicatedPlaylistsTab(),
                // 历史区网格底部留白与收藏列表一致：小于胶囊高度，滚动到底时
                // 最后一行会部分位于半透明胶囊之后（浮在内容上）。
                const HistorySection(
                  bottomPadding: _kFloatingTabsBottomPadding,
                ),
              ],
            ),
          ),
          _buildFloatingTabs(context),
        ],
      ),
    );
  }

  /// 底部浮动常驻的胶囊切换：半透明玻璃（始终模糊，无实心背景/无阴影）。
  ///
  /// 放在 [Stack] 中而不是 AppBar bottom / 列表底部，因此不随 Tab 内容滚动；
  /// 左右留 16dp 边距、距底 12dp，水平居中，三个 Tab 的 key 与文案保持不变。
  /// 不使用 [GlassContainer]（其在不支持模糊时回退为接近不透明的 surface
  /// 色，在纯色页面上会变成「硬背景卡片」），这里始终用 BackdropFilter
  /// 模糊并要求半透明着色，滚动内容经过胶囊下方时可见磨砂效果。
  Widget _buildFloatingTabs(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tint = isDark
        ? Colors.black.withValues(alpha: 0.30)
        : Colors.white.withValues(alpha: 0.58);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.92);
    return Positioned(
      left: 16,
      right: 16,
      bottom: _kFloatingTabsMargin,
      child: Center(
        child: ClipRRect(
          borderRadius: AppRadius.radiusPill,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
            child: DecoratedBox(
              key: const ValueKey<String>('library-tab-floating'),
              decoration: BoxDecoration(
                color: tint,
                borderRadius: AppRadius.radiusPill,
                border: Border.all(color: borderColor, width: 0.8),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: PillSegmented<int>(
                  keyPrefix: 'library-tab',
                  // 透明底让玻璃的半透明着色/模糊透出来。
                  background: Colors.transparent,
                  segments: const [
                    PillSegment<int>(value: 0, label: '收藏'),
                    PillSegment<int>(value: 1, label: '播放列表'),
                    PillSegment<int>(value: 2, label: '历史'),
                  ],
                  selected: _index,
                  onChanged: (value) => _tabController.animateTo(value),
                ),
              ),
            ),
          ),
        ),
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
    final filter = _reviewFilter;
    return Column(
      children: [
        // 顶部范围切换：本地收藏 + 服务端「我的评价 / 我的进度」列表。
        _LibraryScopeChips(selected: filter, onSelected: _handleScopeSelected),
        // 仅本地收藏范围展示收藏夹下拉；服务端列表没有收藏夹概念。
        if (filter == null)
          _FavoritesHeader(
            title: selected?.name ?? '全部收藏',
            count: works.length,
            playlists: playlists,
            selected: selected,
            onAction: (value) => _handleFolderAction(context, value),
          ),
        Expanded(
          child: filter == null
              ? LibraryWorkGrid(
                  works: works,
                  onTapWork: (work) => AppRoutes.openWork(context, work),
                  onLongPressWork: (work) =>
                      _showFavoriteActions(context, work, selected),
                  onRefresh: collection.canSyncFavorites
                      ? () => collection.autoSyncFavorites(force: true)
                      : null,
                  // 底部防遮挡：滚动到末尾时最后一行作品不被浮动胶囊压住。
                  padding: const EdgeInsets.fromLTRB(
                    16,
                    8,
                    16,
                    _kFloatingTabsBottomPadding,
                  ),
                  emptyState: Padding(
                    padding: const EdgeInsets.only(
                      bottom: _kFloatingTabsBottomInset,
                    ),
                    child: EmptyState(
                      title: selected == null ? '还没有收藏' : '收藏夹还是空的',
                      subtitle: selected == null
                          ? '在作品详情页点击收藏按钮，作品会出现在这里；也可用标题菜单新建收藏夹整理'
                          : '在作品详情页把作品加入「${selected.name}」，就会出现在这里',
                      icon: Icons.favorite_border_rounded,
                    ),
                  ),
                )
              : ReviewListSection(
                  key: ValueKey<ReviewListFilter>(filter),
                  filter: filter,
                  bottomPadding: _kFloatingTabsBottomPadding,
                ),
        ),
      ],
    );
  }

  /// 切换收藏 Tab 的列表范围；服务端列表由子组件按新条件重新加载。
  void _handleScopeSelected(ReviewListFilter? filter) {
    if (_reviewFilter == filter) return;
    setState(() => _reviewFilter = filter);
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
                title: Text('从「${folder.name}」移除'),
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

/// 收藏 Tab 顶部的范围切换：本地收藏 + 服务端「我的评价 / 进度」列表。
class _LibraryScopeChips extends StatelessWidget {
  const _LibraryScopeChips({required this.selected, required this.onSelected});

  /// 当前范围；null 表示本地收藏。
  final ReviewListFilter? selected;

  final ValueChanged<ReviewListFilter?> onSelected;

  /// 范围对应的测试 key 后缀（「我的评价」的 filter 为 null，用 reviews）。
  static String _scopeKey(ReviewListFilter filter) =>
      filter.filter ?? 'reviews';

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Row(
        children: [
          _scopeChip(
            context,
            key: 'library-scope-local',
            label: '收藏',
            selected: selected == null,
            onTap: () => onSelected(null),
          ),
          for (final filter in ReviewListFilter.values) ...[
            const SizedBox(width: 8),
            _scopeChip(
              context,
              key: 'library-scope-${_scopeKey(filter)}',
              label: filter.label,
              selected: selected == filter,
              onTap: () => onSelected(filter),
            ),
          ],
        ],
      ),
    );
  }

  Widget _scopeChip(
    BuildContext context, {
    required String key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      key: ValueKey<String>(key),
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selectedColor: AppTheme.brandFill(scheme),
      labelStyle: TextStyle(
        fontSize: 12.5,
        height: 1.2,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected
            ? AppTheme.onBrandFill(scheme)
            : scheme.onSurfaceVariant,
      ),
      onSelected: (_) => onTap(),
    );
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
        crossAxisAlignment: CrossAxisAlignment.start,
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
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: Text(playlist.name, softWrap: true),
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
                        softWrap: true,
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
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '$count 个作品',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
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
        Flexible(
          child: Text(
            label,
            softWrap: true,
            style: TextStyle(color: effective),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 播放列表 Tab（专门播放列表管理）
// ---------------------------------------------------------------------------

class _DedicatedPlaylistsTab extends StatelessWidget {
  const _DedicatedPlaylistsTab();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PlaylistState>();
    final playlists = state.playlists;
    final totalEntries = playlists.fold<int>(
      0,
      (sum, playlist) => sum + playlist.length,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '播放列表',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${playlists.length} 个列表 · $totalEntries 条',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('playlist-create'),
                onPressed: () => _createPlaylist(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('新建播放列表'),
              ),
            ],
          ),
        ),
        Expanded(
          child: playlists.isEmpty
              ? Padding(
                  // 空态整体上移，避免被底部浮动胶囊遮挡。
                  padding: const EdgeInsets.only(
                    bottom: _kFloatingTabsBottomInset,
                  ),
                  child: EmptyState(
                    title: '还没有播放列表',
                    subtitle: '把多个作品里的文件收集成列表，可跨作品组合、随时调整顺序',
                    icon: Icons.queue_music_rounded,
                    actionLabel: '新建播放列表',
                    onAction: () => _createPlaylist(context),
                  ),
                )
              : ReorderableListView.builder(
                  // 底部防遮挡：最后一张列表卡不被浮动胶囊压住。
                  padding: const EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    _kFloatingTabsBottomPadding,
                  ),
                  buildDefaultDragHandles: false,
                  itemCount: playlists.length,
                  onReorder: (oldIndex, newIndex) => context
                      .read<PlaylistState>()
                      .reorderPlaylists(oldIndex, newIndex),
                  itemBuilder: (context, index) {
                    final playlist = playlists[index];
                    return Padding(
                      key: ValueKey<String>('playlist-card-${playlist.id}'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _PlaylistCard(
                        playlist: playlist,
                        index: index,
                        onTap: () => _openPlaylist(context, playlist),
                        onAction: (action) => _handlePlaylistAction(
                          context,
                          playlist,
                          index,
                          action,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _createPlaylist(BuildContext context) async {
    final name = await showPlaylistNameDialog(
      context,
      title: '新建播放列表',
      confirmLabel: '创建',
      hint: '给播放列表起个名字',
    );
    if (name == null || !context.mounted) return;
    final playlist = await context.read<PlaylistState>().createPlaylist(
      name: name,
    );
    if (!context.mounted) return;
    showSnack(context, '已创建「${playlist.name}」');
  }

  Future<void> _openPlaylist(
    BuildContext context,
    DedicatedPlaylist playlist,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailPage(playlistId: playlist.id),
      ),
    );
  }

  Future<void> _handlePlaylistAction(
    BuildContext context,
    DedicatedPlaylist playlist,
    int index,
    _PlaylistMenuAction action,
  ) async {
    final state = context.read<PlaylistState>();
    switch (action) {
      case _PlaylistMenuAction.rename:
        final name = await showPlaylistNameDialog(
          context,
          title: '重命名播放列表',
          confirmLabel: '保存',
          hint: '给播放列表起个名字',
          initialName: playlist.name,
        );
        if (name == null || !context.mounted) return;
        await state.renamePlaylist(playlist.id, name);
      case _PlaylistMenuAction.delete:
        final confirmed = await showDialog<bool>(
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
        if (confirmed != true || !context.mounted) return;
        await state.deletePlaylist(playlist.id);
        if (!context.mounted) return;
        showSnack(context, '已删除「${playlist.name}」');
      case _PlaylistMenuAction.moveUp:
        await state.reorderPlaylists(index, index - 1);
      case _PlaylistMenuAction.moveDown:
        await state.reorderPlaylists(index, index + 2);
    }
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.index,
    required this.onTap,
    required this.onAction,
  });

  final DedicatedPlaylist playlist;
  final int index;
  final VoidCallback onTap;
  final ValueChanged<_PlaylistMenuAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              DedicatedPlaylistCover(
                playlist: playlist,
                size: 60,
                borderRadius: AppRadius.sm,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      softWrap: true,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (!playlist.isWorkScoped)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                            child: Text(
                              '跨作品',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Text(
                          '${playlist.length} 条 · ${FormatUtils.duration(playlist.totalDuration)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    if (playlist.isWorkScoped &&
                        playlist.workTitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        playlist.workTitle,
                        softWrap: true,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant.withValues(
                            alpha: 0.85,
                          ),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 8,
                  ),
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              PopupMenuButton<_PlaylistMenuAction>(
                key: ValueKey<String>('playlist-more-${playlist.id}'),
                tooltip: '列表操作',
                onSelected: onAction,
                itemBuilder: (context) => [
                  const PopupMenuItem<_PlaylistMenuAction>(
                    key: ValueKey<String>('playlist-rename'),
                    value: _PlaylistMenuAction.rename,
                    child: Text('重命名'),
                  ),
                  PopupMenuItem<_PlaylistMenuAction>(
                    key: const ValueKey<String>('playlist-delete'),
                    value: _PlaylistMenuAction.delete,
                    child: Text('删除', style: TextStyle(color: scheme.error)),
                  ),
                  PopupMenuItem<_PlaylistMenuAction>(
                    value: _PlaylistMenuAction.moveUp,
                    enabled: index > 0,
                    child: const Text('上移'),
                  ),
                  PopupMenuItem<_PlaylistMenuAction>(
                    value: _PlaylistMenuAction.moveDown,
                    enabled:
                        index <
                        context.read<PlaylistState>().playlists.length - 1,
                    child: const Text('下移'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 公共组件
// ---------------------------------------------------------------------------

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.work,
    this.cloudRating,
    this.cloudProgress,
  });

  final Work work;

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
          Text(work.title, softWrap: true, style: theme.textTheme.titleSmall),
          const SizedBox(height: 3),
          Text(
            work.displayCircle.isEmpty ? work.workNo : work.displayCircle,
            softWrap: true,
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
                    text: '$cloudRating',
                    icon: Icons.star_rounded,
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
    this.icon,
  });

  final String text;
  final Color background;
  final Color foreground;

  /// 可选 Google Material Icons（如评分星标）。
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: foreground),
            const SizedBox(width: 2),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.2,
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 云端收藏同步 / 下载管理入口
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
