import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 全局视觉效果开关与可用性判断。
///
/// 高斯模糊（[BackdropFilter]）在移动端 / 桌面端均可用；在以下情况自动降级为
/// 半透明纯色背景，保证可读性与低端设备性能：
/// - 系统开启“减少动态效果”（无障碍设置），或
/// - 启动时通过 [glassEnabled] 主动关闭。
class AppEffects {
  AppEffects._();

  /// 是否启用高斯模糊（可由启动流程按设备性能关闭）。
  static bool glassEnabled = true;

  /// 当前上下文是否可以使用高斯模糊。
  static bool isGlassAvailable(BuildContext context) {
    if (!glassEnabled) return false;
    final media = MediaQuery.maybeOf(context);
    if (media != null && media.disableAnimations) return false;
    return true;
  }
}

/// 高斯模糊容器：模糊背后内容 + 半透明着色 + 细描边。
///
/// 不支持模糊时自动使用 [AppSurfaces.glassFallback] 的接近不透明背景，
/// 保证 AppBar / 底部导航上的文字始终清晰可读。
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.blurSigma = 18,
    this.tint,
    this.borderRadius,
    this.border,
    this.padding,
  });

  final Widget child;

  /// 模糊半径，越大越"毛玻璃"。
  final double blurSigma;

  /// 覆盖默认的半透明着色。
  final Color? tint;

  /// 圆角（不传则为直角，用于铺满型 AppBar / 底部导航）。
  final BorderRadius? borderRadius;

  /// 覆盖默认描边。
  final BoxBorder? border;

  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = borderRadius ?? BorderRadius.zero;
    final resolvedBorder =
        border ?? Border.all(color: AppSurfaces.glassBorder(scheme));

    Widget decorated(Color color) => DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: radius,
        border: resolvedBorder,
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    if (!AppEffects.isGlassAvailable(context)) {
      return ClipRRect(
        borderRadius: radius,
        child: decorated(AppSurfaces.glassFallback(scheme)),
      );
    }
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: decorated(tint ?? AppSurfaces.glassTint(scheme)),
      ),
    );
  }
}

/// 统一样式的"毛玻璃 AppBar"。
///
/// 使用该 AppBar 的页面需要设置 `Scaffold.extendBodyBehindAppBar = true`，
/// 并在滚动内容顶部预留 `MediaQuery.paddingOf(context).top +
/// kToolbarHeight` 的 padding，内容滚到 AppBar 下方时即可看到模糊效果。
AppBar glassAppBar(
  BuildContext context, {
  Widget? title,
  List<Widget>? actions,
  Widget? leading,
  bool centerTitle = false,
  PreferredSizeWidget? bottom,
}) {
  final scheme = Theme.of(context).colorScheme;
  return AppBar(
    title: title,
    actions: actions,
    leading: leading,
    centerTitle: centerTitle,
    bottom: bottom,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    flexibleSpace: ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: AppEffects.isGlassAvailable(context) ? 20 : 0,
          sigmaY: AppEffects.isGlassAvailable(context) ? 20 : 0,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppEffects.isGlassAvailable(context)
                ? AppSurfaces.glassTint(scheme)
                : AppSurfaces.glassFallback(scheme),
            border: Border(
              bottom: BorderSide(color: AppSurfaces.glassBorder(scheme)),
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

/// 毛玻璃页面的顶部预留高度（内容 padding 用）。
double glassAppBarInset(BuildContext context) =>
    MediaQuery.paddingOf(context).top + kToolbarHeight;
