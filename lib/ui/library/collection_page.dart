import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../state/downloads_state.dart';
import '../../app_services.dart';
import '../../data/models/server_playlist.dart';
import '../../data/models/work.dart';
import '../../state/auth_state.dart';
import '../../state/playlist_state.dart';
import '../../state/server_playlists_state.dart';
import '../../state/user_reviews_state.dart';
import '../common/cloud_sync_status_icon.dart';
import '../common/pill_widgets.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../downloads/downloads_page.dart';
import '../asr/asr_subtitle_library_page.dart';
import '../navigation/app_routes.dart';
import 'playlist_cover.dart';
import 'review_list_view.dart';
import 'playlist_detail_page.dart';
import 'playlist_picker_sheet.dart';
import 'history_section.dart';

enum _PlaylistMenuAction { rename, delete, moveUp, moveDown }

/// 收藏页顶部范围：与「我的评价 / 五个进度」同一行的「歌单」范围。
enum _LibraryScope {
  review('reviews', '我的评价', ReviewListFilter.review),
  playlists('playlists', '歌单', null),
  marked('marked', '想听', ReviewListFilter.marked),
  listening('listening', '在听', ReviewListFilter.listening),
  listened('listened', '听过', ReviewListFilter.listened),
  replay('replay', '重听', ReviewListFilter.replay),
  postponed('postponed', '搁置', ReviewListFilter.postponed);

  const _LibraryScope(this.key, this.label, this.filter);

  final String key;
  final String label;

  /// 服务端评价 / 进度范围；「歌单」为 null。
  final ReviewListFilter? filter;
}

/// 底部浮动 Tab 胶囊的派生留白指标（随胶囊实际渲染高度自动同步）。
class _FloatingTabsMetrics {
  const _FloatingTabsMetrics(this.barHeight);

  final double barHeight;

  static const double margin = 12;
  static const double defaultBarHeight = 46;

  /// 滚动列表 / 网格底部预留高度：**小于胶囊占用高度**，让滚动到底时最后一行
  /// 也能部分位于胶囊之后（透过半透明玻璃可见），呈现「浮在内容上方」的效果。
  double get scrollBottomPadding => margin + barHeight * 0.48;

  /// 非滚动内容（空态 / 错误 / 加载）底部预留，避免被浮动胶囊压住。
  double get emptyBottomInset => margin + barHeight + 14;
}

/// 测量浮动胶囊渲染高度并通知更新（在 postFrame 中读取尺寸，避免布局期副作用）。
class _MeasureHeight extends StatefulWidget {
  const _MeasureHeight({required this.onMeasured, required this.child});

  final ValueChanged<double> onMeasured;
  final Widget child;

  @override
  State<_MeasureHeight> createState() => _MeasureHeightState();
}

class _MeasureHeightState extends State<_MeasureHeight> {
  double? _lastHeight;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final height = context.size?.height;
      if (height == null || height <= 0) return;
      if (_lastHeight == null || (height - _lastHeight!).abs() > 0.5) {
        _lastHeight = height;
        widget.onMeasured(height);
      }
    });
    return widget.child;
  }
}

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

  /// 收藏页当前范围：我的评价 / 歌单 / 五个进度。
  _LibraryScope _scope = _LibraryScope.review;

  final ValueNotifier<_FloatingTabsMetrics> _floatingMetrics =
      ValueNotifier<_FloatingTabsMetrics>(
        const _FloatingTabsMetrics(_FloatingTabsMetrics.defaultBarHeight),
      );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_handleTabChange);
  }

  @override
  void dispose() {
    _floatingMetrics.dispose();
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
          // 已生成 ASR 字幕文件管理（导出 / 编辑 / 生效范围 / 进度）。
          IconButton(
            key: const ValueKey<String>('library-subtitles'),
            tooltip: '字幕文件',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AsrSubtitleLibraryPage(),
              ),
            ),
            icon: const Icon(Icons.subtitles_rounded),
          ),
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
            child: ValueListenableBuilder<_FloatingTabsMetrics>(
              valueListenable: _floatingMetrics,
              builder: (context, metrics, _) => TabBarView(
                controller: _tabController,
                children: [
                  _buildFavoritesTab(context, metrics),
                  _DedicatedPlaylistsTab(metrics: metrics),
                  // 历史区网格底部留白与收藏列表一致：小于胶囊高度，滚动到底时
                  // 最后一行会部分位于半透明胶囊之后（浮在内容上）。
                  HistorySection(bottomPadding: metrics.scrollBottomPadding),
                ],
              ),
            ),
          ),
          _buildFloatingTabs(context),
        ],
      ),
    );
  }

  /// 底部浮动常驻的胶囊切换：统一走 [GlassContainer.pill]（玻璃参数见 [AppGlass]）。
  ///
  /// 放在 [Stack] 中而不是 AppBar bottom / 列表底部，因此不随 Tab 内容滚动；
  /// 支持“减少动态效果”与设置页毛玻璃开关降级。
  Widget _buildFloatingTabs(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned(
      left: 16,
      right: 16,
      bottom: _FloatingTabsMetrics.margin,
      child: Center(
        child: _MeasureHeight(
          onMeasured: (height) {
            if ((height - _floatingMetrics.value.barHeight).abs() > 0.5) {
              _floatingMetrics.value = _FloatingTabsMetrics(height);
            }
          },
          child: GlassContainer.pill(
            theme: theme,
            surfaceKey: const ValueKey<String>('library-tab-floating'),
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
    );
  }

  Widget _buildFavoritesTab(
    BuildContext context,
    _FloatingTabsMetrics metrics,
  ) {
    final scope = _scope;
    final filter = scope.filter;
    // 收藏页范围与「我的评价 / 五个进度」同一行；「歌单」展示账号播放列表，
    // 沿用原来收藏页的「标题 + 下拉菜单 + 作品网格」样式。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LibraryScopeChips(
          selected: scope,
          onSelected: (value) {
            if (_scope == value) return;
            setState(() => _scope = value);
          },
        ),
        Expanded(
          child: filter == null
              ? _AccountPlaylistsView(metrics: metrics)
              : ReviewListSection(
                  key: ValueKey<ReviewListFilter>(filter),
                  filter: filter,
                  bottomPadding: metrics.emptyBottomInset,
                ),
        ),
      ],
    );
  }
}

