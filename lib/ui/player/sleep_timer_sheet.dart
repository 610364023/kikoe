import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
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

/// 睡眠模式：分钟数输入框 + 20 分钟粗调（左右双箭头）+ 5 分钟微调（加减号）、
/// 播完当前曲目、关闭睡眠、淡出开关与激活状态。
///
/// 视觉与「选择字幕」弹层一致（暗色玻璃），不再使用亮白弹窗。
class SleepTimerSheet extends StatefulWidget {
  const SleepTimerSheet({super.key});

  /// 默认倒计时时长（分钟）。
  static const int defaultMinutes = 30;

  /// 粗调 / 微调步进（分钟）。
  static const int coarseStepMinutes = 20;
  static const int fineStepMinutes = 5;

  /// 允许的最大分钟数。
  static const int maxCustomMinutes = 480;

  @override
  State<SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends State<SleepTimerSheet> {
  late int _minutes;
  late final TextEditingController _minutesController;
  final FocusNode _minutesFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    final sleep = context.read<PlaybackController>().sleepTimer;
    if (sleep.mode == SleepTimerMode.duration && sleep.remaining != null) {
      _minutes = math
          .max(1, (sleep.remaining!.inSeconds / 60).ceil())
          .clamp(1, SleepTimerSheet.maxCustomMinutes);
    } else {
      _minutes = SleepTimerSheet.defaultMinutes;
    }
    _minutesController = TextEditingController(text: '$_minutes');
    _minutesFocus.addListener(_onMinutesFocusChanged);
  }

  @override
  void dispose() {
    _minutesFocus.removeListener(_onMinutesFocusChanged);
    _minutesFocus.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  void _onMinutesFocusChanged() {
    if (_minutesFocus.hasFocus) return;
    _normalizeMinutesField();
  }

  void _normalizeMinutesField() {
    final parsed = int.tryParse(_minutesController.text.trim());
    final next = (parsed ?? _minutes).clamp(
      1,
      SleepTimerSheet.maxCustomMinutes,
    );
    if (next != _minutes) {
      setState(() => _minutes = next);
    }
    final text = '$next';
    if (_minutesController.text != text) {
      _minutesController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  void _adjustMinutes(int delta) {
    final parsed = int.tryParse(_minutesController.text.trim());
    final base = (parsed ?? _minutes).clamp(
      1,
      SleepTimerSheet.maxCustomMinutes,
    );
    final next = (base + delta).clamp(1, SleepTimerSheet.maxCustomMinutes);
    final text = '$next';
    setState(() => _minutes = next);
    _minutesController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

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
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Text(
                  '定时时长',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white60,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: AppRadius.radiusLg,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _StepButton(
                            buttonKey: const Key('sleep-timer-coarse-dec'),
                            icon: Icons.keyboard_double_arrow_left_rounded,
                            stepLabel: '-20',
                            tooltip: '减少 20 分钟',
                            onTap: _minutes > 1
                                ? () => _adjustMinutes(
                                    -SleepTimerSheet.coarseStepMinutes,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 6),
                          _StepButton(
                            buttonKey: const Key('sleep-timer-fine-dec'),
                            icon: Icons.remove_rounded,
                            stepLabel: '-5',
                            tooltip: '减少 5 分钟',
                            onTap: _minutes > 1
                                ? () => _adjustMinutes(
                                    -SleepTimerSheet.fineStepMinutes,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              key: const Key('sleep-timer-minutes-field'),
                              controller: _minutesController,
                              focusNode: _minutesFocus,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.done,
                              textAlign: TextAlign.center,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                suffixText: '分',
                                suffixStyle: theme.textTheme.labelMedium
                                    ?.copyWith(color: Colors.white54),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.08),
                                border: OutlineInputBorder(
                                  borderRadius: AppRadius.radiusMd,
                                  borderSide: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: AppRadius.radiusMd,
                                  borderSide: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: AppRadius.radiusMd,
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                              onChanged: (value) {
                                final parsed = int.tryParse(value.trim());
                                if (parsed == null || parsed <= 0) return;
                                final clamped = parsed.clamp(
                                  1,
                                  SleepTimerSheet.maxCustomMinutes,
                                );
                                if (clamped != _minutes) {
                                  setState(() => _minutes = clamped);
                                }
                              },
                              onSubmitted: (_) =>
                                  _applyDuration(context, controller, settings),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _StepButton(
                            buttonKey: const Key('sleep-timer-fine-inc'),
                            icon: Icons.add_rounded,
                            stepLabel: '+5',
                            tooltip: '增加 5 分钟',
                            onTap: _minutes < SleepTimerSheet.maxCustomMinutes
                                ? () => _adjustMinutes(
                                    SleepTimerSheet.fineStepMinutes,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 6),
                          _StepButton(
                            buttonKey: const Key('sleep-timer-coarse-inc'),
                            icon: Icons.keyboard_double_arrow_right_rounded,
                            stepLabel: '+20',
                            tooltip: '增加 20 分钟',
                            onTap: _minutes < SleepTimerSheet.maxCustomMinutes
                                ? () => _adjustMinutes(
                                    SleepTimerSheet.coarseStepMinutes,
                                  )
                                : null,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton(
                        key: const Key('sleep-timer-apply'),
                        onPressed: () =>
                            _applyDuration(context, controller, settings),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                        ),
                        child: const Text('开始倒计时'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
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

  void _applyDuration(
    BuildContext context,
    PlaybackController controller,
    AppSettings settings,
  ) {
    final parsed = int.tryParse(_minutesController.text.trim());
    final minutes = (parsed ?? _minutes).clamp(
      1,
      SleepTimerSheet.maxCustomMinutes,
    );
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

/// 粗调 / 微调步进按钮（图标 + 步进值角标）。
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.buttonKey,
    required this.icon,
    required this.stepLabel,
    required this.tooltip,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String stepLabel;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = enabled ? Colors.white : Colors.white24;
    return Tooltip(
      message: tooltip,
      child: Material(
        key: buttonKey,
        color: Colors.white.withValues(alpha: enabled ? 0.09 : 0.03),
        borderRadius: AppRadius.radiusMd,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 44,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: fg),
                Text(
                  stepLabel,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                    color: enabled ? Colors.white70 : Colors.white24,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
        borderRadius: AppRadius.radiusLg,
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
            if (selected) Icon(Icons.check_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}
