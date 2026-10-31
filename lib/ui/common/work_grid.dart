import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../data/models/work.dart';
import 'states.dart';
import 'work_card.dart';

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
  });

  final List<Work> works;
  final void Function(Work work) onTapWork;
  final bool loadingMore;
  final bool hasMore;
  final VoidCallback? onLoadMore;
  final EdgeInsetsGeometry padding;

  static int columnsFor(double width) {
    if (width >= 1200) return 6;
    if (width >= 900) return 5;
    if (width >= 700) return 4;
    if (width >= 500) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = columnsFor(width);
    final spacing = width >= 700 ? 16.0 : 12.0;
    return SliverPadding(
      padding: padding,
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 16,
          crossAxisSpacing: spacing,
          mainAxisExtent: _estimatedHeight(width, columns),
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            if (index >= works.length) {
              if (loadingMore) {
                return const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                );
              }
              return null;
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

  double _estimatedHeight(double width, int columns) {
    final itemWidth = (width - 32 - (columns - 1) * (width >= 700 ? 16 : 12)) / columns;
    // 封面(1:1) + 标题两行 + 作者行 + 日期行
    return itemWidth + 74;
  }
}

/// 独立滚动的作品网格（用于搜索结果等页面）。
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

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = WorkSliverGrid.columnsFor(width);
    final spacing = width >= 700 ? 16.0 : 12.0;
    final itemWidth = (width - padding.horizontal - (columns - 1) * spacing) / columns;

    Widget grid = GridView.builder(
      controller: controller,
      padding: padding,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 16,
        crossAxisSpacing: spacing,
        mainAxisExtent: itemWidth + 74,
      ),
      itemCount: works.length + (loadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= works.length) {
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          );
        }
        final work = works[index];
        return WorkCard(work: work, onTap: () => onTapWork(work));
      },
    );

    if (header != null) {
      grid = CustomScrollView(
        controller: controller,
        slivers: [
          SliverToBoxAdapter(child: header),
          SliverFillRemaining(
            hasScrollBody: false,
            child: grid,
          ),
        ],
      );
    }

    if (works.isEmpty && emptyState != null) return emptyState!;

    if (onRefresh != null) {
      return RefreshIndicator(
        onRefresh: onRefresh!,
        child: grid,
      );
    }
    return grid;
  }
}

/// 首页横向作品轨道。
class WorkRail extends StatelessWidget {
  const WorkRail({
    super.key,
    required this.works,
    required this.onTapWork,
    this.height = 200,
    this.itemWidth = 128,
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
