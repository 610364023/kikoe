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

  static const BorderRadius radiusXs = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius radiusSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius radiusMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius radiusLg = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius radiusXl = BorderRadius.all(Radius.circular(xl));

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

  /// 品牌主色（偏暖的莓红，贴合音声类内容）。
  static const Color seed = Color(0xFFE05A7A);

  static ThemeData light({Color? primary}) => _build(
    ColorScheme.fromSeed(
      seedColor: primary ?? seed,
      brightness: Brightness.light,
    ),
  );

  static ThemeData dark({Color? primary}) => _build(
    ColorScheme.fromSeed(
      seedColor: primary ?? seed,
      brightness: Brightness.dark,
    ),
  );

  static ThemeData fromScheme(ColorScheme scheme) => _build(scheme);

  /// 在已有 ColorScheme 基础上构建 Theme。
  static ThemeData build(ColorScheme scheme) => _build(scheme);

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
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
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
          borderRadius: AppRadius.radiusMd,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppRadius.radiusMd,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.radiusMd,
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusSm),
          textStyle: textTheme.labelLarge,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStateProperty.all(
            const RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
          ),
          textStyle: WidgetStateProperty.all(textTheme.labelMedium),
        ),
      ),
      chipTheme: ChipThemeData(
        side: BorderSide.none,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusSm),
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
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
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

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>()!;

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
