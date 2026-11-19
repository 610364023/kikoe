import 'dart:math' as math;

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
/// 视觉约定（第十五轮）：
/// - 无阴影，改用淡描边（outlineVariant 低透明度）区分层次，深浅色通用；
/// - 圆角 [AppRadius.md]、标题字号 13，四周内边距等宽（8）；
/// - 封面**顶/左/右三边直接贴满**卡片（无 padding），且不再叠加编号/日期徽章；
/// - 编号（RJ/displayId）以浅灰小字放在标题上方，发售日期与社团以同样的
///   浅灰小字放在标题下方（日期缺失则不显示）；
/// - 不再展示评分与销量；社团不再用 pill 表示；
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
    // 编号 / 日期 / 社团：统一的浅灰小字。
    final metaStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontSize: 11,
      height: 1.2,
    );
    final workNo = work.workNo;
    final release = work.release?.trim() ?? '';
    final circle = work.displayCircle;
    return KeyedSubtree(
      key: ValueKey('work-card-${work.id}'),
      child: Container(
        decoration: BoxDecoration(
          color: AppSurfaces.cardElevated(scheme),
          borderRadius: BorderRadius.circular(AppRadius.md),
          // 淡描边替代阴影：层次更轻，且深浅色模式下都保持克制。
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 封面顶/左/右三边贴满卡片，不保留任何内边距；编号与日期
              // 移到信息区，不再叠在封面上。
              WorkCover(
                work: work,
                borderRadius: 0,
                showRjBadge: false,
                showDateBadge: false,
              ),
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
                // 上下左右间距等宽。
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 编号与日期同一行：编号左对齐、日期右对齐（小灰字）。
                    // 硬约束：系统超大字号 / 窄卡片下也不得换行 / 截断 / 相互
                    // 挤压；两侧始终使用同一个字号，见 [_WorkCardMetaLine]。
                    if (workNo.isNotEmpty || release.isNotEmpty) ...[
                      _WorkCardMetaLine(
                        workId: work.id,
                        workNo: workNo,
                        releaseDate: release,
                        style: metaStyle,
                      ),
                      const SizedBox(height: 2),
                    ],
                    AutoTranslatedText(
                      key: ValueKey('work-card-title-${work.id}'),
                      text: work.title,
                      scene: TranslationScene.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    if (circle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.groups_rounded,
                              size: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                circle,
                                key: ValueKey('work-card-circle-${work.id}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: metaStyle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    // 社团改为灰字后仍参与「是否展示其他 pill」的判断，
                    // 保证 R18 / 全年龄 / 字幕 / 声优 / 普通标签的展示与之前一致。
                    if (work.tags.isNotEmpty ||
                        work.hasSubtitle ||
                        work.nsfw ||
                        work.displayCircle.isNotEmpty ||
                        work.vas.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      // 社团不再以 pill 展示（改为标题下方的浅灰小字）。
                      WorkMetaPills(work: work, showCircle: false),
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
                if (trailing != null) ...[const SizedBox(width: 6), trailing!],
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
    this.showCircle = true,
  });

  final Work work;

  /// 兼容旧参数（CV 不再以徽章展示）。
  final int maxCv;

  /// 是否用 pill 展示社团名。作品卡片已改为标题下方浅灰小字，传 `false`。
  final bool showCircle;

  /// 多语言 pill 文案（如「多语言」）；非空时插在年龄/字幕之后、普通标签之前。
  final String? multilingualLabel;

  /// 点击多语言 pill 的回调（通常弹出语言版本菜单）。
  final VoidCallback? onMultilingualTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badges = <Widget>[
      // 社团标签放在最前（年龄分级之前）；作品卡片不再使用 pill。
      if (showCircle && work.displayCircle.isNotEmpty)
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
        // 全年龄与普通标签使用同一填充样式（浅色无描边；暗色自动提亮 + 细描边）。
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
        .map(
          (tag) => _Pill(
            text: tag.localizedName('zh'),
            background: theme.colorScheme.surfaceContainerHighest,
            foreground: theme.colorScheme.onSurfaceVariant,
          ),
        )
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
    final scheme = Theme.of(context).colorScheme;
    // 暗色模式下卡片本身就是 surfaceContainerHighest，标签同色会「融进」背景；
    // 统一提亮一档并补细描边，浅色模式保持原样（无描边）。
    final effectiveBackground = AppSurfaces.pillTint(scheme, background);
    final borderColor = AppSurfaces.pillBorder(scheme);
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: effectiveBackground,
        borderRadius: BorderRadius.circular(999),
        border: borderColor == null
            ? null
            : Border.all(color: borderColor, width: 0.8),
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

/// 卡片顶部「编号（左）+ 发布日期（右）」元信息行。
///
/// 硬约束（用户反馈：编号与日期字号一大一小 / 系统大字号下相撞）：
/// 1. 该行属于基础 11sp 辅助信息，文字缩放最大只跟随系统到 1.2×
///    （先按该上限算出目标字号，再整体缩放）；
/// 2. 编号固定最长 `RJ00000000`、日期固定最长 `0000-00-00`：用这两个
///    最大样本 + 实际文本测宽，给两侧分配等宽槽位，**两侧共用同一个字号**
///    （不再分别 `FittedBox` 缩放，避免编号与日期大小不一致）；
/// 3. 编号贴左、日期贴右，不换行、不省略号截断；字体变宽 / 系统字号变大时
///    两侧一起等比缩小，绝不越界或互相挤压。
class _WorkCardMetaLine extends StatelessWidget {
  const _WorkCardMetaLine({
    required this.workId,
    required this.workNo,
    required this.releaseDate,
    required this.style,
  });

  /// 元信息行允许的最大文字缩放倍数（辅助小字，避免跟随系统字号无限放大）。
  static const double maxTextScaleFactor = 1.2;

  /// 两侧槽位之间的固定间距。
  static const double _gap = 6;

  /// 编号最大长度样本（左对齐一侧的布局上限）。
  static const String _workNoSample = 'RJ00000000';

  /// 日期最大长度样本（`yyyy-MM-dd`，右对齐一侧的布局上限）。
  static const String _dateSample = '0000-00-00';

  /// 基础辅助小字号（style 未提供 fontSize 时兜底）。
  static const double _fallbackFontSize = 11;

  final int workId;
  final String workNo;
  final String releaseDate;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final hasWorkNo = workNo.isNotEmpty;
    final hasDate = releaseDate.isNotEmpty;
    if (!hasWorkNo && !hasDate) return const SizedBox.shrink();

    final formattedDate = FormatUtils.date(releaseDate);
    final theme = Theme.of(context);
    final baseStyle =
        style ??
        theme.textTheme.labelSmall ??
        TextStyle(
          color: theme.colorScheme.onSurfaceVariant,
          fontSize: _fallbackFontSize,
          height: 1.2,
        );
    // 先按「基础字号 × 系统缩放（封顶 1.2×）」得到目标字号。
    final textScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: maxTextScaleFactor);
    final baseFontSize = baseStyle.fontSize ?? _fallbackFontSize;
    final desiredFontSize = textScaler.scale(baseFontSize);
    final measureStyle = baseStyle.copyWith(fontSize: desiredFontSize);
    final textDirection = Directionality.of(context);

    double widthOf(String text) {
      if (text.isEmpty) return 0;
      final painter = TextPainter(
        text: TextSpan(text: text, style: measureStyle),
        textDirection: textDirection,
        maxLines: 1,
        textScaler: TextScaler.noScaling,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 180.0;
        // 两侧等宽槽位（编号 / 日期互不抢空间）。
        final halfWidth = math.max(0.0, (available - _gap) / 2);
        // 布局上限取「最大长度样本」与「实际文本」的较宽者：既保证每张卡片
        // 字号稳定，也保证非常规长编号 / 宽字体下不越界。
        final widest = math.max(
          math.max(widthOf(_workNoSample), widthOf(_dateSample)),
          math.max(
            hasWorkNo ? widthOf(workNo) : 0.0,
            hasDate ? widthOf(formattedDate) : 0.0,
          ),
        );
        final scale = widest > 0 && halfWidth > 0
            ? math.min(1.0, halfWidth / widest)
            : 1.0;
        // 关键：两侧使用同一个最终字号，样式完全一致。
        final textStyle = measureStyle.copyWith(
          fontSize: desiredFontSize * scale,
        );

        Widget side({
          required Key key,
          required String text,
          required TextAlign align,
        }) {
          return SizedBox(
            width: halfWidth,
            child: Text(
              text,
              key: key,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              textAlign: align,
              textScaler: TextScaler.noScaling,
              style: textStyle,
            ),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (hasWorkNo)
              side(
                key: ValueKey('work-card-workno-$workId'),
                text: workNo,
                align: TextAlign.left,
              )
            else
              SizedBox(width: halfWidth),
            const SizedBox(width: _gap),
            if (hasDate)
              side(
                key: ValueKey('work-card-date-$workId'),
                text: formattedDate,
                align: TextAlign.right,
              )
            else
              SizedBox(width: halfWidth),
          ],
        );
      },
    );
  }
}
