import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../state/work_list_controller.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';

/// 分类作品列表：Kikoeru 作品流 + 排序切换 + 无限滚动 + 下拉刷新。
///
/// 由首页「查看全部」进入，[initialQuery] 与对应首页轨道保持一致
/// （含隐藏 NSFW / 仅字幕 / 页面大小等条件）。
class CategoryListPage extends StatefulWidget {
  const CategoryListPage({
    super.key,
    required this.title,
    required this.initialQuery,
  });

  final String title;
  final WorkQuery initialQuery;

  @override
  State<CategoryListPage> createState() => _CategoryListPageState();
}

class _CategoryListPageState extends State<CategoryListPage> {
  /// 「查看全部」里提供的可切换排序字段。
  static const List<WorkOrder> _orderOptions = [
    WorkOrder.release,
    WorkOrder.dlCount,
    WorkOrder.rate,
    WorkOrder.reviewCount,
    WorkOrder.createDate,
    // 随机排序：random 分页洗牌 / betterRandom 单条更好随机。
    WorkOrder.random,
    WorkOrder.betterRandom,
  ];

  late final AppServices _services;
  late final ScrollController _scrollController;
  late WorkQuery _query;
  late WorkListController _controller;

  @override
  void initState() {
    super.initState();
    _services = context.read<AppServices>();
    _query = widget.initialQuery;
    _scrollController = ScrollController()..addListener(_onScroll);
    _controller = WorkListController(api: _services.api, query: _query);
    _controller.loadInitial();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    // betterRandom 只返回 1 条且不支持分页，避免触底后反复请求。
    if (_query.order == WorkOrder.betterRandom) return;
    if (_scrollController.position.extentAfter < 600) {
      _controller.loadMore();
    }
  }

  void _updateQuery(WorkQuery next) {
    if (next == _query) return;
    setState(() => _query = next);
    _controller.updateQuery(next);
  }

  void _changeOrder(WorkOrder order) =>
      _updateQuery(_query.copyWith(order: order));

  void _toggleDirection() => _updateQuery(
    _query.copyWith(
      sort: _query.sort == SortDirection.desc
          ? SortDirection.asc
          : SortDirection.desc,
    ),
  );

  void _toggleSubtitles() =>
      _updateQuery(_query.copyWith(subtitleOnly: !_query.subtitleOnly));

  void _toggleNsfw() =>
      _updateQuery(_query.copyWith(hideNsfw: !_query.hideNsfw));

  Future<void> _refresh() => _controller.refresh();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          return RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _buildFilterBar(context)),
                ..._buildContent(context),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = _controller.pagination.totalCount;
    final showCount = total > 0 && !_controller.isLoading;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pagePadding,
        AppSpacing.sm,
        AppSpacing.pagePadding,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          if (showCount) ...[
            Text(
              '共 ${FormatUtils.count(total)} 部',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
          ],
          for (final order in _orderOptions) ...[
            ChoiceChip(
              label: Text(order.label),
              selected: _query.order == order,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onSelected: (_) => _changeOrder(order),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          // 随机排序与升/降序无关，隐藏方向切换。
          if (_query.order.supportsDirection)
            TextButton.icon(
              onPressed: _toggleDirection,
              icon: Icon(
                _query.sort == SortDirection.desc
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 16,
              ),
              label: Text(_query.sort.label),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Text(
                '随机排序无方向',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          FilterChip(
            label: const Text('仅字幕'),
            selected: _query.subtitleOnly,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: (_) => _toggleSubtitles(),
          ),
          const SizedBox(width: AppSpacing.sm),
          FilterChip(
            label: const Text('隐藏 R18'),
            selected: _query.hideNsfw,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: (_) => _toggleNsfw(),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildContent(BuildContext context) {
    final works = _controller.works;
    if (works.isEmpty && _controller.isLoading) {
      return const [_CategoryGridSkeleton()];
    }
    if (works.isEmpty && _controller.error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            message: _controller.error!,
            onRetry: () => _controller.loadInitial(force: true),
          ),
        ),
      ];
    }
    if (works.isEmpty && _controller.initialized) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            title: '暂无作品',
            subtitle: '下拉刷新，或换一个排序条件试试',
            icon: Icons.inbox_outlined,
            actionLabel: '刷新',
            onAction: _refresh,
          ),
        ),
      ];
    }
    return [
      WorkSliverGrid(
        works: works,
        onTapWork: (work) => AppRoutes.openWork(context, work),
        loadingMore: _controller.isLoadingMore,
        hasMore: _controller.hasMore,
        onLoadMore: _controller.loadMore,
      ),
      if (works.isNotEmpty && !_controller.hasMore)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            child: Center(
              child: Text(
                '已经到底啦',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
    ];
  }
}

/// 分类页首屏骨架：masonry 双列卡片占位（封面 4:3），与真实卡片同款
/// 淡描边 / 圆角 / 间距（无阴影）。
class _CategoryGridSkeleton extends StatelessWidget {
  const _CategoryGridSkeleton();

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        // 与 WorkSliverGrid 默认 padding 一致：上下左右等宽。
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _skeletonColumn(3)),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: _skeletonColumn(3)),
          ],
        ),
      ),
    );
  }

  Widget _skeletonColumn(int count) {
    return Column(
      children: [
        for (var i = 0; i < count; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.md),
            child: _CategoryCardSkeleton(),
          ),
      ],
    );
  }
}

/// 分类页卡片骨架：4:3 封面占位 + 文字条。
class _CategoryCardSkeleton extends StatelessWidget {
  const _CategoryCardSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.surfaceContainerHighest.withValues(alpha: 0.55);
    Widget bar(double height, {double widthFactor = 1}) {
      return FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppSurfaces.cardElevated(scheme),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(color: color),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(9, widthFactor: 0.45),
                const SizedBox(height: 5),
                bar(12),
                const SizedBox(height: 5),
                bar(12, widthFactor: 0.8),
                const SizedBox(height: 5),
                bar(9, widthFactor: 0.55),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
