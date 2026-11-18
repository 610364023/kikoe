import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../state/downloads_state.dart';
import '../../data/models/server_playlist.dart';
import '../../state/auth_state.dart';
import '../../state/playlist_state.dart';
import '../../state/server_playlists_state.dart';
import '../../state/user_reviews_state.dart';
import '../common/cloud_sync_status_icon.dart';
import '../common/pill_widgets.dart';
import '../common/states.dart';
import '../downloads/downloads_page.dart';
import 'playlist_cover.dart';
import 'review_list_view.dart';
import 'server_playlist_detail_page.dart';
import 'playlist_detail_page.dart';
import 'playlist_picker_sheet.dart';
import 'history_section.dart';

enum _PlaylistMenuAction { rename, delete, moveUp, moveDown }

/// 收藏页顶部的二级视图：我的评价（账号评价 / 进度）/ 歌单（账号播放列表）。
enum _FavoritesView { reviews, playlists }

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

  /// 收藏 Tab 的列表范围：服务端「我的评价 / 我的进度」（`/api/review`，需登录）。
  ReviewListFilter _reviewFilter = ReviewListFilter.review;

  /// 收藏页二级视图：我的评价 / 歌单（账号播放列表）。
  _FavoritesView _favoritesView = _FavoritesView.reviews;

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
                const _PlaylistsTab(),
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

  Widget _buildFavoritesTab(BuildContext context) {
    final filter = _reviewFilter;
    final reviewing = _favoritesView == _FavoritesView.reviews;
    // 收藏 = 账号的「我的评价」；账号歌单（服务端播放列表）放在收藏页上方的
    // 「歌单」二级标签里，底部「播放列表」Tab 只保留本地文件顺序表。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: PillSegmented<int>(
            keyPrefix: 'library-favorites-view',
            segments: const [
              PillSegment<int>(value: 0, label: '我的评价'),
              PillSegment<int>(value: 1, label: '歌单'),
            ],
            selected: reviewing ? 0 : 1,
            onChanged: (value) {
              final next = value == 0
                  ? _FavoritesView.reviews
                  : _FavoritesView.playlists;
              if (next == _favoritesView) return;
              setState(() => _favoritesView = next);
            },
          ),
        ),
        if (reviewing) ...[
          _LibraryScopeChips(
            selected: filter,
            onSelected: (value) {
              if (_reviewFilter == value) return;
              setState(() => _reviewFilter = value);
            },
          ),
          Expanded(
            child: ReviewListSection(
              key: ValueKey<ReviewListFilter>(filter),
              filter: filter,
              bottomPadding: _kFloatingTabsBottomInset,
            ),
          ),
        ] else
          const Expanded(child: _AccountPlaylistsView()),
      ],
    );
  }
}

class _LibraryScopeChips extends StatelessWidget {
  const _LibraryScopeChips({required this.selected, required this.onSelected});

  /// 当前范围（我的评价 / 想听 / 在听 / 听过 / 重听 / 搁置）。
  final ReviewListFilter selected;

