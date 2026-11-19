/// ASR 长句自动拆分器：把句级识别结果按字级时间戳、标点与静音间隔拆成
/// 适合作为歌词 / 字幕展示的单行 cue。
///
/// 处理流程：
/// 1. `sentences[].words` 可用时，按顺序把每个词对齐到 `sentences[].text`，
///    词之间的标点 / 空白附着到前一个词的文本（时间不变）；
/// 2. 没有可用字级时间戳（或 words 与文本完全对不上）时，把文本切成"原子"：
///    CJK / 其它非 ASCII 字符逐字符成原子，ASCII 连续字母数字为一段，
///    空白与标点附着到前一个原子，时间按累计视觉单位线性插值；
/// 3. 按"句末强标点 > 词间静音 > 按长度硬断"的优先级贪心断行，
///    只有达到软断阈值后才在强标点 / 静音处断行；弱标点（逗号、顿号）
///    永不作断点，单行通常不超过 [AsrSplitOptions.maxLineUnits]（合并短行时最多放宽到 1.15 倍）；
/// 4. 合并过短行，并去掉每行末尾的句号 / 逗号 / 顿号，避免歌词出现
///    "嗯。" 这类短行和行末标点；
/// 5. 全局规范化时间：起点非负、终点大于起点、按文本顺序单调不重叠。
library;

import '../../core/utils/subtitle_parser.dart';

/// 一个带时间戳的字 / 词（毫秒）。
class AsrTimedWord {
  const AsrTimedWord({
    required this.text,
    required this.beginMs,
    required this.endMs,
  });

  /// 字 / 词文本（可能带标点）。
  final String text;

  /// 起始时间（毫秒）。
  final int beginMs;

  /// 结束时间（毫秒）。
  final int endMs;

  @override
  String toString() => 'AsrTimedWord($beginMs-$endMs: $text)';
}

/// 一句 ASR 识别结果（句级时间 + 可选字级时间戳）。
class AsrTimedSentence {
  const AsrTimedSentence({
    required this.text,
    required this.beginMs,
    required this.endMs,
    this.words = const <AsrTimedWord>[],
  });

  /// 句子文本（带标点）。
  final String text;

  /// 句子起始时间（毫秒）。
  final int beginMs;

  /// 句子结束时间（毫秒）。
  final int endMs;

  /// 字 / 词级时间戳；为空时按字符权重在句级区间内插值。
  final List<AsrTimedWord> words;

  @override
  String toString() => 'AsrTimedSentence($beginMs-$endMs: $text)';
}

/// 长句拆分参数。
class AsrSplitOptions {
  const AsrSplitOptions({
    this.maxLineUnits = 48,
    this.maxLineDurationMs = 10000,
    this.gapSplitMs = 600,
    this.minLineUnits = 8,
    this.minCueDurationMs = 300,
    this.softBreakRatio = 0.5,
  });

  /// 单行最大"视觉长度"（加权单位），见 [AsrLineSplitter.unitsOf]。
  ///
  /// 默认 48：ASMR 台词常为长句，过小的上限会把一句话切成很多短行。
  final int maxLineUnits;

  /// 单行最大时长（毫秒），超长即使没有标点也拆行。
  final int maxLineDurationMs;

  /// 词间静音间隔达到该值（毫秒）优先作为断点。
  final int gapSplitMs;

  /// 一行至少多少单位才考虑断行（避免"嗯。"独占一行 / 过短句）。
  final int minLineUnits;

  /// 每条 cue 的最小时长（毫秒）。
  final int minCueDurationMs;

  /// 句末强标点触发提前换行的比例阈值：行单位 >=
  /// `maxLineUnits * softBreakRatio` 时，遇到句末强标点立即断行。
  final double softBreakRatio;

