import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../data/models/work.dart';
import '../../state/app_settings.dart';
import 'states.dart';
import 'work_card.dart';

/// 作品集展示布局：卡片流 / 列表。
class WorkLayoutToggle extends StatelessWidget {
  const WorkLayoutToggle({super.key, this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final layout = context.select<AppSettings, WorkLayout>(
      (settings) => settings.workLayout,
    );
    return SegmentedButton<WorkLayout>(
      segments: const [
        ButtonSegment(
          value: WorkLayout.card,
          icon: Icon(Icons.grid_view_rounded, size: 18),
          tooltip: '卡片流',
        ),
        ButtonSegment(
          value: WorkLayout.list,
          icon: Icon(Icons.view_agenda_outlined, size: 18),
          tooltip: '列表',
        ),
      ],
      selected: {layout},
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: dense ? VisualDensity.compact : VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: dense ? 6 : 10),
        ),
      ),
      onSelectionChanged: (selection) {
        if (selection.isEmpty) return;
        context.read<AppSettings>().workLayout = selection.first;
      },
    );
  }
}

/// 自适应列数的作品网格（Sliver 版本，用于 CustomScrollView）。
class WorkSliverGrid extends StatelessWidget {
  const WorkSliverGrid({
    super.key,
    required this.works,
    required this.onTapWork,
    this.loadingMore = false,
    this.hasMore = false,
    this.onLoadMore,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
    this.layout = WorkLayout.card,
    this.columns,
  });

  final List<Work> works;
  final void Function(Work work) onTapWork;
  final bool loadingMore;
  final bool hasMore;
  final VoidCallback? onLoadMore;
  final EdgeInsetsGeometry padding;
  final WorkLayout layout;
  final int? columns;

  static int columnsFor(double width) {
    if (width >= 1400) return 6;
    if (width >= 1100) return 5;
    if (width >= 860) return 4;
    if (width >= 620) return 3;
    return 2;
  }

  /// 卡片流中卡片文字区域所需高度（随系统字体缩放）。
  static double cardTextHeight(BuildContext context) {
    final scale =
        MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6).toDouble();
    return 158 * scale;
  }

  /// 列表布局单行高度（随系统字体缩放）。
  static double listTileHeight(BuildContext context) {
    final scale =
        MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6).toDouble();
    return 124 * scale;
  }

  @override
  Widget build(BuildContext context) {
    if (layout == WorkLayout.list) {
      return SliverPadding(
        padding: EdgeInsets.only(
          top: padding.resolve(Directionality.of(context)).top,
          bottom: padding.resolve(Directionality.of(context)).bottom,
        ),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (index >= works.length) {
                return _loadMoreIndicator();
              }
              final work = works[index];
              return WorkListTile(
                work: work,
                onTap: () => onTapWork(work),
              );
            },
            childCount: works.length + (loadingMore ? 1 : 0),
          ),
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final columnCount = columns ?? columnsFor(width);
    final spacing = width >= 700 ? 16.0 : 12.0;
    final contentPadding = padding.resolve(Directionality.of(context));
    final itemWidth = (width -
            contentPadding.horizontal -
            (columnCount - 1) * spacing) /
        columnCount;
    return SliverPadding(
      padding: padding,
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columnCount,
          mainAxisSpacing: 16,
          crossAxisSpacing: spacing,
          mainAxisExtent: itemWidth * (3 / 4) + cardTextHeight(context),
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            if (index >= works.length) {
              return _loadMoreIndicator();
            }
            final work = works[index];
            return WorkCard(
              work: work,
              onTap: () => onTapWork(work),
            );
          },
          childCount: works.length + (hasMore ? 1 : 0),
        ),
      ),
    );
  }

  Widget _loadMoreIndicator() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      ),
    );
  }
}

/// 独立滚动的作品集合（卡片流 / 列表两种布局，用于搜索、分类、收藏等页面）。
class WorkGrid extends StatelessWidget {
  const WorkGrid({
    super.key,
    required this.works,
    required this.onTapWork,
    this.controller,
    this.padding = const EdgeInsets.all(16),
    this.onRefresh,
    this.loadingMore = false,
    this.hasMore = false,
    this.onLoadMore,
    this.header,
    this.emptyState,
    this.layout = WorkLayout.card,
    this.layoutToggle,
    this.columns,
    this.onLongPressWork,
  });