  final ValueChanged<ReviewListFilter> onSelected;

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
          for (final filter in ReviewListFilter.values) ...[
            if (filter != ReviewListFilter.values.first)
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

// ---------------------------------------------------------------------------
// 播放列表 Tab（专门播放列表管理）
// ---------------------------------------------------------------------------

/// 收藏页「歌单」二级视图：账号播放列表（服务端同步，/api/playlist）。
class _AccountPlaylistsView extends StatefulWidget {
  const _AccountPlaylistsView();

  @override
  State<_AccountPlaylistsView> createState() => _AccountPlaylistsViewState();
}

class _AccountPlaylistsViewState extends State<_AccountPlaylistsView> {
  bool _loadScheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  void _scheduleLoad() {
    if (_loadScheduled) return;
    _loadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScheduled = false;
      if (!mounted) return;
      final state = context.read<ServerPlaylistsState>();
      if (!state.canUse) return;
      if (state.initialized || state.isLoading) return;
      unawaited(state.load());
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loggedIn = context.watch<AuthState>().isLoggedIn;
    final server = context.watch<ServerPlaylistsState>();
    final playlists = server.playlists
        .where((item) => !item.isSystem)
        .toList(growable: false);
    if (loggedIn &&
        !server.initialized &&
        !server.isLoading &&
        server.error == null) {
      _scheduleLoad();
    }
    return RefreshIndicator(
      onRefresh: () async {
        if (!loggedIn) return;
        await context.read<ServerPlaylistsState>().refresh();
      },
      child: ListView(
        key: const ValueKey<String>('account-playlists-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        children: [
          _sectionHeader(
            context,
            title: '账号歌单',
            trailing: loggedIn
                ? IconButton(
                    key: const ValueKey<String>(
                      'library-server-playlist-create',
                    ),
                    tooltip: '新建账号歌单',
                    onPressed: () => _createServerPlaylist(context),
                    icon: const Icon(Icons.add_rounded),
                  )
                : null,
          ),
          if (!loggedIn)
            _hintCard(
              context,
              key: 'server-playlist-login',
              icon: Icons.cloud_outlined,
              text: '登录后可查看并同步账号歌单',
            )
          else if (server.isLoading && playlists.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            )
          else if (server.error != null && playlists.isEmpty)
            _hintCard(
              context,
              key: 'server-playlist-error',
              icon: Icons.cloud_off_rounded,
              text: server.error!,
              action: TextButton(
                onPressed: () => unawaited(server.load(force: true)),
                child: const Text('重试'),
              ),
            )
          else if (playlists.isEmpty)
            _hintCard(
              context,
              key: 'server-playlist-empty',
              icon: Icons.queue_music_rounded,
              text: '还没有账号歌单，点右上角新建，或在详情页长按收藏加入',
            )
          else
            for (final playlist in playlists)
              _ServerPlaylistCard(
                key: ValueKey<String>('server-playlist-${playlist.id}'),
                playlist: playlist,
                onTap: () => _openServerPlaylist(context, playlist),
                onAction: (action) =>
                    _handleServerAction(context, playlist, action),
              ),
          Padding(
            padding: const EdgeInsets.only(bottom: _kFloatingTabsBottomInset),
            child: Text(
              '账号歌单与 asmr.one 播放列表同步；本地歌单在「播放列表」页',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(
    BuildContext context, {
    required String title,
    Widget? trailing,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _hintCard(
    BuildContext context, {
    required String key,
    required IconData icon,
    required String text,
    Widget? action,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: ValueKey<String>(key),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppSurfaces.card(scheme),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }

  Future<void> _createServerPlaylist(BuildContext context) async {
    final name = await showPlaylistNameDialog(
      context,
      title: '新建账号歌单',
      hint: '给账号歌单起个名字',
    );
    if (name == null || !context.mounted) return;
    final error = await context.read<ServerPlaylistsState>().createPlaylist(
      name,
    );
    if (!context.mounted) return;
    if (error != null) {
      showSnack(context, error, error: true);
    } else {
      showSnack(context, '已创建账号歌单「$name」');
    }
  }

  Future<void> _handleServerAction(
    BuildContext context,
    ServerPlaylist playlist,
    _PlaylistMenuAction action,
  ) async {
    switch (action) {
      case _PlaylistMenuAction.rename:
        final name = await showPlaylistNameDialog(
          context,
          title: '重命名歌单',
          hint: '输入新的歌单名称',
          initialName: playlist.name,
        );
        if (name == null || !context.mounted) return;
        final error = await context
            .read<ServerPlaylistsState>()
            .renamePlaylist(playlist.id, name);
        if (!context.mounted) return;
        if (error != null) showSnack(context, error, error: true);
      case _PlaylistMenuAction.delete:
        final confirmed = await _confirmPlaylistDelete(
          context,
          title: '删除歌单',
          message: '确定删除「${playlist.name}」吗？此操作会同步到账号。',
        );
        if (!confirmed || !context.mounted) return;
        final error = await context
            .read<ServerPlaylistsState>()
            .deletePlaylist(playlist.id);
        if (!context.mounted) return;
        if (error != null) showSnack(context, error, error: true);
      case _PlaylistMenuAction.moveUp:
      case _PlaylistMenuAction.moveDown:
        return;
    }
  }

  Future<void> _openServerPlaylist(
    BuildContext context,
    ServerPlaylist playlist,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ServerPlaylistDetailPage(playlist: playlist),
      ),
    );
  }
}

/// 资料库「播放列表」Tab：**只**包含本地文件顺序表（`DedicatedPlaylist`）。
///
/// 账号歌单（服务端播放列表）不在本页展示，统一放在收藏页上方的「歌单」标签。
class _PlaylistsTab extends StatelessWidget {
  const _PlaylistsTab();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final playlists = context.watch<PlaylistState>().playlists;
    return ListView(
      key: const ValueKey<String>('library-playlists-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '本地播放列表',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey<String>('library-local-playlist-create'),
                tooltip: '新建播放列表',
                onPressed: () => _createLocalPlaylist(context),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
        ),
        Text(
          '按文件顺序收集播放的本地列表，仅保存在本机；账号歌单在收藏页「歌单」标签',
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        if (playlists.isEmpty)
          _hintCard(
            context,
            key: 'local-playlist-empty',
            icon: Icons.playlist_add_rounded,
            text: '还没有播放列表，可在作品多选中把文件加入，或点右上角新建',
          )
        else
          for (var i = 0; i < playlists.length; i++)
            _LocalPlaylistCard(
              playlist: playlists[i],
              index: i,
              onTap: () => _openLocalPlaylist(context, playlists[i]),
              onAction: (action) =>
                  _handleLocalAction(context, playlists[i], action),
            ),
        Padding(
          padding: const EdgeInsets.only(bottom: _kFloatingTabsBottomInset),
          child: Text(
            '本页只包含本地文件顺序表',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _hintCard(
    BuildContext context, {
    required String key,
    required IconData icon,
    required String text,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: ValueKey<String>(key),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppSurfaces.card(scheme),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _createLocalPlaylist(BuildContext context) async {
    final name = await showPlaylistNameDialog(
      context,
      title: '新建播放列表',
      hint: '给播放列表起个名字',
    );
    if (name == null || !context.mounted) return;
    final playlist = await context.read<PlaylistState>().createPlaylist(
      name: name,
    );
    if (!context.mounted) return;
    await _openLocalPlaylist(context, playlist);
  }

  Future<void> _openLocalPlaylist(
    BuildContext context,
    DedicatedPlaylist playlist,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailPage(playlistId: playlist.id),
      ),
    );
  }

  Future<void> _handleLocalAction(
    BuildContext context,
    DedicatedPlaylist playlist,
    _PlaylistMenuAction action,
  ) async {
    switch (action) {
      case _PlaylistMenuAction.rename:
        final name = await showPlaylistNameDialog(
          context,
          title: '重命名播放列表',
          hint: '输入新的播放列表名称',
          initialName: playlist.name,
        );
        if (name == null || !context.mounted) return;
        await context.read<PlaylistState>().renamePlaylist(playlist.id, name);
      case _PlaylistMenuAction.delete:
        final confirmed = await _confirmPlaylistDelete(
          context,
          title: '删除播放列表',
          message: '确定删除「${playlist.name}」吗？',
        );
        if (!confirmed || !context.mounted) return;
        await context.read<PlaylistState>().deletePlaylist(playlist.id);
      case _PlaylistMenuAction.moveUp:
      case _PlaylistMenuAction.moveDown:
        return;
    }
  }
}

Future<bool> _confirmPlaylistDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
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
  return result ?? false;
}

class _ServerPlaylistCard extends StatelessWidget {
  const _ServerPlaylistCard({
    super.key,
    required this.playlist,
    required this.onTap,
    required this.onAction,
  });

  final ServerPlaylist playlist;
  final VoidCallback onTap;
  final ValueChanged<_PlaylistMenuAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: AppSurfaces.card(scheme),
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  playlist.isSystem
                      ? Icons.bookmark_rounded
                      : Icons.queue_music_rounded,
                  size: 28,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${playlist.worksCount} 个作品 · ${playlist.privacyLabel}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_PlaylistMenuAction>(
                key: ValueKey<String>('server-playlist-more-${playlist.id}'),
                tooltip: '播放列表操作',
                onSelected: onAction,
                itemBuilder: (context) => [
                  const PopupMenuItem<_PlaylistMenuAction>(
                    value: _PlaylistMenuAction.rename,
                    child: Text('重命名'),
                  ),
                  PopupMenuItem<_PlaylistMenuAction>(
                    value: _PlaylistMenuAction.delete,
                    child: Text('删除', style: TextStyle(color: scheme.error)),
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

class _LocalPlaylistCard extends StatelessWidget {
  const _LocalPlaylistCard({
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
      key: ValueKey<String>('playlist-card-${playlist.id}'),
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${playlist.length} 条 · ${FormatUtils.duration(playlist.totalDuration)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_PlaylistMenuAction>(
                key: ValueKey<String>('local-playlist-more-${playlist.id}'),
                tooltip: '歌单操作',
                onSelected: onAction,
                itemBuilder: (context) => [
                  const PopupMenuItem<_PlaylistMenuAction>(
                    value: _PlaylistMenuAction.rename,
                    child: Text('重命名'),
                  ),
                  PopupMenuItem<_PlaylistMenuAction>(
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
