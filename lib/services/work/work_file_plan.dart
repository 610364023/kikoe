import '../../data/models/track.dart';

/// 主列表：按「偏好音频格式 + 无 SE」挑选出的目录及其曲目。
class WorkMainList {
  const WorkMainList({required this.path, required this.tracks});

  /// 目录路径，例如 `['mp3', '无SE']`；根目录为空列表。
  final List<String> path;

  /// 主列表曲目（index 已按顺序重排，供播放使用）。
  final List<PlayableTrack> tracks;

  bool get isRoot => path.isEmpty;

  String get pathLabel => path.join(' / ');
}

/// 详情页文件索引：
/// - 原始模式默认展开的「偏好版本目录」（[preferredPath] / [preferredKeys]）；
/// - 播放全部 / 下载全部使用的 [main] 主列表；
/// - 文件 key → 可播放曲目映射。
class WorkFilePlan {
  WorkFilePlan({
    required this.main,
    required this.preferredPath,
    required this.preferredKeys,
    required this.tracksByKey,
    required this.nodes,
  });

  /// 主列表；无音频时为 null。
  final WorkMainList? main;

  /// 偏好版本目录路径（原始模式默认只展开这条路径上的文件夹）。
  final List<String> preferredPath;

  /// 偏好版本目录下（含子目录）所有文件的节点 key。
  final Set<String> preferredKeys;

  final Map<String, PlayableTrack> tracksByKey;

  /// 原始文件树（供原始模式渲染）。
  final List<TrackNode> nodes;

  List<PlayableTrack> get mainTracks => main?.tracks ?? const <PlayableTrack>[];

  /// 该目录路径是否位于偏好版本目录内（含自身）。
  bool isUnderPreferred(List<String> path) {
    if (path.length < preferredPath.length) return false;
    for (var i = 0; i < preferredPath.length; i++) {
      if (path[i] != preferredPath[i]) return false;
    }
    return true;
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

    // 1) 收集每个目录下的音频节点，用于挑选偏好版本目录。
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
    final preferredPath = best == null ? const <String>[] : best.path;
    final preferredKeys = <String>{};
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
      main = WorkMainList(path: best.path, tracks: reindexed);

      // 偏好目录下所有文件 key。
      void collect(List<TrackNode> siblings, List<String> path) {
        for (final node in siblings) {
          if (node.isFolder) {
            collect(node.children, [...path, node.title]);
          } else if (_isUnder(path, preferredPath)) {
            preferredKeys.add(node.key);
          }
        }
      }

      collect(nodes, const <String>[]);
    }

    return WorkFilePlan(
      main: main,
      preferredPath: preferredPath,
      preferredKeys: preferredKeys,
      tracksByKey: byKey,
      nodes: nodes,
    );
  }

  /// 是否是原始模式可多选的文件（音频 / 台本文档，字幕除外）。
  static bool isSelectableNode(TrackNode node) =>
      node.isAudio || node.isScriptFile;

  static bool _isUnder(List<String> path, List<String> parent) {
    if (path.length < parent.length) return false;
    for (var i = 0; i < parent.length; i++) {
      if (path[i] != parent[i]) return false;
    }
    return true;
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
