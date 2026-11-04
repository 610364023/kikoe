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

  // ---------------------------------------------------------------------------
  // 目录树（详情页原始模式）
  // ---------------------------------------------------------------------------

  /// 收起的文件夹。
  static const String folderClosed =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M3.5 7.6a2.1 2.1 0 0 1 2.1-2.1h3.8l2 2.2h7a2.1 2.1 0 0 1 '
      '2.1 2.1v7.6a2.1 2.1 0 0 1-2.1 2.1H5.6a2.1 2.1 0 0 1-2.1-2.1V7.6Z" '
      'stroke="currentColor" stroke-width="1.75" stroke-linejoin="round"/>'
      '</svg>';

  /// 展开的文件夹（开口）。
  static const String folderOpen =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M3.5 8.2V7.1A2.1 2.1 0 0 1 5.6 5h3.8l2 2.2h6.9a2.1 2.1 0 0 1 '
      '2.1 2.1v1.1" stroke="currentColor" stroke-width="1.75" '
      'stroke-linejoin="round" stroke-linecap="round"/>'
      '<path d="M3.5 9.1h17.2l-2.3 7.6a2.1 2.1 0 0 1-2 1.5H5.7a2.1 2.1 0 0 1-2-2.7'
      'l2-6.4Z" stroke="currentColor" stroke-width="1.75" '
      'stroke-linejoin="round"/></svg>';

  /// 纯音符（音频文件行）。
  static const String note =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<circle cx="8.7" cy="17.2" r="2.6" stroke="currentColor" '
      'stroke-width="1.75"/>'
      '<path d="M11.3 17.2V6.1l7.2-1.7v11.2" stroke="currentColor" '
      'stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>'
      '<circle cx="16" cy="15.6" r="2.6" stroke="currentColor" '
      'stroke-width="1.75"/></svg>';

  /// 播放（圆形 + 三角）。
  static const String play =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<circle cx="12" cy="12" r="8.4" stroke="currentColor" '
      'stroke-width="1.75"/>'
      '<path d="M10.1 8.9v6.2l5-3.1-5-3.1Z" stroke="currentColor" '
      'stroke-width="1.6" stroke-linejoin="round"/></svg>';

  // ---------------------------------------------------------------------------
  // 文件类型图标（详情页原始文件列表的灰字元信息行）
  // ---------------------------------------------------------------------------

  /// 音频文件：音符 + 文件角。
  static const String audio =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M14 3.5H7.5A2.5 2.5 0 0 0 5 6v12a2.5 2.5 0 0 0 2.5 2.5h9A2.5 2.5 0 0 0 19 18V8.5L14 3.5Z" '
      'stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/>'
      '<path d="M14 3.5v5h5" stroke="currentColor" stroke-width="1.7" '
      'stroke-linejoin="round"/>'
      '<path d="M12.4 17v-4.6l2.3-.7v4.6" stroke="currentColor" '
      'stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>'
      '<circle cx="10.6" cy="17.2" r="1.6" stroke="currentColor" '
      'stroke-width="1.6"/></svg>';

  /// 视频文件：播放三角 + 文件角。
  static const String video =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M14 3.5H7.5A2.5 2.5 0 0 0 5 6v12a2.5 2.5 0 0 0 2.5 2.5h9A2.5 2.5 0 0 0 19 18V8.5L14 3.5Z" '
      'stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/>'
      '<path d="M14 3.5v5h5" stroke="currentColor" stroke-width="1.7" '
      'stroke-linejoin="round"/>'
      '<path d="M10.4 12.2v4.2l3.6-2.1-3.6-2.1Z" stroke="currentColor" '
      'stroke-width="1.5" stroke-linejoin="round"/></svg>';

  /// 文本 / 台本文件。
  static const String text =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M14 3.5H7.5A2.5 2.5 0 0 0 5 6v12a2.5 2.5 0 0 0 2.5 2.5h9A2.5 2.5 0 0 0 19 18V8.5L14 3.5Z" '
      'stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/>'
      '<path d="M14 3.5v5h5" stroke="currentColor" stroke-width="1.7" '
      'stroke-linejoin="round"/>'
      '<path d="M8.8 12.2h6.4M8.8 15.2h4.4" stroke="currentColor" '
      'stroke-width="1.6" stroke-linecap="round"/></svg>';

  /// 图片文件。
  static const String image =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<rect x="4.5" y="5" width="15" height="14" rx="2.2" '
      'stroke="currentColor" stroke-width="1.7"/>'
      '<circle cx="9" cy="9.6" r="1.4" stroke="currentColor" '
      'stroke-width="1.5"/>'
      '<path d="M6 17l4-3.8 2.6 2.3 2.7-2.7L19 17" stroke="currentColor" '
      'stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  /// 字幕 / 歌词文件。
  static const String subtitle =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<rect x="3.5" y="5" width="17" height="14" rx="2.4" '
      'stroke="currentColor" stroke-width="1.7"/>'
      '<path d="M7.2 11h4.2M7.2 14.2h2.4" stroke="currentColor" '
      'stroke-width="1.6" stroke-linecap="round"/>'
      '<path d="M14 11h3.2M16.2 14.2h1" stroke="currentColor" '
      'stroke-width="1.6" stroke-linecap="round"/></svg>';

  /// 未知 / 其他文件。
  static const String file =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">'
      '<path d="M14 3.5H7.5A2.5 2.5 0 0 0 5 6v12a2.5 2.5 0 0 0 2.5 2.5h9A2.5 2.5 0 0 0 19 18V8.5L14 3.5Z" '
      'stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/>'
      '<path d="M14 3.5v5h5" stroke="currentColor" stroke-width="1.7" '
      'stroke-linejoin="round"/></svg>';
}

/// 渲染内联 SVG 图标；`currentColor` 会被替换成 [color]。
class AppSvgIcon extends StatelessWidget {
  const AppSvgIcon({super.key, required this.data, this.size = 22, this.color});

  final String data;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effective =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SvgPicture.string(
      data,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(effective, BlendMode.srcIn),
    );
  }
}