  AsrSplitOptions copyWith({
    int? maxLineUnits,
    int? maxLineDurationMs,
    int? gapSplitMs,
    int? minLineUnits,
    int? minCueDurationMs,
    double? softBreakRatio,
  }) => AsrSplitOptions(
    maxLineUnits: maxLineUnits ?? this.maxLineUnits,
    maxLineDurationMs: maxLineDurationMs ?? this.maxLineDurationMs,
    gapSplitMs: gapSplitMs ?? this.gapSplitMs,
    minLineUnits: minLineUnits ?? this.minLineUnits,
    minCueDurationMs: minCueDurationMs ?? this.minCueDurationMs,
    softBreakRatio: softBreakRatio ?? this.softBreakRatio,
  );

  @override
  String toString() =>
      'AsrSplitOptions(maxLineUnits: $maxLineUnits, '
      'maxLineDurationMs: $maxLineDurationMs, gapSplitMs: $gapSplitMs, '
      'minLineUnits: $minLineUnits, minCueDurationMs: $minCueDurationMs, '
      'softBreakRatio: $softBreakRatio)';
}

/// 纯 Dart 长句自动拆分器（无 IO、无 Flutter 依赖，便于单测）。
class AsrLineSplitter {
  AsrLineSplitter._();

  /// 时间戳非法时补的默认时长（毫秒）。
  static const int _fallbackDurationMs = 400;

  /// 词对齐时允许向前搜索的最大字符数（避免单次匹配扫过整段文本退化为 O(n²)）。
  static const int _alignLookahead = 64;

  /// 句末强标点（"嗯。"这类话轮结束符）。
  static const Set<String> _strongEndChars = <String>{
    '。',
    '！',
    '？',
    '!',
    '?',
    '…',
    '‥',
  };

  /// 收尾符号：紧跟在强标点之后时仍视为句末（例如 "。」"）。
  static const Set<String> _closingChars = <String>{
    '」',
    '』',
    '）',
    ')',
    '］',
    ']',
    '｝',
    '}',
    '】',
    '》',
    '〉',
    '”',
    '’',
    '"',
    "'",
    '〙',
    '〛',
    '〗',
    '〞',
    '〟',
    '｣',
    '｠',
  };

  // ---------------------------------------------------------------------------
  // 对外 API
  // ---------------------------------------------------------------------------

  /// 把 ASR 句子拆成字幕行。
  ///
  /// 保持文本内容：除每行末尾被去掉的句号 / 逗号 / 顿号外，所有输出 cue
  /// 的文本按顺序拼接覆盖输入文本的每个非空白字符（空格分布允许差异，
  /// 跨句合并时内部标点保留）。
  /// 输出时间单调不重叠：每条 `end > start`，且 `cues[i].end <= cues[i + 1].start`。
  static List<SubtitleCue> split(
    List<AsrTimedSentence> sentences, {
    AsrSplitOptions options = const AsrSplitOptions(),
  }) {
    if (sentences.isEmpty) return const <SubtitleCue>[];
    final allLines = <_Line>[];
    for (final sentence in sentences) {
      final text = _normalizeText(sentence.text);
      if (text.trim().isEmpty) continue;
      final tokens = _buildTokens(sentence, text);
      if (tokens.isEmpty) continue;
      allLines.addAll(_splitTokens(tokens, options));
    }
    // 跨句合并：ASR 常把一句话拆成多个短 sentence（如「嗯。」/「好的。」），
    // 单句内部拆分后再做一次全局短行合并，尽量形成更长的歌词行。
    final mergedLines = _mergeShortLines(allLines, options);
    final rawCues = <_RawCue>[];
    for (final line in mergedLines) {
      final text = trimLineEndPunctuation(line.text);
      if (text.isEmpty) continue;
      rawCues.add(_RawCue(text: text, startMs: line.beginMs, endMs: line.endMs));
    }
    return _normalizeCues(rawCues, options);
  }

