import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/work.dart';

/// 详情页「标签区」：视觉与 `../../ui/common/work_card.dart` 的 `WorkMetaPills`
/// 完全一致（同一套 pill 尺寸/配色/换行）。
///
/// **社团 / 标签 / 声优 pill 均可点击**：点击后回到首页并以对应 DSL 展示搜索
/// 结果页（`$circle:` / `$tag:` / `$va:`）。R18 / 全年龄 / 字幕等徽章不可点击。
class WorkDetailMetaPills extends StatelessWidget {
  const WorkDetailMetaPills({
    super.key,
    required this.work,
    this.showCircle = true,
    this.multilingualLabel,
    this.onMultilingualTap,
    this.onTagTap,
    this.onCircleTap,
    this.onVaTap,
  });

  final Work work;

  /// 是否用 pill 展示社团名（详情页默认展示）。
  final bool showCircle;

  /// 多语言 pill 文案（如「多语言」）；非空时插在年龄/字幕之后、普通标签之前。
  final String? multilingualLabel;

  /// 点击多语言 pill 的回调（通常弹出语言版本菜单）。
  final VoidCallback? onMultilingualTap;

  /// 点击作品标签 pill：参数为该标签（原始名用于搜索 DSL）。
  final ValueChanged<Tag>? onTagTap;

  /// 点击社团 pill：回首页按 `$circle:` 搜索。
  final VoidCallback? onCircleTap;

  /// 点击声优 pill：参数为该声优（原始名用于搜索 DSL）。
  final ValueChanged<Va>? onVaTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 普通标签/全年龄共用的填充样式（与 WorkMetaPills 一致）。
    final tagBackground = scheme.surfaceContainerHighest;
    final tagForeground = scheme.onSurfaceVariant;
    final badges = <Widget>[
      if (showCircle && work.displayCircle.isNotEmpty)
        _DetailPill(
          key: const ValueKey<String>('detail-circle-pill'),
          text: work.displayCircle,
          background: scheme.secondaryContainer,
          foreground: scheme.onSecondaryContainer,
          onTap: onCircleTap,
        ),
      if (work.nsfw)
        _DetailPill(
          text: 'R18',
          background: scheme.errorContainer,
          foreground: scheme.onErrorContainer,
        )
      else
        _DetailPill(
          text: '全年龄',
          background: AppTheme.safeBadgeFill(scheme),
          foreground: AppTheme.onSafeBadgeFill(scheme),
        ),
      if (work.hasSubtitle)
        _DetailPill(
          text: '中文字幕',
          background: scheme.primaryContainer,
          foreground: scheme.onPrimaryContainer,
        ),
    ];
    if (multilingualLabel != null && multilingualLabel!.isNotEmpty) {
      badges.add(
        _DetailPill(
          text: multilingualLabel!,
          icon: Icons.language_rounded,
          background: scheme.tertiaryContainer,
          foreground: scheme.onTertiaryContainer,
          onTap: onMultilingualTap,
        ),
      );
    }
    final tags = <Widget>[
      for (final tag in work.tags)
        _DetailPill(
          key: ValueKey<String>('detail-tag-pill-${tag.id}'),
          text: tag.localizedName('zh'),
          background: tagBackground,
          foreground: tagForeground,
          onTap: onTagTap == null ? null : () => onTagTap!(tag),
        ),
    ];
    final vaPills = <Widget>[
      for (final va in work.vas)
        if (va.name.isNotEmpty)
          _DetailPill(
            key: ValueKey<String>('detail-va-pill-${va.id}'),
            text: va.name,
            background: scheme.tertiaryContainer,
            foreground: scheme.onTertiaryContainer,
            onTap: onVaTap == null ? null : () => onVaTap!(va),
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

/// 单个 pill：尺寸/圆角/文字与 `WorkMetaPills` 完全一致。
class _DetailPill extends StatelessWidget {
  const _DetailPill({
    super.key,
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
