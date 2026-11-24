import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';

import 'helpers/fixtures.dart';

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
      expect(
        doc.cues.first.start,
        const Duration(seconds: 4, milliseconds: 548),
      );
      expect(doc.cues.first.text, '呐，我说你啊，差不多该起床了吧');
      expect(
        doc.cues.last.start,
        const Duration(seconds: 8, milliseconds: 677),
      );
      expect(doc.isSynced, isTrue);
      expect(doc.lastEnd, const Duration(seconds: 11, milliseconds: 362));
    });

    test('解析真实 ASMR One 字幕（docs/probe_subtitle_bearer.vtt）', () {
      final doc = SubtitleDocument.parse(Fixtures.vtt());
      expect(doc.format, SubtitleFormat.vtt);
      expect(doc.cues.length, 105);
      expect(doc.isSynced, isTrue);
      expect(
        doc.cues.first.start,
        const Duration(seconds: 4, milliseconds: 548),
      );
      expect(doc.cues.first.text, '呐，我说你啊，差不多该起床了吧');
      expect(
        doc.cues.last.end,
        const Duration(minutes: 9, seconds: 25, milliseconds: 435),
      );
      // 顺序严格递增。
      for (var i = 1; i < doc.cues.length; i++) {
        expect(doc.cues[i].start >= doc.cues[i - 1].start, isTrue);
      }
      // 所有 cue 的文本都非空。
      expect(doc.cues.every((c) => c.text.isNotEmpty), isTrue);
      // 具体位置可命中。
      expect(doc.cueAt(const Duration(seconds: 5))?.text, '呐，我说你啊，差不多该起床了吧');
      expect(doc.cueAt(const Duration(seconds: 30)), isNotNull);
      expect(
        doc.cueAt(const Duration(seconds: 30, milliseconds: 1))?.text,
        isNotNull,
      );
    });

    test('解析 SRT（逗号毫秒分隔）', () {
      const raw = '''1
00:00:01,000 --> 00:00:02,500
你好

2
00:00:03,000 --> 00:00:04,000
再见
''';
      final doc = SubtitleDocument.parse(raw);
      expect(doc.format, SubtitleFormat.vtt);
      expect(doc.cues.length, 2);
      expect(doc.cues.first.start, const Duration(seconds: 1));
      expect(doc.cues.first.end, const Duration(seconds: 2, milliseconds: 500));
    });

    test('BOM / CRLF / 标签与实体清理', () {
      const raw =
          '\uFEFFWEBVTT\r\n\r\n00:00:01.000 --> 00:00:02.000\r\n<c.yellow>你好</c>\r\n&nbsp;世界 &amp; 朋友\r\n';
      final doc = SubtitleDocument.parse(raw);
      expect(doc.format, SubtitleFormat.vtt);
      expect(doc.cues.length, 1);
      expect(doc.cues.first.text, '你好\n世界 & 朋友');
    });

    test('多行 cue 文本以换行合并', () {
      const raw = '''WEBVTT

00:00:01.000 --> 00:00:02.000
第一行
第二行
''';
      final doc = SubtitleDocument.parse(raw);
      expect(doc.cues.single.text, '第一行\n第二行');
    });
  });

  group('SubtitleDocument.parse LRC', () {
    test('解析带元数据的 LRC', () {
      const raw = '''[ti:测试]
[ar:某某]
[00:01.50]第一句
[00:05.20]第二句
''';
      final doc = SubtitleDocument.parse(raw);
      expect(doc.format, SubtitleFormat.lrc);
      expect(doc.cues.length, 2);
      expect(
        doc.cues.first.start,
        const Duration(seconds: 1, milliseconds: 500),
      );
      expect(doc.cues.first.end, const Duration(seconds: 5, milliseconds: 200));
      expect(
        doc.cues.last.end,
        const Duration(seconds: 5, milliseconds: 200) +
            const Duration(seconds: 4),
      );
      expect(doc.isSynced, isTrue);
    });

    test('一行多个时间戳展开', () {
      const raw = '[00:01.00][00:05.00]合唱';
      final doc = SubtitleDocument.parse(raw);
      expect(doc.cues.length, 2);
      expect(doc.cues[0].start, const Duration(seconds: 1));
      expect(doc.cues[0].end, const Duration(seconds: 5));
      expect(doc.cues[1].start, const Duration(seconds: 5));
      expect(doc.cues[1].text, '合唱');
    });

    test('1 位 / 2 位 / 3 位毫秒小数', () {
      final one = SubtitleDocument.parseLrc('[00:01.5]a');
      final two = SubtitleDocument.parseLrc('[00:01.50]b');
      final three = SubtitleDocument.parseLrc('[00:01.500]c');
      expect(one.single.start, const Duration(seconds: 1, milliseconds: 500));
      expect(two.single.start, const Duration(seconds: 1, milliseconds: 500));
      expect(three.single.start, const Duration(seconds: 1, milliseconds: 500));
    });

    test('offset 元数据不影响解析，空文本行被忽略', () {
      const raw = '''[offset:500]
[00:01.00]
[00:02.00]有内容
''';
      final cues = SubtitleDocument.parseLrc(raw);
      expect(cues.length, 1);
      expect(cues.single.text, '有内容');
      expect(cues.single.start, const Duration(seconds: 2));
    });

    test('重复行去重', () {
      const raw = '''[00:01.00]重复
[00:01.00]重复
[00:02.00]另一句
''';
      final cues = SubtitleDocument.parseLrc(raw);
      expect(cues.length, 2);
    });

    test('真实 VTT 转 LRC 可回读（毫秒级精度损失 < 10ms）', () {
      final doc = SubtitleDocument.parse(Fixtures.vtt());
      final lrc = doc.toLrc(title: '测试标题');
      expect(lrc, contains('[ti:测试标题]'));
      expect(lrc, contains('[by:Kikoe]'));
      final reparsed = SubtitleDocument.parse(lrc);
      expect(reparsed.format, SubtitleFormat.lrc);
      expect(reparsed.cues.length, doc.cues.length);
      expect(
        reparsed.cues.first.start.inMilliseconds,
        closeTo(doc.cues.first.start.inMilliseconds, 10),
      );
      expect(reparsed.cues.first.text, doc.cues.first.text);
    });
  });

  group('纯文本与空内容', () {
    test('纯文本逐行解析且不同步', () {
      final doc = SubtitleDocument.parse('第一行\n\n第二行');
      expect(doc.format, SubtitleFormat.plain);
      expect(doc.cues.length, 2);
      expect(doc.isSynced, isFalse);
      expect(doc.cueAt(const Duration(seconds: 10)), isNotNull);
    });

    test('空内容', () {
      final doc = SubtitleDocument.parse('   \n  ');
      expect(doc.cues, isEmpty);
      expect(doc.isEmpty, isTrue);
      expect(doc.lastEnd, Duration.zero);
      expect(doc.cueAt(Duration.zero), isNull);
      expect(doc.indexAt(Duration.zero), -1);
      expect(doc.isSynced, isFalse);
    });

    test('无时间轴内容落入 plain', () {
      final doc = SubtitleDocument.parse('只是一段没有时间的台本。');
      expect(doc.format, SubtitleFormat.plain);
      expect(doc.cues.single.text, '只是一段没有时间的台本。');
    });
  });

  group('cueAt / indexAt 边界', () {
    final doc = SubtitleDocument.parse('''WEBVTT

00:00:01.000 --> 00:00:03.000
A

00:00:03.000 --> 00:00:05.000
B

00:00:06.000 --> 00:00:07.000
C
''');

    test('cueAt 命中与间隙', () {
      expect(doc.cueAt(const Duration(seconds: 2))?.text, 'A');
      expect(doc.cueAt(const Duration(seconds: 3))?.text, 'B');
      expect(doc.cueAt(const Duration(seconds: 4))?.text, 'B');
      expect(
        doc.cueAt(const Duration(seconds: 5))?.text,
        'B',
        reason: '结束时间按闭区间处理',
      );
      expect(
        doc.cueAt(const Duration(seconds: 5, milliseconds: 500)),
        isNull,
        reason: '5.5s 落在间隙中',
      );
      expect(doc.cueAt(const Duration(seconds: 9)), isNull);
      expect(doc.cueAt(Duration.zero), isNull);
      expect(doc.cueAt(const Duration(milliseconds: 1500)), isNotNull);
    });

    test('indexAt 返回最后一个已开始的 cue', () {
      expect(doc.indexAt(const Duration(seconds: 2)), 0);
      expect(doc.indexAt(const Duration(seconds: 3)), 1);
      expect(doc.indexAt(const Duration(seconds: 9)), 2);
      expect(doc.indexAt(Duration.zero), -1);
    });
  });

  test('toLrc / toVtt 往返', () {
    final doc = SubtitleDocument.parse('''WEBVTT

00:00:01.500 --> 00:00:03.000
Hello
''');
    final lrc = doc.toLrc();
    final reparsed = SubtitleDocument.parse(lrc);
    expect(reparsed.cues.length, 1);
    expect(
      reparsed.cues.first.start,
      const Duration(seconds: 1, milliseconds: 500),
    );
    expect(reparsed.cues.first.text, 'Hello');

    final vtt = doc.toVtt();
    expect(vtt.startsWith('WEBVTT'), isTrue);
    expect(vtt, contains('00:00:01.500 --> 00:00:03.000'));
    final fromVtt = SubtitleDocument.parse(vtt);
    expect(fromVtt.format, SubtitleFormat.vtt);
    expect(
      fromVtt.cues.single.start,
      const Duration(seconds: 1, milliseconds: 500),
    );
    expect(fromVtt.cues.single.text, 'Hello');
  });

  test('cue.duration 与 copyWith', () {
    const cue = SubtitleCue(
      start: Duration(seconds: 1),
      end: Duration(seconds: 3),
      text: 'x',
    );
    expect(cue.duration, const Duration(seconds: 2));
    expect(cue.contains(const Duration(seconds: 2)), isTrue);
    final copy = cue.copyWith(text: 'y');
    expect(copy.text, 'y');
    expect(copy.start, cue.start);
    const inverted = SubtitleCue(
      start: Duration(seconds: 3),
      end: Duration(seconds: 1),
      text: 'z',
    );
    expect(inverted.duration, Duration.zero);
  });

  group('SubtitleAssembler.merge（ASR 结果合并）', () {
    test('空输入', () {
      expect(SubtitleAssembler.merge(const []), isEmpty);
    });

    test('相同文本且间隙小于阈值时合并', () {
      final cues = SubtitleAssembler.merge(const [
        SubtitleCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 2),
          text: '你好',
        ),
        SubtitleCue(
          start: Duration(seconds: 3),
          end: Duration(seconds: 4),
          text: '你好',
        ),
      ]);
      expect(cues.length, 1);
      expect(cues.single.start, const Duration(seconds: 1));
      expect(cues.single.end, const Duration(seconds: 4));
    });

    test('间隙超过阈值不合并', () {
      final cues = SubtitleAssembler.merge(const [
        SubtitleCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 2),
          text: '你好',
        ),
        SubtitleCue(
          start: Duration(seconds: 6),
          end: Duration(seconds: 7),
          text: '你好',
        ),
      ]);
      expect(cues.length, 2);
    });

    test('不同文本不合并', () {
      final cues = SubtitleAssembler.merge(const [
        SubtitleCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 2),
          text: '甲',
        ),
        SubtitleCue(
          start: Duration(seconds: 2, milliseconds: 200),
          end: Duration(seconds: 3),
          text: '乙',
        ),
      ]);
      expect(cues.length, 2);
    });

    test('缺失结束时间时按下一句开始或最短时长补齐', () {
      final cues = SubtitleAssembler.merge(const [
        SubtitleCue(start: Duration(seconds: 1), end: Duration.zero, text: '甲'),
        SubtitleCue(start: Duration(seconds: 5), end: Duration.zero, text: '乙'),
      ]);
      expect(cues.length, 2);
      expect(cues[0].end, const Duration(seconds: 5));
      expect(
        cues[1].end,
        const Duration(seconds: 5) + const Duration(milliseconds: 400),
      );
    });

    test('乱序输入按开始时间排序并保证最短时长', () {
      final cues = SubtitleAssembler.merge(const [
        SubtitleCue(
          start: Duration(seconds: 5),
          end: Duration(seconds: 5, milliseconds: 100),
          text: '乙',
        ),
        SubtitleCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 1, milliseconds: 100),
          text: '甲',
        ),
      ], minDuration: const Duration(milliseconds: 400));
      expect(cues.map((c) => c.text).toList(), ['甲', '乙']);
      expect(
        cues[0].duration,
        greaterThanOrEqualTo(const Duration(milliseconds: 400)),
      );
      expect(
        cues[1].duration,
        greaterThanOrEqualTo(const Duration(milliseconds: 400)),
      );
    });
  });
}
