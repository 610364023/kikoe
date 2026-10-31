import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../state/app_settings.dart';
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
    final layout = context.select<AppSettings, WorkLayout>(
      (settings) => settings.workLayout,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          const Padding(
            padding: EdgeInsets.only(right: AppSpacing.sm),
            child: WorkLayoutToggle(),
          ),
        ],
      ),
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
                ..._buildContent(context, layout),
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
          TextButton.icon(
            onPressed: _toggleDirection,
            icon: Icon(
              _query.sort == SortDirection.desc
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              size: 16,
            ),
            label: Text(_query.sort.label),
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

  List<Widget> _buildContent(BuildContext context, WorkLayout layout) {
    final works = _controller.works;
    if (works.isEmpty && _controller.isLoading) {
      return [_CategoryGridSkeleton(layout: layout)];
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
        layout: layout,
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

/// 分类页首屏骨架（随卡片流 / 列表布局变化）。
class _CategoryGridSkeleton extends StatelessWidget {
  const _CategoryGridSkeleton({required this.layout});

  final WorkLayout layout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base = scheme.surfaceContainerHighest.withValues(alpha: 0.55);
    if (layout == WorkLayout.list) {
      return SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) => Container(
            height: WorkSliverGrid.listTileHeight(context) - 16,
            margin: const EdgeInsets.symmetric(
              horizontal: AppSpacing.pagePadding,
              vertical: AppSpacing.xs,
            ),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 104,
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: base,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _skeletonBar(base, 12),
                      const SizedBox(height: 8),
                      _skeletonBar(base, 12, widthFactor: 0.7),
                      const SizedBox(height: 10),
                      _skeletonBar(base, 10, widthFactor: 0.45),
                      const SizedBox(height: 8),
                      _skeletonBar(base, 10, widthFactor: 0.6),
                    ],
                  ),
                ),
              ],
            ),
          ),
          childCount: 6,
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final columns = WorkSliverGrid.columnsFor(width);
    final spacing = width >= 700 ? 16.0 : 12.0;
    const padding = AppSpacing.pagePadding;
    final itemWidth = (width - padding * 2 - (columns - 1) * spacing) / columns;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(padding, 0, padding, padding),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 16,
          crossAxisSpacing: spacing,
          mainAxisExtent:
              itemWidth * (3 / 4) + WorkSliverGrid.cardTextHeight(context),
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) => Card(
            clipBehavior: Clip.antiAlias,
            color: scheme.surfaceContainerLow,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 4 / 3,
                  child: DecoratedBox(decoration: BoxDecoration(color: base)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _skeletonBar(base, 12),
                      const SizedBox(height: 6),
                      _skeletonBar(base, 12, widthFactor: 0.7),
                      const SizedBox(height: 8),
                      _skeletonBar(base, 10, widthFactor: 0.45),
                      const SizedBox(height: 6),
                      _skeletonBar(base, 10, widthFactor: 0.75),
                    ],
                  ),
                ),
              ],
            ),
          ),
          childCount: columns * 3,
        ),
      ),
    );
  }

  Widget _skeletonBar(Color color, double height, {double widthFactor = 1}) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }
}
