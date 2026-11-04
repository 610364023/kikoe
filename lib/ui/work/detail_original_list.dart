import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/download.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../services/work/work_file_plan.dart';
import '../../state/downloads_state.dart';
import '../translation/translated_text.dart';

/// 原始模式文件列表：完整文件树、统一行样式。
///
/// - 文件名/文件夹名默认显示译文（[TranslationScene.fileName]），可切原文；
/// - 默认只展开「偏好版本目录」（[WorkFilePlan.preferredPath]）路径上的文件夹；
/// - 树形引导线由 [_TreeGuidePainter] 自绘（竖线 + 圆角肘形），每层 18px；
/// - 每个目录渲染顺序：普通文件 → 图片卡片组 → 子目录；
/// - 同目录内「同名前缀」的字幕合并进音频行灰字，不再单独成行；
/// - 文件夹行显示子项概览（按类型统计）与「播放该目录音频」按钮（有直接音频时）。
class OriginalFileList extends StatefulWidget {
  const OriginalFileList({
    super.key,
    required this.work,
    required this.plan,
    required this.showOriginalNames,
    required this.selectionMode,
    required this.selectedKeys,
    required this.onToggleSelection,
    required this.onPlayTrack,
    required this.onPlayFolder,
    required this.onOpenDocument,
    required this.onOpenImage,
  });

  final Work work;
  final WorkFilePlan plan;
  final bool showOriginalNames;
  final bool selectionMode;
  final Set<String> selectedKeys;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<PlayableTrack> onPlayTrack;

  /// 播放某个目录的「直接音频子项」（按显示顺序）。
  final ValueChanged<List<PlayableTrack>> onPlayFolder;
  final ValueChanged<TrackNode> onOpenDocument;
  final ValueChanged<TrackNode> onOpenImage;

  @override
  State<OriginalFileList> createState() => _OriginalFileListState();
}

class _OriginalFileListState extends State<OriginalFileList> {
  final Set<String> _expanded = <String>{};
  bool _initialized = false;
  String _preferredSignature = '';

  @override
  void didUpdateWidget(covariant OriginalFileList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final signature = widget.plan.preferredPath.join('\u0000');
    if (_initialized && signature != _preferredSignature) {
      _initialized = false;
    }
  }

