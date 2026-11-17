import 'package:flutter/material.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/playback_track.dart';
import '../common/marquee_text.dart';

/// 播放队列中的单行曲目：点击播放、左滑移除、更多菜单。
///
/// [showWorkTitle] 为 false 时不显示作品名副标题（整条队列都来自同一作品时，
/// 逐行重复的作品名没有信息量）。
class PlayerQueueItem extends StatelessWidget {
  const PlayerQueueItem({
    super.key,
    required this.track,
    required this.index,
    required this.active,
    required this.onPlay,
    required this.onRemove,
    required this.onMenu,
    this.showWorkTitle = true,
  });

  final PlaybackTrack track;
  final int index;
  final bool active;
  final VoidCallback onPlay;
  final VoidCallback onRemove;
  final VoidCallback onMenu;
  final bool showWorkTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dismissible(
      key: ValueKey<String>('queue-dismiss-$index-${track.trackKey}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.32),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white70),
      ),
      child: ListTile(
        key: Key('player-queue-item-$index'),
        onTap: onPlay,
        contentPadding: const EdgeInsets.only(left: 6, right: 0),
        visualDensity: VisualDensity.compact,
        titleAlignment: showWorkTitle
            ? ListTileTitleAlignment.top
            : ListTileTitleAlignment.center,
        leading: SizedBox(
          width: 24,
          child: Center(
            child: active
                ? Icon(
                    Icons.equalizer_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  )
                : Text(
                    '${index + 1}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white38,
                    ),
                  ),
          ),
        ),
        title: Text(
          track.trackTitle,
          softWrap: true,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: active ? theme.colorScheme.primary : Colors.white,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            fontSize: 14.5,
            height: 1.3,
          ),
        ),
        subtitle: showWorkTitle
            ? MarqueeText(
                key: Key('player-queue-work-title-$index'),
                text: track.workTitle,
                velocity: 20,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white38,
                  height: 1.3,
                ),
              )
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              FormatUtils.duration(track.duration),
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white38,
              ),
            ),
            IconButton(
              key: Key('player-queue-item-more-$index'),
              tooltip: '更多操作',
              onPressed: onMenu,
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
