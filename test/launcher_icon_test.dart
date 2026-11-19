// 应用启动图标规范守卫：Material You 自适应图标（Material Symbols earbuds）。
//
// 设计约束（见 README「图标规范」与 tool/generate_icons.py）：
// - Android 使用自适应图标：纯色 background + 矢量 foreground + monochrome 层；
// - 扁平高饱和粉色纯色背景（Material Pink 300 #F06292），无渐变/阴影；白色图形为
//   Material Symbols Outlined「earbuds」顺时针旋转 45°，位于 66dp 安全区内；
// - 图形由 tool/generate_icons.py 生成，禁止手改或引入位图前景。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// 读取 PNG 的宽高（IHDR 固定位于文件头 16..23 字节）。
({int width, int height}) _pngSize(String path) {
  final bytes = File(path).readAsBytesSync();
  expect(bytes.length, greaterThan(24), reason: '$path 不是有效 PNG');
  final header = Uint8List.fromList(bytes.sublist(12, 16));
  expect(
    String.fromCharCodes(header),
    'IHDR',
    reason: '$path 不是有效 PNG（缺少 IHDR）',
  );
  final data = ByteData.sublistView(bytes, 16, 24);
  return (width: data.getUint32(0), height: data.getUint32(4));
}

/// 用 Flutter 引擎解码 PNG，返回原始 RGBA 像素（每像素 4 字节）。
Future<ByteData> _pngPixels(String path) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    File(path).readAsBytesSync(),
  );
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final codec = await descriptor.instantiateCodec();
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  );
  expect(data, isNotNull, reason: '$path 像素解码失败');
  return data!;
}

String _read(String path) => File(path).readAsStringSync();

void main() {
  const res = 'android/app/src/main/res';

  test('Android 自适应图标包含纯色背景 / 矢量前景 / monochrome 层', () {
    final xml = _read('$res/mipmap-anydpi-v26/ic_launcher.xml');
    expect(xml, contains('<adaptive-icon'));
    expect(
      xml,
      contains('<background android:drawable="@color/ic_launcher_background"'),
      reason: '背景必须引用纯色资源（禁止渐变 drawable）',
    );
    expect(
      xml,
      contains(
        '<foreground android:drawable="@drawable/ic_launcher_foreground"',
      ),
      reason: '前景应为矢量 drawable',
    );
    expect(
      xml,
      contains(
        '<monochrome android:drawable="@drawable/ic_launcher_monochrome"',
      ),
      reason: 'Android 13+ 主题图标需要 monochrome 层',
    );

    // 旧渐变背景 drawable 已删除，避免被其它入口误用。
    expect(
      File('$res/drawable/ic_launcher_background.xml').existsSync(),
      isFalse,
      reason: '不应保留渐变背景 drawable',
    );
  });

  test('背景为 Material Pink 300 高饱和粉扁平纯色（无渐变/阴影）', () {
    final colors = _read('$res/values/colors.xml');
    final match = RegExp(
      r'<color name="ic_launcher_background">([^<]+)</color>',
    ).firstMatch(colors);
    expect(match, isNotNull, reason: '缺少 ic_launcher_background 颜色资源');
    expect(
      match!.group(1)!.trim().toUpperCase(),
      '#FFF06292',
      reason: '背景色应为 Material Pink 300 #F06292（扁平纯色，无渐变/阴影）',
    );
    expect(colors.toLowerCase(), isNot(contains('gradient')));
  });

  test('前景/主题图标为 108dp 矢量图形（旋转已烘焙，无渐变）', () {
    for (final file in const [
      'ic_launcher_foreground.xml',
      'ic_launcher_monochrome.xml',
    ]) {
      final xml = _read('$res/drawable/$file');
      expect(xml, contains('android:viewportWidth="108"'));
      expect(xml, contains('android:viewportHeight="108"'));
      expect(xml, contains('<path'));
      // 高饱和粉底上的图形保持纯白（不跟随主题色）。
      expect(xml, contains('android:fillColor="#FFFFFFFF"'));
      expect(xml.toLowerCase(), isNot(contains('gradient')));
      expect(
        xml,
        isNot(contains('android:rotation=')),
        reason: '45° 旋转应在生成时烘焙进 pathData，避免运行时变换',
      );
      final pathData = RegExp(
        r'android:pathData="([^"]+)"',
      ).firstMatch(xml)?.group(1);
      expect(pathData, isNotNull);
      expect(pathData!.length, greaterThan(200), reason: '矢量路径不应为空');
      expect(pathData, contains('Q'), reason: '应保留二次贝塞尔曲线（矢量而非折线近似）');
    }
  });

  test('Android 旧版图标尺寸齐全，且不再使用位图前景', () {
    const legacy = {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };
    legacy.forEach((density, size) {
      final path = '$res/mipmap-$density/ic_launcher.png';
      expect(File(path).existsSync(), isTrue, reason: '缺少 $path');
      final dimensions = _pngSize(path);
      expect(
        (dimensions.width, dimensions.height),
        (size, size),
        reason: '$path 尺寸不符（旧版图标）',
      );
      expect(
        File('$res/mipmap-$density/ic_launcher_foreground.png').existsSync(),
        isFalse,
        reason: '自适应前景已改为矢量，不应保留位图前景',
      );
    });
  });

  test('主图 / iOS / Windows 图标已同步生成', () {
    final master = _pngSize('assets/icon/app_icon.png');
    expect((master.width, master.height), (1024, 1024));

    final ios = _pngSize(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
    );
    expect((ios.width, ios.height), (1024, 1024));

    final ico = File('windows/runner/resources/app_icon.ico');
    expect(ico.existsSync(), isTrue);
    expect(ico.lengthSync(), greaterThan(1024));
  });

  test('生成的主图为高饱和粉背景 + 白色图形（栅格像素同源）', () async {
    const masterPath = 'assets/icon/app_icon.png';
    final size = _pngSize(masterPath);
    expect((size.width, size.height), (1024, 1024));
    final pixels = await _pngPixels(masterPath);
    int rgbaAt(int x, int y) => pixels.getUint32((y * size.width + x) * 4);
    // 顶部中间位于图形之外：背景为 Material Pink 300 #F06292。
    expect(
      rgbaAt(size.width ~/ 2, 120),
      0xF06292FF,
      reason: '主图背景应为 Material Pink 300 #F06292',
    );
    // 图形保持纯白 #FFFFFF。
    var whitePixels = 0;
    for (var offset = 0; offset < pixels.lengthInBytes; offset += 4) {
      if (pixels.getUint32(offset) == 0xFFFFFFFF) whitePixels++;
    }
    expect(whitePixels, greaterThan(10000), reason: '主图图形应为纯白色');

    // iOS 1024 同源大图背景同样为高饱和粉。
    const iosPath =
        'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png';
    final iosPixels = await _pngPixels(iosPath);
    expect(
      iosPixels.getUint32((120 * 1024 + 120) * 4),
      0xF06292FF,
      reason: 'iOS 大图应与主图同源（高饱和粉背景）',
    );
  });

  test('Android 12+ 启动画面底色与默认淡粉主题一致', () {
    final colors = _read('$res/values/colors.xml');
    final match = RegExp(
      r'<color name="brand_splash">([^<]+)</color>',
    ).firstMatch(colors);
    expect(match, isNotNull, reason: '缺少 brand_splash 颜色资源');
    expect(
      match!.group(1)!.trim().toUpperCase(),
      '#FFF8BBD0',
      reason: '启动画面应使用默认主题色淡粉 #F8BBD0',
    );
  });
}
