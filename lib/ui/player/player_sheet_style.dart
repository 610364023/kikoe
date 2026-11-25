import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// 播放页底部弹层的统一「暗色玻璃」视觉语言。
///
/// 复制自「选择字幕」弹层（[lyric_source_sheet.dart]）：
/// 透明 modal + 顶部 22 圆角裁剪 + 24 高斯模糊 + 78% 黑色遮罩。
/// 浅色 App 下也不会出现亮白弹窗，播放页的各类面板保持一致观感。

/// 弹层内容主题：由 App 主色生成的暗色配色，文本主题沿用 App。
///
/// 与「选择字幕」弹层完全一致的构造方式，避免同一播放页出现两套深色风格。
ThemeData playerSheetTheme(BuildContext context) {
  final baseTheme = Theme.of(context);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: baseTheme.colorScheme.primary,
      brightness: Brightness.dark,
    ),
    textTheme: baseTheme.textTheme,
  );
}

/// 暗色玻璃表面：顶部圆角裁剪 + 背景模糊 + 半透明黑底。
Widget playerSheetGlass({required Widget child}) {
  return ClipRRect(
    borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.78),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    ),
  );
}

/// 打开播放页统一样式的暗色玻璃底部弹层。
///
/// 参数与「选择字幕」弹层保持一致：透明背景、无投影、安全区、
/// 可随内容调整高度，并始终套上暗色玻璃主题。
Future<T?> showPlayerGlassSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  final darkTheme = playerSheetTheme(context);
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => Theme(
      data: darkTheme,
      child: playerSheetGlass(child: builder(sheetContext)),
    ),
  );
}

/// 弹层标题栏：标题（titleMedium、白色）+ 可选尾随控件 + 关闭按钮。
///
/// 关闭按钮的 key / tooltip 由各面板传入，便于测试与无障碍语义保持稳定。
class PlayerSheetHeader extends StatelessWidget {
  const PlayerSheetHeader({
    super.key,
    required this.title,
    required this.closeKey,
    this.closeTooltip = '关闭',
    this.trailing,
  });

  final String title;
  final Key closeKey;
  final String closeTooltip;

  /// 标题与关闭按钮之间的额外控件（如状态 chip）。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 0),
      child: Row(
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
          IconButton(
            key: closeKey,
            tooltip: closeTooltip,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(
              Icons.close_rounded,
              size: 22,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}
