import 'package:flutter/material.dart';

import '../../data/models/playback_track.dart';
import 'player_queue_item.dart';

/// 播放队列列表（空态 / 标题 / 清空 / 曲目行）。
class PlayerQueueList extends StatelessWidget {
  const PlayerQueueList({
    super.key,
    required this.queue,
    required this.currentIndex,
    required this.onPlay,
    required this.onRemove,
    required this.onMenu,
    required this.onClear,
  });

  final List<PlaybackTrack> queue;
  final int currentIndex;
  final ValueChanged<int> onPlay;
  final ValueChanged<int> onRemove;
  final ValueChanged<int> onMenu;
  final VoidCallback onClear;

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
    return ListView(
      key: const Key('player-queue-list'),
      padding: EdgeInsets.zero,
      children: [
        _QueueSectionLabel(
          label: '当前播放队列 · ${queue.length} 首',
          action: TextButton(
            key: const Key('player-queue-clear'),
            onPressed: onClear,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white54,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            ),
            child: const Text('清空', style: TextStyle(fontSize: 11.5)),
          ),
        ),
        for (var index = 0; index < queue.length; index++) ...[
          PlayerQueueItem(
            track: queue[index],
            index: index,
            active: index == currentIndex,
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
        const SizedBox(height: 8),
      ],
    );
  }
}

class _QueueSectionLabel extends StatelessWidget {
  const _QueueSectionLabel({required this.label, this.action});

  final String label;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 0, 2),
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
          if (action != null) action!,
        ],
      ),
    );
  }
}
