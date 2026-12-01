import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// 全局圆角尺度：大卡片 16 / 控件 12 / 小标签 6-8。
///
/// 新页面与重设计页面统一从这里取值，避免各页面硬编码半径。
class AppRadius {
  AppRadius._();

  /// 小标签 / 小徽章。
  static const double xs = 6;

  /// 小控件（chip、小按钮、缩略图）。
  static const double sm = 8;

  /// 常规控件（输入框、按钮、分段按钮、列表行）。
  static const double md = 12;

  /// 大卡片 / 面板 / 底部导航。
  static const double lg = 16;

  /// 全屏面板 / 对话框。
  static const double xl = 24;

  /// 两端半圆（stadium）控件：搜索栏、标签、横向分段按钮。
  static const double pill = 999;

  static const BorderRadius radiusXs = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius radiusSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius radiusMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius radiusLg = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius radiusXl = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius radiusPill = BorderRadius.all(
    Radius.circular(pill),
  );

  /// 页面左右统一 padding。
  static const double pagePadding = 16;
}

/// 背景 / 卡片 / 浮层颜色层次。
///
/// 只依赖 [ColorScheme]，无需注册 ThemeExtension，旧页面不受影响；
/// 新页面（档案 / 设置）统一从这里取层次色，保证 surface 分层一致。
class AppSurfaces {
  AppSurfaces._();

  static bool _isDark(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark;

  /// 页面底色。
  static Color page(ColorScheme scheme) => scheme.surface;

  /// 页面背景渐变（顶部到底部轻微层次变化，避免大面积纯色）。
  static Gradient pageGradient(ColorScheme scheme) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [scheme.surfaceContainerLowest, scheme.surface],
  );

  /// 分组卡片底色。
  static Color card(ColorScheme scheme) => _isDark(scheme)
      ? scheme.surfaceContainerHigh
      : scheme.surfaceContainerLow;

  /// 更高一层的卡片 / 强调块。
  static Color cardElevated(ColorScheme scheme) => _isDark(scheme)
      ? scheme.surfaceContainerHighest
      : scheme.surfaceContainerLowest;

  /// 标签（pill）底色：暗色模式下把容器色与白色混合提亮一点。
  ///
  /// 暗色模式下作品卡片底色就是 `surfaceContainerHighest`，普通标签若继续
  /// 使用同色会与卡片融为一体；统一叠一点白色即可拉开层次（浅色模式不变）。
  static Color pillTint(ColorScheme scheme, Color container) {
    if (!_isDark(scheme)) return container;
    return Color.alphaBlend(Colors.white.withValues(alpha: 0.10), container);
  }

  /// 标签细描边：仅暗色模式返回颜色，浅色模式保持无描边。
  static Color? pillBorder(ColorScheme scheme) =>
      _isDark(scheme) ? scheme.outlineVariant.withValues(alpha: 0.55) : null;

  /// 高斯模糊层上的半透明着色（支持模糊时使用）。
  static Color glassTint(ColorScheme scheme) => _isDark(scheme)
      ? scheme.surfaceContainer.withValues(alpha: 0.72)
      : scheme.surface.withValues(alpha: 0.78);

  /// 不支持 / 关闭模糊时的兜底：接近不透明的深色/浅色背景。
  static Color glassFallback(ColorScheme scheme) => _isDark(scheme)
      ? scheme.surfaceContainerLow.withValues(alpha: 0.97)
      : scheme.surface.withValues(alpha: 0.97);

  /// 高斯模糊层的细描边。
  static Color glassBorder(ColorScheme scheme) =>
      scheme.outlineVariant.withValues(alpha: 0.4);
}

/// 应用主题：Material 3、现代排版、圆角卡片、柔和的表面色。
class AppTheme {
  AppTheme._();

  /// 品牌主色 / 默认主题色：**淡粉**（Material Pink 100）。
  ///
  /// 遵循 MD3 的种子色机制：由它生成完整色调映射。
  /// - 浅色模式：`primary` 为 tone 40 深粉（承担文字 / 图标等前景的对比度），
  ///   大面积「淡粉」由 `primaryContainer` 与粉色表面层次表达；
  /// - 深色模式：`primary` 本身即 tone 80 浅粉，用于按钮 / 胶囊填充。
  static const Color seed = Color(0xFFF8BBD0);

  /// 品牌「淡粉」填充色：按钮、选中胶囊、导航指示器等品牌块。
  ///
  /// 浅色模式用 `primaryContainer`（tone 90 淡粉）避免大面积深色压过内容；
  /// 深色模式用 `primary`（tone 80 浅粉）。两者与 on 色对比度均 > 7:1。
  static Color brandFill(ColorScheme scheme) =>
      scheme.brightness == Brightness.light
      ? scheme.primaryContainer
      : scheme.primary;

  /// 品牌填充块上的前景色（文字 / 图标）。
  static Color onBrandFill(ColorScheme scheme) =>
      scheme.brightness == Brightness.light
      ? scheme.onPrimaryContainer
      : scheme.onPrimary;

  /// 「全年龄」等安全标签的淡绿色填充背景。
  static Color safeBadgeFill(ColorScheme scheme) =>
      scheme.brightness == Brightness.light
      ? const Color(0xFFDCF2E0)
      : const Color(0xFF1F3B27);

  /// 「全年龄」等安全标签的前景色（文字 / 图标）。
  static Color onSafeBadgeFill(ColorScheme scheme) =>
      scheme.brightness == Brightness.light
      ? const Color(0xFF1B5E20)
      : const Color(0xFFB7E4C0);