  /// 已有字幕行（无字级时间戳）再拆分。
  ///
  /// 把每个 cue 当作一个没有 `words` 的句子，时间按字符权重在
  /// `[cue.start, cue.end]` 内线性插值。
  static List<SubtitleCue> splitCues(
    List<SubtitleCue> cues, {
    AsrSplitOptions options = const AsrSplitOptions(),
  }) {
    if (cues.isEmpty) return const <SubtitleCue>[];
    final sentences = <AsrTimedSentence>[];
    for (final cue in cues) {
      sentences.add(
        AsrTimedSentence(
          text: cue.text,
          beginMs: cue.start.inMilliseconds,
          endMs: cue.end.inMilliseconds,
        ),
      );
    }
    return split(sentences, options: options);
  }

  /// 行末需要去掉的标点：句号 / 逗号 / 顿号（含 ASCII 逗号、句点）。
  ///
  /// 用户要求歌词每行末尾不显示这些标点；行内标点保持不变。
  static const Set<String> lineEndTrimPunctuation = <String>{
    '。',
    '，',
    '、',
    ',',
    '.',
  };

  /// 去掉行末空白与句号 / 逗号 / 顿号（可能连续多个）。
  static String trimLineEndPunctuation(String text) {
    var value = text.trimRight();
    while (value.isNotEmpty &&
        lineEndTrimPunctuation.contains(
          value.substring(value.length - 1),
        )) {
      value = value.substring(0, value.length - 1).trimRight();
    }
    return value;
  }

  /// 文本的加权视觉长度。
  ///
  /// 权重约定（可按需微调，但保持加性，便于按比例插值 / 累加比较）：
  /// - 空白（含全角空格、换行）0.25；
  /// - CJK / 假名 / 韩文 / 全角字符 / emoji 等宽字符 1.0；
  /// - ASCII 字母、数字、ASCII 标点及其它窄字符 0.5。
  static double unitsOf(String text) {
    if (text.isEmpty) return 0;
    var total = 0.0;
    for (final rune in text.runes) {
      total += _unitOfRune(rune);
    }
    return total;
  }

  // ---------------------------------------------------------------------------
  // token 构造
  // ---------------------------------------------------------------------------

  /// 按字级时间戳优先构造 token；words 完全对不上时退回原子切分。
  static List<_Token> _buildTokens(AsrTimedSentence sentence, String text) {
    final fromWords = _tokensFromWords(sentence.words, text);
    if (fromWords != null) return fromWords;
    return _tokensFromAtoms(text, sentence.beginMs, sentence.endMs);
  }

  /// 用 words 对齐 [text]；返回 null 表示 words 完全不可用（交给原子路径）。
  ///
  /// 标点 / 空白（原文中两个词之间的部分）附着到前一个词的文本上，
  /// 保持该词自己的时间戳不变；找不到的 word 按契约追加到当前行尾。
  static List<_Token>? _tokensFromWords(List<AsrTimedWord> words, String text) {
    if (words.isEmpty) return null;
    final tokens = <_Token>[];
    final pending = StringBuffer();
    var position = 0;
    var matched = 0;
    for (final word in words) {
      final wordText = _normalizeText(word.text);
      if (wordText.trim().isEmpty) continue;
      final index = _indexOfBounded(
        text,
        wordText,
        position,
        wordText.length + _alignLookahead,
      );
      if (index < 0) {
        // 对不上：把该词追加到当前行尾（不消耗原文，原文后续会作为间隔字符
        // 附着到相邻 token，保证文本不丢）。先攒在 buffer 里避免反复拼长串。
        pending.write(wordText);
        continue;
      }
      matched++;
      final gap = text.substring(position, index);
      if (tokens.isEmpty) {
        final prefix = pending.isEmpty ? '' : pending.toString();
        tokens.add(_Token('$prefix$gap$wordText', word.beginMs, word.endMs));
      } else {
        if (pending.isNotEmpty) {
          tokens.last.text += pending.toString();
        }
        tokens.last.text += gap;
        tokens.add(_Token(wordText, word.beginMs, word.endMs));
      }
      pending.clear();
      position = index + wordText.length;
    }
    if (matched == 0) return null;
    if (pending.isNotEmpty) tokens.last.text += pending.toString();
    if (position < text.length) {
      final rest = text.substring(position);
      if (rest.trim().isNotEmpty) tokens.last.text += rest;
    }
    // 纯标点 / 纯空白的 word（ASR 偶尔会把标点作为独立 token 返回）合并到前一个词，
    // 避免出现"标点单独成行"。
    final merged = <_Token>[];
    for (final token in tokens) {
      if (merged.isNotEmpty && !_hasContent(token.text)) {
        merged.last.text += token.text;
      } else {
        merged.add(token);
      }
    }
    _normalizeTokenTimes(merged);
    for (final token in merged) {
      token.refreshUnits();
    }
    return merged;
  }