  void _ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    _preferredSignature = widget.plan.preferredPath.join('\u0000');
    _expanded
      ..clear()
      ..addAll(_prefixPaths(widget.plan.preferredPath));
  }

  static List<String> _prefixPaths(List<String> path) {
    final result = <String>[];
    final current = <String>[];
    for (final part in path) {
      current.add(part);
      result.add(current.join('\u0000'));
    }
    return result;
  }

  void _toggleFolder(String key) {
    setState(() {
      if (!_expanded.remove(key)) _expanded.add(key);
    });
  }

  @override
  Widget build(BuildContext context) {
    _ensureInitialized();
    final rows = <_TreeRow>[];
    _flatten(
      widget.plan.nodes,
      depth: 0,
      path: const <String>[],
      ancestorContinues: const <bool>[],
      rows: rows,
    );
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) => switch (rows[index]) {
        _FolderTreeRow row => _FolderRow(
          rowKey: row.key,
          node: row.node,
          depth: row.depth,
          ancestorContinues: row.ancestorContinues,
          hasNextSibling: row.hasNextSibling,
          expanded: _expanded.contains(row.key),
          showOriginalNames: widget.showOriginalNames,
          directAudioTracks: row.directAudioTracks,
          onTap: () => _toggleFolder(row.key),
          onPlayFolder: widget.onPlayFolder,
        ),
        _FileTreeRow row => _FileRow(
          node: row.node,
          track: widget.plan.tracksByKey[row.node.key],
          depth: row.depth,
          ancestorContinues: row.ancestorContinues,
          hasNextSibling: row.hasNextSibling,
          showOriginalNames: widget.showOriginalNames,
          selectionMode: widget.selectionMode,
          selected: widget.selectedKeys.contains(row.node.key),
          subtitleExt: row.subtitleExt,
          onToggleSelection: widget.onToggleSelection,
          onPlayTrack: widget.onPlayTrack,
          onOpenDocument: widget.onOpenDocument,
        ),
        _ImageGroupTreeRow row => _ImageGrid(
          work: widget.work,
          nodes: row.nodes,
          depth: row.depth,
          ancestorContinues: row.ancestorContinues,
          hasNextSibling: row.hasNextSibling,
          onOpenImage: widget.onOpenImage,
        ),
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 行构建：目录内排序 + 字幕合并 + 递归展开
  // ---------------------------------------------------------------------------

  void _flatten(
    List<TrackNode> nodes, {
    required int depth,
    required List<String> path,
    required List<bool> ancestorContinues,
    required List<_TreeRow> rows,
  }) {
    if (nodes.isEmpty) return;
    final merges = _matchSubtitles(nodes);
    final files = <TrackNode>[];
    final folders = <TrackNode>[];
    final images = <TrackNode>[];
    for (final node in nodes) {
      if (node.isFolder) {
        folders.add(node);
      } else if (node.isImage) {
        images.add(node);
      } else {
        if (merges.consumedKeys.contains(node.key)) continue;
        files.add(node);
      }
    }
    final entries = <Object>[
      ...files,
      if (images.isNotEmpty) images,
      ...folders,
    ];
    for (var i = 0; i < entries.length; i++) {
      final hasNext = i < entries.length - 1;
      final entry = entries[i];
      if (entry is List<TrackNode>) {
        rows.add(
          _ImageGroupTreeRow(
            nodes: entry,
            depth: depth,
            ancestorContinues: ancestorContinues,
            hasNextSibling: hasNext,
          ),
        );
        continue;
      }
      final node = entry as TrackNode;
      if (node.isFolder) {
        final folderPath = [...path, node.title];
        final key = folderPath.join('\u0000');
        final directAudio = <PlayableTrack>[
          for (final child in node.children)
            if (child.isAudio && widget.plan.tracksByKey[child.key] != null)
              widget.plan.tracksByKey[child.key]!,
        ];
        rows.add(
          _FolderTreeRow(
            key: key,
            node: node,
            depth: depth,
            ancestorContinues: ancestorContinues,
            hasNextSibling: hasNext,
            directAudioTracks: directAudio,
          ),
        );
        if (_expanded.contains(key)) {
          _flatten(
            node.children,
            depth: depth + 1,
            path: folderPath,
            ancestorContinues: <bool>[...ancestorContinues, hasNext],
            rows: rows,
          );
        }
      } else {
        rows.add(
          _FileTreeRow(
            node: node,
            depth: depth,
            ancestorContinues: ancestorContinues,
            hasNextSibling: hasNext,
            subtitleExt: merges.audioSuffixes[node.key],
          ),
        );
      }
    }
  }

  /// 同目录内字幕与音频「同名前缀」匹配结果。
  ///
  /// 音频行 key → 合并字幕的后缀（如 `.vtt`）；被合并的字幕 key 集合。
  static _SubtitleMergeResult _matchSubtitles(List<TrackNode> nodes) {
    final audios = <TrackNode>[
      for (final node in nodes)
        if (node.isAudio) node,
    ];
    if (audios.isEmpty) return const _SubtitleMergeResult();
    final audioStems = <String, String>{
      for (final audio in audios) audio.key: _audioStem(audio.title),
    };
    final audioSuffixes = <String, String>{};
    final consumedKeys = <String>{};
    for (final node in nodes) {
      if (!_isSubtitleNode(node)) continue;
      final subStem = _subtitleStem(node.title);
      if (subStem.isEmpty) continue;
      String? bestKey;
      var bestLength = 0;
      audioStems.forEach((key, stem) {
        if (stem.isEmpty) return;
        final equal = subStem == stem;
        final prefixed =
            subStem.length > stem.length &&
            subStem.startsWith(stem) &&
            _isSeparator(subStem.substring(stem.length, stem.length + 1));
        if (!equal && !prefixed) return;
        if (stem.length > bestLength) {
          bestLength = stem.length;
          bestKey = key;
        }
      });
      if (bestKey != null) {
        final ext = node.extension;
        audioSuffixes[bestKey!] = ext.isEmpty ? '.vtt' : '.$ext';
        consumedKeys.add(node.key);
      }
    }
    return _SubtitleMergeResult(
      audioSuffixes: audioSuffixes,
      consumedKeys: consumedKeys,
    );
  }

  static bool _isSubtitleNode(TrackNode node) {
    if (node.isSubtitleFile) return true;
    return _subtitleExtensions.any(node.title.toLowerCase().endsWith);
  }

  static String _audioStem(String title) {
    final lower = title.toLowerCase();
    for (final ext in _audioExtensions) {
      if (lower.endsWith(ext)) {
        return lower.substring(0, lower.length - ext.length).trim();
      }
    }
    return lower.trim();
  }

  static String _subtitleStem(String title) {
    var lower = title.toLowerCase().trim();
    for (final ext in _subtitleExtensions) {
      if (lower.endsWith(ext)) {
        lower = lower.substring(0, lower.length - ext.length);
        break;
      }
    }
    for (final ext in _audioExtensions) {
      if (lower.endsWith(ext)) {
        lower = lower.substring(0, lower.length - ext.length);
        break;
      }
    }
    return lower.trim();
  }

  static bool _isSeparator(String char) => const <String>{
    '.',
    '-',
    '_',
    ' ',
    '(',
    '（',
    '[',
    '【',
    '　',
  }.contains(char);

  static const List<String> _audioExtensions = <String>[
    '.mp3',
    '.wav',
    '.flac',
    '.m4a',
    '.ogg',
    '.opus',
    '.aac',
  ];

  static const List<String> _subtitleExtensions = <String>[
    '.vtt',
    '.lrc',
    '.srt',
    '.ass',
    '.ssa',
  ];
}