class _LibraryScopeChips extends StatelessWidget {
  const _LibraryScopeChips({required this.selected, required this.onSelected});

  /// 当前范围（我的评价 / 歌单 / 想听 / 在听 / 听过 / 重听 / 搁置）。
  final _LibraryScope selected;

  final ValueChanged<_LibraryScope> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Row(
        children: [
          for (final scope in _LibraryScope.values) ...[
            if (scope != _LibraryScope.values.first) const SizedBox(width: 8),
            _scopeChip(
              context,
              key: 'library-scope-${scope.key}',
              label: scope.label,
              selected: selected == scope,
              onTap: () => onSelected(scope),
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

/// 收藏页「歌单」范围：账号播放列表（服务端同步）。
///
/// 沿用原收藏页样式：标题 + 下拉菜单（切换歌单 / 新建 / 重命名 / 删除）+
/// 下方作品卡片流。
class _AccountPlaylistsView extends StatefulWidget {
  const _AccountPlaylistsView({required this.metrics});

  final _FloatingTabsMetrics metrics;

  @override
  State<_AccountPlaylistsView> createState() => _AccountPlaylistsViewState();
}

class _AccountPlaylistsViewState extends State<_AccountPlaylistsView> {
  static const String _newPlaylist = '__new_playlist__';
  static const String _renamePlaylist = '__rename_playlist__';
  static const String _deletePlaylist = '__delete_playlist__';

  bool _loadScheduled = false;
  bool _selectionScheduled = false;
  String? _selectedId;
  List<Work> _works = const [];
  Pagination _pagination = Pagination.empty;
  bool _loadingWorks = false;
  bool _loadingMore = false;
  String? _worksError;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _schedulePlaylists();
  }

  void _schedulePlaylists() {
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

  ServerPlaylist? _selectedOf(List<ServerPlaylist> playlists) {
    final id = _selectedId;
    if (id != null) {
      for (final playlist in playlists) {
        if (playlist.id == id) return playlist;
      }
    }
    return playlists.isEmpty ? null : playlists.first;
  }

  void _ensureSelection(List<ServerPlaylist> playlists) {
    if (_selectionScheduled) return;
    final selected = _selectedOf(playlists);
    if (selected == null || _selectedId == selected.id) return;
    // 首次进入 / 选中项被删除后：晚一帧再选中并拉取作品，避免 build 期间 setState。
    // 注意不要在这里根据「作品为空」重复拉取，否则空歌单会陷入
    // 「正在加载 → 歌单还是空的」循环。
    _selectionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionScheduled = false;
      if (!mounted) return;
      _selectPlaylist(selected.id);
    });
  }

  void _selectPlaylist(String id) {
    if (_selectedId == id && (_works.isNotEmpty || _loadingWorks)) {
      setState(() => _selectedId = id);
      return;
    }
    setState(() {
      _selectedId = id;
      _works = const [];
      _pagination = Pagination.empty;
      _worksError = null;
    });
    _loadWorks(playlistId: id, reset: true);
  }

  Future<void> _loadWorks({
    required String playlistId,
    required bool reset,
  }) async {
    final token = ++_requestToken;
    if (reset) {
      setState(() {
        _loadingWorks = true;
        _worksError = null;
      });
    }
    try {
      final page = await context.read<AppServices>().api.fetchPlaylistWorks(
        playlistId,
        page: 1,
      );
      if (!mounted || token != _requestToken) return;
      setState(() {
        _works = page.works;
        _pagination = page.pagination;
        _loadingWorks = false;
        _worksError = null;
      });
    } on Exception {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _loadingWorks = false;
        _worksError = '加载歌单失败';
      });
    }
  }

  Future<void> _loadMore() async {
    final id = _selectedId;
    if (id == null || _loadingMore || _loadingWorks) return;
    if (_pagination.totalCount <= _works.length) return;
    final token = _requestToken;
    setState(() => _loadingMore = true);
    try {
      final page = await context.read<AppServices>().api.fetchPlaylistWorks(
        id,
        page: _pagination.currentPage + 1,
      );
      if (!mounted || token != _requestToken) return;
      final ids = _works.map((work) => work.id).toSet();
      setState(() {
        _works = [..._works, ...page.works.where((work) => ids.add(work.id))];
        _pagination = page.pagination;
        _loadingMore = false;
      });
    } on Exception {
      if (!mounted || token != _requestToken) return;
      setState(() => _loadingMore = false);
      showSnack(context, '加载更多失败', error: true);
    }
  }

  Future<void> _handleAction(
    BuildContext context,
    String value,
    List<ServerPlaylist> playlists,
  ) async {
    final state = context.read<ServerPlaylistsState>();
    if (value == _newPlaylist) {
      final name = await showPlaylistNameDialog(
        context,
        title: '新建歌单',
        hint: '给歌单起个名字',
      );
      if (name == null || !context.mounted) return;
      final error = await state.createPlaylist(name);
      if (!context.mounted) return;
      if (error != null) {
        showSnack(context, error, error: true);
        return;
      }
      ServerPlaylist? created;
      for (final playlist in state.playlists) {
        if (playlist.displayName == name) {
          created = playlist;
          break;
        }
      }
      if (created != null) _selectPlaylist(created.id);
      return;
    }
    if (value == _renamePlaylist) {
      final selected = _selectedOf(playlists);
      if (selected == null || selected.isSystem) return;
      final name = await showPlaylistNameDialog(
        context,
        title: '重命名歌单',
        hint: '输入新的歌单名称',
        initialName: selected.displayName,
      );
      if (name == null || !context.mounted) return;
      final error = await state.renamePlaylist(selected.id, name);
      if (!context.mounted) return;
      if (error != null) showSnack(context, error, error: true);
      return;
    }
    if (value == _deletePlaylist) {
      final selected = _selectedOf(playlists);
      if (selected == null || selected.isSystem) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('删除歌单'),
          content: Text('确定删除「${selected.displayName}」吗？'),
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
      if (confirmed != true || !context.mounted) return;
      final error = await state.deletePlaylist(selected.id);
      if (!context.mounted) return;
      if (error != null) {
        showSnack(context, error, error: true);
        return;
      }
      setState(() => _selectedId = null);
      return;
    }
    _selectPlaylist(value);
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = context.watch<AuthState>().isLoggedIn;
    final server = context.watch<ServerPlaylistsState>();
    final playlists = server.playlists;
    if (loggedIn &&
        !server.initialized &&
        !server.isLoading &&
        server.error == null) {
      _schedulePlaylists();
    }
    final bottomInset = widget.metrics.emptyBottomInset;
    Widget inset(Widget child) => Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: child,
    );
    if (!loggedIn) {
      return inset(
        const EmptyState(
          key: ValueKey<String>('account-playlists-login'),
          title: '登录后查看账号歌单',
          icon: Icons.lock_outline_rounded,
        ),
      );
    }
    if (server.isLoading && playlists.isEmpty) {
      return inset(const LoadingView(message: '正在加载歌单…'));
    }
    final error = server.error;
    if (error != null && playlists.isEmpty) {
      return inset(
        ErrorView(
          message: error,
          onRetry: () => unawaited(server.load(force: true)),
        ),
      );
    }
    if (playlists.isEmpty) {
      return inset(
        const EmptyState(
          key: ValueKey<String>('account-playlists-empty'),
          title: '还没有账号歌单',
          icon: Icons.queue_music_rounded,
        ),
      );
    }
    _ensureSelection(playlists);
    final selected = _selectedOf(playlists);
    final count = _works.isNotEmpty
        ? _pagination.totalCount
        : (selected?.worksCount ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AccountPlaylistHeader(
          title: selected?.displayName ?? '歌单',
          count: count,
          playlists: playlists,
          selected: selected,
          onAction: (value) => _handleAction(context, value, playlists),
        ),
        Expanded(child: _buildWorks(context)),
      ],
    );
  }

  Widget _buildWorks(BuildContext context) {
    if (_loadingWorks && _works.isEmpty) {
      return const LoadingView(message: '正在加载…');
    }
    final error = _worksError;
    if (error != null && _works.isEmpty) {
      return ErrorView(
        message: error,
        onRetry: () {
          final id = _selectedId;
          if (id != null) _loadWorks(playlistId: id, reset: true);
        },
      );
    }
    if (_works.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: widget.metrics.emptyBottomInset),
        child: const EmptyState(
          title: '歌单还是空的',
          icon: Icons.queue_music_rounded,
        ),
      );
    }
    return WorkGrid(
      works: _works,
      padding: EdgeInsets.fromLTRB(12, 4, 12, widget.metrics.emptyBottomInset),
      onTapWork: (work) => AppRoutes.openWork(context, work),
      onRefresh: () {
        final id = _selectedId;
        if (id == null) return Future<void>.value();
        return _loadWorks(playlistId: id, reset: true);
      },
      loadingMore: _loadingMore,
      hasMore: _pagination.totalCount > _works.length,
      onLoadMore: _loadMore,
    );
  }
}

