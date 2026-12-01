import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../../core/constants.dart';
import '../../data/models/work.dart';
import 'work_card.dart';

/// 自适应列数：手机 2 列（masonry 可变高度），平板递增。
int workColumnsFor(double width) {
  if (width >= 1400) return 6;
  if (width >= 1100) return 5;
  if (width >= 860) return 4;
  if (width >= 620) return 3;
  return 2;
}

/// 作品网格（Sliver 版本）：masonry 卡片流，高度可变、底部不对齐。
///
/// 未指定 [columns] 时通过 [SliverLayoutBuilder] 按父约束宽度（而非全屏宽度）
/// 计算列数，适配分屏、窄窗或嵌套面板。
class WorkSliverGrid extends StatelessWidget {
  const WorkSliverGrid({
    super.key,
    required this.works,
    required this.onTapWork,
    this.loadingMore = false,
    this.hasMore = false,
    this.onLoadMore,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onLongPressWork,
    this.columns,
  });

  final List<Work> works;
  final void Function(Work work) onTapWork;
  final bool loadingMore;
  final bool hasMore;
  final VoidCallback? onLoadMore;
  final EdgeInsetsGeometry padding;
  final void Function(Work work)? onLongPressWork;
  final int? columns;

  @override
  Widget build(BuildContext context) {
    final fixed = columns;
    if (fixed != null) {
      return _buildSliver(fixed);
    }
    return SliverLayoutBuilder(
      builder: (context, constraints) =>
          _buildSliver(workColumnsFor(constraints.crossAxisExtent)),
    );
  }

  Widget _buildSliver(int columnCount) {
    return SliverPadding(
      padding: padding,
      sliver: SliverMasonryGrid.count(
        crossAxisCount: columnCount,
        mainAxisSpacing: AppSpacing.md,
        crossAxisSpacing: AppSpacing.md,
        childCount: works.length + (loadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= works.length) return _loadMoreIndicator();
          final work = works[index];
          return WorkCard(
            work: work,
            onTap: () => onTapWork(work),
            onLongPress: onLongPressWork == null
                ? null
                : () => onLongPressWork!(work),
          );
        },
      ),
    );
  }

  Widget _loadMoreIndicator() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      ),
    );
  }
}

/// 独立滚动的作品集合（仅 masonry 卡片流）。
class WorkGrid extends StatelessWidget {
  const WorkGrid({
    super.key,
    required this.works,
    required this.onTapWork,
    this.controller,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onRefresh,
    this.loadingMore = false,
    this.hasMore = false,
    this.onLoadMore,
    this.header,
    this.emptyState,
    this.onLongPressWork,
    this.columns,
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
  final void Function(Work work)? onLongPressWork;
  final int? columns;

  @override
  Widget build(BuildContext context) {
    if (works.isEmpty && emptyState != null && !loadingMore) {
      final content = emptyState!;
      if (onRefresh == null) return content;
      return LayoutBuilder(
        builder: (context, constraints) {
          final minHeight = constraints.hasBoundedHeight
              ? constraints.maxHeight * 0.6
              : MediaQuery.sizeOf(context).height * 0.6;
          return RefreshIndicator(
            onRefresh: onRefresh!,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [SizedBox(height: minHeight, child: content)],
            ),
          );
        },
      );
    }

    Widget body = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (header != null) SliverToBoxAdapter(child: header!),
        WorkSliverGrid(
          works: works,
          onTapWork: onTapWork,
          loadingMore: loadingMore,
          hasMore: hasMore,
          onLoadMore: onLoadMore,
          padding: padding,
          onLongPressWork: onLongPressWork,
          columns: columns,
        ),
      ],
    );

    if (onRefresh != null) {
      body = RefreshIndicator(onRefresh: onRefresh!, child: body);
    }
    return body;
  }
}