/// 字幕合并结果：音频行 → 字幕后缀；需隐藏的字幕行 key。
class _SubtitleMergeResult {
  const _SubtitleMergeResult({
    this.audioSuffixes = const <String, String>{},
    this.consumedKeys = const <String>{},
  });

  final Map<String, String> audioSuffixes;
  final Set<String> consumedKeys;
}

// ---------------------------------------------------------------------------
// 行数据
// ---------------------------------------------------------------------------

sealed class _TreeRow {
  const _TreeRow({
    required this.depth,
    required this.ancestorContinues,
    required this.hasNextSibling,
  });

  final int depth;

  /// 每个祖先层级（index=祖先深度）是否有后续兄弟。
  final List<bool> ancestorContinues;

  /// 当前节点是否是同层最后一个。
  final bool hasNextSibling;
}

class _FolderTreeRow extends _TreeRow {
  const _FolderTreeRow({
    required this.key,
    required this.node,
    required super.depth,
    required super.ancestorContinues,
    required super.hasNextSibling,
    required this.directAudioTracks,
  });

  final String key;
  final TrackNode node;
  final List<PlayableTrack> directAudioTracks;
}

class _FileTreeRow extends _TreeRow {
  const _FileTreeRow({
    required this.node,
    required super.depth,
    required super.ancestorContinues,
    required super.hasNextSibling,
    this.subtitleExt,
  });

  final TrackNode node;

  /// 合并进该音频行的字幕后缀（如 `.vtt`）；null 表示无合并字幕。
  final String? subtitleExt;
}

class _ImageGroupTreeRow extends _TreeRow {
  const _ImageGroupTreeRow({
    required this.nodes,
    required super.depth,
    required super.ancestorContinues,
    required super.hasNextSibling,
  });

  final List<TrackNode> nodes;
}

// ---------------------------------------------------------------------------
// 树形引导线
// ---------------------------------------------------------------------------

const double _baseIndent = 12;
const double _indentStep = 18;
const int _maxGuideDepth = 6;

double _visualDepth(int depth) =>
    depth <= 0 ? 0 : math.min(depth, _maxGuideDepth).toDouble();

double _contentIndent(int depth) =>
    _baseIndent + _visualDepth(depth) * _indentStep;

/// 自绘圆滑树形引导线：祖先竖线 + 当前行圆角肘形。
class _TreeGuidePainter extends CustomPainter {
  const _TreeGuidePainter({
    required this.depth,
    required this.ancestorContinues,
    required this.hasNextSibling,
    required this.color,
    this.showElbow = true,
  });

  final int depth;
  final List<bool> ancestorContinues;
  final bool hasNextSibling;
  final Color color;

  /// 是否为当前行绘制「转向内容」的肘形；图片卡片组等非单行内容关闭。
  final bool showElbow;

