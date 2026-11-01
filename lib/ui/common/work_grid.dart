import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../data/models/work.dart';
import '../../state/app_settings.dart';
import 'states.dart';
import 'work_card.dart';

/// 作品集展示布局切换：卡片流 / 列表。
class WorkLayoutToggle extends StatelessWidget {
  const WorkLayoutToggle({super.key, this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final layout = context.select<AppSettings, WorkLayout>(
      (settings) => settings.workLayout,
    );
    return SegmentedButton<WorkLayout>(
      key: const ValueKey('work-layout-toggle'),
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

/// 自适应列数：手机 2 列（masonry 可变高度），平板递增。
int workColumnsFor(double width) {
  if (width >= 1400) return 6;
  if (width >= 1100) return 5;
  if (width >= 860) return 4;
  if (width >= 620) return 3;
  return 2;
}

/// 作品网格（Sliver 版本）：卡片流为 masonry 两列、高度可变；列表为单列行。
class WorkSliverGrid extends StatelessWidget {
  const WorkSliverGrid({
    super.key,
    required this.works,
    required this.onTapWork,
    this.loadingMore = false,
    this.hasMore = false,
    this.onLoadMore,
    this.padding = const EdgeInsets.fromLTRB(12, 0, 12, 16),
    this.layout = WorkLayout.card,
    this.onLongPressWork,
    this.columns,
  });

  final List<Work> works;
  final void Function(Work work) onTapWork;
  final bool loadingMore;
  final bool hasMore;
  final VoidCallback? onLoadMore;
  final EdgeInsetsGeometry padding;
  final WorkLayout layout;
  final void Function(Work work)? onLongPressWork;
  final int? columns;

  /// 兼容旧代码（masonry 不再需要预估高度）。
  @Deprecated('masonry 布局不再需要预估卡片高度')
  static double cardTextHeight(BuildContext context) =>
      158 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);

  @Deprecated('masonry 布局不再需要预估高度')
  static double listTileHeight(BuildContext context) =>
      124 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);

  @override
  Widget build(BuildContext context) {
    if (layout == WorkLayout.list) {
      final resolved = padding.resolve(Directionality.of(context));
      return SliverPadding(
        padding: EdgeInsets.fromLTRB(
          resolved.left < 16 ? 16 : resolved.left,
          resolved.top,
          resolved.right < 16 ? 16 : resolved.right,
          resolved.bottom,
        ),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (index >= works.length) return _loadMoreIndicator();
              final work = works[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: WorkListRow(
                  work: work,
                  onTap: () => onTapWork(work),
                  onLongPress: onLongPressWork == null
                      ? null
                      : () => onLongPressWork!(work),
                ),
              );
            },
            childCount: works.length + (loadingMore ? 1 : 0),
          ),
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final columnCount = columns ?? workColumnsFor(width);
    return SliverPadding(
      padding: padding,
      sliver: SliverMasonryGrid.count(
        crossAxisCount: columnCount,
        mainAxisSpacing: 18,
        crossAxisSpacing: 10,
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

/// 独立滚动的作品集合（masonry 卡片流 / 列表）。
class WorkGrid extends StatelessWidget {
  const WorkGrid({
    super.key,
    required this.works,
    required this.onTapWork,
    this.controller,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 24),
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
    final columnCount = columns ?? workColumnsFor(width);
    final resolvedPadding = padding.resolve(Directionality.of(context));

    Widget body = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (header != null) SliverToBoxAdapter(child: header!),
        if (layout == WorkLayout.list)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              resolvedPadding.left < 16 ? 16 : resolvedPadding.left,
              resolvedPadding.top,
              resolvedPadding.right < 16 ? 16 : resolvedPadding.right,
              resolvedPadding.bottom,
            ),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  if (index >= works.length) return _footerLoader();
                  final work = works[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: WorkListRow(
                      work: work,
                      onTap: () => onTapWork(work),
                      onLongPress: onLongPressWork == null
                          ? null
                          : () => onLongPressWork!(work),
                    ),
                  );
                },
                childCount: works.length + (loadingMore ? 1 : 0),
              ),
            ),
          )
        else
          SliverPadding(
            padding: padding,
            sliver: SliverMasonryGrid.count(
              crossAxisCount: columnCount,
              mainAxisSpacing: 18,
              crossAxisSpacing: 10,
              childCount: works.length + (loadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= works.length) return _footerLoader();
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
          ),
      ],
    );

    if (onRefresh != null) {
      body = RefreshIndicator(onRefresh: onRefresh!, child: body);
    }
    return body;
  }

  Widget _footerLoader() {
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

/// 兼容旧代码：横向作品轨道（首页已改为卡片信息流）。
@Deprecated('首页已改为卡片信息流')
class WorkRail extends StatelessWidget {
  const WorkRail({
    super.key,
    required this.works,
    required this.onTapWork,
    this.height = 320,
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
          return SizedBox(
            width: itemWidth,
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: WorkCard(
                work: work,
                onTap: () => onTapWork(work),
                showProgress: false,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 兼容旧代码：横向轨道骨架。
@Deprecated('首页已改为卡片信息流')
class WorkRailSkeleton extends StatelessWidget {
  const WorkRailSkeleton({
    super.key,
    this.height = 320,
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
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }
}
