import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 玻璃质感设计 token（统一模糊半径、圆角与遮罩参数）。
class AppGlass {
  AppGlass._();

  /// 常规毛玻璃容器默认模糊半径。
  static const double surfaceSigma = 18;

  /// 毛玻璃 AppBar 模糊半径。
  static const double appBarSigma = 20;

  /// 首页 / 资料库底部浮动胶囊模糊半径。
  static const double pillSigma = 26;

  /// 底部浮动胶囊描边宽度。
  static const double pillBorderWidth = 0.8;

  /// 播放页暗色玻璃弹层模糊半径。
  static const double sheetSigma = 24;

  /// 播放页暗色玻璃弹层顶部圆角。
  static const double sheetTopRadius = 22;

  /// 播放页暗色玻璃弹层遮罩透明度（降级时提高不透明度）。
  static const double sheetOverlayAlpha = 0.78;
  static const double sheetFallbackAlpha = 0.94;

  static const BorderRadius sheetBorderRadius = BorderRadius.vertical(
    top: Radius.circular(sheetTopRadius),
  );

  /// 浮动胶囊的半透明着色（模糊可用时）。
  static Color pillTint(ThemeData theme) => theme.brightness == Brightness.dark
      ? Colors.black.withValues(alpha: 0.30)
      : Colors.white.withValues(alpha: 0.58);

  /// 浮动胶囊在降级/关闭毛玻璃时的兜底背景色。
  static Color pillFallbackTint(ThemeData theme) =>
      theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.95);

  /// 浮动胶囊细描边。
  static Color pillBorderColor(ThemeData theme) =>
      theme.brightness == Brightness.dark
      ? Colors.white.withValues(alpha: 0.16)
      : Colors.white.withValues(alpha: 0.92);

  /// 播放页暗色玻璃弹层背景色（随玻璃可用性切换透明度）。
  static Color sheetOverlayColor(BuildContext context) =>
      Colors.black.withValues(
        alpha: AppEffects.isGlassAvailable(context)
            ? sheetOverlayAlpha
            : sheetFallbackAlpha,
      );
}

/// 全局视觉效果开关与可用性判断。
///
/// 高斯模糊（[BackdropFilter]）在移动端 / 桌面端均可用；在以下情况自动降级为
/// 半透明/高不透明纯色背景，保证可读性与低端设备性能：
/// - 系统开启“减少动态效果”（无障碍设置），或
/// - 设置页「毛玻璃效果」关闭 / 启动时通过 [glassEnabled] 主动关闭。
class AppEffects {
  AppEffects._();

  static final ValueNotifier<bool> _glassEnabled = ValueNotifier<bool>(true);

  /// 订阅毛玻璃总开关变化的监听器。
  static ValueListenable<bool> get glassEnabledNotifier => _glassEnabled;

  /// 是否启用高斯模糊（与 `AppSettings.enableGlassEffects` 同步）。
  static bool get glassEnabled => _glassEnabled.value;

  static set glassEnabled(bool value) {
    if (_glassEnabled.value == value) return;
    _glassEnabled.value = value;
  }

  /// 当前上下文是否可以使用高斯模糊。
  static bool isGlassAvailable(BuildContext context) {
    if (!_glassEnabled.value) return false;
    final media = MediaQuery.maybeOf(context);
    if (media != null && media.disableAnimations) return false;
    return true;
  }
}

/// 高斯模糊容器：模糊背后内容 + 半透明着色 + 细描边。
///
/// 不支持或关闭模糊时自动跳过 [BackdropFilter]，改用 [fallbackTint] 或
/// [AppSurfaces.glassFallback]，保证文字始终清晰可读且不耗费 GPU 离屏合成。
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.blurSigma = AppGlass.surfaceSigma,
    this.tint,
    this.fallbackTint,
    this.borderRadius,
    this.border,
    this.padding,
    this.surfaceKey,
  });

  /// 浮动胶囊快捷构造（供首页工具条与资料库切换胶囊复用）。
  factory GlassContainer.pill({
    Key? key,
    Key? surfaceKey,
    required ThemeData theme,
    required Widget child,
    EdgeInsetsGeometry? padding,
  }) => GlassContainer(
    key: key,
    surfaceKey: surfaceKey,
    blurSigma: AppGlass.pillSigma,
    tint: AppGlass.pillTint(theme),
    fallbackTint: AppGlass.pillFallbackTint(theme),
    borderRadius: AppRadius.radiusPill,
    border: Border.all(
      color: AppGlass.pillBorderColor(theme),
      width: AppGlass.pillBorderWidth,
    ),
    padding: padding,
    child: child,
  );

  final Widget child;

  /// 模糊半径，越大越"毛玻璃"。
  final double blurSigma;

  /// 覆盖默认的半透明着色（模糊可用时）。
  final Color? tint;

  /// 覆盖降级/关闭模糊时的兜底背景色。
  final Color? fallbackTint;

  /// 圆角（不传则为直角，用于铺满型 AppBar 等容器）。
  final BorderRadius? borderRadius;

  /// 覆盖默认描边。
  final BoxBorder? border;

  final EdgeInsetsGeometry? padding;

  /// 内层装饰容器的可选 key（方便定位内部玻璃表面）。
  final Key? surfaceKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = borderRadius ?? BorderRadius.zero;
    final resolvedBorder =
        border ?? Border.all(color: AppSurfaces.glassBorder(scheme));

    Widget decorated(Color color) => DecoratedBox(
      key: surfaceKey,
      decoration: BoxDecoration(
        color: color,
        borderRadius: radius,
        border: resolvedBorder,
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    return ValueListenableBuilder<bool>(
      valueListenable: AppEffects.glassEnabledNotifier,
      builder: (context, _, __) {
        if (!AppEffects.isGlassAvailable(context)) {
          return ClipRRect(
            borderRadius: radius,
            child: decorated(fallbackTint ?? AppSurfaces.glassFallback(scheme)),
          );
        }
        return ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: decorated(tint ?? AppSurfaces.glassTint(scheme)),
          ),
        );
      },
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
    flexibleSpace: ValueListenableBuilder<bool>(
      valueListenable: AppEffects.glassEnabledNotifier,
      builder: (context, _, __) {
        final glassAvailable = AppEffects.isGlassAvailable(context);
        final surface = DecoratedBox(
          decoration: BoxDecoration(
            color: glassAvailable
                ? AppSurfaces.glassTint(scheme)
                : AppSurfaces.glassFallback(scheme),
            border: Border(
              bottom: BorderSide(color: AppSurfaces.glassBorder(scheme)),
            ),
          ),
          child: const SizedBox.expand(),
        );
        if (!glassAvailable) return surface;
        return ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: AppGlass.appBarSigma,
              sigmaY: AppGlass.appBarSigma,
            ),
            child: surface,
          ),
        );
      },
    ),
  );
}

/// 毛玻璃页面的顶部预留高度（内容 padding 用）。
double glassAppBarInset(BuildContext context) =>
    MediaQuery.paddingOf(context).top + kToolbarHeight;