  static ThemeData light({Color? primary}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary ?? seed,
      brightness: Brightness.light,
    );
    // 默认品牌主题额外注入淡粉色表面层次；用户自选主题色保持 MD3 生成值。
    return _build(primary == null ? _brandLightScheme(scheme) : scheme);
  }

  static ThemeData dark({Color? primary}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary ?? seed,
      brightness: Brightness.dark,
    );
    return _build(primary == null ? _brandDarkScheme(scheme) : scheme);
  }

  static ThemeData fromScheme(ColorScheme scheme) => _build(scheme);

  /// 默认「淡粉」主题的浅色表面层次（MD3 中性色加入粉色倾向）。
  ///
  /// 表面色仍是低饱和的粉色系中性色，不改变 MD3 的角色语义：
  /// surface → 页面底色，surfaceContainerLow → 卡片，
  /// surfaceContainerHighest → 标签 / 输入框，保证文字对比度。
  static ColorScheme _brandLightScheme(ColorScheme base) => base.copyWith(
    surface: const Color(0xFFFFF6F9),
    surfaceContainerLowest: const Color(0xFFFFFFFF),
    surfaceContainerLow: const Color(0xFFFFEDF4),
    surfaceContainer: const Color(0xFFFBE5EE),
    surfaceContainerHigh: const Color(0xFFF6DDE8),
    surfaceContainerHighest: const Color(0xFFF0D5E1),
  );

  /// 默认「淡粉」主题的深色表面层次（带一点梅子粉的暗面）。
  static ColorScheme _brandDarkScheme(ColorScheme base) => base.copyWith(
    surface: const Color(0xFF191114),
    surfaceContainerLowest: const Color(0xFF120B0E),
    surfaceContainerLow: const Color(0xFF21181C),
    surfaceContainer: const Color(0xFF271D22),
    surfaceContainerHigh: const Color(0xFF33262C),
    surfaceContainerHighest: const Color(0xFF3F3238),
  );

  static ThemeData _build(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
    );

    final textTheme = base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
      bodySmall: base.textTheme.bodySmall?.copyWith(height: 1.4),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );

    return base.copyWith(
      textTheme: textTheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        elevation: 0,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        // 透明背景：由 AppShell 的高斯模糊/半透明容器提供层次。
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 66,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        // 品牌淡粉指示器（浅色模式淡粉 / 深色模式浅粉）。
        indicatorColor: brandFill(scheme),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? onBrandFill(scheme) : scheme.onSurfaceVariant,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            // 第十四轮：底部导航标签字号缩小（默认 labelSmall 11 → 10）。
            fontSize: 10,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          );
        }),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: AppSurfaces.card(scheme),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
      ),
      listTileTheme: ListTileThemeData(
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
        iconColor: scheme.onSurfaceVariant,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: const OutlineInputBorder(
          borderRadius: AppRadius.radiusPill,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppRadius.radiusPill,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.radiusPill,
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          // 品牌淡粉填充 + 深色前景：整套界面的主强调块统一为柔和粉。
          backgroundColor: brandFill(scheme),
          foregroundColor: onBrandFill(scheme),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStateProperty.all(const StadiumBorder()),
          textStyle: WidgetStateProperty.all(textTheme.labelMedium),
        ),
      ),
      chipTheme: ChipThemeData(
        side: BorderSide.none,
        shape: const StadiumBorder(),
        backgroundColor: isDark
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        labelStyle: textTheme.labelMedium,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow.withValues(alpha: 0.98),
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surfaceContainerLow.withValues(
          alpha: 0.98,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
        ),
        showDragHandle: true,
        dragHandleColor: scheme.outlineVariant,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow.withValues(alpha: 0.98),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusXl),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? scheme.surfaceContainerHighest
            : scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: isDark ? scheme.onSurface : scheme.onInverseSurface,
        ),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.5),
        space: 1,
        thickness: 1,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearMinHeight: 3,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          // Android 预测式（渐进式）返回动画临时禁用：预测式返回手势按
          // WidgetsBindingObserver 注册顺序派发，本项目 AppShell 内部
          // Navigator 中压在播放页 / 全屏图片预览下方的页面会抢先处理手势，
          // 导致返回键作用在错误的页面（表现为先弹播放页下面的页面）。
          // 在完成「手势只作用于根 Navigator 顶层路由」的嵌套导航处理前，
          // 统一使用标准 Zoom 过渡，并配合 AndroidManifest 中的
          // android:enableOnBackInvokedCallback="false"。
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// 主题扩展：集中管理少量自定义语义色，避免各页面硬编码。
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.coverPlaceholder,
    required this.success,
    required this.warning,
    required this.lyricActive,
    required this.lyricInactive,
  });

  final Color coverPlaceholder;
  final Color success;
  final Color warning;
  final Color lyricActive;
  final Color lyricInactive;

  @override
  AppColors copyWith({
    Color? coverPlaceholder,
    Color? success,
    Color? warning,
    Color? lyricActive,
    Color? lyricInactive,
  }) => AppColors(
    coverPlaceholder: coverPlaceholder ?? this.coverPlaceholder,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    lyricActive: lyricActive ?? this.lyricActive,
    lyricInactive: lyricInactive ?? this.lyricInactive,
  );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      coverPlaceholder: Color.lerp(
        coverPlaceholder,
        other.coverPlaceholder,
        t,
      )!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      lyricActive: Color.lerp(lyricActive, other.lyricActive, t)!,
      lyricInactive: Color.lerp(lyricInactive, other.lyricInactive, t)!,
    );
  }

  static AppColors fromScheme(ColorScheme scheme) => AppColors(
    coverPlaceholder: scheme.surfaceContainerHighest,
    success: const Color(0xFF3E9E68),
    warning: const Color(0xFFE0A526),
    lyricActive: scheme.primary,
    lyricInactive: scheme.onSurfaceVariant.withValues(alpha: 0.65),
  );
}
