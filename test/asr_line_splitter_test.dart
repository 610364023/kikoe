import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/services/asr/asr_line_splitter.dart';

/// 加权视觉长度（直接使用契约 API）。
double units(String text) => AsrLineSplitter.unitsOf(text);

/// 去掉所有空白，用于校验文本完整性。
String squeeze(String text) => text.replaceAll(RegExp(r'\s+'), '');

/// 统计子串出现次数。
int occurrences(String text, String pattern) => pattern.allMatches(text).length;

/// 构造按固定字符数分块的词级时间戳句子。
AsrTimedSentence chunkedSentence(
  String text, {
  int chunkSize = 2,
  int beginMs = 0,
  int stepMs = 200,
  int durationMs = 180,
}) {
  final runes = text.runes.toList(growable: false);
  final words = <AsrTimedWord>[];
  var time = beginMs;
  for (var i = 0; i < runes.length; i += chunkSize) {
    var end = i + chunkSize;
    if (end > runes.length) end = runes.length;
    words.add(
      AsrTimedWord(
        text: String.fromCharCodes(runes.sublist(i, end)),
        beginMs: time,
        endMs: time + durationMs,
      ),
    );
    time += stepMs;
  }
  return AsrTimedSentence(
    text: text,
    beginMs: beginMs,
    endMs: words.isEmpty ? beginMs : words.last.endMs,
    words: words,
  );
}

/// 构造逐字符词级时间戳（标点也作为独立 word，模拟 ASR 的返回）。
AsrTimedSentence glyphSentence(
  String text, {
  int beginMs = 0,
  int stepMs = 120,
  int durationMs = 110,
}) {
  final words = <AsrTimedWord>[];
  var time = beginMs;
  for (final rune in text.runes) {
    words.add(
      AsrTimedWord(
        text: String.fromCharCode(rune),
        beginMs: time,
        endMs: time + durationMs,
      ),
    );
    time += stepMs;
  }
  return AsrTimedSentence(
    text: text,
    beginMs: beginMs,
    endMs: words.isEmpty ? beginMs : words.last.endMs,
    words: words,
  );
}

/// 断言 cue 列表的时间约束：文本非空且无首尾空白、end > start、起点非负、
/// 相邻不重叠（时间单调）。
void expectWellFormed(List<SubtitleCue> cues) {
  for (var i = 0; i < cues.length; i++) {
    final cue = cues[i];
    expect(cue.text, isNotEmpty, reason: 'cue $i 文本为空');
    expect(cue.text.trim(), cue.text, reason: 'cue $i 首尾还有空白');
    expect(
      cue.end.inMilliseconds > cue.start.inMilliseconds,
      isTrue,
      reason: 'cue $i end 不大于 start：$cue',
    );
    expect(cue.start.inMilliseconds >= 0, isTrue, reason: 'cue $i 起点为负：$cue');
    if (i > 0) {
      expect(
        cue.start.inMilliseconds >= cues[i - 1].end.inMilliseconds,
        isTrue,
        reason: 'cue $i 与上一条重叠：${cue.text}',
      );
    }
  }
}

