import '../../data/models/track.dart';

/// 文件节点类型（详情页文件列表渲染用）。
enum WorkFileKind { audio, document, subtitle, image }

/// 文件列表中的一行：文件夹或具体文件。
class WorkFileNode {
  const WorkFileNode._({
    required this.title,
    this.children = const <WorkFileNode>[],
    this.kind,
    this.node,
    this.track,
  });

  factory WorkFileNode.folder(String title, List<WorkFileNode> children) =>
      WorkFileNode._(title: title, children: children);

  factory WorkFileNode.audio(TrackNode node, PlayableTrack track) =>
      WorkFileNode._(
        title: node.title,
        kind: WorkFileKind.audio,
        node: node,
        track: track,
      );

  factory WorkFileNode.document(TrackNode node) => WorkFileNode._(
    title: node.title,
    kind: WorkFileKind.document,
    node: node,
  );

  factory WorkFileNode.subtitle(TrackNode node) => WorkFileNode._(
    title: node.title,
    kind: WorkFileKind.subtitle,
    node: node,
  );

  factory WorkFileNode.image(TrackNode node) =>
      WorkFileNode._(title: node.title, kind: WorkFileKind.image, node: node);

  /// 文件夹显示名 / 文件名（原始名，含扩展名）。
  final String title;

  /// 文件夹子项；文件为 null。
  final List<WorkFileNode> children;

  /// null 表示文件夹。
  final WorkFileKind? kind;
  final TrackNode? node;
  final PlayableTrack? track;

  bool get isFolder => kind == null;
  bool get isAudio => kind == WorkFileKind.audio;
  bool get isDocument => kind == WorkFileKind.document;
  bool get isSubtitle => kind == WorkFileKind.subtitle;
  bool get isImage => kind == WorkFileKind.image;

  /// 可多选的文件（音频 / 台本文档）。
  bool get isSelectable => isAudio || isDocument;

  String get key => node?.key ?? title;

  int get audioCount {
    if (isAudio) return 1;
    var total = 0;
    for (final child in children) {
      total += child.audioCount;
    }
    return total;
  }

  int get fileCount {
    if (!isFolder) return 1;
    var total = 0;
    for (final child in children) {
      total += child.fileCount;
    }
    return total;
  }
}

/// 专辑模式选出的主列表（默认播放 / 下载 / 展示方向）。
class WorkMainList {
  const WorkMainList({required this.path, required this.tracks});

  /// 目录路径，例如 `['mp3', '无SE']`；根目录为空列表。
  final List<String> path;

  /// 主列表曲目（index 已按顺序重排，供播放使用）。
  final List<PlayableTrack> tracks;

  bool get isRoot => path.isEmpty;

  String get pathLabel => path.join(' / ');
}

/// 详情页文件索引：专辑模式主列表 + 专辑模式计划外目录树 + 原始模式完整目录树。
class WorkFilePlan {
  WorkFilePlan({
    required this.main,
    required this.extras,
    required this.original,
    required this.tracksByKey,
  });

  /// 专辑模式主列表；无音频时为 null。
  final WorkMainList? main;

  /// 专辑模式「计划外内容」目录树（其他格式 / 特典 / 台本 / 图片等，字幕已隐藏）。
  final List<WorkFileNode> extras;

  /// 原始模式完整目录树（含字幕 / 图片，不翻译）。
  final List<WorkFileNode> original;

  final Map<String, PlayableTrack> tracksByKey;

  List<PlayableTrack> get mainTracks => main?.tracks ?? const <PlayableTrack>[];

  /// 当前模式下的全选目标（音频 + 台本文档）。
  Set<String> selectableKeys({required bool albumMode}) {
    final keys = <String>{};
    void visit(List<WorkFileNode> nodes) {
      for (final node in nodes) {
        if (node.isSelectable) {
          keys.add(node.key);
        } else if (node.isFolder) {
          visit(node.children);
        }
      }
    }

    if (albumMode) {
      for (final track in mainTracks) {
        keys.add(track.key);
      }
      visit(extras);
    } else {
      visit(original);
    }
    return keys;
  }

