import 'package:flutter/material.dart';

/// 分段选择器的一个选项。
class PillSegment<T> {
  const PillSegment({
    required this.value,
    this.label,
    this.icon,
    this.leading,
    this.enabled = true,
    this.tooltip,
  });

  final T value;

  /// 文字标签；为 null 时只显示图标（图标模式）。
  final String? label;

  /// Material 图标（与 [leading] 二选一）。
  final IconData? icon;

  /// 自定义图标（如内联 SVG），优先于 [icon]。
  final Widget? leading;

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
    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: background ?? scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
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
    required this.onTap,
  });

  final PillSegment<T> segment;
  final bool selected;
  final bool dense;
  final double hPad;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected
        ? scheme.onPrimary
        : scheme.onSurfaceVariant.withValues(alpha: 0.9);
    final iconSize = dense ? 16.0 : 18.0;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (segment.leading != null)
          IconTheme(
            data: IconThemeData(size: iconSize, color: foreground),
            child: segment.leading!,
          )
        else if (segment.icon != null)
          Icon(segment.icon, size: iconSize, color: foreground),
        if (segment.label != null) ...[
          if (segment.leading != null || segment.icon != null)
            const SizedBox(width: 5),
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
      padding: EdgeInsets.symmetric(horizontal: hPad),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? scheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: content,
    );
    final tappable = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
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