  @override
  void paint(Canvas canvas, Size size) {
    final visual = _visualDepth(depth).toInt();
    if (visual <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // 祖先竖线：index l（1..visual-1）对应祖先是否有后续兄弟。
    for (var level = 1; level < visual; level++) {
      if (level < ancestorContinues.length && ancestorContinues[level]) {
        final x = 3 + _indentStep * level;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
    }
    final x = 3 + _indentStep * visual;
    const centerY = 20.0;
    if (hasNextSibling) {
      // 非末尾兄弟：竖线贯穿整行，保证子树与后续兄弟相连。
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      if (showElbow) {
        canvas.drawLine(
          Offset(x, centerY),
          Offset(_contentIndent(depth), centerY),
          paint,
        );
      }
      return;
    }
    if (!showElbow) {
      // 非单行内容（如图片卡片组）且无后续兄弟：画半截竖线收口，避免悬空。
      canvas.drawLine(Offset(x, 0), Offset(x, centerY), paint);
      return;
    }
    // 末尾兄弟：竖线到内容垂直中心附近后圆角转向水平指向内容。
    final path = Path()..moveTo(x, 0);
    if (centerY > 5) path.lineTo(x, centerY - 5);
    path.quadraticBezierTo(x, centerY, x + 5, centerY);
    path.lineTo(_contentIndent(depth), centerY);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _TreeGuidePainter oldDelegate) =>
      oldDelegate.depth != depth ||
      oldDelegate.hasNextSibling != hasNextSibling ||
      oldDelegate.showElbow != showElbow ||
      oldDelegate.color != color ||
      !_listEquals(oldDelegate.ancestorContinues, ancestorContinues);

  static bool _listEquals(List<bool> a, List<bool> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 行外壳：自绘引导线 + 行内容 + 自适应缩进的分割线。
class _TreeRowShell extends StatelessWidget {
  const _TreeRowShell({
    required this.depth,
    required this.ancestorContinues,
    required this.hasNextSibling,
    required this.child,
    this.dividerKey,
  });

  final int depth;
  final List<bool> ancestorContinues;
  final bool hasNextSibling;
  final Widget child;
  final Key? dividerKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _TreeGuidePainter(
        depth: depth,
        ancestorContinues: ancestorContinues,
        hasNextSibling: hasNextSibling,
        color: scheme.outlineVariant.withValues(alpha: 0.45),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          child,
          Divider(
            key: dividerKey,
            height: 0.6,
            thickness: 0.6,
            indent: depth == 0 ? 16 : _contentIndent(depth),
            endIndent: 12,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ],
      ),
    );
  }
}

/// 文件名/文件夹名：默认译文（fileName 场景），可切原文；不截断。
class _TranslatedName extends StatelessWidget {
  const _TranslatedName({
    required this.text,
    required this.showOriginal,
    this.style,
  });

  final String text;
  final bool showOriginal;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (showOriginal || text.trim().isEmpty) {
      return Text(text, softWrap: true, style: style);
    }
    return AutoTranslatedText(
      text: text,
      scene: TranslationScene.fileName,
      style: style,
      showOriginal: false,
    );
  }
}

// ---------------------------------------------------------------------------
// 文件夹行
// ---------------------------------------------------------------------------

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.rowKey,
    required this.node,
    required this.depth,
    required this.ancestorContinues,
    required this.hasNextSibling,
    required this.expanded,
    required this.showOriginalNames,
    required this.directAudioTracks,
    required this.onTap,
    required this.onPlayFolder,
  });

  final String rowKey;
  final TrackNode node;
  final int depth;
  final List<bool> ancestorContinues;
  final bool hasNextSibling;
  final bool expanded;
  final bool showOriginalNames;
  final List<PlayableTrack> directAudioTracks;
  final VoidCallback onTap;
  final ValueChanged<List<PlayableTrack>> onPlayFolder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
      height: 1.35,
    );
    return _TreeRowShell(
      depth: depth,
      ancestorContinues: ancestorContinues,
      hasNextSibling: hasNextSibling,
      dividerKey: ValueKey<String>('detail-row-divider-$rowKey'),
      child: InkWell(
        key: ValueKey<String>('detail-folder-row-$rowKey'),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(_contentIndent(depth), 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                key: ValueKey<String>('detail-folder-icon-$rowKey'),
                expanded ? Icons.folder_open_rounded : Icons.folder_rounded,
                size: 22,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TranslatedName(
                      text: node.title,
                      showOriginal: showOriginalNames,
                      style: style,
                    ),
                    const SizedBox(height: 3),
                    _FolderOverview(children: node.children),
                  ],
                ),
              ),
              if (directAudioTracks.isNotEmpty) ...[
                const SizedBox(width: 6),
                IconButton(
                  key: ValueKey<String>('detail-folder-play-$rowKey'),
                  tooltip: '播放该目录音频',
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onPressed: () => onPlayFolder(directAudioTracks),
                  icon: Icon(
                    Icons.play_circle_outline_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 子项概览：按类型统计直接子项（文件夹/音频/字幕/视频/图片/文本）。
class _FolderOverview extends StatelessWidget {
  const _FolderOverview({required this.children});

  final List<TrackNode> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) {
      return Text(
        '空目录',
        style: TextStyle(
          fontSize: 11,
          height: 1.2,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }
    var folders = 0;
    var audios = 0;
    var subtitles = 0;
    var videos = 0;
    var images = 0;
    var texts = 0;
    for (final node in children) {
      if (node.isFolder) {
        folders += 1;
      } else if (node.isAudio) {
        audios += 1;
      } else if (_OriginalFileListState._isSubtitleNode(node)) {
        subtitles += 1;
      } else if (_isVideoNode(node)) {
        videos += 1;
      } else if (node.isImage) {
        images += 1;
      } else {
        texts += 1;
      }
    }
    final entries = <_OverviewEntry>[
      if (folders > 0)
        _OverviewEntry(icon: Icons.folder_rounded, count: folders),
      if (audios > 0)
        _OverviewEntry(icon: Icons.music_note_rounded, count: audios),
      if (subtitles > 0)
        _OverviewEntry(icon: Icons.subtitles_rounded, count: subtitles),
      if (videos > 0)
        _OverviewEntry(icon: Icons.movie_rounded, count: videos),
      if (images > 0)
        _OverviewEntry(icon: Icons.image_rounded, count: images),
      if (texts > 0)
        _OverviewEntry(icon: Icons.description_rounded, count: texts),
    ];
    // 可读文案按「音频 · 字幕 · 视频 · 图片 · 文本 · 文件夹」顺序，便于语义化。
    final semanticsParts = <String>[
      if (audios > 0) '$audios 个音频',
      if (subtitles > 0) '$subtitles 个字幕',
      if (videos > 0) '$videos 个视频',
      if (images > 0) '$images 个图片',
      if (texts > 0) '$texts 个文本',
      if (folders > 0) '$folders 个文件夹',
    ];
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final textStyle = TextStyle(fontSize: 11, height: 1.2, color: color);
    return Semantics(
      label: semanticsParts.join(' · '),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final entry in entries)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  entry.icon,
                  size: 12,
                  color: color.withValues(alpha: 0.85),
                ),
                const SizedBox(width: 3),
                Text('${entry.count}', style: textStyle),
              ],
            ),
        ],
      ),
    );
  }

  static bool _isVideoNode(TrackNode node) {
    if (node.type == 'video') return true;
    const videoExt = <String>['.mp4', '.mkv', '.webm', '.avi', '.mov', '.m4v'];
    final lower = node.title.toLowerCase();
    return videoExt.any(lower.endsWith);
  }
}

