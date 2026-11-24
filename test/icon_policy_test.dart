// 设计规范守卫：全部 UI 图标只使用 Google 官方 Material Icons（Flutter 内置
// `Icons`，由 `uses-material-design: true` 提供字体），不允许自绘 / 内联 SVG /
// Cupertino / 自定义图标字体或图片资源图标。
//
// 该测试直接扫描源码，防止后续新增非 Material 图标来源。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lib 中不包含非 Material Icons 的图标来源', () {
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue, reason: '需在项目根目录运行测试');

    /// 禁止出现的图标来源标记（命中即视为违反设计规范）。
    const forbidden = <String>[
      'flutter_svg',
      'SvgPicture',
      'AppSvg',
      'AppSvgIcon',
      'CupertinoIcons',
      "fontFamily: 'MaterialIcons'",
      'Image.asset',
      'AssetImage',
    ];

    final violations = <String>[];
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final marker in forbidden) {
        if (source.contains(marker)) {
          violations.add('${entity.path}: $marker');
        }
      }
    }
    expect(
      violations,
      isEmpty,
      reason:
          '设计规范要求全部 UI 图标使用 Google Material Icons：\n'
          '${violations.join('\n')}',
    );
  });

  test('pubspec 不依赖非 Material 图标字体/矢量图包', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final dependency in const <String>[
      'flutter_svg',
      'cupertino_icons',
      'font_awesome_flutter',
      'flutter_icons',
    ]) {
      expect(
        pubspec.contains(RegExp('^\\s*$dependency:', multiLine: true)),
        isFalse,
        reason: 'pubspec.yaml 不应依赖 $dependency（只允许 Google Material Icons）',
      );
    }
    // Material Icons 字体必须随包启用。
    expect(pubspec.contains('uses-material-design: true'), isTrue);
  });
}