/// 账号歌单标题 + 下拉菜单（切换 / 新建 / 重命名 / 删除）+ 作品数量。
class _AccountPlaylistHeader extends StatelessWidget {
  const _AccountPlaylistHeader({
    required this.title,
    required this.count,
    required this.playlists,
    required this.selected,
    required this.onAction,
  });

  final String title;
  final int count;
  final List<ServerPlaylist> playlists;
  final ServerPlaylist? selected;
  final ValueChanged<String> onAction;

  static const String _newPlaylist = _AccountPlaylistsViewState._newPlaylist;
  static const String _renamePlaylist =
      _AccountPlaylistsViewState._renamePlaylist;
  static const String _deletePlaylist =
      _AccountPlaylistsViewState._deletePlaylist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canEditSelected = selected != null && !selected!.isSystem;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 16, 0),
      child: Row(
        children: [
          Flexible(
            child: PopupMenuButton<String>(
              key: const ValueKey<String>('account-playlist-menu'),
              tooltip: '账号歌单',
              onSelected: onAction,
              itemBuilder: (context) => [
                for (final playlist in playlists)
                  CheckedPopupMenuItem<String>(
                    key: ValueKey<String>('account-playlist-${playlist.id}'),
                    value: playlist.id,
                    checked: selected?.id == playlist.id,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: Text(playlist.displayName, softWrap: true),
                    ),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  key: ValueKey<String>('account-playlist-new'),
                  value: _newPlaylist,
                  child: Text('新建歌单'),
                ),
                PopupMenuItem<String>(
                  key: const ValueKey<String>('account-playlist-rename'),
                  value: _renamePlaylist,
                  enabled: canEditSelected,
                  child: const Text('重命名'),
                ),
                PopupMenuItem<String>(
                  key: const ValueKey<String>('account-playlist-delete'),
                  value: _deletePlaylist,
                  enabled: canEditSelected,
                  child: Text('删除', style: TextStyle(color: scheme.error)),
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
          const Spacer(),
          // 数量贴右，并与歌单名垂直居中对齐。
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

class _DedicatedPlaylistsTab extends StatelessWidget {
  const _DedicatedPlaylistsTab({required this.metrics});

  final _FloatingTabsMetrics metrics;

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
                  padding: EdgeInsets.only(bottom: metrics.emptyBottomInset),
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
                  padding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    metrics.scrollBottomPadding,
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
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => PlaylistDetailPage(playlistId: playlist.id),
        transitionsBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.06, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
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
      borderRadius: AppRadius.radiusMd,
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
                              borderRadius: AppRadius.radiusPill,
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

class _DownloadsEntryButton extends StatelessWidget {
  const _DownloadsEntryButton();

  @override
  Widget build(BuildContext context) {
    final active = context.select<DownloadsState, int>(
      (state) => state.activeTasks.length,
    );
    return IconButton(
      tooltip: '下载管理',
      onPressed: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const DownloadsPage())),
      icon: Badge(
        isLabelVisible: active > 0,
        label: Text(active > 99 ? '99+' : '$active'),
        child: const Icon(Icons.download_rounded),
      ),
    );
  }
}
