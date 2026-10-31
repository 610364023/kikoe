import 'work.dart';

/// 作品的文件树节点（ASMR One / Kikoeru 的 /tracks 接口）。
class TrackNode {
  const TrackNode({
    required this.type,
    this.hash,
    required this.title,
    this.workId,
    this.workNo,
    this.workTitle,
    this.mediaStreamUrl,
    this.mediaDownloadUrl,
    this.streamLowQualityUrl,
    this.durationSeconds,
    this.sizeBytes,
    this.children = const [],
  });

  /// folder / audio / text / image
  final String type;
  final String? hash;
  final String title;
  final int? workId;
  final String? workNo;
  final String? workTitle;
  final String? mediaStreamUrl;
  final String? mediaDownloadUrl;
  final String? streamLowQualityUrl;
  final double? durationSeconds;
  final int? sizeBytes;
  final List<TrackNode> children;

  bool get isFolder => type == 'folder';
  bool get isAudio => type == 'audio';
  bool get isText => type == 'text';
  bool get isImage => type == 'image';

  /// 唯一标识：hash（形如 "1707990/1965671"），否则用标题。
  String get key => hash ?? '$workId/$title';

  /// 是否是可识别的字幕文件（ASMR One 使用 .vtt）。
  bool get isSubtitleFile {
    final lower = title.toLowerCase();
    return isText &&
        (lower.endsWith('.vtt') ||
            lower.endsWith('.lrc') ||
            lower.endsWith('.srt') ||
            lower.endsWith('.ass') ||
            lower.endsWith('.ssa'));
  }

  /// 是否是可识别的文本文档（台本等）。
  bool get isScriptFile => isText && !isSubtitleFile;

  /// 音频地址（优先原始文件）。
  String? get playableUrl => mediaStreamUrl;

  /// 低码率音频地址。
  String? get lowQualityUrl =>
      (streamLowQualityUrl != null && streamLowQualityUrl!.isNotEmpty)
          ? streamLowQualityUrl
          : mediaStreamUrl;

  String get extension {
    final index = title.lastIndexOf('.');
    if (index < 0 || index == title.length - 1) return '';
    return title.substring(index + 1).toLowerCase();
  }

