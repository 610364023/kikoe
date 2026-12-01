import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/theme/glass.dart';

/// 播放页底部弹层的统一「暗色玻璃」视觉语言。
///
/// 统一读取 [AppGlass] 参数：透明 modal + 顶部 22 圆角裁剪 + 24 高斯模糊 +
/// 78% 黑色遮罩（降级/关闭毛玻璃时跳过模糊并提高遮罩不透明度）。
/// 浅色 App 下也不会出现亮白弹窗，播放页的各类面板保持一致观感。

/// 弹层内容主题：由 App 主色生成的暗色配色，文本主题沿用 App。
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

/// 暗色玻璃表面：顶部圆角裁剪 + 背景模糊（可降级） + 半透明黑底。
Widget playerSheetGlass({required Widget child}) {
  return ValueListenableBuilder<bool>(
    valueListenable: AppEffects.glassEnabledNotifier,
    builder: (context, _, __) {
      final body = ColoredBox(
        color: AppGlass.sheetOverlayColor(context),
        child: Material(type: MaterialType.transparency, child: child),
      );
      return ClipRRect(
        borderRadius: AppGlass.sheetBorderRadius,
        child: AppEffects.isGlassAvailable(context)
            ? BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: AppGlass.sheetSigma,
                  sigmaY: AppGlass.sheetSigma,
                ),
                child: body,
              )
            : body,
      );
    },
  );
}

/// 打开播放页统一样式的暗色玻璃底部弹层。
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
              color: Colors.white70,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
}
