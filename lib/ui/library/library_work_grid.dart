import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../data/models/work.dart';
import '../../state/app_settings.dart';
import '../common/work_grid.dart';

/// 带长按回调的响应式作品集合（收藏 / 歌单使用）。
///
/// 复用公共 [WorkGrid]（卡片流 / 列表两种布局 + 长按），
/// 布局跟随全局设置 [AppSettings.workLayout]。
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
    final layout = context.select<AppSettings, WorkLayout>(
      (settings) => settings.workLayout,
    );
    return WorkGrid(
      works: works,
      layout: layout,
      padding: padding,
      onTapWork: onTapWork,
      onLongPressWork: onLongPressWork,
      onRefresh: onRefresh,
      emptyState: emptyState,
    );
  }
}
