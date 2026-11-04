import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../state/search_state.dart';
import '../translation/translated_text.dart';
import 'work_cover.dart';

/// 作品卡片（唯一布局：信息流卡片）。
///
/// 视觉约定（第十四轮）：
/// - 无描边、轻阴影，圆角容器；
/// - 封面**顶/左/右三边直接贴满**卡片（无 padding）；
/// - 封面下方信息区使用与页面底色略有差异的表面色（浅色模式为白色）；
/// - 标题完整显示、绝不截断（不设 maxLines、不使用省略号）。
class WorkCard extends StatelessWidget {
  const WorkCard({
    super.key,
    required this.work,
    this.onTap,
    this.onLongPress,
    this.showProgress = true,
  });

  final Work work;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 是否在封面下方显示收听进度条。
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    HistoryEntry? history;
    if (showProgress) {
      history = context.select<CollectionState, HistoryEntry?>(
        (state) => state.historyFor(work.id),
      );
    }
    final progress = history?.progressRatio ?? 0;
    final isDark = theme.brightness == Brightness.dark;
    return KeyedSubtree(
      key: ValueKey('work-card-${work.id}'),
      child: Container(
        decoration: BoxDecoration(
          color: AppSurfaces.cardElevated(scheme),
          borderRadius: BorderRadius.circular(AppRadius.md),
          // 轻阴影：让卡片从信息流底色中浮起；深色模式加重以保持层次。
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.10),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 封面顶/左/右三边贴满卡片，不保留任何内边距。
              WorkCover(work: work, borderRadius: 0),
              if (progress > 0.01)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      minHeight: 3,
                      backgroundColor: scheme.surfaceContainerHighest,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AutoTranslatedText(
                      text: work.title,
                      scene: TranslationScene.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    if (work.rating > 0 || work.dlCount > 0) ...[
                      const SizedBox(height: 3),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (work.rating > 0) ...[
                            Icon(
                              Icons.star_rounded,
                              size: 13,
                              color: Colors.amber.shade600,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              FormatUtils.rating(work.rating),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          if (work.rating > 0 && work.dlCount > 0)
                            Text(
                              '  ·  ',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          if (work.dlCount > 0)
                            Text(
                              '${FormatUtils.count(work.dlCount)} 销量',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (work.tags.isNotEmpty ||
                        work.hasSubtitle ||
                        work.nsfw ||
                        work.displayCircle.isNotEmpty ||
                        work.vas.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      WorkMetaPills(work: work),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 作品行（历史/下载等场景仍在使用的精简行；不含任何布局切换）。
class WorkListRow extends StatelessWidget {
  const WorkListRow({
    super.key,
    required this.work,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.subtitle,
    this.showProgress = false,
    this.progress,
    this.coverWidth = 112,
  });

  final Work work;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;
  final String? subtitle;
  final bool showProgress;
  final double? progress;
  final double coverWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return KeyedSubtree(
      key: ValueKey('work-row-${work.id}'),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: coverWidth,
                  child: WorkCover(
                    work: work,
                    size: CoverSize.thumbnail,
                    borderRadius: 6,
                    showRjBadge: false,
                    showDateBadge: false,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AutoTranslatedText(
                        text: work.title,
                        scene: TranslationScene.title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      if (work.rating > 0 || work.dlCount > 0) ...[
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (work.rating > 0) ...[
                              Icon(
                                Icons.star_rounded,
                                size: 13,
                                color: Colors.amber.shade600,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                FormatUtils.rating(work.rating),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                            if (work.rating > 0 && work.dlCount > 0)
                              Text(
                                '  ·  ',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            if (work.dlCount > 0)
                              Text(
                                '${FormatUtils.count(work.dlCount)} 销量',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (work.tags.isNotEmpty ||
                          work.hasSubtitle ||
                          work.nsfw) ...[
                        const SizedBox(height: 5),
                        WorkMetaPills(work: work),
                      ],
                      if (subtitle != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          subtitle!,
                          softWrap: true,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.3,
                          ),
                        ),
                      ],
                      if (showProgress && progress != null) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress!.clamp(0.0, 1.0),
                            minHeight: 3,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 6),
                  trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 作品徽章 + 标签（全部展示，不截断；无 DLsite、无 CV 徽章、标签无 # 前缀）。
class WorkMetaPills extends StatelessWidget {
  const WorkMetaPills({
    super.key,
    required this.work,
    this.maxCv = 0,
    this.multilingualLabel,
    this.onMultilingualTap,
  });

  final Work work;

  /// 兼容旧参数（CV 不再以徽章展示）。
  final int maxCv;

  /// 多语言 pill 文案（如「多语言」）；非空时插在年龄/字幕之后、普通标签之前。
  final String? multilingualLabel;

  /// 点击多语言 pill 的回调（通常弹出语言版本菜单）。
  final VoidCallback? onMultilingualTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badges = <Widget>[
      // 社团标签放在最前（年龄分级之前）。
      if (work.displayCircle.isNotEmpty)
        _Pill(
          text: work.displayCircle,
          background: theme.colorScheme.secondaryContainer,
          foreground: theme.colorScheme.onSecondaryContainer,
        ),
      if (work.nsfw)
        _Pill(
          text: 'R18',
          background: theme.colorScheme.errorContainer,
          foreground: theme.colorScheme.onErrorContainer,
        )
      else
        // 全年龄与普通标签使用同一填充样式（无描边）。
        _Pill(
          text: '全年龄',
          background: theme.colorScheme.surfaceContainerHighest,
          foreground: theme.colorScheme.onSurfaceVariant,
        ),
      if (work.hasSubtitle)
        _Pill(
          text: '中文字幕',
          background: theme.colorScheme.primaryContainer,
          foreground: theme.colorScheme.onPrimaryContainer,
        ),
    ];
    if (multilingualLabel != null && multilingualLabel!.isNotEmpty) {
      badges.add(
        _Pill(
          text: multilingualLabel!,
          icon: Icons.language_rounded,
          background: theme.colorScheme.tertiaryContainer,
          foreground: theme.colorScheme.onTertiaryContainer,
          onTap: onMultilingualTap,
        ),
      );
    }
    final tags = work.tags
        .map((tag) => _Pill(
              text: tag.localizedName('zh'),
              background: theme.colorScheme.surfaceContainerHighest,
              foreground: theme.colorScheme.onSurfaceVariant,
            ))
        .toList();
    final vaPills = [
      for (final va in work.vas)
        if (va.name.isNotEmpty)
          _Pill(
            text: va.name,
            background: theme.colorScheme.tertiaryContainer,
            foreground: theme.colorScheme.onTertiaryContainer,
          ),
    ];
    if (badges.isEmpty && tags.isEmpty && vaPills.isEmpty) {
      return const SizedBox.shrink();
    }
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [...badges, ...tags, ...vaPills],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    required this.background,
    required this.foreground,
    this.icon,
    this.onTap,
  });

  final String text;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              text,
              softWrap: true,
              style: TextStyle(
                fontSize: 11,
                height: 1.18,
                color: foreground,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: child,
    );
  }
}

/// 社团 + 声优：彩色小标签样式（社团在前、声优名在后，不加「CV」前缀）。
class WorkRelationPills extends StatelessWidget {
  const WorkRelationPills({super.key, required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pills = <Widget>[];
    final circle = work.displayCircle;
    if (circle.isNotEmpty) {
      pills.add(
        _Pill(
          text: circle,
          background: theme.colorScheme.secondaryContainer,
          foreground: theme.colorScheme.onSecondaryContainer,
        ),
      );
    }
    for (final va in work.vas) {
      if (va.name.isEmpty) continue;
      pills.add(
        _Pill(
          text: va.name,
          background: theme.colorScheme.tertiaryContainer,
          foreground: theme.colorScheme.onTertiaryContainer,
        ),
      );
    }
    if (pills.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 5, runSpacing: 5, children: pills);
  }
}
/// 兼容旧代码：列表行别名。
@Deprecated('请使用 WorkListRow')
class WorkListTile extends StatelessWidget {
  const WorkListTile({
    super.key,
    required this.work,
    this.onTap,
    this.trailing,
    this.subtitle,
    this.onLongPress,
    this.showProgress = false,
    this.progress,
    this.showTags = true,
    this.leading,
  });

  final Work work;
  final VoidCallback? onTap;
  final Widget? trailing;
  final String? subtitle;
  final VoidCallback? onLongPress;
  final bool showProgress;
  final double? progress;
  final bool showTags;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return WorkListRow(
      work: work,
      onTap: onTap,
      onLongPress: onLongPress,
      trailing: leading == null ? trailing : null,
      subtitle: subtitle,
      showProgress: showProgress,
      progress: progress,
    );
  }
}







