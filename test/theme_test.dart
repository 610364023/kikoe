// 默认主题规范守卫：淡粉色 Material 3 配色。
//
// 设计约束（见 docs/CONVENTIONS.md「颜色」与 README「设计规范」）：
// - 默认主题色为淡粉 `#F8BBD0`，由 MD3 `ColorScheme.fromSeed` 生成完整色调映射；
// - 浅色模式下主强调块（FilledButton / 选中胶囊 / 导航指示器）使用
//   `primaryContainer` 淡粉填充，可读前景 `onPrimaryContainer`，对比度 > 7:1；
// - 深色模式下同一批组件使用 `primary`（tone 80 浅粉）；
// - 默认主题的表面层次带粉色倾向；用户自选主题色时仍使用 MD3 原生表面色。
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/ui/common/pill_widgets.dart';

/// 相对亮度（WCAG 2.x）。
double _luminance(Color color) {
  double channel(double value) => value <= 0.03928
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

/// 对比度（WCAG 2.x）。
double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// 粉色倾向：红通道最高，蓝通道略高于绿通道（洋红侧）。
bool _isPinkTinted(Color color) =>
    color.r > color.g && color.b > color.g && color.r > color.b;

void main() {
  test('默认主题色为淡粉，且按 MD3 种子色生成配色', () {
    expect(AppTheme.seed.toARGB32(), 0xFFF8BBD0);

    final light = AppTheme.light().colorScheme;
    expect(light.brightness, Brightness.light);
    // 浅色模式：primary 承担前景（文字 / 图标），必须满足 4.5:1。
    expect(_contrast(light.primary, light.surface), greaterThanOrEqualTo(4.5));
    // 淡粉落在 primaryContainer（tone 90），前景对比度应 > 7:1。
    expect(_luminance(light.primaryContainer), greaterThan(0.6));
    expect(
      _contrast(light.onPrimaryContainer, light.primaryContainer),
      greaterThanOrEqualTo(7),
    );

    final dark = AppTheme.dark().colorScheme;
    expect(dark.brightness, Brightness.dark);
    // 深色模式：primary 本身即浅粉（tone 80）。
    expect(_luminance(dark.primary), greaterThan(0.5));
    expect(_contrast(dark.onPrimary, dark.primary), greaterThanOrEqualTo(4.5));
  });

  test('默认主题的表面层次带粉色倾向（浅色 / 深色）', () {
    for (final scheme in [
      AppTheme.light().colorScheme,
      AppTheme.dark().colorScheme,
    ]) {
      // 最底层可以是纯白（MD3 surfaceContainerLowest）；其余层次带粉色倾向。
      for (final surface in [
        scheme.surface,
        scheme.surfaceContainerLow,
        scheme.surfaceContainer,
        scheme.surfaceContainerHigh,
        scheme.surfaceContainerHighest,
      ]) {
        expect(
          _isPinkTinted(surface),
          isTrue,
          reason: '表面色 $surface 应为粉色倾向（默认淡粉主题）',
        );
      }
    }
  });

  test('用户自选主题色仍使用 MD3 原生表面色（不套用淡粉表面）', () {
    const blue = Color(0xFF3D7EDB);
    final base = ColorScheme.fromSeed(seedColor: blue);
    final scheme = AppTheme.light(primary: blue).colorScheme;
    expect(scheme.surface, base.surface);
    expect(scheme.surfaceContainerLow, base.surfaceContainerLow);
    expect(scheme.surfaceContainerHighest, base.surfaceContainerHighest);
    expect(_isPinkTinted(scheme.surface), isFalse);
  });

  test('品牌填充色：浅色用淡粉容器色，深色用浅粉主色，对比度达标', () {
    final light = AppTheme.light().colorScheme;
    expect(AppTheme.brandFill(light), light.primaryContainer);
    expect(AppTheme.onBrandFill(light), light.onPrimaryContainer);

    final dark = AppTheme.dark().colorScheme;
    expect(AppTheme.brandFill(dark), dark.primary);
    expect(AppTheme.onBrandFill(dark), dark.onPrimary);

    for (final scheme in [light, dark]) {
      expect(
        _contrast(AppTheme.onBrandFill(scheme), AppTheme.brandFill(scheme)),
        greaterThanOrEqualTo(7),
        reason: '品牌填充块前景对比度应满足 AAA（> 7:1）',
      );
    }
  });

  test('主要动作按钮 / 底部导航 / 选中胶囊使用品牌淡粉', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      final scheme = theme.colorScheme;
      final fill = AppTheme.brandFill(scheme);
      final onFill = AppTheme.onBrandFill(scheme);

      final buttonStyle = theme.filledButtonTheme.style!;
      expect(
        buttonStyle.backgroundColor!.resolve(const <WidgetState>{}),
        fill,
        reason: 'FilledButton 默认填充应为品牌淡粉',
      );
      expect(
        buttonStyle.foregroundColor!.resolve(const <WidgetState>{}),
        onFill,
        reason: 'FilledButton 前景应使用与淡粉配套的 on 色',
      );

      expect(theme.navigationBarTheme.indicatorColor, fill);
      expect(
        theme.navigationBarTheme.iconTheme!.resolve(const {
          WidgetState.selected,
        })!.color,
        onFill,
      );
    }
  });

  testWidgets('分段选择器选中项渲染为品牌淡粉胶囊', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: PillSegmented<int>(
              segments: const [
                PillSegment<int>(value: 0, label: '最新'),
                PillSegment<int>(value: 1, label: '热门'),
              ],
              selected: 0,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    final scheme = AppTheme.light().colorScheme;
    final selectedPill = tester.widget<AnimatedContainer>(
      find
          .ancestor(
            of: find.text('最新'),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    final decoration = selectedPill.decoration! as BoxDecoration;
    expect(decoration.color, scheme.primaryContainer);
    expect(
      tester.widget<Text>(find.text('最新')).style!.color,
      scheme.onPrimaryContainer,
    );
  });
}
