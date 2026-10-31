import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/playback_track.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import 'player_common.dart';

/// 打开播放队列面板。
Future<void> showQueueSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const QueueSheet(),
  );
}

/// 播放队列：当前项高亮、拖动排序、删除、点击播放、清空、另存为歌单。
class QueueSheet extends StatelessWidget {
  const QueueSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final queue = controller.queue;
    final theme = Theme.of(context);

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 8, 4),
            child: Row(
              children: [
                Text('播放队列', style: theme.textTheme.titleMedium),
                const SizedBox(width: 8),
                Text(
                  '${queue.length} 首',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                if (queue.isNotEmpty)
                  TextButton.icon(
                    onPressed: () =>
                        unawaited(_saveAsPlaylist(context, controller)),
                    icon: const Icon(Icons.playlist_add_rounded, size: 18),
                    label: const Text('另存为歌单'),
                  ),
                IconButton(
                  tooltip: '清空队列',
                  onPressed: queue.isEmpty
                      ? null
                      : () => unawaited(_confirmClear(context, controller)),
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: queue.isEmpty
                ? const EmptyState(
                    icon: Icons.queue_music_rounded,
                    title: '队列是空的',
                    subtitle: '从作品详情页添加曲目后会显示在这里',
                  )
                : ReorderableListView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: queue.length,
                    onReorder: (oldIndex, newIndex) =>
                        unawaited(controller.move(oldIndex, newIndex)),
                    itemBuilder: (context, index) {
                      final track = queue[index];
                      final isCurrent = index == controller.currentIndex;
                      return ListTile(
                        key: ValueKey<String>(
                          'queue-$index-${track.workId}-${track.trackKey}',
                        ),
                        onTap: () => unawaited(controller.playAt(index)),
                        selected: isCurrent,
                        selectedTileColor: theme.colorScheme.primaryContainer
                            .withValues(alpha: 0.35),
                        leading: SizedBox(
                          width: 28,
                          child: Center(
                            child: isCurrent
                                ? Icon(
                                    Icons.equalizer_rounded,
                                    size: 20,
                                    color: theme.colorScheme.primary,
                                  )
                                : Text(
                                    '${index + 1}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                          ),
                        ),
                        title: Text(
                          track.trackTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: isCurrent
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                        subtitle: Text(
                          track.groupPath.isEmpty
                              ? track.workTitle
                              : '${track.workTitle} · ${track.groupPath}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: '更多',
                          onSelected: (value) {
                            switch (value) {
                              case 'next':
                                unawaited(
                                  _moveToNext(context, controller, index),
                                );
                              case 'remove':
                                unawaited(controller.removeAt(index));
                            }
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(value: 'next', child: Text('下一首播放')),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text('从队列移除'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _moveToNext(
    BuildContext context,
    PlaybackController controller,
    int index,
  ) async {
    final length = controller.queue.length;
    if (length <= 1) return;
    final currentIndex = controller.currentIndex;
    final destination = (currentIndex < 0 ? 0 : currentIndex + 1).clamp(
      0,
      length - 1,
    );
    if (index == destination) return;
    final rawTarget = index < destination ? destination + 1 : destination;
    await controller.move(index, rawTarget);
  }

  Future<void> _confirmClear(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空播放队列'),
        content: const Text('将停止播放并移除队列中的全部曲目，确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await controller.clearQueue();
    if (!context.mounted) return;
    showSnack(context, '播放队列已清空');
  }

  Future<void> _saveAsPlaylist(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final queue = controller.queue;
    if (queue.isEmpty) return;
    final suggestedName =
        controller.currentWork?.title ?? queue.first.workTitle;
    final nameController = TextEditingController(text: suggestedName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('另存为歌单'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(hintText: '歌单名称'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(nameController.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (name == null || name.isEmpty) return;
    if (!context.mounted) return;

    final collection = context.read<CollectionState>();
    final playlist = await collection.createPlaylist(name);
    final seenWorkIds = <int>{};
    for (final PlaybackTrack track in queue) {
      if (!seenWorkIds.add(track.workId)) continue;
      final work = workForTrack(
        track,
        controller.currentWork?.id == track.workId
            ? controller.currentWork
            : null,
      );
      await collection.addToPlaylist(playlist.id, work);
    }
    if (!context.mounted) return;
    showSnack(context, '已保存到歌单「${playlist.name}」（${seenWorkIds.length} 个作品）');
  }
}