  /// 无 words：把文本切成原子并插值出时间。
  ///
  /// 原子规则：CJK / 其它非 ASCII 字符逐字符一个原子；ASCII 连续字母数字为
  /// 一个原子；空白与标点附着到前一个原子（位于开头时附着到第一个原子）。
  static List<_Token> _tokensFromAtoms(
    String text,
    int sentenceBeginMs,
    int sentenceEndMs,
  ) {
    final beginMs = sentenceBeginMs < 0 ? 0 : sentenceBeginMs;
    final durationMs = sentenceEndMs > beginMs
        ? sentenceEndMs - beginMs
        : _fallbackDurationMs;
    final atoms = <_Token>[];
    final leading = StringBuffer();
    final wordBuffer = StringBuffer();

    void pushAtom(String atomText) {
      // 开头就出现的标点 / 空白附着到第一个原子之前；首尾空白可以丢弃。
      final combined = atoms.isEmpty ? '$leading$atomText' : atomText;
      atoms.add(_Token(combined.trimLeft(), 0, 0));
    }

    void flushWord() {
      if (wordBuffer.isEmpty) return;
      pushAtom(wordBuffer.toString());
      wordBuffer.clear();
    }

    for (final rune in text.runes) {
      if (_isAsciiAlnumRune(rune)) {
        wordBuffer.write(String.fromCharCode(rune));
        continue;
      }
      flushWord();
      if (_isWhitespaceRune(rune) || _isPunctuationRune(rune)) {
        if (atoms.isEmpty) {
          leading.write(String.fromCharCode(rune));
        } else {
          atoms.last.text += String.fromCharCode(rune);
        }
        continue;
      }
      pushAtom(String.fromCharCode(rune));
    }
    flushWord();
    if (atoms.isEmpty) {
      // 只剩标点 / 空白（例如纯省略号）：整句作为一个原子，避免文本丢失。
      final fallback = text.trim();
      if (fallback.isEmpty) return atoms;
      atoms.add(_Token(fallback, beginMs, beginMs + durationMs));
      atoms.last.refreshUnits();
      return atoms;
    }

    var totalUnits = 0.0;
    for (final atom in atoms) {
      atom.refreshUnits();
      totalUnits += atom.units;
    }
    var accumulated = 0.0;
    for (var i = 0; i < atoms.length; i++) {
      final atom = atoms[i];
      final startRatio = totalUnits > 0
          ? accumulated / totalUnits
          : i / atoms.length;
      accumulated += totalUnits > 0 ? atom.units : 1;
      final endRatio = totalUnits > 0
          ? accumulated / totalUnits
          : (i + 1) / atoms.length;
      final atomBegin = beginMs + (durationMs * startRatio).round();
      final atomEnd = beginMs + (durationMs * endRatio).round();
      atom.beginMs = atomBegin;
      atom.endMs = atomEnd > atomBegin ? atomEnd : atomBegin;
    }
    return atoms;
  }

