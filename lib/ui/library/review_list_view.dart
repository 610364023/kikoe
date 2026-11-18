import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/review.dart';
import '../../state/auth_state.dart';
import '../../state/user_reviews_state.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';
import '../work/work_review_sheet.dart';

/// 滚动到底前多少像素触发翻页（asmr.one 列表体验：提前加载下一页）。
const double _kLoadMoreThreshold = 240;

/// 列表底部默认留白。
///
/// 资料库页会传入与浮动胶囊一致的防遮挡留白；这里的默认值同样**小于**
/// 资料库底部浮动胶囊占用高度（46），保证独立使用时观感一致。
const double _kDefaultBottomPadding = 34;

/// 资料库收藏页的「我的评价 / 我的进度」服务端列表。
///
/// 数据由 [UserReviewsState] 提供（`GET /api/review`，需登录）。父组件只负责
/// 传入 [filter]；切换范围时用 `key: ValueKey<ReviewListFilter>(filter)` 重建
/// 本组件，由本组件在挂载后同步 [UserReviewsState.filter] 并触发加载。
class ReviewListSection extends StatefulWidget {
  const ReviewListSection({
    super.key,
    required this.filter,
    this.bottomPadding = _kDefaultBottomPadding,
  });

  /// 当前列表范围（我的评价 / 想听 / 在听 / 听过 / 重听 / 搁置）。
  final ReviewListFilter filter;

  /// 列表底部留白，避免内容被资料库底部浮动胶囊遮挡。
  final double bottomPadding;

  @override
  State<ReviewListSection> createState() => _ReviewListSectionState();
}

class _ReviewListSectionState extends State<ReviewListSection> {
  final ScrollController _scrollController = ScrollController();
  bool _loadScheduled = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(ReviewListSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 正常切换范围由父组件的 ValueKey 重建本组件；这里兜底处理未换 key
    // 的原地更新（例如外部直接替换 filter）。
    if (oldWidget.filter != widget.filter) _scheduleLoad();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  /// 首帧之后再触发加载：build 期间不发起 I/O，也不在 build 里通知状态。
  void _scheduleLoad() {
    if (_loadScheduled) return;
    _loadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScheduled = false;
      if (!mounted) return;
      unawaited(_bootstrap());
    });
  }

  Future<void> _bootstrap() async {
    final state = context.read<UserReviewsState>();
    if (!state.canBrowse) return;
    if (state.filter != widget.filter) {
      // 切换范围：selectFilter 会清空旧列表并按新条件重新加载。
      await state.selectFilter(widget.filter);
      return;
    }
    await state.load();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    // 内容不足一屏时不要自动翻页，避免刚进入页面就连翻多页。
    if (position.maxScrollExtent <= 0) return;
    if (position.extentAfter > _kLoadMoreThreshold) return;
    final state = context.read<UserReviewsState>();
    if (!state.hasMore || state.isLoadingMore || state.isLoading) return;
    unawaited(state.loadMore());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<UserReviewsState>();
    // watch 登录态：未登录时显示登录提示，登录后（例如从档案页登录返回）
    // 需要自动补一次加载。
    final canBrowse = context.watch<AuthState>().isLoggedIn;
    if (canBrowse &&
        !state.initialized &&
        !state.isLoading &&
        state.error == null) {
      _scheduleLoad();
    }
    if (!canBrowse) {
      return _buildPlaceholder(
        const EmptyState(
          key: ValueKey<String>('review-login-required'),
          title: '登录后可查看我的评价与进度',
          subtitle: '登录账号后，评价过的作品与「想听 / 在听 / 听过」等收听进度会显示在这里',
          icon: Icons.lock_outline_rounded,
        ),
      );
    }
    if (state.filter != widget.filter) {
      // 范围刚切换、状态尚未同步：先显示加载占位，避免闪现上一个范围的数据。
      // 下一帧的 postFrameCallback 会通过 selectFilter 完成同步与加载。
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildToolbar(context, state, loading: true),
          Expanded(
            child: _buildPlaceholder(const LoadingView(message: '正在加载…')),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolbar(context, state),
        Expanded(child: _buildBody(context, state)),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 结构
  // ---------------------------------------------------------------------------

  Widget _buildToolbar(
    BuildContext context,
    UserReviewsState state, {
    bool loading = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final countLabel = loading || (state.isLoading && state.reviews.isEmpty)
        ? '正在加载…'
        : state.initialized
        ? '${state.pagination.totalCount} 个作品'
        : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              countLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<ReviewListSort>(
              key: const ValueKey<String>('review-sort-dropdown'),
              value: state.sort,
              isDense: true,
              borderRadius: BorderRadius.circular(AppRadius.md),
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurface,
              ),
              items: [
                for (final option in ReviewListSort.values)
                  DropdownMenuItem<ReviewListSort>(
                    value: option,
                    child: Text(option.label),
                  ),
              ],
              onChanged: (value) {
                if (value == null || value == state.sort) return;
                unawaited(state.selectSort(value));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, UserReviewsState state) {
    if (state.isLoading && state.reviews.isEmpty) {
      return _buildPlaceholder(const LoadingView(message: '正在加载…'));
    }
    final error = state.error;
    if (error != null && state.reviews.isEmpty) {
      return _buildScrollablePlaceholder(
        ErrorView(
          message: error,
          onRetry: () => unawaited(state.load(force: true)),
        ),
      );
    }
    final reviews = state.reviews;
    if (reviews.isEmpty) {
      return _buildScrollablePlaceholder(_buildEmptyState());
    }
    // 与首页 / 收藏一致：作品列表统一使用 masonry 卡片流，不再为评价列表
    // 单独做「列表行」样式。长按卡片打开评价面板。
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: CustomScrollView(
        key: const ValueKey<String>('review-list'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          WorkSliverGrid(
            works: [for (final review in reviews) review.work],
            onTapWork: (work) => AppRoutes.openWork(context, work),
            onLongPressWork: (work) {
              for (final review in reviews) {
                if (review.work.id == work.id) {
                  unawaited(_openReviewSheet(review));
                  return;
                }
              }
            },
            loadingMore: state.isLoadingMore,
            hasMore: state.hasMore,
            onLoadMore: () => unawaited(state.loadMore()),
            padding: EdgeInsets.fromLTRB(12, 4, 12, widget.bottomPadding),
          ),
          if (state.hasMore && !state.isLoadingMore)
            SliverToBoxAdapter(child: _buildLoadMoreFooter(context, state)),
        ],
      ),
    );
  }

  /// 非滚动占位（登录提示）：底部留白避免被浮动胶囊遮挡。
  Widget _buildPlaceholder(Widget child) {
    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomPadding),
      child: child,
    );
  }

  /// 可下拉刷新的占位（空态 / 错误）：内容不足一屏时也能下拉刷新。
  Widget _buildScrollablePlaceholder(Widget child) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: EdgeInsets.only(bottom: widget.bottomPadding),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final copy = _emptyCopy(widget.filter);
    return EmptyState(
      key: const ValueKey<String>('review-empty'),
      title: copy.title,
      subtitle: copy.subtitle,
      icon: copy.icon,
    );
  }

  Widget _buildLoadMoreFooter(BuildContext context, UserReviewsState state) {
    final theme = Theme.of(context);
    if (state.isLoadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            '正在加载更多…',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: TextButton(
          onPressed: () => unawaited(state.loadMore()),
          child: const Text('加载更多'),
        ),
      ),
    );
  }

  Future<void> _refresh() => context.read<UserReviewsState>().refresh();

  Future<void> _openReviewSheet(RemoteReview review) async {
    await showWorkReviewSheet(context, review.work);
  }
}

