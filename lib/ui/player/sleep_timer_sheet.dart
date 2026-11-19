import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_settings.dart';
import '../../state/playback/playback_controller.dart';
import 'player_sheet_style.dart';

/// 打开睡眠模式面板。
Future<void> showSleepTimerSheet(BuildContext context) {
  return showPlayerGlassSheet<void>(
    context,
    builder: (_) => const SleepTimerSheet(),
  );
}

/// 睡眠模式：预设倒计时、播完当前曲目、关闭睡眠、淡出开关与激活状态。
///
/// 视觉与「选择字幕」弹层一致（暗色玻璃），不再使用亮白弹窗。
class SleepTimerSheet extends StatelessWidget {
  const SleepTimerSheet({super.key});

  /// 预设倒计时时长（分钟），以 3 列网格展示。
  static const List<int> presets = [5, 10, 15, 30, 45, 60, 90];

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final settings = context.watch<AppSettings>();
    final sleep = controller.sleepTimer;
    final theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Container(
          key: const Key('sleep-timer-sheet'),
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PlayerSheetHeader(
                title: '睡眠模式',
                closeKey: const Key('sleep-timer-close'),
              ),
              if (sleep.isActive)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  child: _SleepTimerStatus(sleep: sleep),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                child: Text(
                  '预设时长',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white60,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = 8.0;
                    final itemWidth = (constraints.maxWidth - spacing * 2) / 3;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        for (final minutes in presets)
                          SizedBox(
                            width: itemWidth,
                            child: ChoiceChip(
                              key: Key('sleep-timer-preset-$minutes'),
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(
                                  '$minutes 分钟',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                              selected:
                                  sleep.mode == SleepTimerMode.duration &&
                                  (sleep.remaining?.inMinutes ?? -1) ==
                                      minutes,
                              onSelected: (_) => _selectDuration(
                                context,
                                controller,
                                settings,
                                minutes,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _SleepActionGroup(
                  children: [
                    _SleepActionTile(
                      key: const Key('sleep-timer-end-of-track'),
                      icon: Icons.playlist_play_rounded,
                      title: '播完当前曲目',
                      selected: sleep.mode == SleepTimerMode.endOfTrack,
                      onTap: () =>
                          _selectEndOfTrack(context, controller, settings),
                    ),
                    Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    _SleepActionTile(
                      key: const Key('sleep-timer-off'),
                      icon: Icons.timer_off_rounded,
                      title: '关闭睡眠',
                      selected: sleep.mode == SleepTimerMode.off,
                      onTap: () => _turnOff(context, controller),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              SwitchListTile(
                key: const Key('sleep-timer-fade'),
                contentPadding: const EdgeInsets.fromLTRB(20, 2, 12, 0),
                dense: true,
                value: settings.sleepFadeOut,
                onChanged: (value) =>
                    _setFadeOut(controller, settings, sleep, value),
                title: Text(
                  '淡出后暂停',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  '最后 2 秒音量渐弱',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white38,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectDuration(
    BuildContext context,
    PlaybackController controller,
    AppSettings settings,
    int minutes,
  ) {
    controller.setSleepTimer(
      SleepTimerMode.duration,
      duration: Duration(minutes: minutes),
      fadeOut: settings.sleepFadeOut,
    );
    Navigator.of(context).pop();
  }

  void _selectEndOfTrack(
    BuildContext context,
    PlaybackController controller,
    AppSettings settings,
  ) {
    controller.setSleepTimer(
      SleepTimerMode.endOfTrack,
      fadeOut: settings.sleepFadeOut,
    );
    Navigator.of(context).pop();
  }

  void _turnOff(BuildContext context, PlaybackController controller) {
    controller.cancelSleepTimer();
    Navigator.of(context).pop();
  }

  /// 淡出开关：写入设置；若睡眠模式已激活则同步重设睡眠定时。
  void _setFadeOut(
    PlaybackController controller,
    AppSettings settings,
    SleepTimerState sleep,
    bool value,
  ) {
    settings.sleepFadeOut = value;
    if (sleep.isActive) {
      controller.setSleepTimer(
        sleep.mode,
        duration: sleep.remaining,
        fadeOut: value,
      );
    }
  }
}

/// 已激活状态行：剩余时间 / 播完当前曲目 + 预计暂停时间。
class _SleepTimerStatus extends StatelessWidget {
  const _SleepTimerStatus({required this.sleep});

  final SleepTimerState sleep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final endOfTrack = sleep.mode == SleepTimerMode.endOfTrack;
    final endsAt = sleep.endsAt;
    final detail = endOfTrack
        ? '当前曲目结束后暂停，不再自动连播'
        : endsAt == null
        ? '倒计时结束后自动暂停'
        : '将于 ${TimeOfDay.fromDateTime(endsAt).format(context)} 自动暂停';
    return Container(
      key: const Key('sleep-timer-status'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.32),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.bedtime_rounded,
            size: 20,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  endOfTrack ? '播完当前曲目' : '剩余 ${sleep.label}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 操作分组容器（半透明卡片）。
class _SleepActionGroup extends StatelessWidget {
  const _SleepActionGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// 睡眠模式操作行：图标 + 标题 +（选中时）对勾。
class _SleepActionTile extends StatelessWidget {
  const _SleepActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected ? theme.colorScheme.primary : Colors.white70;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white,
                  fontSize: 14,
                ),
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}
