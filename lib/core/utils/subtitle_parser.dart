/// 字幕 / 歌词解析：支持 WebVTT（ASMR One 翻译字幕）、LRC（Kikoeru 自建服务器的歌词）
/// 以及纯文本。
library;

/// 字幕格式。
enum SubtitleFormat {
  vtt,
  lrc,
  srt,
  plain;

  String get label => switch (this) {
    SubtitleFormat.vtt => 'VTT',
    SubtitleFormat.lrc => 'LRC',
    SubtitleFormat.srt => 'SRT',
    SubtitleFormat.plain => '纯文本',
  };
}

/// 一条字幕。
class SubtitleCue implements Comparable<SubtitleCue> {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;

  Duration get duration => end > start ? end - start : Duration.zero;

  bool contains(Duration position) =>
      position >= start && (position < end || end == start);

  SubtitleCue copyWith({Duration? start, Duration? end, String? text}) =>
      SubtitleCue(
        start: start ?? this.start,
        end: end ?? this.end,
        text: text ?? this.text,
      );

  @override
  int compareTo(SubtitleCue other) => start.compareTo(other.start);

  @override
  String toString() => 'SubtitleCue($start -> $end: $text)';
}

/// 一份完整的字幕文档。
class SubtitleDocument {
  SubtitleDocument({
    required this.cues,
    required this.format,
    this.title,
    this.raw,
    this.sourceLabel,
  });

  final List<SubtitleCue> cues;
  final SubtitleFormat format;
  final String? title;
  final String? raw;

  /// 来源描述，例如 "内嵌字幕" / "ASR 生成"。
  final String? sourceLabel;

  bool get isEmpty => cues.isEmpty;

  /// 是否为带时间轴的字幕。
  bool get isSynced =>
      format != SubtitleFormat.plain &&
      cues.isNotEmpty &&
      cues.any((c) => c.end > c.start);

  Duration get lastEnd =>
      cues.isEmpty ? Duration.zero : cues.map((c) => c.end).reduce(_max);

