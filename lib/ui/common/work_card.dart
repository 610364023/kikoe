import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../state/search_state.dart';
import 'cover_image.dart';

/// 作品卡片（卡片流布局）：封面按 4:3 比例完整展示，并列出作者/标签/发售日期
/// 等元数据。
class WorkCard extends StatelessWidget {
  const WorkCard({
    super.key,
    required this.work,
    this.onTap,
    this.onLongPress,
    this.showProgress = true,
    this.showTags = true,
  });

  final Work work;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool showProgress;
  final bool showTags;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    HistoryEntry? history;
    if (showProgress) {
      history = context.select<CollectionState, HistoryEntry?>(
        (state) => state.historyFor(work.id),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: CoverImage.aspectRatio,
              child: CoverImage(
                work: work,
                width: double.infinity,
                borderRadius: 0,
                showNsfwBadge: true,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    work.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _AuthorLine(work: work),
                  const SizedBox(height: 2),
                  _MetaLine(work: work),
                  if (showTags && work.tags.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      work.tagNames('zh').map((t) => '#$t').join(' '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary
                            .withValues(alpha: 0.85),
                        height: 1.3,
                      ),
                    ),
                  ],
                  if (history != null && history.progressRatio > 0.01) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: history.progressRatio,
                        minHeight: 3,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 横向轨道中的紧凑卡片。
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
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: Card(
        clipBehavior: Clip.antiAlias,
        color: theme.colorScheme.surfaceContainerLow,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: CoverImage.aspectRatio,
                child: CoverImage(
                  work: work,
                  width: width,
                  borderRadius: 0,
                  showNsfwBadge: true,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      work.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    _AuthorLine(work: work, dense: true),
                    const SizedBox(height: 2),
                    _MetaLine(work: work, dense: true),
                    if (work.tags.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        work.tagNames('zh').take(2).map((t) => '#$t').join(' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: theme.colorScheme.primary
                              .withValues(alpha: 0.85),
                        ),
                      ),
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

/// 列表行（列表布局 / 收藏 / 下载 / 历史）：封面 4:3 完整展示 + 元数据。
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
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leading ??
                  SizedBox(
                    width: 104,
                    child: AspectRatio(
                      aspectRatio: CoverImage.aspectRatio,
                      child: CoverImage(work: work, borderRadius: 8),
                    ),
                  ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      work.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    _AuthorLine(work: work),
                    const SizedBox(height: 2),
                    subtitle != null
                        ? Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          )
                        : _MetaLine(work: work),
                    if (showTags && work.tags.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        work.tagNames('zh').take(3).map((t) => '#$t').join(' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary
                              .withValues(alpha: 0.85),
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
    );
  }
}

/// 作者（社团 / 声优）行。
class _AuthorLine extends StatelessWidget {
  const _AuthorLine({required this.work, this.dense = false});

  final Work work;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: dense ? 11 : null,
    );
    final author = work.displayCircle;
    final va = work.vaNames;
    final text = author.isEmpty
        ? (va.isEmpty ? '未知作者' : 'CV: $va')
        : (va.isEmpty ? author : '$author · CV: $va');
    return Row(
      children: [
        Icon(
          Icons.person_outline_rounded,
          size: dense ? 12 : 13,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 3),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }
}

/// 发售日期 / 评分 / 销量行。
class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.work, this.dense = false});

  final Work work;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.9),
      fontSize: dense ? 10.5 : null,
    );
    final parts = <String>[
      if (work.release != null && work.release!.isNotEmpty)
        FormatUtils.date(work.release),
      if (work.rating > 0) '★ ${FormatUtils.rating(work.rating)}',
      if (work.dlCount > 0) '${FormatUtils.count(work.dlCount)} 销量',
    ];
    return Text(
      parts.join('  ·  '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

