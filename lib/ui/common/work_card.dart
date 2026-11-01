import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../translation/translated_text.dart';
import '../../state/search_state.dart';
import 'work_cover.dart';

/// 作品卡片（卡片流 / masonry 布局）。
///
/// 关键设计：
/// - 封面按真实比例完整显示（[WorkCover]），不裁切、小圆角；
/// - 标题、作者、标签全部完整展示，**不做省略/截断**，卡片高度可变；
/// - 标签以 pill 形式换行排列；DLSITE / 年龄 / 字幕 / CV 使用彩色徽章；
/// - 封面叠 RJ 编号与发售日期。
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
    HistoryEntry? history;
    if (showProgress) {
      history = context.select<CollectionState, HistoryEntry?>(
        (state) => state.historyFor(work.id),
      );
    }
    final progress = history?.progressRatio ?? 0;
    return KeyedSubtree(
      key: ValueKey('work-card-${work.id}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            WorkCover(work: work, borderRadius: 6),
            if (progress > 0.01)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    minHeight: 3,
                    backgroundColor:
                        theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            AutoTranslatedText(
              text: work.title,
              scene: TranslationScene.title,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              authorLine(work),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.3,
              ),
            ),
            if (work.tags.isNotEmpty || work.hasSubtitle || work.nsfw) ...[
              const SizedBox(height: 6),
              WorkMetaPills(work: work, maxCv: 2),
            ],
            if (work.rating > 0 || work.dlCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                [
                  if (work.rating > 0) '★ ${FormatUtils.rating(work.rating)}',
                  if (work.dlCount > 0)
                    '${FormatUtils.count(work.dlCount)} 销量',
                ].join('  ·  '),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 列表布局的作品行：封面固定宽度、高度随比例自适应，信息完整展示。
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
                    showSubtitleBadge: false,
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
                      const SizedBox(height: 3),
                      Text(
                        subtitle ?? authorLine(work),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.3,
                        ),
                      ),
                      if (work.tags.isNotEmpty ||
                          work.hasSubtitle ||
                          work.nsfw) ...[
                        const SizedBox(height: 5),
                        WorkMetaPills(work: work, maxCv: 1),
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

/// 作品元信息徽章 + 标签（全部展示，不截断）。
class WorkMetaPills extends StatelessWidget {
  const WorkMetaPills({super.key, required this.work, this.maxCv = 2});

  final Work work;
  final int maxCv;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final source = work.sourceType?.toUpperCase();
    final badges = <Widget>[
      if (source != null && source.isNotEmpty)
        _Pill(
          text: source == 'DLSITE' ? 'DLsite' : source,
          background: const Color(0xFFF08A24)
              .withValues(alpha: isDark ? 0.28 : 0.16),
          foreground:
              isDark ? const Color(0xFFFFB877) : const Color(0xFFA65100),
        ),
      if (work.nsfw)
        _Pill(
          text: 'R18',
          background: theme.colorScheme.errorContainer,
          foreground: theme.colorScheme.onErrorContainer,
        )
      else
        _Pill(
          text: '全年龄',
          background: Colors.transparent,
          foreground:
              isDark ? const Color(0xFF7FD8A8) : const Color(0xFF2E7D5B),
          borderColor:
              isDark ? const Color(0xFF3E7A5E) : const Color(0xFF8BCBA9),
        ),
      if (work.hasSubtitle)
        _Pill(
          text: '中文字幕',
          background: theme.colorScheme.primaryContainer,
          foreground: theme.colorScheme.onPrimaryContainer,
        ),
      for (final va in work.vas.take(maxCv))
        _Pill(
          text: 'CV ${va.name}',
          background:
              const Color(0xFF2E9E6B).withValues(alpha: isDark ? 0.26 : 0.14),
          foreground:
              isDark ? const Color(0xFF8EE6B8) : const Color(0xFF166B47),
        ),
    ];
    final tags = work.tags
        .map((tag) => _Pill(
              text: '#${tag.localizedName('zh')}',
              background: Colors.transparent,
              foreground: theme.colorScheme.onSurfaceVariant,
              borderColor: theme.colorScheme.outlineVariant,
            ))
        .toList();
    if (badges.isEmpty && tags.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [...badges, ...tags],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    required this.background,
    required this.foreground,
    this.borderColor,
  });

  final String text;
  final Color background;
  final Color foreground;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.25,
          color: foreground,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// 作者行：有社团时只显示社团（CV 已由下方徽章/标签展示，不重复）。
String authorLine(Work work) {
  final circle = work.displayCircle;
  if (circle.isNotEmpty) return circle;
  final va = work.vaNames;
  if (va.isEmpty) return '未知作者';
  return 'CV: $va';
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

/// 兼容旧代码：横向紧凑卡片（首页已改为卡片信息流）。
@Deprecated('首页已改为卡片信息流，请使用 WorkCard')
class WorkCompactCard extends StatelessWidget {
  const WorkCompactCard({
    super.key,
    required this.work,
    this.onTap,
    this.width = 180,
  });

  final Work work;
  final VoidCallback? onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: width, child: WorkCard(work: work, onTap: onTap));
  }
}