  /// 二分查找当前字幕。
  SubtitleCue? cueAt(Duration position) {
    if (cues.isEmpty) return null;
    var low = 0;
    var high = cues.length - 1;
    // 找到最后一个 start <= position 的 cue
    while (low <= high) {
      final mid = (low + high) >> 1;
      final cue = cues[mid];
      if (cue.start <= position) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    if (high < 0) return null;
    final candidate = cues[high];
    if (candidate.end == Duration.zero) return candidate;
    if (position <= candidate.end) return candidate;
    return null;
  }

  /// 当前字幕条目索引，找不到返回 -1。
  int indexAt(Duration position) {
    if (cues.isEmpty) return -1;
    var low = 0;
    var high = cues.length - 1;
    var result = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (cues[mid].start <= position) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }

  static Duration _max(Duration a, Duration b) => a > b ? a : b;

  /// 导出为 LRC 文本。
  ///
  /// [language] 为语言标注（ISO 639-1，如 ja/zh），写入 `[la:<code>]` 头。
  String toLrc({String? title, String? artist, String? language}) {
    final buffer = StringBuffer();
    if (title != null && title.isNotEmpty) buffer.writeln('[ti:$title]');
    if (artist != null && artist.isNotEmpty) buffer.writeln('[ar:$artist]');
    if (language != null && language.isNotEmpty) {
      buffer.writeln('[la:$language]');
    }
    buffer.writeln('[by:Kikoe]');
    for (final cue in cues) {
      buffer.writeln('${_lrcStamp(cue.start)}${cue.text}');
    }
    return buffer.toString();
  }

  /// 导出为标准 SRT 文本。
  ///
  /// 格式：序号 + `HH:MM:SS,mmm --> HH:MM:SS,mmm` + 文本 + 空行。
  String toSrt() {
    final buffer = StringBuffer();
    for (var i = 0; i < cues.length; i++) {
      final cue = cues[i];
      buffer
        ..writeln(i + 1)
        ..writeln('${_srtStamp(cue.start)} --> ${_srtStamp(cue.end)}')
        ..writeln(cue.text)
        ..writeln();
    }
    return buffer.toString();
  }

  /// 导出为 WebVTT 文本。
  String toVtt() {
    final buffer = StringBuffer('WEBVTT\n\n');
    for (var i = 0; i < cues.length; i++) {
      final cue = cues[i];
      buffer
        ..writeln(i + 1)
        ..writeln('${_vttStamp(cue.start)} --> ${_vttStamp(cue.end)}')
        ..writeln(cue.text)
        ..writeln();
    }
    return buffer.toString();
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _lrcStamp(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    final centis = (d.inMilliseconds % 1000) ~/ 10;
    return '[$minutes:${_two(seconds)}.${_two(centis)}]';
  }

  static String _vttStamp(Duration d) {
    final h = _two(d.inHours);
    final m = _two(d.inMinutes % 60);
    final s = _two(d.inSeconds % 60);
    final ms = (d.inMilliseconds % 1000).toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }

  static String _srtStamp(Duration d) {
    final h = _two(d.inHours);
    final m = _two(d.inMinutes % 60);
    final s = _two(d.inSeconds % 60);
    final ms = (d.inMilliseconds % 1000).toString().padLeft(3, '0');
    return '$h:$m:$s,$ms';
  }

  /// 自动识别格式并解析。
  static SubtitleDocument parse(String raw, {String? sourceLabel}) {
    final content = raw.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n');
    final trimmed = content.trimLeft();
    if (trimmed.isEmpty) {
      return SubtitleDocument(
        cues: const [],
        format: SubtitleFormat.plain,
        raw: raw,
        sourceLabel: sourceLabel,
      );
    }
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('webvtt')) {
      return SubtitleDocument(
        cues: parseVtt(content),
        format: SubtitleFormat.vtt,
        raw: raw,
        sourceLabel: sourceLabel,
      );
    }
    if (_lrcTimePattern.hasMatch(content) && trimmed.contains('[')) {
      return SubtitleDocument(
        cues: parseLrc(content),
        format: SubtitleFormat.lrc,
        raw: raw,
        sourceLabel: sourceLabel,
      );
    }
    if (content.contains('-->')) {
      return SubtitleDocument(
        cues: parseVtt(content),
        format: SubtitleFormat.vtt,
        raw: raw,
        sourceLabel: sourceLabel,
      );
    }
    return SubtitleDocument(
      cues: parsePlain(content),
      format: SubtitleFormat.plain,
      raw: raw,
      sourceLabel: sourceLabel,
    );
  }

  static final RegExp _lrcTimePattern = RegExp(
    r'\[\d{1,3}:\d{1,2}[.:]\d{1,3}\]',
  );
  static final RegExp _vttTimeLine = RegExp(
    r'((?:\d{1,2}:)?\d{1,2}:\d{2}[.,]\d{1,3})\s*-->\s*((?:\d{1,2}:)?\d{1,2}:\d{2}[.,]\d{1,3})',
  );

  /// 解析 WebVTT / SRT。
  static List<SubtitleCue> parseVtt(String content) {
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    final cues = <SubtitleCue>[];
    var i = 0;
    while (i < lines.length) {
      final line = lines[i].trim();
      final match = _vttTimeLine.firstMatch(line);
      if (match == null) {
        i++;
        continue;
      }
      final start = _parseStamp(match.group(1)!);
      final end = _parseStamp(match.group(2)!);
      i++;
      final textLines = <String>[];
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        textLines.add(_cleanCueText(lines[i].trim()));
        i++;
      }
      final text = textLines.where((l) => l.isNotEmpty).join('\n');
      if (text.isNotEmpty) {
        cues.add(SubtitleCue(start: start, end: end, text: text));
      }
    }
    cues.sort();
    return _dedupe(cues);
  }