  /// 词级时间戳可能乱序：逐 token 收敛成单调递增，避免 cue 时间倒退。
  static void _normalizeTokenTimes(List<_Token> tokens) {
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.beginMs < 0) token.beginMs = 0;
      if (token.endMs < token.beginMs) token.endMs = token.beginMs;
      if (i == 0) continue;
      final previous = tokens[i - 1];
      if (token.beginMs < previous.beginMs) {
        token.beginMs = previous.beginMs;
      }
      if (token.endMs < token.beginMs) token.endMs = token.beginMs;
    }
  }

  // ---------------------------------------------------------------------------
  // 断行
  // ---------------------------------------------------------------------------

  /// 按断点优先级贪心切分 token 列表。
  ///
  /// 断点优先级：句末强标点 > 词间静音 > 硬断（按长度切）。
  ///
  /// 用户反馈的约束：
  /// - **不使用弱标点（逗号 / 顿号等）作为断点**，避免一句话被逗号切成很多
  ///   过短的行（这些标点只保留在行内）；
  /// - 只有行单位达到 `maxLineUnits * softBreakRatio` 后才允许在强标点 / 静音
  ///   处断行，避免开头几个字就单独成行；
  /// - 硬上限时优先强标点 / 静音，且同样必须达到软断阈值；否则按长度切，
  ///   不为了「踩标点」而制造短行；
  /// - 切完后合并仍过短的行（见 [_mergeShortLines]）。
  static List<_Line> _splitTokens(
    List<_Token> tokens,
    AsrSplitOptions options,
  ) {
    final lines = <_Line>[];
    final count = tokens.length;
    if (count == 0) return lines;
    final maxUnits = options.maxLineUnits < 1
        ? 1.0
        : options.maxLineUnits.toDouble();
    final softUnits = maxUnits * options.softBreakRatio;
    final maxDuration = options.maxLineDurationMs;
    var index = 0;
    while (index < count) {
      final lineStart = index;
      final lineBeginMs = tokens[lineStart].beginMs;
      var units = 0.0;
      var strongIndex = -1;
      var strongUnits = 0.0;
      var gapIndex = -1;
      var gapUnits = 0.0;
      var emitted = false;
      var cursor = lineStart;
      while (cursor < count) {
        final token = tokens[cursor];
        final nextUnits = units + token.units;
        final duration = token.endMs - lineBeginMs;
        if (_endsWithStrong(token.text)) {
          strongIndex = cursor;
          strongUnits = nextUnits;
        }
        if (cursor + 1 < count) {
          final gap = tokens[cursor + 1].beginMs - token.endMs;
          if (gap >= options.gapSplitMs) {
            gapIndex = cursor;
            gapUnits = nextUnits;
          }
        }
        final overUnits = nextUnits > maxUnits;
        final overDuration = duration > maxDuration;
        if (!overUnits && !overDuration) {
          // 软断：强标点 + 已达到阈值。
          if (_endsWithStrong(token.text) && nextUnits >= softUnits) {
            lines.add(_buildLine(tokens, lineStart, cursor));
            index = cursor + 1;
            emitted = true;
            break;
          }
          // 静音断点：间隔足够大且已达到阈值。
          if (gapIndex == cursor && nextUnits >= softUnits) {
            lines.add(_buildLine(tokens, lineStart, cursor));
            index = cursor + 1;
            emitted = true;
            break;
          }
          units = nextUnits;
          cursor++;
          continue;
        }
        // 达到硬上限：强标点 / 静音断点必须已达软断阈值，避免短行。
        var breakAt = -1;
        if (strongIndex >= lineStart && strongUnits >= softUnits) {
          breakAt = strongIndex;
        } else if (gapIndex >= lineStart && gapUnits >= softUnits) {
          breakAt = gapIndex;
        }
        if (breakAt >= 0 && breakAt != cursor) {
          lines.add(_buildLine(tokens, lineStart, breakAt));
          index = breakAt + 1;
          emitted = true;
          break;
        }
        if (cursor > lineStart) {
          // 当前 token 会把行撑出上限：按长度留给下一行。
          lines.add(_buildLine(tokens, lineStart, cursor - 1));
          index = cursor;
          emitted = true;
          break;
        }
        // 单个 token 就超过上限：独占一行，避免死循环。
        lines.add(_buildLine(tokens, lineStart, cursor));
        index = cursor + 1;
        emitted = true;
        break;
      }
      if (!emitted) {
        lines.add(_buildLine(tokens, lineStart, count - 1));
        break;
      }
    }
    return _mergeShortLines(lines, options);
  }

  /// 合并相邻的过短行（尽量并入长句）。
  ///
  /// 只在「任一行低于 [AsrSplitOptions.minLineUnits]」、合并后不超过 max 的
  /// 1.15 倍、且两行间隔不超过 [AsrSplitOptions.gapSplitMs] 时合并；跨大段
  /// 静音仍保留分行，避免字幕跨越长时间空白。
  static List<_Line> _mergeShortLines(
    List<_Line> lines,
    AsrSplitOptions options,
  ) {
    if (lines.length < 2) return lines;
    final maxUnits = (options.maxLineUnits < 1
            ? 1
            : options.maxLineUnits)
        .toDouble();
    final minUnits = options.minLineUnits < 0
        ? 0.0
        : options.minLineUnits.toDouble();
    final merged = <_Line>[];
    for (final line in lines) {
      if (merged.isNotEmpty) {
        final previous = merged.last;
        final previousUnits = unitsOf(trimLineEndPunctuation(previous.text));
        final lineUnits = unitsOf(trimLineEndPunctuation(line.text));
        final gap = line.beginMs - previous.endMs;
        final short = previousUnits < minUnits || lineUnits < minUnits;
        final fits = previousUnits + lineUnits <= maxUnits * 1.15;
        if (short && fits && gap <= options.gapSplitMs) {
          merged[merged.length - 1] = _Line(
            text: _joinLineTexts(previous.text, line.text),
            beginMs: previous.beginMs,
            endMs: line.endMs,
          );
          continue;
        }
      }
      merged.add(line);
    }
    return merged;
  }

  /// 拼接两行文本：两侧都是 ASCII 字母/数字时补一个空格，其余直接相连。
  static String _joinLineTexts(String left, String right) {
    if (left.isEmpty) return right;
    if (right.isEmpty) return left;
    final leftCode = left.codeUnitAt(left.length - 1);
    final rightCode = right.codeUnitAt(0);
    if (_isAsciiAlnumRune(leftCode) && _isAsciiAlnumRune(rightCode)) {
      return '$left $right';
    }
    return '$left$right';
  }
  /// 把 `[start, end]` 区间的 token 拼成一行。
  static _Line _buildLine(List<_Token> tokens, int start, int end) {
    final buffer = StringBuffer();
    for (var i = start; i <= end; i++) {
      buffer.write(tokens[i].text);
    }
    return _Line(
      text: buffer.toString().trim(),
      beginMs: tokens[start].beginMs,
      endMs: tokens[end].endMs,
    );
  }

  // ---------------------------------------------------------------------------
  // 时间规范化
  // ---------------------------------------------------------------------------

  /// 全局规范化：起点非负、终点大于起点、按文本顺序单调不重叠、
  /// 必要时补足 [AsrSplitOptions.minCueDurationMs]。
  static List<SubtitleCue> _normalizeCues(
    List<_RawCue> rawCues,
    AsrSplitOptions options,
  ) {
    if (rawCues.isEmpty) return const <SubtitleCue>[];
    final ordered = <_RawCue>[];
    for (final raw in rawCues) {
      var startMs = raw.startMs < 0 ? 0 : raw.startMs;
      var endMs = raw.endMs;
      if (endMs <= startMs) endMs = startMs + _fallbackDurationMs;
      if (ordered.isNotEmpty) {
        final previous = ordered.last;
        if (startMs < previous.startMs) startMs = previous.startMs;
        if (endMs <= startMs) endMs = startMs + _fallbackDurationMs;
        if (startMs < previous.endMs) {
          // 把前一条 end 收到后一条 start，保证相邻不重叠。
          final trimmed = startMs;
          previous.endMs = trimmed > previous.startMs
              ? trimmed
              : previous.startMs + 1;
          if (previous.endMs > startMs) {
            // 与前一条起点相同，无法让出空间：把当前条起点后移。
            startMs = previous.endMs;
            if (endMs <= startMs) endMs = startMs + _fallbackDurationMs;
          }
        }
      }
      ordered.add(_RawCue(text: raw.text, startMs: startMs, endMs: endMs));
    }
    final minDurationMs = options.minCueDurationMs > 0
        ? options.minCueDurationMs
        : 0;
    if (minDurationMs > 0) {
      for (var i = 0; i < ordered.length; i++) {
        final cue = ordered[i];
        final target = cue.startMs + minDurationMs;
        if (target <= cue.endMs) continue;
        var endMs = target;
        if (i + 1 < ordered.length && endMs > ordered[i + 1].startMs) {
          endMs = ordered[i + 1].startMs;
        }
        if (endMs > cue.endMs) cue.endMs = endMs;
      }
    }
    final cues = <SubtitleCue>[];
    for (final cue in ordered) {
      cues.add(
        SubtitleCue(
          start: Duration(milliseconds: cue.startMs),
          end: Duration(milliseconds: cue.endMs),
          text: cue.text,
        ),
      );
    }
    return cues;
  }

  // ---------------------------------------------------------------------------
  // 文本工具
  // ---------------------------------------------------------------------------

  /// 行内换行 / Tab 统一成空格（空白分布差异在契约允许范围内）。
  static String _normalizeText(String value) {
    if (value.isEmpty) return value;
    return value
        .replaceAll('\r\n', ' ')
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('\t', ' ');
  }

  /// 是否以句末强标点结尾（允许紧跟 `」』）】` 等收尾符号）。
  static bool _endsWithStrong(String text) {
    return _endsWithPunctuation(text, _strongEndChars);
  }

  static bool _endsWithPunctuation(String text, Set<String> punctuation) {
    if (text.isEmpty) return false;
    var end = text.length;
    while (end > 0 && _closingChars.contains(text[end - 1])) {
      end--;
    }
    if (end <= 0) return false;
    return punctuation.contains(text[end - 1]);
  }

  /// 是否含有非空白、非标点的内容字符。
  static bool _hasContent(String text) {
    for (final rune in text.runes) {
      if (_isWhitespaceRune(rune)) continue;
      if (_isPunctuationRune(rune)) continue;
      return true;
    }
    return false;
  }

  /// 在 `[start, start + maxSpan]` 范围内按顺序查找 [word]（限制搜索窗口，
  /// 保证整体 O(n)）；找不到返回 -1。
  static int _indexOfBounded(
    String source,
    String word,
    int start,
    int maxSpan,
  ) {
    if (word.isEmpty) return -1;
    final from = start < 0 ? 0 : start;
    final lastPossible = source.length - word.length;
    if (lastPossible < from) return -1;
    var last = from + (maxSpan > 0 ? maxSpan : 0);
    if (last > lastPossible) last = lastPossible;
    for (var i = from; i <= last; i++) {
      var matched = true;
      for (var j = 0; j < word.length; j++) {
        if (source.codeUnitAt(i + j) != word.codeUnitAt(j)) {
          matched = false;
          break;
        }
      }
      if (matched) return i;
    }
    return -1;
  }

  static bool _isAsciiAlnumRune(int rune) {
    return (rune >= 0x30 && rune <= 0x39) ||
        (rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A);
  }

  static bool _isWhitespaceRune(int rune) {
    if (rune == 0x20 ||
        rune == 0x09 ||
        rune == 0x0A ||
        rune == 0x0B ||
        rune == 0x0C ||
        rune == 0x0D) {
      return true;
    }
    if (rune == 0x85 || rune == 0xA0 || rune == 0x1680) return true;
    if (rune >= 0x2000 && rune <= 0x200A) return true;
    if (rune == 0x2028 ||
        rune == 0x2029 ||
        rune == 0x202F ||
        rune == 0x205F ||
        rune == 0x3000) {
      return true;
    }
    return false;
  }

  /// 常见标点 / 符号（用于把独立的标点 token 合并到前一个词）。
  static bool _isPunctuationRune(int rune) {
    if (rune < 0x80) {
      return (rune >= 0x21 && rune <= 0x2F) ||
          (rune >= 0x3A && rune <= 0x40) ||
          (rune >= 0x5B && rune <= 0x60) ||
          (rune >= 0x7B && rune <= 0x7E);
    }
    if (rune >= 0x2000 && rune <= 0x206F) return true; // 常用标点
    if (rune >= 0x2E00 && rune <= 0x2E7F) return true; // 补充标点
    if (rune >= 0x3000 && rune <= 0x303F) return true; // CJK 标点
    if (rune >= 0xFE10 && rune <= 0xFE1F) return true;
    if (rune >= 0xFE30 && rune <= 0xFE4F) return true;
    if (rune >= 0xFF01 && rune <= 0xFF0F) return true;
    if (rune >= 0xFF1A && rune <= 0xFF20) return true;
    if (rune >= 0xFF3B && rune <= 0xFF40) return true;
    if (rune >= 0xFF5B && rune <= 0xFF65) return true;
    return false;
  }

  /// 单个 rune 的视觉单位权重。
  static double _unitOfRune(int rune) {
    if (_isWhitespaceRune(rune)) return 0.25;
    return _isWideRune(rune) ? 1 : 0.5;
  }

  /// CJK / 假名 / 韩文 / 全角字符 / emoji 等宽字符。
  static bool _isWideRune(int rune) {
    if (rune < 0x1100) return false;
    if (rune <= 0x11FF) return true; // 韩文字母
    if (rune < 0x2E80) return false;
    if (rune <= 0x303F) return true; // CJK 部首 / 符号 / 标点
    if (rune <= 0x33FF) return true; // 假名 / 注音 / 韩文兼容 / CJK 兼容
    if (rune >= 0x3400 && rune <= 0x4DBF) return true; // CJK 扩展 A
    if (rune >= 0x4E00 && rune <= 0x9FFF) return true; // CJK 统一表意
    if (rune >= 0xA000 && rune <= 0xA4CF) return true; // 彝文
    if (rune >= 0xAC00 && rune <= 0xD7AF) return true; // 韩文音节
    if (rune >= 0xF900 && rune <= 0xFAFF) return true; // CJK 兼容表意
    if (rune >= 0xFE30 && rune <= 0xFE4F) return true; // CJK 兼容形式
    if (rune >= 0xFF00 && rune <= 0xFF60) return true; // 全角 ASCII
    if (rune >= 0xFFE0 && rune <= 0xFFE6) return true; // 全角符号
    if (rune >= 0x1F000 && rune <= 0x1FAFF) return true; // emoji 等宽字符
    if (rune >= 0x20000 && rune <= 0x3FFFD) return true; // CJK 扩展 B+
    return false;
  }
}

/// 拆分过程中的内部 token（可变文本 / 时间）。
class _Token {
  _Token(this.text, this.beginMs, this.endMs);

  String text;
  int beginMs;
  int endMs;
  double units = 0;

  void refreshUnits() {
    units = AsrLineSplitter.unitsOf(text);
  }

  @override
  String toString() => '_Token($beginMs-$endMs: $text)';
}

/// 拆分过程中的内部行。
class _Line {
  const _Line({required this.text, required this.beginMs, required this.endMs});

  final String text;
  final int beginMs;
  final int endMs;
}

/// 规范化前的原始 cue。
class _RawCue {
  _RawCue({required this.text, required this.startMs, required this.endMs});

  final String text;
  int startMs;
  int endMs;
}