// ---------------------------------------------------------------------------
// 空态文案
// ---------------------------------------------------------------------------

/// 各范围的空态文案（参考 asmr.one 收藏页提示）。
({String title, String subtitle, IconData icon}) _emptyCopy(
  ReviewListFilter filter,
) {
  switch (filter) {
    case ReviewListFilter.review:
      return (
        title: '还没有评价过作品',
        subtitle: '在作品详情页给作品评分或写下评价，就会显示在这里',
        icon: Icons.rate_review_outlined,
      );
    case ReviewListFilter.marked:
      return (
        title: '还没有想听的作品',
        subtitle: '在作品界面上点击星标或标记进度，作品就会出现在这里',
        icon: Icons.bookmark_border_rounded,
      );
    case ReviewListFilter.listening:
      return (
        title: '还没有在听的作品',
        subtitle: '把作品标记为「在听」，收听进度会显示在这里',
        icon: Icons.headphones_outlined,
      );
    case ReviewListFilter.listened:
      return (
        title: '还没有听过的作品',
        subtitle: '把作品标记为「听过」，就会显示在这里',
        icon: Icons.check_circle_outline_rounded,
      );
    case ReviewListFilter.replay:
      return (
        title: '还没有重听的作品',
        subtitle: '把作品标记为「重听」，就会显示在这里',
        icon: Icons.replay_rounded,
      );
    case ReviewListFilter.postponed:
      return (
        title: '还没有搁置的作品',
        subtitle: '把作品标记为「搁置」，就会显示在这里',
        icon: Icons.pause_circle_outline_rounded,
      );
  }
}
