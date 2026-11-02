import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 应用内 SVG 图标（内联字符串，避免引入 asset 管线）。
///
/// 详情页文件列表的模式切换、译文切换等需要比 Material Icons 更贴切的
/// 线性图标，因此集中在这里维护。全部为 24x24、stroke 风格，颜色由
/// [AppSvgIcon] 的 `color` 统一着色。
class AppSvg {
  AppSvg._();

  /// 原始目录模式：缩进的文件树。
  static const String tree =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M4 5h5M4 12h5M4 19h5" stroke="currentColor" stroke-width="1.8" '
      'stroke-linecap="round"/>'
      '<path d="M9 5v14" stroke="currentColor" stroke-width="1.8" '
      'stroke-linecap="round"/>'
      '<path d="M9 9h6M9 16h6" stroke="currentColor" stroke-width="1.8" '
      'stroke-linecap="round"/>'
      '<rect x="15" y="6.5" width="5" height="5" rx="1.2" '
      'stroke="currentColor" stroke-width="1.8"/>'
      '<rect x="15" y="13.5" width="5" height="5" rx="1.2" '
      'stroke="currentColor" stroke-width="1.8"/></svg>';

  /// 专辑模式：纵向堆叠的播放列表。
  static const String albums =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<rect x="4" y="3.5" width="16" height="6" rx="2" '
      'stroke="currentColor" stroke-width="1.8"/>'
      '<rect x="4" y="11.5" width="16" height="4" rx="2" '
      'stroke="currentColor" stroke-width="1.8"/>'
      '<rect x="4" y="17.5" width="16" height="3" rx="1.5" '
      'stroke="currentColor" stroke-width="1.8"/></svg>';

  /// 译文 / 原文切换：A 与「文」的组合。
  static const String translate =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M3.5 5.5h8M7.5 3.8v1.7M9.8 5.5c-.6 3.4-2.4 5.9-5.3 7.4" '
      'stroke="currentColor" stroke-width="1.7" stroke-linecap="round"/>'
      '<path d="M4.6 9.2c1.3 1.9 3 3.2 5.1 3.9" stroke="currentColor" '
      'stroke-width="1.7" stroke-linecap="round"/>'
      '<path d="M13 20l3.4-8.6L19.8 20M14.2 17.2h4.4" stroke="currentColor" '
      'stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  /// 播放列表（带音符的列表）。
  static const String playlist =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M4 6.5h9M4 11.5h9M4 16.5h5" stroke="currentColor" '
      'stroke-width="1.8" stroke-linecap="round"/>'
      '<path d="M17.5 16.8V8.2l3-1v8.6" stroke="currentColor" '
      'stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>'
      '<circle cx="16" cy="17.2" r="1.9" stroke="currentColor" '
      'stroke-width="1.8"/></svg>';
}

/// 渲染内联 SVG 图标；`currentColor` 会被替换成 [color]。
class AppSvgIcon extends StatelessWidget {
  const AppSvgIcon({
    super.key,
    required this.data,
    this.size = 22,
    this.color,
  });

  final String data;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effective = color ?? IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SvgPicture.string(
      data,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(effective, BlendMode.srcIn),
    );
  }
}
