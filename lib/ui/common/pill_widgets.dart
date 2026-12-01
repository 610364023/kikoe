import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 分段选择器的一个选项。
class PillSegment<T> {
  const PillSegment({
    required this.value,
    this.label,
    this.icon,
    this.enabled = true,
    this.tooltip,
  });

  final T value;

  /// 文字标签；为 null 时只显示图标（图标模式）。
  final String? label;

  /// Google Material Icons 图标（纯图标模式必填）。
  final IconData? icon;

  final bool enabled;

  final String? tooltip;
}

/// 两端半圆（stadium）分段选择器。
///
/// 用于顶部信息流切换、详情页文件模式切换等横向控件：整体一个胶囊底，
/// 选中项为实心胶囊。支持纯图标模式（[PillSegment.label] 为 null）。
class PillSegmented<T> extends StatelessWidget {
  const PillSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.dense = false,
    this.keyPrefix,
    this.background,
  });

  final List<PillSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  /// 紧凑尺寸（高度更小、内边距更少）。
  final bool dense;

  /// 用于测试定位的 key 前缀，例如 `detail-mode`。
  final String? keyPrefix;

  /// 胶囊底色；默认取主题 surfaceContainerHigh。
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final height = dense ? 32.0 : 38.0;
    final hPad = dense ? 10.0 : 14.0;
    final itemMinHeight = height - 6;
    return Container(
      constraints: BoxConstraints(minHeight: height),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: background ?? scheme.surfaceContainerHigh,
        borderRadius: AppRadius.radiusPill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final segment in segments)
            _PillSegmentButton<T>(
              key: keyPrefix == null
                  ? null
                  : ValueKey<String>('$keyPrefix-${segment.value}'),
              segment: segment,
              selected: segment.value == selected,
              dense: dense,
              hPad: hPad,
              minHeight: itemMinHeight,
              onTap: segment.enabled ? () => onChanged(segment.value) : null,
            ),
        ],
      ),
    );
  }
}

class _PillSegmentButton<T> extends StatelessWidget {
  const _PillSegmentButton({
    super.key,
    required this.segment,
    required this.selected,
    required this.dense,
    required this.hPad,
    required this.minHeight,
    required this.onTap,
  });

  final PillSegment<T> segment;
  final bool selected;
  final bool dense;
  final double hPad;
  final double minHeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected
        ? AppTheme.onBrandFill(scheme)
        : scheme.onSurfaceVariant.withValues(alpha: 0.9);
    final iconSize = dense ? 16.0 : 18.0;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (segment.icon != null)
          Icon(segment.icon, size: iconSize, color: foreground),
        if (segment.label != null) ...[
          if (segment.icon != null) const SizedBox(width: 5),
          Text(
            segment.label!,
            style: TextStyle(
              fontSize: dense ? 12.5 : 13.5,
              height: 1.2,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: foreground,
            ),
          ),
        ],
      ],
    );
    final button = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      constraints: BoxConstraints(minHeight: minHeight),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        // 选中胶囊使用品牌淡粉填充（浅色淡粉 / 深色浅粉）。
        color: selected ? AppTheme.brandFill(scheme) : Colors.transparent,
        borderRadius: AppRadius.radiusPill,
      ),
      child: content,
    );
    final tappable = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: AppRadius.radiusPill,
        onTap: onTap,
        child: button,
      ),
    );
    final wrapped = segment.tooltip == null
        ? tappable
        : Tooltip(message: segment.tooltip!, child: tappable);
    if (segment.enabled) return wrapped;
    return Opacity(opacity: 0.38, child: IgnorePointer(child: wrapped));
  }
}
