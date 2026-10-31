import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';

void main() {
  group('SubtitleDocument.parse VTT', () {
    test('解析基础 WebVTT', () {
      const raw = '''WEBVTT

1
00:00:04.548 --> 00:00:08.677
呐，我说你啊，差不多该起床了吧

2
00:00:08.677 --> 00:00:11.362
你以为现在几点了？
''';
      final doc = SubtitleDocument.parse(raw);
      expect(doc.format, SubtitleFormat.vtt);
      expect(doc.cues.length, 2);
      expect(doc.cues.first.start, const Duration(seconds: 4, milliseconds: 548));
      expect(doc.cues.first.text, '呐，我说你啊，差不多该起床了吧');
      expect(doc.isSynced, isTrue);
    });

    test('解析 LRC', () {
      const raw = '''[ti:测试]
[00:01.50]第一句
[00:05.20]第二句
''';
      final doc = SubtitleDocument.parse(raw);
      expect(doc.format, SubtitleFormat.lrc);
      expect(doc.cues.length, 2);
      expect(doc.cues.first.start, const Duration(seconds: 1, milliseconds: 500));
      expect(doc.cues.first.end, const Duration(seconds: 5, milliseconds: 200));
    });
  });

  test('cueAt 二分查找', () {
    final doc = SubtitleDocument.parse('''WEBVTT

00:00:01.000 --> 00:00:03.000
A

00:00:03.000 --> 00:00:05.000
B
''');
    expect(doc.cueAt(const Duration(seconds: 2))?.text, 'A');
    expect(doc.cueAt(const Duration(seconds: 4))?.text, 'B');
    expect(doc.cueAt(const Duration(seconds: 9)), isNull);
  });

  test('toLrc / toVtt 往返', () {
    final doc = SubtitleDocument.parse('''WEBVTT

00:00:01.500 --> 00:00:03.000
Hello
''');
    final lrc = doc.toLrc();
    final reparsed = SubtitleDocument.parse(lrc);
    expect(reparsed.cues.length, 1);
    expect(reparsed.cues.first.start, const Duration(seconds: 1, milliseconds: 500));
    expect(reparsed.cues.first.text, 'Hello');
  });
}
