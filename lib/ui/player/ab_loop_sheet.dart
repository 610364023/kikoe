import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../state/playback/playback_controller.dart';

/// 打开 A-B 循环面板。
Future<void> showAbLoopSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (_) => const AbLoopSheet(),
  );
}

/// A-B 循环：标记 / 重设 A、B 点，显示区间时长与启用状态。
class AbLoopSheet extends StatelessWidget {
  const AbLoopSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final loop = controller.abLoop;
    final theme = Theme.of(context);

    String stamp(Duration? value) =>
        value == null ? '--:--' : FormatUtils.duration(value);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('A-B 循环', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (loop.enabled)
                  Chip(
                    avatar: Icon(
                      Icons.repeat_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    label: const Text('已启用'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ValueListenableBuilder<Duration>(
              valueListenable: controller.positionListenable,
              builder: (context, position, _) => Text(
                '当前位置 ${stamp(position)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: controller.markLoopPointA,
                    icon: const Icon(Icons.flag_rounded, size: 18),
                    label: Text('标记 A ${stamp(loop.a)}'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: controller.markLoopPointB,
                    icon: const Icon(Icons.flag_outlined, size: 18),
                    label: Text('标记 B ${stamp(loop.b)}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (loop.isComplete)
              Text(
                '区间：${stamp(loop.a)} → ${stamp(loop.b)}（共 ${stamp(loop.length)}）',
                style: theme.textTheme.bodyMedium,
              )
            else
              Text(
                '请先标记 A、B 两点（要求 A < B）',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: loop.enabled,
              onChanged: loop.isComplete ? controller.setAbLoopEnabled : null,
              title: const Text('启用 A-B 循环'),
              subtitle: Text(
                loop.isComplete ? '播放到 B 点会自动跳回 A 点' : '标记完整区间后才能启用',
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: controller.clearAbLoop,
                    icon: const Icon(Icons.clear_rounded, size: 18),
                    label: const Text('清除 A/B 标记'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
