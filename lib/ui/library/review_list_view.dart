import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/review.dart';
import '../../state/auth_state.dart';
import '../../state/user_reviews_state.dart';
import '../common/states.dart';
import '../common/work_cover.dart';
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
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: ListView.builder(
        key: const ValueKey<String>('review-list'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, widget.bottomPadding),
        itemCount: reviews.length + (state.hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= reviews.length) {
            return _buildLoadMoreFooter(context, state);
          }
          final review = reviews[index];
          return _ReviewListItem(
            key: ValueKey<String>('review-item-${review.work.id}'),
            review: review,
            showReviewText: widget.filter == ReviewListFilter.review,
            onEdit: () => _openReviewSheet(review),
          );
        },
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

// ---------------------------------------------------------------------------
// 列表项
// ---------------------------------------------------------------------------

/// 一条服务端评价 / 进度记录：封面 + 标题 + 社团 / 发售日 + 评分 + 进度标签。
class _ReviewListItem extends StatelessWidget {
  const _ReviewListItem({
    super.key,
    required this.review,
    required this.showReviewText,
    required this.onEdit,
  });

  final RemoteReview review;

  /// 「我的评价」范围展示评价文字（2 行）；进度范围只展示标记信息。
  final bool showReviewText;

  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final work = review.work;
    final rating = review.rating ?? work.userRating?.round();
    final hasRating = rating != null && rating > 0;
    final reviewText = (review.reviewText ?? work.reviewText ?? '').trim();
    final progress = ReviewProgress.fromValue(review.progress ?? work.progress);
    final meta = [
      if (work.displayCircle.isNotEmpty) work.displayCircle,
      if ((work.release ?? '').isNotEmpty) FormatUtils.date(work.release),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: AppSurfaces.card(scheme),
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => AppRoutes.openWork(context, work),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WorkCover(
                  work: work,
                  size: CoverSize.thumbnail,
                  showRjBadge: false,
                  showDateBadge: false,
                  width: 56,
                  borderRadius: AppRadius.sm,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        work.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (hasRating || progress != null) ...[
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (hasRating)
                              _StarRating(
                                key: ValueKey<String>(
                                  'review-item-stars-${work.id}',
                                ),
                                rating: rating,
                              ),
                            if (progress != null)
                              _ProgressBadge(progress: progress),
                          ],
                        ),
                      ],
                      if (showReviewText && reviewText.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          reviewText,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey<String>('review-item-edit-${work.id}'),
                  tooltip: '编辑评价',
                  visualDensity: VisualDensity.compact,
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 我的评分星星（amber 实心 / 灰色空心，固定 5 颗）。
class _StarRating extends StatelessWidget {
  const _StarRating({super.key, required this.rating});

  final int rating;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = rating.clamp(0, 5);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 1; star <= 5; star++)
          Icon(
            star <= value ? Icons.star_rounded : Icons.star_border_rounded,
            size: 14,
            color: star <= value
                ? Colors.amber.shade600
                : scheme.onSurfaceVariant.withValues(alpha: 0.45),
          ),
      ],
    );
  }
}

/// 收听进度小标签（想听 / 在听 / 听过 / 重听 / 搁置）。
class _ProgressBadge extends StatelessWidget {
  const _ProgressBadge({required this.progress});

  final ReviewProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Text(
        progress.label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
      ),
    );
  }
}