void main() {
  group('AsrLineSplitter.split + 字级时间戳', () {
    test('40+ 字无内部标点的中文长句拆成多行，行单位不超、时间单调、文本完整', () {
      const text = '夜深人静的时候我一个人走在这条漫长又安静的路上想着那些已经远去的日子和再也回不去的人';
      final sentence = chunkedSentence(text);
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[sentence]);
      expect(cues.length, 2);
      expect(cues.map((c) => c.text).join(), text);
      expectWellFormed(cues);
      for (final cue in cues) {
        expect(units(cue.text), lessThanOrEqualTo(24 + 1e-9), reason: cue.text);
      }
      // 2 字词 = 2 单位：正好 12 个词（24 单位）后断行。
      expect(cues.first.start, Duration.zero);
      expect(cues.first.end, Duration(milliseconds: 11 * 200 + 180));
      expect(cues.last.start, Duration(milliseconds: 12 * 200));
      expect(cues.last.end, Duration(milliseconds: sentence.words.last.endMs));
    });

    test('带句末强标点的中文在标点后断行，软断阈值生效', () {
      const text = '第一句话已经足够长了。第二句话也足够长了。第三句话短。';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        glyphSentence(text),
      ], options: const AsrSplitOptions(maxLineUnits: 20));
      expect(cues.map((c) => c.text).toList(), <String>[
        '第一句话已经足够长了。',
        '第二句话也足够长了。',
        '第三句话短。',
      ]);
      expectWellFormed(cues);
      for (final cue in cues) {
        expect(cue.text.endsWith('。'), isTrue);
        expect(units(cue.text), lessThanOrEqualTo(20 + 1e-9));
      }
    });

    test('放大 maxLineUnits 后同一文本不再在句末标点处提前断行', () {
      const text = '第一句话已经足够长了。第二句话也足够长了。第三句话短。';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        glyphSentence(text),
      ], options: const AsrSplitOptions(maxLineUnits: 40));
      // 阈值 = 40 * 0.5 = 20：第一句（11 单位）不断，二三句合计 22 单位后断。
      expect(cues.length, 2);
      expect(cues.first.text, '第一句话已经足够长了。第二句话也足够长了。');
      expect(cues.last.text, '第三句话短。');
    });

    test('弱标点只在硬上限处作为回退断点，不会提前换行', () {
      const text = '第一个，第二个，第三个，第四个，第五个，第六个，第七个。';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        glyphSentence(text),
      ]);
      expect(cues.length, 2);
      expect(cues.first.text, '第一个，第二个，第三个，第四个，第五个，第六个，');
      expect(units(cues.first.text), closeTo(24, 1e-9));
      expect(cues.last.text, '第七个。');
      expect(cues.map((c) => c.text).join(), text);
      expectWellFormed(cues);
    });

    test('「」收尾符号跟随强标点断行，标点不单独成行', () {
      const text = '「今日はとても良い天気ですね。」と彼は言いました。';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        glyphSentence(text),
      ], options: const AsrSplitOptions(maxLineUnits: 20));
      expect(cues.length, 2);
      expect(cues.first.text, '「今日はとても良い天気ですね。」');
      expect(cues.last.text, 'と彼は言いました。');
      expectWellFormed(cues);
    });

    test('词间 800ms 静音间隔即使行很短也在间隔处断行', () {
      const sentence = AsrTimedSentence(
        text: '你好世界',
        beginMs: 0,
        endMs: 1400,
        words: <AsrTimedWord>[
          AsrTimedWord(text: '你好', beginMs: 0, endMs: 300),
          AsrTimedWord(text: '世界', beginMs: 1100, endMs: 1400),
        ],
      );
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[sentence]);
      expect(cues.length, 2);
      expect(cues.first.text, '你好');
      expect(cues.first.start, Duration.zero);
      expect(cues.first.end, const Duration(milliseconds: 300));
      expect(cues.last.text, '世界');
      expect(cues.last.start, const Duration(milliseconds: 1100));
      expect(cues.last.end, const Duration(milliseconds: 1400));
    });

    test('每行起止时间等于该行首尾词的起止时间', () {
      const text = '夜深人静的时候我一个人走在这条漫长又安静的路上想着那些已经远去的日子和再也回不去的人';
      final sentence = chunkedSentence(
        text,
        chunkSize: 4,
        stepMs: 300,
        durationMs: 250,
      );
      final words = sentence.words;
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[sentence]);
      expect(cues.length, 2);
      expect(cues.first.start.inMilliseconds, words.first.beginMs);
      expect(cues.first.end.inMilliseconds, words[5].endMs);
      expect(cues.last.start.inMilliseconds, words[6].beginMs);
      expect(cues.last.end.inMilliseconds, words.last.endMs);
      expect(cues.first.text, text.substring(0, 24));
      expect(cues.last.text, text.substring(24));
    });

    test('百炼风格：标点只在 sentence.text、不在 words 里也附着到前一词', () {
      // 真实 API 的 words 往往不含标点，标点只出现在句子的 text 中。
      const text = 'あ、そうですね。じゃあ、行きましょう。はい、わかりました。';
      const wordTexts = <String>[
        'あ',
        'そう',
        'です',
        'ね',
        'じゃあ',
        '行き',
        'ましょう',
        'はい',
        'わかりました',
      ];
      final words = <AsrTimedWord>[];
      for (var i = 0; i < wordTexts.length; i++) {
        words.add(
          AsrTimedWord(
            text: wordTexts[i],
            beginMs: i * 400,
            endMs: i * 400 + 300,
          ),
        );
      }
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        AsrTimedSentence(
          text: text,
          beginMs: 0,
          endMs: words.last.endMs,
          words: words,
        ),
      ]);
      expect(cues.map((c) => c.text).toList(), <String>[
        'あ、そうですね。じゃあ、行きましょう。',
        'はい、わかりました。',
      ]);
      expectWellFormed(cues);
      // 标点一个都不能丢，且全部附着在前一个词上。
      expect(cues.map((c) => c.text).join(), text);
      expect(cues.first.start, Duration.zero);
      expect(cues.first.end, Duration(milliseconds: words[6].endMs));
      expect(cues.last.start, Duration(milliseconds: words[7].beginMs));
    });
  });

  group('AsrLineSplitter.split + 无 words（原子插值）', () {
    test('英文长句按单词边界拆行，行单位不超', () {
      const text =
          'hello world this is a long english sentence that should be split into multiple subtitle lines because it is definitely too long to fit in one single line';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        const AsrTimedSentence(text: text, beginMs: 0, endMs: 20000),
      ]);
      expect(cues.length, greaterThan(1));
      expectWellFormed(cues);
      for (final cue in cues) {
        expect(units(cue.text), lessThanOrEqualTo(24 + 1e-9), reason: cue.text);
        expect(cue.text.startsWith(' '), isFalse);
        expect(cue.text.endsWith(' '), isFalse);
        expect(cue.text.contains('  '), isFalse);
      }
      // 断点只落在单词边界：按空格重新切分后与原文单词序列一致。
      expect(cues.map((c) => c.text).join(' ').split(' '), text.split(' '));
    });

    test('日文长句按原子拆分，标点保留且不单独成行', () {
      const text =
          'これはとても長い日本語の文章ですので、いくつかの行に分ける必要があります。「引用」も含まれています。したがって、句読点の位置で丁寧に分割してください。';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        const AsrTimedSentence(text: text, beginMs: 0, endMs: 24000),
      ]);
      expect(cues.length, greaterThan(2));
      expectWellFormed(cues);
      final joined = cues.map((c) => c.text).join();
      expect(squeeze(joined), squeeze(text));
      // 标点一个都不能少。
      for (final punct in <String>['、', '。', '「', '」']) {
        expect(occurrences(joined, punct), occurrences(text, punct));
      }
      // 每行都必须含有假名 / 汉字，不允许纯标点成行。
      final letters = RegExp(r'[ぁ-んァ-ヶ一-龠]');
      for (final cue in cues) {
        expect(
          letters.hasMatch(cue.text),
          isTrue,
          reason: '标点单独成行：${cue.text}',
        );
        expect(units(cue.text), lessThanOrEqualTo(24 + 1e-9));
      }
    });

    test('maxLineDurationMs 超长时即使没有标点也拆行', () {
      const text = '这是一句非常非常长的歌词需要在播放时被自动拆分才可以正常显示';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        const AsrTimedSentence(text: text, beginMs: 0, endMs: 30000),
      ], options: const AsrSplitOptions(maxLineUnits: 999));
      expect(cues.length, 3);
      expectWellFormed(cues);
      expect(squeeze(cues.map((c) => c.text).join()), text);
      for (final cue in cues) {
        expect(cue.duration.inMilliseconds, lessThanOrEqualTo(10000));
      }
      expect(cues.first.start, Duration.zero);
      expect(cues.last.end, const Duration(milliseconds: 30000));
    });

    test('没有可断点的单个超长原子独占一行（不会死循环）', () {
      const text = 'supercalifragilisticexpialidocious';
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        const AsrTimedSentence(text: text, beginMs: 0, endMs: 4000),
      ], options: const AsrSplitOptions(maxLineUnits: 4));
      expect(cues.length, 1);
      expect(cues.single.text, text);
      expect(units(cues.single.text), greaterThan(4));
    });
  });

  group('splitCues', () {
    test('30 秒长 cue 拆成多行且时间递增、文本不丢', () {
      const text = '这是一句特别特别长的歌词它必须在播放的时候被拆成好几行才能看得清楚对不对';
      final cues = AsrLineSplitter.splitCues(<SubtitleCue>[
        const SubtitleCue(
          start: Duration.zero,
          end: Duration(seconds: 30),
          text: text,
        ),
      ]);
      expect(cues.length, 3);
      expectWellFormed(cues);
      expect(cues.map((c) => c.text).join(), text);
      expect(cues.first.start, Duration.zero);
      expect(cues.last.end, const Duration(seconds: 30));
      for (var i = 1; i < cues.length; i++) {
        expect(
          cues[i].start.inMilliseconds > cues[i - 1].start.inMilliseconds,
          isTrue,
        );
      }
    });
  });

  group('时间规范化', () {
    test('负数 / end<=begin / 重叠输入被规范化为单调不重叠', () {
      final cues = AsrLineSplitter.split(<AsrTimedSentence>[
        const AsrTimedSentence(text: '第一句', beginMs: 0, endMs: 500),
        const AsrTimedSentence(text: '第二句', beginMs: 200, endMs: 800),
        const AsrTimedSentence(text: '第三句', beginMs: -300, endMs: -200),
        const AsrTimedSentence(text: '第四句', beginMs: 1000, endMs: 1000),
      ]);
      expectWellFormed(cues);
      expect(cues.map((c) => c.text).join(), '第一句第二句第三句第四句');
      expect(cues.every((c) => c.start >= Duration.zero), isTrue);
      expect(cues.length, 4);
    });
  });

  group('空输入', () {
    test('空句子列表 / 全空白句子返回空列表', () {
      expect(AsrLineSplitter.split(const <AsrTimedSentence>[]), isEmpty);
      expect(
        AsrLineSplitter.split(const <AsrTimedSentence>[
          AsrTimedSentence(text: '   ', beginMs: 0, endMs: 1000),
          AsrTimedSentence(text: '', beginMs: 0, endMs: 1000),
          AsrTimedSentence(text: '\n\t', beginMs: 0, endMs: 1000),
        ]),
        isEmpty,
      );
      expect(AsrLineSplitter.splitCues(const <SubtitleCue>[]), isEmpty);
    });
  });

  group('稳定性（幂等）', () {
    test('split → splitCues 行数与文本基本不变，仍在 maxLineUnits 内', () {
      const text = '夜深人静的时候我一个人走在这条漫长又安静的路上想着那些已经远去的日子和再也回不去的人';
      final first = AsrLineSplitter.split(<AsrTimedSentence>[
        chunkedSentence(text),
      ]);
      expect(first.length, 2);
      final second = AsrLineSplitter.splitCues(first);
      expect(second.length, first.length);
      expect(
        second.map((c) => c.text).toList(),
        first.map((c) => c.text).toList(),
      );
      expectWellFormed(second);
      for (final cue in second) {
        expect(units(cue.text), lessThanOrEqualTo(24 + 1e-9));
      }
      final third = AsrLineSplitter.splitCues(second);
      expect(third.length, second.length);
      expect(
        third.map((c) => c.text).toList(),
        second.map((c) => c.text).toList(),
      );
    });
  });

  group('性能冒烟', () {
    test('约 2.4 万词 / 2000 句一次拆完，结果完整且单调', () {
      final sentences = <AsrTimedSentence>[];
      var time = 0;
      for (var s = 0; s < 2000; s++) {
        final words = <AsrTimedWord>[];
        for (var i = 0; i < 12; i++) {
          words.add(AsrTimedWord(text: '测试', beginMs: time, endMs: time + 180));
          time += 200;
        }
        sentences.add(
          AsrTimedSentence(
            text: '测试' * 12,
            beginMs: words.first.beginMs,
            endMs: words.last.endMs,
            words: words,
          ),
        );
      }
      final cues = AsrLineSplitter.split(sentences);
      // 每句 24 单位，正好一行。
      expect(cues.length, sentences.length);
      expectWellFormed(cues);
      expect(cues.last.end.inMilliseconds, sentences.last.words.last.endMs);
    });
  });

  group('unitsOf', () {
    test('加权视觉长度', () {
      expect(units(''), 0);
      expect(units('你好'), closeTo(2, 1e-9));
      expect(units('日本語'), closeTo(3, 1e-9));
      expect(units('abc'), closeTo(1.5, 1e-9));
      expect(units('hello'), closeTo(2.5, 1e-9));
      expect(units('a b'), closeTo(1.25, 1e-9)); // 0.5 + 0.25 + 0.5
      expect(units('  '), closeTo(0.5, 1e-9));
      expect(units('，'), closeTo(1, 1e-9)); // 全角标点按宽字符 1
      expect(units(','), closeTo(0.5, 1e-9)); // ASCII 标点 0.5
      expect(units('こんにちは'), closeTo(5, 1e-9));
    });
  });

  group('AsrSplitOptions', () {
    test('默认值与 copyWith 只替换指定字段', () {
      const base = AsrSplitOptions();
      expect(base.maxLineUnits, 24);
      expect(base.maxLineDurationMs, 10000);
      expect(base.gapSplitMs, 600);
      expect(base.minLineUnits, 2);
      expect(base.minCueDurationMs, 300);
      expect(base.softBreakRatio, 0.5);
      final copy = base.copyWith(maxLineUnits: 10, softBreakRatio: 0.8);
      expect(copy.maxLineUnits, 10);
      expect(copy.softBreakRatio, 0.8);
      expect(copy.maxLineDurationMs, base.maxLineDurationMs);
      expect(copy.gapSplitMs, base.gapSplitMs);
      expect(copy.minLineUnits, base.minLineUnits);
      expect(copy.minCueDurationMs, base.minCueDurationMs);
    });
  });
}
