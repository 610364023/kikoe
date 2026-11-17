import 'package:flutter/material.dart';

import '../../data/models/playback_track.dart';
import 'player_queue_item.dart';

/// 播放队列列表（空态 / 标题 / 长按拖动排序 / 曲目行）。
///
/// 队列顺序即播放顺序：长按任意曲目行即可上下拖动，松手后通过
/// [onReorder] 把新的索引交给播放控制器。
class PlayerQueueList extends StatelessWidget {
  const PlayerQueueList({
    super.key,
    required this.queue,
    required this.currentIndex,
    required this.onPlay,
    required this.onRemove,
    required this.onMenu,
    required this.onReorder,
  });

  final List<PlaybackTrack> queue;
  final int currentIndex;
  final ValueChanged<int> onPlay;
  final ValueChanged<int> onRemove;
  final ValueChanged<int> onMenu;

  /// 拖动排序回调，参数语义与 [ReorderableListView.onReorder] 完全一致：
  /// 向下移动时 [newIndex] 是「移除该项之前」的插入位置，调用方
  /// （`PlaybackController.move`）会自行减 1，这里不能提前修正。
  final void Function(int oldIndex, int newIndex) onReorder;

  @override
  Widget build(BuildContext context) {
    if (queue.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Text(
          '队列是空的\n从作品详情页添加曲目后会显示在这里',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.white38,
            height: 1.6,
          ),
        ),
      );
    }
    // 整条队列都来自同一作品时，逐行重复作品名没有信息量，直接隐藏副标题。
    final sameWork = queue.every((track) => track.workId == queue.first.workId);
    return ReorderableListView.builder(
      key: const Key('player-queue-list'),
      padding: EdgeInsets.zero,
      // 关闭桌面端默认拖动手柄：统一由整行长按触发拖动，避免手柄与行尾
      // 「更多」按钮重叠，移动端 / 桌面端行为也保持一致。
      buildDefaultDragHandles: false,
      header: _QueueSectionLabel(
        label: '当前播放队列 · ${queue.length} 首',
        hint: queue.length > 1 ? '长按拖动排序' : null,
      ),
      footer: const SizedBox(height: 8),
      itemCount: queue.length,
      onReorder: onReorder,
      proxyDecorator: _buildDragProxy,
      itemBuilder: (context, index) {
        final track = queue[index];
        // 用实例身份作为 key：拖动 / move 只搬移同一批实例，顺序变化时 key
        // 保持稳定；同一曲目在队列里重复出现时也是不同实例，不会撞 key。
        return ReorderableDelayedDragStartListener(
          key: ObjectKey(track),
          index: index,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlayerQueueItem(
                track: track,
                index: index,
                active: index == currentIndex,
                showWorkTitle: !sameWork,
                onPlay: () => onPlay(index),
                onRemove: () => onRemove(index),
                onMenu: () => onMenu(index),
              ),
              if (index != queue.length - 1)
                Divider(
                  height: 1,
                  thickness: 1,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
            ],
          ),
        );
      },
    );
  }

  /// 拖动中的悬浮行：深色半透明高亮 + 圆角，与沉浸式暗色主题一致。
  static Widget _buildDragProxy(
    Widget child,
    int index,
    Animation<double> animation,
  ) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(animation.value);
        return Material(
          key: const Key('player-queue-drag-proxy'),
          color: Color.lerp(
            Colors.white.withValues(alpha: 0.02),
            Colors.white.withValues(alpha: 0.10),
            t,
          ),
          elevation: 0,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: child,
        );
      },
      child: child,
    );
  }
}

class _QueueSectionLabel extends StatelessWidget {
  const _QueueSectionLabel({required this.label, this.hint});

  final String label;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white38,
                letterSpacing: 0.3,
              ),
            ),
          ),
          if (hint != null)
            Text(
              hint!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white24,
                fontSize: 10.5,
              ),
            ),
        ],
      ),
    );
  }
}
