import 'package:flutter/material.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../common/work_card.dart';

/// 播放历史行：封面 + 进度 + 「继续收听」入口。
class HistoryTile extends StatelessWidget {
  const HistoryTile({
    super.key,
    required this.entry,
    this.onTap,
    this.onContinue,
    this.onLongPress,
  });

  final HistoryEntry entry;
  final VoidCallback? onTap;
  final VoidCallback? onContinue;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final position = Duration(milliseconds: entry.positionMs);
    final duration = Duration(milliseconds: entry.durationMs);
    final parts = <String>[
      if (entry.trackTitle.isNotEmpty) '听到「${entry.trackTitle}」',
      if (duration.inMilliseconds > 0)
        '${FormatUtils.duration(position)} / ${FormatUtils.duration(duration)}'
      else if (entry.positionMs > 0)
        FormatUtils.duration(position),
      FormatUtils.percentText(entry.progressRatio),
      FormatUtils.relative(entry.updatedAt.toIso8601String()),
    ];
    return WorkListRow(
      work: entry.work,
      coverWidth: 96,
      subtitle: parts.join(' · '),
      showProgress: true,
      progress: entry.progressRatio,
      onTap: onTap,
      onLongPress: onLongPress,
      trailing: TextButton(
        onPressed: onContinue,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          foregroundColor: theme.colorScheme.primary,
        ),
        child: const Text('继续收听'),
      ),
    );
  }
}