class _OverviewEntry {
  const _OverviewEntry({required this.icon, required this.count});

  final IconData icon;
  final int count;
}

// ---------------------------------------------------------------------------
// 文件行
// ---------------------------------------------------------------------------

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.node,
    required this.track,
    required this.depth,
    required this.ancestorContinues,
    required this.hasNextSibling,
    required this.showOriginalNames,
    required this.selectionMode,
    required this.selected,
    required this.subtitleExt,
    required this.onToggleSelection,
    required this.onPlayTrack,
    required this.onOpenDocument,
  });

  final TrackNode node;
  final PlayableTrack? track;
  final int depth;
  final List<bool> ancestorContinues;
  final bool hasNextSibling;
  final bool showOriginalNames;
  final bool selectionMode;
  final bool selected;
  final String? subtitleExt;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<PlayableTrack> onPlayTrack;
  final ValueChanged<TrackNode> onOpenDocument;

  bool get _selectable => track != null || node.isScriptFile;

  void _handleTap(BuildContext context) {
    if (selectionMode) {
      if (_selectable) onToggleSelection(node.key);
      return;
    }
    if (track != null) {
      onPlayTrack(track!);
    } else if (node.isScriptFile) {
      onOpenDocument(node);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      height: 1.35,
      fontWeight: selectionMode && selected ? FontWeight.w600 : null,
    );
    return _TreeRowShell(
      depth: depth,
      ancestorContinues: ancestorContinues,
      hasNextSibling: hasNextSibling,
      dividerKey: ValueKey<String>('detail-row-divider-${node.key}'),
      child: Material(
        color: selected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
            : Colors.transparent,
        child: InkWell(
          key: ValueKey<String>('detail-file-row-${node.key}'),
          onTap: () => _handleTap(context),
          onLongPress: _selectable ? () => onToggleSelection(node.key) : null,
          child: Padding(
            padding: EdgeInsets.fromLTRB(_contentIndent(depth), 10, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selectionMode && _selectable)
                  Padding(
                    padding: const EdgeInsets.only(top: 1, right: 7),
                    child: Icon(
                      selected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 19,
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    node.isAudio
                        ? Icons.music_note_rounded
                        : _fileTypeIcon(node),
                    size: 22,
                    color: node.isAudio
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _TranslatedName(
                        text: node.title,
                        showOriginal: showOriginalNames,
                        style: style,
                      ),
                      const SizedBox(height: 4),
                      _FileMetaLine(
                        key: ValueKey<String>('detail-file-meta-${node.key}'),
                        node: node,
                        track: track,
                        subtitleExt: subtitleExt,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 文件灰字元信息行：类型图标 + 大小 + 时长（音频）+ 合并字幕后缀 + 下载状态。
class _FileMetaLine extends StatelessWidget {
  const _FileMetaLine({
    super.key,
    required this.node,
    required this.track,
    this.subtitleExt,
  });

  final TrackNode node;
  final PlayableTrack? track;
  final String? subtitleExt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final sizeBytes = node.sizeBytes;
    final sizeLabel = sizeBytes != null && sizeBytes > 0
        ? FormatUtils.bytes(sizeBytes)
        : '—';
    final duration = track?.duration ?? Duration.zero;
    final parts = <String>[
      sizeLabel,
      if (duration.inSeconds > 0) FormatUtils.duration(duration),
    ];
    final ext = subtitleExt;
    return Row(
      children: [
        Icon(
          _fileTypeIcon(node),
          size: 12,
          color: color.withValues(alpha: 0.8),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            parts.join(' · '),
            softWrap: true,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontSize: 11,
              height: 1.2,
            ),
          ),
        ),
        if (ext != null && ext.isNotEmpty) ...[
          const SizedBox(width: 5),
          Icon(
            Icons.subtitles_rounded,
            size: 12,
            color: color.withValues(alpha: 0.8),
          ),
          const SizedBox(width: 2),
          Text(
            ext,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontSize: 11,
              height: 1.2,
            ),
          ),
        ],
        if (track != null) ...[
          const SizedBox(width: 6),
          _MetaDownloadStatus(track: track!),
        ],
      ],
    );
  }
}

IconData _fileTypeIcon(TrackNode node) {
  final lower = node.title.toLowerCase();
  const audioExt = <String>[
    '.mp3',
    '.wav',
    '.flac',
    '.m4a',
    '.ogg',
    '.opus',
    '.aac',
  ];
  const videoExt = <String>['.mp4', '.mkv', '.webm', '.avi', '.mov', '.m4v'];
  const imageExt = <String>['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'];
  const subtitleExt = <String>['.vtt', '.lrc', '.srt', '.ass', '.ssa'];
  const textExt = <String>['.txt', '.md', '.rtf', '.html', '.htm', '.json'];
  bool has(List<String> exts) => exts.any(lower.endsWith);
  if (node.isAudio || has(audioExt)) return Icons.music_note_rounded;
  if (node.type == 'video' || has(videoExt)) return Icons.movie_rounded;
  if (node.isImage || has(imageExt)) return Icons.image_rounded;
  if (node.isSubtitleFile || has(subtitleExt)) {
    return Icons.subtitles_rounded;
  }
  if (node.isText || has(textExt)) return Icons.description_rounded;
  return Icons.insert_drive_file_rounded;
}

// ---------------------------------------------------------------------------
// 图片卡片流
// ---------------------------------------------------------------------------

/// 同一目录的图片文件收拢为卡片流（放在普通文件之后、子目录之前）。
class _ImageGrid extends StatelessWidget {
  const _ImageGrid({
    required this.work,
    required this.nodes,
    required this.depth,
    required this.ancestorContinues,
    required this.hasNextSibling,
    required this.onOpenImage,
  });

  final Work work;
  final List<TrackNode> nodes;
  final int depth;
  final List<bool> ancestorContinues;
  final bool hasNextSibling;
  final ValueChanged<TrackNode> onOpenImage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _TreeGuidePainter(
        depth: depth,
        ancestorContinues: ancestorContinues,
        hasNextSibling: hasNextSibling,
        showElbow: false,
        color: scheme.outlineVariant.withValues(alpha: 0.45),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(_contentIndent(depth), 4, 16, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 8.0;
            final width = constraints.maxWidth;
            final columns = width >= 720 ? 4 : 3;
            final cardWidth = math.max(
              64.0,
              (width - spacing * (columns - 1)) / columns,
            );
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final node in nodes)
                  _ImageCard(
                    key: ValueKey<String>('detail-image-card-${node.key}'),
                    work: work,
                    node: node,
                    width: cardWidth,
                    onTap: () => onOpenImage(node),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ImageCard extends StatelessWidget {
  const _ImageCard({
    super.key,
    required this.work,
    required this.node,
    required this.width,
    required this.onTap,
  });

  final Work work;
  final TrackNode node;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final services = context.read<AppServices>();
    final raw = node.mediaStreamUrl ?? node.mediaDownloadUrl ?? '';
    final url = raw.trim().isEmpty ? '' : services.api.resolveMediaUrl(raw);
    final blur = work.nsfw && services.settings.blurNsfwCovers;
    final image = Container(
      height: math.max(96.0, width * 0.75),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: url.isEmpty
          ? Icon(
              Icons.image_not_supported_outlined,
              color: theme.colorScheme.onSurfaceVariant,
            )
          : CachedNetworkImage(
              imageUrl: url,
              httpHeaders: services.api.authHeadersFor(url),
              fit: BoxFit.contain,
              placeholder: (_, __) => const SizedBox.shrink(),
              errorWidget: (_, __, ___) => Icon(
                Icons.broken_image_outlined,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
    );
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (blur)
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: image,
              )
            else
              image,
            const SizedBox(height: 5),
            Text(
              node.title,
              softWrap: true,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 11,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 下载状态
// ---------------------------------------------------------------------------

/// 灰字行里的下载状态小图标（已下载 / 下载中 / 失败；未下载不显示）。
class _MetaDownloadStatus extends StatelessWidget {
  const _MetaDownloadStatus({required this.track});

  final PlayableTrack track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<DownloadsState, _TrackDownloadState>(
      selector: (_, state) => _TrackDownloadState(
        task: state.taskFor(track.key),
        downloaded: state.isTrackDownloaded(track.key),
      ),
      builder: (context, state, _) {
        final task = state.task;
        if (state.downloaded) {
          return Tooltip(
            message: '已下载',
            child: Icon(
              Icons.download_done_rounded,
              size: 13,
              color: theme.colorScheme.primary,
            ),
          );
        }
        if (task != null && task.status.isActive) {
          return SizedBox(
            width: 12,
            height: 12,
            child: Tooltip(
              message: '下载中',
              child: CircularProgressIndicator(
                value: task.totalBytes > 0
                    ? task.progress.clamp(0.0, 1.0)
                    : null,
                strokeWidth: 1.8,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          );
        }
        if (task != null && task.status == DownloadStatus.failed) {
          return Tooltip(
            message: task.error ?? '下载失败',
            child: Icon(
              Icons.error_outline_rounded,
              size: 13,
              color: theme.colorScheme.error,
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }
}

class _TrackDownloadState {
  const _TrackDownloadState({required this.task, required this.downloaded});

  final DownloadTask? task;
  final bool downloaded;

  @override
  bool operator ==(Object other) =>
      other is _TrackDownloadState &&
      identical(other.task, task) &&
      other.downloaded == downloaded;

  @override
  int get hashCode => Object.hash(identityHashCode(task), downloaded);
}
