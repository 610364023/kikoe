import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_image.dart';

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFFFFCCDD),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  codec.dispose();
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('无法识别的字节抛 FormatException', () async {
    await expectLater(
      TranslationImage.prepare(Uint8List.fromList(<int>[1, 2, 3, 4, 5])),
      throwsA(isA<FormatException>()),
    );
  });

  test('空字节抛 FormatException', () async {
    await expectLater(
      TranslationImage.prepare(Uint8List(0)),
      throwsA(isA<FormatException>()),
    );
  });

  testWidgets('小图保持原始字节与 MIME', (tester) async {
    final bytes = await tester.runAsync(() => _png(320, 200));
    final image = await tester.runAsync(() => TranslationImage.prepare(bytes!));
    expect(image!.mimeType, 'image/png');
    expect(image.bytes, bytes);
  });

  testWidgets('超大图按最长边缩小到 1600 并重新编码为 PNG', (tester) async {
    final bytes = await tester.runAsync(() => _png(2400, 1200));
    final image = await tester.runAsync(() => TranslationImage.prepare(bytes!));
    expect(image!.mimeType, 'image/png');
    expect(image.bytes, isNot(equals(bytes)));
    final decoded = await tester.runAsync(() => _decode(image.bytes));
    expect(decoded!.width, 1600);
    expect(decoded.height, 800);
    decoded.dispose();
  });

  testWidgets('自定义 maxEdge 生效', (tester) async {
    final bytes = await tester.runAsync(() => _png(1000, 1000));
    final image = await tester.runAsync(
      () => TranslationImage.prepare(bytes!, maxEdge: 512),
    );
    final decoded = await tester.runAsync(() => _decode(image!.bytes));
    expect(decoded!.width, 512);
    expect(decoded.height, 512);
    decoded.dispose();
  });
}