  /// 构建文件索引。
  ///
  /// [preferLossless] 为 true 时优先 flac/wav，否则优先 mp3/m4a 等压缩格式；
  /// [preferNoSe] 为 true 时优先「无 SE」目录（默认）。
  factory WorkFilePlan.build({
    required List<TrackNode> nodes,
    required List<PlayableTrack> tracks,
    required bool preferLossless,
    bool preferNoSe = true,
  }) {
    final byKey = <String, PlayableTrack>{for (final t in tracks) t.key: t};

    // 1) 收集每个目录下的音频节点，用于挑选主列表目录。
    final dirs = <String, _DirCandidate>{};
    void scan(List<TrackNode> siblings, List<String> path) {
      final key = path.join('\u0000');
      for (final node in siblings) {
        if (node.isAudio && byKey.containsKey(node.key)) {
          final candidate = dirs.putIfAbsent(
            key,
            () => _DirCandidate(path: List<String>.of(path)),
          );
          candidate.nodes.add(node);
        } else if (node.isFolder) {
          scan(node.children, [...path, node.title]);
        }
      }
    }

    scan(nodes, const <String>[]);

    _DirCandidate? best;
    var bestScore = -1 << 30;
    for (final candidate in dirs.values) {
      if (candidate.nodes.isEmpty) continue;
      final score = _scoreDir(candidate, preferLossless, preferNoSe);
      if (score > bestScore) {
        best = candidate;
        bestScore = score;
      }
    }

    WorkMainList? main;
    final mainKeys = <String>{};
    if (best != null) {
      final mainTracks = <PlayableTrack>[
        for (final track in tracks)
          if (best.nodes.any((node) => node.key == track.key)) track,
      ];
      final reindexed = <PlayableTrack>[
        for (var i = 0; i < mainTracks.length; i++)
          PlayableTrack(
            work: mainTracks[i].work,
            audio: mainTracks[i].audio,
            subtitle: mainTracks[i].subtitle,
            groupPath: mainTracks[i].groupPath,
            index: i,
          ),
      ];
      mainKeys.addAll(best.nodes.map((node) => node.key));
      main = WorkMainList(path: best.path, tracks: reindexed);
    }

    // 2) 专辑模式计划外目录树（字幕/歌词隐藏）。
    List<WorkFileNode> buildExtras(List<TrackNode> siblings) {
      final result = <WorkFileNode>[];
      for (final node in siblings) {
        if (node.isFolder) {
          final children = buildExtras(node.children);
          if (children.isEmpty) continue;
          result.add(_mergeChain(node.title, children));
        } else if (node.isAudio) {
          if (mainKeys.contains(node.key)) continue;
          final track = byKey[node.key];
          if (track == null) continue;
          result.add(WorkFileNode.audio(node, track));
        } else if (node.isScriptFile) {
          result.add(WorkFileNode.document(node));
        } else if (node.isImage) {
          result.add(WorkFileNode.image(node));
        }
      }
      return result;
    }

    // 3) 原始模式完整目录树（含字幕 / 图片，不翻译）。
    List<WorkFileNode> buildOriginal(List<TrackNode> siblings) {
      final result = <WorkFileNode>[];
      for (final node in siblings) {
        if (node.isFolder) {
          final children = buildOriginal(node.children);
          result.add(WorkFileNode.folder(node.title, children));
        } else if (node.isAudio) {
          final track = byKey[node.key];
          if (track == null) continue;
          result.add(WorkFileNode.audio(node, track));
        } else if (node.isText) {
          if (node.isSubtitleFile) {
            result.add(WorkFileNode.subtitle(node));
          } else {
            result.add(WorkFileNode.document(node));
          }
        } else if (node.isImage) {
          result.add(WorkFileNode.image(node));
        }
      }
      return result;
    }

    return WorkFilePlan(
      main: main,
      extras: buildExtras(nodes),
      original: buildOriginal(nodes),
      tracksByKey: byKey,
    );
  }

  /// 剪枝后 `/xx/yy/` 下没有除 yy 外的项目时，把两级目录折叠为一行 `xx/yy`。
  static WorkFileNode _mergeChain(String title, List<WorkFileNode> children) {
    var mergedTitle = title;
    var current = children;
    while (current.length == 1 && current.first.isFolder) {
      mergedTitle = '$mergedTitle / ${current.first.title}';
      current = current.first.children;
    }
    return WorkFileNode.folder(mergedTitle, current);
  }

  static int _scoreDir(
    _DirCandidate candidate,
    bool preferLossless,
    bool preferNoSe,
  ) {
    // 大目录优先（主要列表通常包含全部音轨）。
    var score = candidate.nodes.length * 100;
    // 偏好音频格式。
    var bestFormat = 0;
    for (final node in candidate.nodes) {
      final value = _formatScore(node.extension, preferLossless);
      if (value > bestFormat) bestFormat = value;
    }
    score += bestFormat * 6;
    // SE 偏好。
    score += _seScore(candidate.path, preferNoSe) * 8;
    return score;
  }

  static int _formatScore(String extension, bool preferLossless) {
    const lossless = ['.flac', '.wav'];
    const compressed = ['.mp3', '.m4a', '.aac', '.ogg', '.opus'];
    final preferred = preferLossless ? lossless : compressed;
    final other = preferLossless ? compressed : lossless;
    final ext = '.$extension'.toLowerCase();
    final p = preferred.indexOf(ext);
    if (p >= 0) return 6 - p;
    final o = other.indexOf(ext);
    if (o >= 0) return 1;
    return 0;
  }

  static int _seScore(List<String> path, bool preferNoSe) {
    if (path.isEmpty) return 0;
    final label = path.join('/').toLowerCase().replaceAll(' ', '');
    var score = 0;
    if (label.contains('无se') ||
        label.contains('無se') ||
        label.contains('nose') ||
        label.contains('no-se') ||
        label.contains('なし')) {
      score += 8;
    }
    if (label.contains('効果音') ||
        label.contains('效果音') ||
        label.contains('se有') ||
        label.contains('有se') ||
        label.contains('se付')) {
      score -= 8;
    }
    // 单独的 se 目录（含义不明确）按「有 SE」倾向处理。
    if (RegExp(r'(^|[^a-z])se([^a-z]|$)').hasMatch(label)) {
      score -= 4;
    }
    return preferNoSe ? score : -score;
  }
}

class _DirCandidate {
  _DirCandidate({required this.path});

  final List<String> path;
  final List<TrackNode> nodes = <TrackNode>[];
}
