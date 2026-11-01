import 'package:flutter/material.dart';

import '../../data/models/work.dart';
import '../common/work_grid.dart';

/// 带长按回调的作品集合（收藏 / 歌单使用）。
///
/// 复用公共 [WorkGrid] 的卡片流（masonry）布局，不再提供列表布局切换。
class LibraryWorkGrid extends StatelessWidget {
  const LibraryWorkGrid({
    super.key,
    required this.works,
    required this.onTapWork,
    this.onLongPressWork,
    this.onRefresh,
    this.emptyState,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
  });

  final List<Work> works;
  final void Function(Work work) onTapWork;
  final void Function(Work work)? onLongPressWork;
  final Future<void> Function()? onRefresh;
  final Widget? emptyState;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return WorkGrid(
      works: works,
      padding: padding,
      onTapWork: onTapWork,
      onLongPressWork: onLongPressWork,
      onRefresh: onRefresh,
      emptyState: emptyState,
    );
  }
}
