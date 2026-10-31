import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_settings.dart';
import '../../state/playback/playback_controller.dart';

/// 打开定时关闭面板。
Future<void> showSleepTimerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (_) => const SleepTimerSheet(),
  );
}

/// 定时关闭：预设时长、播完当前、关闭、淡出开关与倒计时。
class SleepTimerSheet extends StatelessWidget {
  const SleepTimerSheet({super.key});

  static const List<int> _presets = [5, 10, 15, 30, 45, 60, 90];

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final settings = context.watch<AppSettings>();
    final sleep = controller.sleepTimer;
    final theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('定时关闭', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (sleep.isActive)
                  Chip(
                    avatar: const Icon(Icons.bedtime_rounded, size: 16),
                    label: Text(sleep.label),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '到点后自动暂停播放；开启淡出时最后 2 秒音量渐弱。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final minutes in _presets)
                  ChoiceChip(
                    label: Text('$minutes 分钟'),
                    selected:
                        sleep.mode == SleepTimerMode.duration &&
                        (sleep.remaining?.inMinutes ?? -1) == minutes,
                    onSelected: (_) {
                      controller.setSleepTimer(
                        SleepTimerMode.duration,
                        duration: Duration(minutes: minutes),
                        fadeOut: settings.sleepFadeOut,
                      );
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.playlist_play_rounded),
                    title: const Text('播完当前曲目'),
                    subtitle: const Text('当前曲目结束后暂停，不自动连播'),
                    trailing: sleep.mode == SleepTimerMode.endOfTrack
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () {
                      controller.setSleepTimer(
                        SleepTimerMode.endOfTrack,
                        fadeOut: settings.sleepFadeOut,
                      );
                      Navigator.of(context).pop();
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.timer_off_rounded),
                    title: const Text('关闭定时'),
                    trailing: sleep.mode == SleepTimerMode.off
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () {
                      controller.cancelSleepTimer();
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: settings.sleepFadeOut,
              onChanged: (value) {
                settings.sleepFadeOut = value;
                if (sleep.isActive) {
                  controller.setSleepTimer(
                    sleep.mode,
                    duration: sleep.remaining,
                    fadeOut: value,
                  );
                }
              },
              title: const Text('淡出后暂停'),
              subtitle: const Text('最后 2 秒音量线性渐弱，避免突然静音'),
            ),
            if (sleep.mode == SleepTimerMode.duration && sleep.endsAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '开始于 ${TimeOfDay.fromDateTime(sleep.endsAt!.subtract(sleep.remaining ?? Duration.zero)).format(context)}，'
                  '将在 ${TimeOfDay.fromDateTime(sleep.endsAt!).format(context)} 自动暂停',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
