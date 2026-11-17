import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';

/// 播放历史卡片流：供资料库「历史」Tab 复用。
///
/// - 顶部一行「最近播放 · N 条」+ 清空按钮（确认后清空全部历史）；
/// - 作品以重做后的 [WorkGrid] 卡片流展示，点击进详情，长按可查看详情 /
///   从历史中移除；
/// - 无历史时显示空态。
class HistorySection extends StatelessWidget {
  const HistorySection({super.key, this.bottomPadding = 24});

  /// 网格底部留白：资料库页会传入小于浮动胶囊高度的值，让最后一行可部分
  /// 位于半透明胶囊之后，形成「浮在内容上」的效果。
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return Selector<CollectionState, List<HistoryEntry>>(
      selector: (_, state) => state.history,
      builder: (context, history, _) {
        if (history.isEmpty) {
          return const EmptyState(
            title: '暂无播放记录',
            subtitle: '播放过的作品会出现在这里，方便下次继续收听',
            icon: Icons.history_rounded,
          );
        }
        return Column(
          children: [
            _Header(
              count: history.length,
              onClear: () => _confirmClear(context),
            ),
            Expanded(
              child: WorkGrid(
                works: [for (final entry in history) entry.work],
                padding: EdgeInsets.fromLTRB(12, 8, 12, bottomPadding),
                onTapWork: (work) => AppRoutes.openWork(context, work),
                onLongPressWork: (work) => _showActions(context, work),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showActions(BuildContext context, Work work) async {
    final action = await showModalBottomSheet<_HistoryAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(
                work.title,
                style: Theme.of(sheetContext).textTheme.titleSmall,
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('查看详情'),
              onTap: () => Navigator.of(sheetContext).pop(_HistoryAction.open),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Text(
                '从历史中移除',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_HistoryAction.remove),
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _HistoryAction.open:
        await AppRoutes.openWork(context, work);
      case _HistoryAction.remove:
        await context.read<CollectionState>().removeHistory(work.id);
        if (!context.mounted) return;
        showSnack(context, '已从历史中移除');
    }
  }

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空播放历史'),
        content: const Text('确定清空全部播放历史吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await context.read<CollectionState>().clearHistory();
    if (!context.mounted) return;
    showSnack(context, '播放历史已清空');
  }
}

enum _HistoryAction { open, remove }

class _Header extends StatelessWidget {
  const _Header({required this.count, required this.onClear});

  final int count;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text('最近播放 · $count 条', style: theme.textTheme.titleMedium),
          ),
          TextButton(
            key: const ValueKey<String>('history-clear'),
            onPressed: onClear,
            child: const Text('清空'),
          ),
        ],
      ),
    );
  }
}