  /// 解析 LRC。
  static List<SubtitleCue> parseLrc(String content) {
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    final cues = <SubtitleCue>[];
    var title = '';
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final meta = RegExp(r'^\[(ti|ar|al|by|offset):(.*)\]$').firstMatch(line);
      if (meta != null) {
        if (meta.group(1) == 'ti') title = meta.group(2)!.trim();
        if (meta.group(1) == 'offset') {
          // 暂不处理 offset 全局偏移
        }
        continue;
      }
      final stamps = _lrcTimePattern.allMatches(line).toList();
      if (stamps.isEmpty) continue;
      final text = line.substring(stamps.last.end).trim();
      if (text.isEmpty) continue;
      final starts = stamps.map((m) => _parseLrcStamp(m.group(0)!)).toList();
      for (final start in starts) {
        cues.add(SubtitleCue(start: start, end: Duration.zero, text: text));
      }
    }
    cues.sort();
    // 用下一条的开始时间作为上一条的结束时间
    final result = <SubtitleCue>[];
    for (var i = 0; i < cues.length; i++) {
      final next = i + 1 < cues.length ? cues[i + 1].start : null;
      final end = next != null && next > cues[i].start
          ? next
          : cues[i].start + const Duration(seconds: 4);
      result.add(cues[i].copyWith(end: end));
    }
    return _dedupe(result, ignoreTitle: title);
  }

  static List<SubtitleCue> parsePlain(String content) {
    final lines = content
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return lines
        .map(
          (line) =>
              SubtitleCue(start: Duration.zero, end: Duration.zero, text: line),
        )
        .toList();
  }

  static List<SubtitleCue> _dedupe(
    List<SubtitleCue> cues, {
    String ignoreTitle = '',
  }) {
    final seen = <String>{};
    final result = <SubtitleCue>[];
    for (final cue in cues) {
      final key = '${cue.start.inMilliseconds}|${cue.text}';
      if (seen.add(key)) result.add(cue);
    }
    return result;
  }

  static Duration _parseStamp(String value) {
    final normalized = value.replaceAll(',', '.');
    final parts = normalized.split(':');
    var hours = 0;
    var minutes = 0;
    var seconds = 0;
    var millis = 0;
    if (parts.length == 3) {
      hours = int.tryParse(parts[0]) ?? 0;
      minutes = int.tryParse(parts[1]) ?? 0;
      seconds = int.tryParse(parts[2].split('.').first) ?? 0;
      final frac = parts[2].split('.');
      if (frac.length > 1) {
        millis = int.tryParse(frac[1].padRight(3, '0').substring(0, 3)) ?? 0;
      }
    } else if (parts.length == 2) {
      minutes = int.tryParse(parts[0]) ?? 0;
      seconds = int.tryParse(parts[1].split('.').first) ?? 0;
      final frac = parts[1].split('.');
      if (frac.length > 1) {
        millis = int.tryParse(frac[1].padRight(3, '0').substring(0, 3)) ?? 0;
      }
    }
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }

  static Duration _parseLrcStamp(String value) {
    final inner = value.substring(1, value.length - 1);
    final parts = inner.split(RegExp(r'[.:]'));
    final minutes = int.tryParse(parts[0]) ?? 0;
    final seconds = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    var fraction = 0;
    if (parts.length > 2) {
      final raw = parts[2];
      fraction = int.tryParse(raw) ?? 0;
      if (raw.length == 2) {
        fraction *= 10;
      } else if (raw.length == 1) {
        fraction *= 100;
      } else if (raw.length > 3) {
        fraction = int.tryParse(raw.substring(0, 3)) ?? 0;
      }
    }
    return Duration(minutes: minutes, seconds: seconds, milliseconds: fraction);
  }

  static String _cleanCueText(String text) {
    var value = text;
    value = value.replaceAll(RegExp(r'<[^>]*>'), '');
    value = value.replaceAll(RegExp(r'\{\\[^}]*\}'), '');
    value = value
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    return value.trim();
  }
}

/// 从 ASR 分段结果拼装字幕（时间偏移 + 合并）。
class SubtitleAssembler {
  static List<SubtitleCue> merge(
    List<SubtitleCue> cues, {
    Duration minDuration = const Duration(milliseconds: 400),
    Duration maxGap = const Duration(seconds: 2),
  }) {
    if (cues.isEmpty) return const [];
    final sorted = List<SubtitleCue>.from(cues)..sort();
    final result = <SubtitleCue>[];
    for (var i = 0; i < sorted.length; i++) {
      final cue = sorted[i];
      final start = cue.start;
      var end = cue.end;
      if (end <= start) {
        end =
            start +
            (i + 1 < sorted.length ? sorted[i + 1].start - start : minDuration);
      }
      if (end < start + minDuration) end = start + minDuration;
      if (result.isNotEmpty &&
          start - result.last.end < maxGap &&
          result.last.text == cue.text) {
        result[result.length - 1] = result.last.copyWith(end: end);
      } else {
        result.add(SubtitleCue(start: start, end: end, text: cue.text));
      }
    }
    return result;
  }
}