  factory TrackNode.fromJson(Map<String, dynamic> json) {
    final childrenJson = json['children'];
    final workJson = json['work'];
    int? workId;
    String? workNo;
    if (workJson is Map) {
      workId = int.tryParse('${workJson['id']}');
      workNo = workJson['source_id']?.toString();
    }
    return TrackNode(
      type: (json['type'] ?? 'audio').toString(),
      hash: json['hash']?.toString(),
      title: (json['title'] ?? '').toString(),
      workId: workId,
      workNo: workNo,
      workTitle: json['workTitle']?.toString(),
      mediaStreamUrl: json['mediaStreamUrl']?.toString(),
      mediaDownloadUrl: json['mediaDownloadUrl']?.toString(),
      streamLowQualityUrl: json['streamLowQualityUrl']?.toString(),
      durationSeconds: json['duration'] == null
          ? null
          : double.tryParse('${json['duration']}'),
      sizeBytes: json['size'] == null ? null : int.tryParse('${json['size']}'),
      children: childrenJson is List
          ? childrenJson
              .whereType<Map>()
              .map((e) => TrackNode.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        if (hash != null) 'hash': hash,
        'title': title,
        if (workId != null) 'work': {'id': workId, if (workNo != null) 'source_id': workNo},
        if (workTitle != null) 'workTitle': workTitle,
        if (mediaStreamUrl != null) 'mediaStreamUrl': mediaStreamUrl,
        if (mediaDownloadUrl != null) 'mediaDownloadUrl': mediaDownloadUrl,
        if (streamLowQualityUrl != null) 'streamLowQualityUrl': streamLowQualityUrl,
        if (durationSeconds != null) 'duration': durationSeconds,
        if (sizeBytes != null) 'size': sizeBytes,
        if (children.isNotEmpty)
          'children': children.map((e) => e.toJson()).toList(),
      };

  /// 深度优先展开全部节点。
  List<TrackNode> flatten() {
    final result = <TrackNode>[];
    void visit(TrackNode node) {
      result.add(node);
      for (final child in node.children) {
        visit(child);
      }
    }

    visit(this);
    return result;
  }

  /// 仅音频节点。
  List<TrackNode> audioTracks() =>
      flatten().where((n) => n.isAudio).toList();

  /// 文本节点（字幕/台本）。
  List<TrackNode> textTracks() =>
      flatten().where((n) => n.isText).toList();

  /// 图片节点（插画）。
  List<TrackNode> images() => flatten().where((n) => n.isImage).toList();

  /// 文件夹路径 → 用于展示分组。
  String get displayTitle {
    if (isAudio) {
      final index = title.lastIndexOf('.');
      return index > 0 ? title.substring(0, index) : title;
    }
    return title;
  }
}

/// 可播放曲目：音频节点 + 对应的字幕节点（若有）+ 所属分组路径。
class PlayableTrack {
  const PlayableTrack({
    required this.work,
    required this.audio,
    this.subtitle,
    this.groupPath = const [],
    required this.index,
  });

  final Work work;
  final TrackNode audio;
  final TrackNode? subtitle;
  final List<String> groupPath;
  final int index;

  String get key => audio.key;

  String get title => audio.displayTitle;

  String get rawTitle => audio.title;

  double get durationSeconds => audio.durationSeconds ?? 0;

  Duration get duration =>
      Duration(milliseconds: ((audio.durationSeconds ?? 0) * 1000).round());

  String get url => audio.playableUrl ?? '';

  String get lowQualityUrl => audio.lowQualityUrl ?? url;

  String? get subtitleUrl => subtitle?.mediaStreamUrl;

  String get sizeLabel => audio.sizeBytes == null ? '' : '';

  bool get hasSubtitle => subtitle != null;

  /// 分组展示名，例如 "mp3 / Track"。
  String get groupLabel => groupPath.isEmpty ? '' : groupPath.join(' / ');
}

/// 把文件树转换成可播放列表，并配对字幕文件。
///
/// 配对策略（参考 ASMR One 前端）：
/// 1. 同一目录、文件名（去掉音频/字幕扩展名后）完全一致 —— 最高优先；
/// 2. 全局搜索字幕节点，按「标题相似度 0.3 + 时长相似度 0.7」打分，阈值 0.55；
/// 3. 只把 .vtt/.lrc/.srt/.ass/.ssa 视为字幕，.txt 台本不参与配对。
class TrackTreeParser {
  TrackTreeParser._();

  static const List<String> _subtitleExtensions = [
    '.vtt',
    '.lrc',
    '.srt',
    '.ass',
    '.ssa',
  ];

  static const List<String> _audioExtensions = [
    '.mp3',
    '.wav',
    '.flac',
    '.m4a',
    '.ogg',
    '.opus',
    '.aac',
    '.wma',
  ];

  /// [nodes] 为 /tracks 接口返回的根节点列表。
  static List<PlayableTrack> parse(Work work, List<TrackNode> nodes) {
    final audios = <_AudioEntry>[];
    final subtitles = <_SubtitleEntry>[];

    void visit(List<TrackNode> siblings, List<String> path) {
      for (final node in siblings) {
        if (node.isAudio) {
          audios.add(_AudioEntry(node, path));
        } else if (node.isText && _isSubtitleNode(node)) {
          subtitles.add(_SubtitleEntry(node, path));
        }
        if (node.isFolder) {
          visit(node.children, [...path, node.title]);
        }
      }
    }

    visit(nodes, const []);
    if (audios.isEmpty) return const [];

    // 已配对：字幕节点 -> 音频条目
    final matched = <TrackNode, List<_AudioEntry>>{};
    final pairedAudioKeys = <String>{};

    // 第一轮：同目录 + 去扩展名后完全同名（最高优先级）
    for (final entry in audios) {
      final audioStem = _normalizedStem(entry.node.title);
      for (final sub in subtitles) {
        if (matched.containsKey(sub.node)) continue;
        if (!_samePath(sub.path, entry.path)) continue;
        if (_normalizedStem(sub.node.title) != audioStem) continue;
        matched.putIfAbsent(sub.node, () => []).add(entry);
        pairedAudioKeys.add(entry.node.key);
        break;
      }
    }

    // 第二轮：全局评分兜底（处理字幕改名 / 语言后缀 / 时长接近的情况）
    final unmatched =
        audios.where((e) => !pairedAudioKeys.contains(e.node.key)).toList();
    for (final entry in unmatched) {
      TrackNode? bestSubtitle;
      var bestScore = 0.55;
      for (final sub in subtitles) {
        if (matched.containsKey(sub.node)) continue;
        final score = _score(entry.node, sub.node);
        if (score > bestScore) {
          bestScore = score;
          bestSubtitle = sub.node;
        }
      }
      if (bestSubtitle != null) {
        matched.putIfAbsent(bestSubtitle, () => []).add(entry);
        pairedAudioKeys.add(entry.node.key);
      }
    }

    // 组装：字幕 -> 音频
    final subtitleByAudioKey = <String, TrackNode>{};
    matched.forEach((subtitle, entries) {
      for (final entry in entries) {
        subtitleByAudioKey[entry.node.key] = subtitle;
      }
    });

    audios.sort((a, b) => _naturalCompare(a.node.title, b.node.title));
    final result = <PlayableTrack>[];
    for (var i = 0; i < audios.length; i++) {
      final entry = audios[i];
      result.add(PlayableTrack(
        work: work,
        audio: entry.node,
        subtitle: subtitleByAudioKey[entry.node.key],
        groupPath: entry.path,
        index: i,
      ));
    }
    return result;
  }

  /// 同一作品的音轨常常同时提供 mp3 / wav / flac 多个版本，
  /// 直接全播会出现「每首放两遍」。这里按标题去重，只保留一个版本。
  ///
  /// [preferLossless] 为 true 时优先 flac/wav，否则优先体积更小的 mp3/m4a。
  static List<PlayableTrack> dedupeVersions(
    List<PlayableTrack> tracks, {
    bool preferLossless = false,
  }) {
    if (tracks.length < 2) return tracks;
    const losslessExtensions = ['.flac', '.wav'];
    const compressedExtensions = ['.mp3', '.m4a', '.aac', '.ogg', '.opus'];

    int priority(TrackNode node) {
      final ext = '.${node.extension}';
      final lossless = losslessExtensions.indexOf(ext);
      final compressed = compressedExtensions.indexOf(ext);
      if (preferLossless) {
        if (lossless >= 0) return lossless;
        if (compressed >= 0) return 10 + compressed;
        return 20;
      }
      if (compressed >= 0) return compressed;
      if (lossless >= 0) return 10 + lossless;
      return 20;
    }

    final groups = <String, List<PlayableTrack>>{};
    for (final track in tracks) {
      final key = _normalizedStem(track.rawTitle);
      groups.putIfAbsent(key.isEmpty ? track.key : key, () => []).add(track);
    }
    if (groups.length == tracks.length) return tracks;

    final selected = <PlayableTrack>[];
    for (final group in groups.values) {
      group.sort((a, b) => priority(a.audio).compareTo(priority(b.audio)));
      selected.add(group.first);
    }
    selected.sort((a, b) => _naturalCompare(a.rawTitle, b.rawTitle));
    return [
      for (var i = 0; i < selected.length; i++)
        PlayableTrack(
          work: selected[i].work,
          audio: selected[i].audio,
          subtitle: selected[i].subtitle,
          groupPath: selected[i].groupPath,
          index: i,
        ),
    ];
  }

  static bool _samePath(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _isSubtitleNode(TrackNode node) {
    final lower = node.title.toLowerCase();
    return _subtitleExtensions.any(lower.endsWith);
  }

  static String _stripExtension(String name, List<String> extensions) {
    var value = name.trim();
    final lower = value.toLowerCase();
    for (final ext in extensions) {
      if (lower.endsWith(ext)) {
        value = value.substring(0, value.length - ext.length);
        break;
      }
    }
    return value.trim();
  }

  /// 归一化的标题词干：去掉字幕扩展名与音频扩展名。
  static String _normalizedStem(String title) {
    var value = _stripExtension(title, _subtitleExtensions);
    value = _stripExtension(value, _audioExtensions);
    return value.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  }

  static double _titleSimilarity(String a, String b) {
    final left = _normalizedStem(a);
    final right = _normalizedStem(b);
    if (left.isEmpty || right.isEmpty) return 0;
    if (left == right) return 1;
    final lcs = _lcsLength(left, right);
    return lcs / (left.length > right.length ? left.length : right.length);
  }

  static double _durationSimilarity(double? a, double? b) {
    if (a == null || b == null || a <= 0 || b <= 0) return 0.5;
    final diff = (a - b).abs();
    final max = a > b ? a : b;
    if (max <= 0) return 0.5;
    final ratio = 1 - diff / max;
    return ratio.clamp(0.0, 1.0);
  }

  static double _score(TrackNode audio, TrackNode subtitle) {
    final title = _titleSimilarity(audio.title, subtitle.title);
    final duration = _durationSimilarity(
      audio.durationSeconds,
      subtitle.durationSeconds,
    );
    return 0.3 * title + 0.7 * duration;
  }

  static int _lcsLength(String a, String b) {
    if (a.length > 120 || b.length > 120) {
      return a.length < b.length ? a.length : b.length;
    }
    final prev = List<int>.filled(b.length + 1, 0);
    final current = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      for (var j = 1; j <= b.length; j++) {
        if (a[i - 1] == b[j - 1]) {
          current[j] = prev[j - 1] + 1;
        } else {
          current[j] = prev[j] > current[j - 1] ? prev[j] : current[j - 1];
        }
      }
      for (var j = 0; j <= b.length; j++) {
        prev[j] = current[j];
        current[j] = 0;
      }
    }
    return prev[b.length];
  }

  /// 自然排序：01 < 02 < 10。
  static int _naturalCompare(String a, String b) {
    final regex = RegExp(r'(\d+)|(\D+)');
    final aParts = regex.allMatches(a).map((m) => m.group(0)!).toList();
    final bParts = regex.allMatches(b).map((m) => m.group(0)!).toList();
    for (var i = 0; i < aParts.length && i < bParts.length; i++) {
      final left = aParts[i];
      final right = bParts[i];
      final leftNum = int.tryParse(left);
      final rightNum = int.tryParse(right);
      if (leftNum != null && rightNum != null) {
        final compare = leftNum.compareTo(rightNum);
        if (compare != 0) return compare;
      } else {
        final compare = left.toLowerCase().compareTo(right.toLowerCase());
        if (compare != 0) return compare;
      }
    }
    return aParts.length.compareTo(bParts.length);
  }
}

class _AudioEntry {
  const _AudioEntry(this.node, this.path);

  final TrackNode node;
  final List<String> path;
}

class _SubtitleEntry {
  const _SubtitleEntry(this.node, this.path);

  final TrackNode node;
  final List<String> path;
}