  final List<Work> works;
  final void Function(Work work) onTapWork;
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;
  final Future<void> Function()? onRefresh;
  final bool loadingMore;
  final bool hasMore;
  final VoidCallback? onLoadMore;
  final Widget? header;
  final Widget? emptyState;
  final WorkLayout layout;
  final Widget? layoutToggle;
  final int? columns;
  final void Function(Work work)? onLongPressWork;

  @override
  Widget build(BuildContext context) {
    if (works.isEmpty && emptyState != null && !loadingMore) {
      final content = emptyState!;
      if (onRefresh == null) return content;
      return RefreshIndicator(
        onRefresh: onRefresh!,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.6,
              child: content,
            ),
          ],
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final columnCount = columns ?? WorkSliverGrid.columnsFor(width);
    final spacing = width >= 700 ? 16.0 : 12.0;
    final resolvedPadding = padding.resolve(Directionality.of(context));
    final itemWidth = (width -
            resolvedPadding.horizontal -
            (columnCount - 1) * spacing) /
        columnCount;

    final slivers = <Widget>[
      if (header != null) SliverToBoxAdapter(child: header!),
      if (layout == WorkLayout.list)
        SliverPadding(
          padding: EdgeInsets.only(
            top: resolvedPadding.top,
            bottom: resolvedPadding.bottom,
          ),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                if (index >= works.length) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    ),
                  );
                }
                final work = works[index];
                return WorkListTile(
                  work: work,
                  onTap: () => onTapWork(work),
                  onLongPress: onLongPressWork == null
                      ? null
                      : () => onLongPressWork!(work),
                );
              },
              childCount: works.length + (loadingMore ? 1 : 0),
            ),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.only(
            left: resolvedPadding.left,
            right: resolvedPadding.right,
            top: resolvedPadding.top,
            bottom: resolvedPadding.bottom,
          ),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columnCount,
              mainAxisSpacing: 16,
              crossAxisSpacing: spacing,
              mainAxisExtent:
                  itemWidth * (3 / 4) + WorkSliverGrid.cardTextHeight(context),
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                if (index >= works.length) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    ),
                  );
                }
                final work = works[index];
                return WorkCard(
                  work: work,
                  onTap: () => onTapWork(work),
                  onLongPress: onLongPressWork == null
                      ? null
                      : () => onLongPressWork!(work),
                );
              },
              childCount: works.length + (loadingMore ? 1 : 0),
            ),
          ),
        ),
    ];

    Widget body = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: slivers,
    );

    if (onRefresh != null) {
      body = RefreshIndicator(onRefresh: onRefresh!, child: body);
    }
    return body;
  }
}

/// 首页横向作品轨道（卡片流）。
class WorkRail extends StatelessWidget {
  const WorkRail({
    super.key,
    required this.works,
    required this.onTapWork,
    this.height = 262,
    this.itemWidth = 180,
    this.loading = false,
    this.emptyHint,
  });

  final List<Work> works;
  final void Function(Work work) onTapWork;
  final double height;
  final double itemWidth;
  final bool loading;
  final Widget? emptyHint;

  @override
  Widget build(BuildContext context) {
    if (loading && works.isEmpty) {
      return SizedBox(
        height: height,
        child: const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    if (works.isEmpty) {
      return SizedBox(
        height: 80,
        child: emptyHint ??
            const EmptyState(
              title: '暂无内容',
              icon: Icons.auto_awesome_outlined,
              compact: true,
            ),
      );
    }
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.pagePadding),
        itemCount: works.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final work = works[index];
          return WorkCompactCard(
            work: work,
            width: itemWidth,
            onTap: () => onTapWork(work),
          );
        },
      ),
    );
  }
}

class WorkRailSkeleton extends StatelessWidget {
  const WorkRailSkeleton({
    super.key,
    this.height = 262,
    this.itemWidth = 180,
  });

  final double height;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.pagePadding),
        itemCount: 4,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, __) => Container(
          width: itemWidth,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}

