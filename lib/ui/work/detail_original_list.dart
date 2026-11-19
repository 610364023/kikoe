import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/download.dart';
import '../../data/models/track.dart';
import '../../services/translation/translation_models.dart';
import '../../services/work/work_file_plan.dart';
import '../../state/asr_state.dart';
import '../../state/downloads_state.dart';
import '../translation/translated_text.dart';

/// 原始模式文件列表：完整文件树、统一文件行样式。
///
/// - 层级只用左侧缩进表达：不再绘制树形引导线/连接线；
/// - 缩进随可见深度自适应：可见最深层级 <= 3 时每层固定 30dp（子项标题与
///   父文件夹名对齐）；更深时整表切换为相对缩进（每层 = 3×30 / 可见最深层级），
///   最深层总缩进恒为 90dp；切换时行缩进与分隔线缩进在 180ms 内平滑过渡；
/// - 文件行（音频/字幕/文本）文件名前不显示大的类型图标，类型只在副行小图标体现；
/// - 图片文件行在行首额外显示 40dp 预览缩略图（懒加载、失败占位，点击仍打开图集）；
/// - 文件主行与副行用字号/字重/颜色区分层级；副行保留小类型图标；
/// - 文件名/文件夹名默认显示译文（[TranslationScene.fileName]），可切原文；
/// - 默认只展开「偏好版本目录」（[WorkFilePlan.preferredPath]）路径上的文件夹；
/// - 每个目录渲染顺序：普通文件（含图片）→ 子目录；
/// - 文件夹行用「文件夹/打开文件夹」Material 图标提示展开状态（不用 chevron），
///   展开与收起使用同一图标颜色（仅形状变化），副行子项概览把「子文件夹」空心
///   图标放在最后，可播放该目录直接音频；
/// - 文件夹行复用文件行的行高/上下内边距/主行字号与配色，只把标题字重调轻，
///   行首文件夹图标在整行（含副行）中垂直居中；
/// - 相邻两行之间的分隔线缩进取「较浅一层」（= 相邻两行应有线长中更长的一条），
///   保证某行上下的分隔线都能覆盖该行、较深行也不会被横穿；
/// - 同目录内「同名前缀」的字幕合并进音频行灰字，不再单独成行；合并显示的
///   字幕扩展名不带前导点（如 `vtt`）；
/// - 音频副行把「已有 ASR 字幕」与下载状态小图标内联在灰字元信息末尾
///   （跟随文字换行，不再单独贴在行尾右侧）。
class OriginalFileList extends StatefulWidget {
  const OriginalFileList({
    super.key,
    required this.plan,
    required this.showOriginalNames,
    required this.selectionMode,
    required this.selectedKeys,
    required this.onToggleSelection,
    required this.onPlayTrack,
    required this.onPlayFolder,
    required this.onOpenDocument,
    required this.onOpenImage,
    this.blurImagePreviews = false,
  });

  final WorkFilePlan plan;
  final bool showOriginalNames;
  final bool selectionMode;
  final Set<String> selectedKeys;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<PlayableTrack> onPlayTrack;

  /// 播放某个目录的「直接音频子项」（按显示顺序）。
  final ValueChanged<List<PlayableTrack>> onPlayFolder;
  final ValueChanged<TrackNode> onOpenDocument;

  /// 点击图片行（与普通文件行同样式，仅行为上仍打开图集）。
  final ValueChanged<TrackNode> onOpenImage;

  /// 图片行预览缩略图是否按设置模糊（NSFW 作品）。
  final bool blurImagePreviews;

  @override
  State<OriginalFileList> createState() => _OriginalFileListState();
}

class _OriginalFileListState extends State<OriginalFileList> {
  final Set<String> _expanded = <String>{};
  bool _initialized = false;
  String _preferredSignature = '';

  /// 当前可见行（已按展开状态拍平）；SliverAnimatedList 的插入 / 移除期间
  /// 也始终是「最终形态」，动画由列表按索引区间负责。
  List<_TreeRow> _rows = <_TreeRow>[];
  GlobalKey<SliverAnimatedListState> _listKey =
      GlobalKey<SliverAnimatedListState>();

  /// 目录展开 / 收起动画时长。
  static const Duration _expandDuration = Duration(milliseconds: 180);

  @override
  void didUpdateWidget(covariant OriginalFileList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final signature = widget.plan.preferredPath.join('\u0000');
    // 文件树重新加载（节点列表换了对象）或偏好目录变化时，整体重建行列表。
    final nodesChanged = !identical(oldWidget.plan.nodes, widget.plan.nodes);
    if (_initialized && (signature != _preferredSignature || nodesChanged)) {
      _initialized = false;
      _rows = <_TreeRow>[];
      _listKey = GlobalKey<SliverAnimatedListState>();
    }
  }

  void _ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    _preferredSignature = widget.plan.preferredPath.join('\u0000');
    _expanded
      ..clear()
      ..addAll(_prefixPaths(widget.plan.preferredPath));
    _rows = _computeRows();
  }

  List<_TreeRow> _computeRows() {
    final rows = <_TreeRow>[];
    _flatten(widget.plan.nodes, depth: 0, path: const <String>[], rows: rows);
    return rows;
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
    final before = List<_TreeRow>.of(_rows);
    setState(() {
      if (!_expanded.remove(key)) _expanded.add(key);
    });
    _syncAnimatedRows(before, _computeRows());
  }

  /// 行唯一标识：目录用路径、文件用节点 key，用于 diff 展开 / 收起的区间。
  static String _rowKey(_TreeRow row) => switch (row) {
    _FolderTreeRow row => 'f:${row.key}',
    _FileTreeRow row => 'x:${row.node.key}',
  };

  int _dividerDepthFor(_TreeRow row, int nextDepth) =>
      nextDepth < row.depth ? nextDepth : row.depth;

  /// 当前可见行（已展开部分）中的最深层级；空列表按第 0 层处理。
  static int _maxVisibleDepth(List<_TreeRow> rows) {
    var maxDepth = 0;
    for (final row in rows) {
      if (row.depth > maxDepth) maxDepth = row.depth;
    }
    return maxDepth;
  }

  /// 把「展开 / 收起后的可见行」同步到 [SliverAnimatedList]：
  /// 中间连续变化区间逐个插入 / 移除，配合 [SizeTransition] 形成展开动画；
  /// 未变化的前后缀不动，动画期间列表仍按需构建（不一次性构建整棵树）。
  void _syncAnimatedRows(List<_TreeRow> before, List<_TreeRow> after) {
    final listState = _listKey.currentState;
    if (listState == null) {
      setState(() => _rows = after);
      return;
    }
    var start = 0;
    while (start < before.length &&
        start < after.length &&
        _rowKey(before[start]) == _rowKey(after[start])) {
      start++;
    }
    var beforeEnd = before.length - 1;
    var afterEnd = after.length - 1;
    while (beforeEnd >= start &&
        afterEnd >= start &&
        _rowKey(before[beforeEnd]) == _rowKey(after[afterEnd])) {
      beforeEnd--;
      afterEnd--;
    }
    final removed = beforeEnd - start + 1;
    final inserted = afterEnd - start + 1;
    // 移除动画期间的行仍按「移除前」的步长绘制，避免收缩中的行缩进跳变。
    final removedIndentStep = treeIndentStepForDepth(_maxVisibleDepth(before));
    setState(() => _rows = after);
    if (removed <= 0 && inserted <= 0) return;
    // 先移除旧行（动画收缩），再插入新行（动画展开）。
    for (var i = 0; i < removed; i++) {
      final removedRow = before[start + i];
      final nextDepth = start + i + 1 < before.length
          ? before[start + i + 1].depth
          : removedRow.depth;
      final dividerDepth = _dividerDepthFor(removedRow, nextDepth);
      listState.removeItem(
        start,
        (context, animation) => _buildAnimatedRow(
          removedRow,
          dividerDepth,
          animation,
          removedIndentStep,
        ),
        duration: _expandDuration,
      );
    }
    for (var i = 0; i < inserted; i++) {
      listState.insertItem(start + i, duration: _expandDuration);
    }
  }

  Widget _buildAnimatedRow(
    _TreeRow row,
    int dividerDepth,
    Animation<double> animation,
    double indentStep,
  ) {
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return SizeTransition(
      sizeFactor: curved,
      axisAlignment: -1,
      child: FadeTransition(
        opacity: curved,
        child: _buildRow(row, dividerDepth, indentStep),
      ),
    );
  }

  Widget _buildRow(_TreeRow row, int dividerDepth, double indentStep) {
    return switch (row) {
      _FolderTreeRow row => _FolderRow(
        rowKey: row.key,
        node: row.node,
        depth: row.depth,
        dividerDepth: dividerDepth,
        indentStep: indentStep,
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
        dividerDepth: dividerDepth,
        indentStep: indentStep,
        showOriginalNames: widget.showOriginalNames,
        selectionMode: widget.selectionMode,
        selected: widget.selectedKeys.contains(row.node.key),
        subtitleExt: row.subtitleExt,
        blurImagePreview: widget.blurImagePreviews,
        onToggleSelection: widget.onToggleSelection,
        onPlayTrack: widget.onPlayTrack,
        onOpenDocument: widget.onOpenDocument,
        onOpenImage: widget.onOpenImage,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    _ensureInitialized();
    // 可见最深层级决定整表缩进步长（展开 / 收起会改变它）：
    // <= 3 层用固定 30dp，更深时用 90 / 最深层级的相对步长。
    final indentStep = treeIndentStepForDepth(_maxVisibleDepth(_rows));
    return SliverAnimatedList(
      key: _listKey,
      initialItemCount: _rows.length,
      itemBuilder: (context, index, animation) {
        final row = _rows[index];
        // 分隔线缩进取「相邻两行中较浅的一层」：缩进越深线越短，所以两行中
        // 较浅者的线更长、可同时覆盖本行与下一行；最后一行按自身层级收尾。
        final nextDepth = index + 1 < _rows.length
            ? _rows[index + 1].depth
            : row.depth;
        return _buildAnimatedRow(
          row,
          _dividerDepthFor(row, nextDepth),
          animation,
          indentStep,
        );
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
    required List<_TreeRow> rows,
  }) {
    if (nodes.isEmpty) return;
    final merges = _matchSubtitles(nodes);
    final files = <TrackNode>[];
    final folders = <TrackNode>[];
    for (final node in nodes) {
      if (node.isFolder) {
        folders.add(node);
      } else {
        if (merges.consumedKeys.contains(node.key)) continue;
        // 图片与音频/文本同样作为普通文件行参与排序，不再单独成组。
        files.add(node);
      }
    }
    final entries = <TrackNode>[...files, ...folders];
    for (final node in entries) {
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
            directAudioTracks: directAudio,
          ),
        );
        if (_expanded.contains(key)) {
          _flatten(
            node.children,
            depth: depth + 1,
            path: folderPath,
            rows: rows,
          );
        }
      } else {
        rows.add(
          _FileTreeRow(
            node: node,
            depth: depth,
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
        // 合并显示的后缀不带前导点（如 `vtt`）。
        audioSuffixes[bestKey!] = ext.isEmpty ? 'vtt' : ext;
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
  const _TreeRow({required this.depth});

  final int depth;
}

class _FolderTreeRow extends _TreeRow {
  const _FolderTreeRow({
    required this.key,
    required this.node,
    required super.depth,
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
    this.subtitleExt,
  });

  final TrackNode node;

  /// 合并进该音频行的字幕后缀（如 `vtt`，不带前导点）；null 表示无合并字幕。
  final String? subtitleExt;
}

// ---------------------------------------------------------------------------
// 缩进：目录层级只由左侧缩进表达（无树形引导线）
// ---------------------------------------------------------------------------

/// 递归第 0 层（根层）的左侧基础缩进。
const double _baseIndent = 16;

/// 文件夹行首图标尺寸。
const double _folderIconSize = 20;

/// 文件夹图标与其名称之间的间距（用户反馈：适当调大更美观）。
const double _folderIconGap = 10;

/// 浅树使用的固定每层缩进步长 = 文件夹图标宽 + 图标与名称间距，
/// 使子项标题与父文件夹名左对齐（图片行预览缩略图也随缩进对齐）。
const double _fixedIndentStep = _folderIconSize + _folderIconGap;

/// 固定步长适用的最大可见层级：更深时整表切换为相对缩进，避免很深目录
/// 把文件标题挤到屏幕右侧。
const int _fixedIndentMaxDepth = 3;

/// 相对缩进模式下最深层级的总缩进：恒等于 3 个固定步长（90dp）。
const double _relativeIndentTotal = _fixedIndentStep * _fixedIndentMaxDepth;

/// 行缩进 / 分隔线缩进在可见最深层级变化时的过渡动画。
const Duration _indentAnimationDuration = Duration(milliseconds: 180);
const Curve _indentAnimationCurve = Curves.easeOutCubic;

/// 按当前可见最深层级（根层为 0）计算每一层的缩进步长。
///
/// - [maxDepth] <= 3：固定 30dp，子项标题与父文件夹名对齐；
/// - [maxDepth] > 3：相对步长 = 3 × 30 / [maxDepth]，最深层级的绝对额外缩进
///   恒为 90dp（例如 4 层 → 22.5dp，6 层 → 15dp）；
/// - 层数极大时步长很小但恒为正，不会出现负值 / NaN / 溢出。
@visibleForTesting
double treeIndentStepForDepth(int maxDepth) {
  if (maxDepth <= _fixedIndentMaxDepth) return _fixedIndentStep;
  return _relativeIndentTotal / maxDepth;
}

double _contentIndent(int depth, double indentStep) {
  final visual = depth <= 0 ? 0 : depth;
  return _baseIndent + visual * indentStep;
}

/// 行内容上下内边距：文件行与文件夹行共用，保证两种行的行间距一致。
const double _rowVerticalPadding = 6;

/// 行内容缩进 + 右侧留白：文件行/文件夹行共用同一套边距。
EdgeInsets _rowPadding(int depth, double indentStep) => EdgeInsets.fromLTRB(
  _contentIndent(depth, indentStep),
  _rowVerticalPadding,
  12,
  _rowVerticalPadding,
);

/// 主行（文件名/文件夹名）基础文字样式：两种行共用字号/行高/颜色，
/// 字重由各自的语义决定（文件夹标题 w600 更重，文件标题 w500）。
TextStyle _mainTitleStyle(ThemeData theme) =>
    (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: 14,
      color: theme.colorScheme.onSurface,
      height: 1.3,
    );

/// 行外壳：行内容 + 与缩进对齐的细分隔线。
class _TreeRowShell extends StatelessWidget {
  const _TreeRowShell({
    required this.dividerDepth,
    required this.indentStep,
    required this.child,
    this.dividerKey,
  });

  /// 分隔线缩进使用的层级（取相邻两行中较浅者 = 线长更长的一条）。
  final int dividerDepth;

  /// 当前整表使用的每层缩进步长。
  final double indentStep;

  final Widget child;
  final Key? dividerKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        child,
        // 分隔线与行内容使用同一步长：可见最深层级变化时线长同步平滑过渡。
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: _contentIndent(dividerDepth, indentStep)),
          duration: _indentAnimationDuration,
          curve: _indentAnimationCurve,
          builder: (context, indent, _) => Divider(
            key: dividerKey,
            height: 0.6,
            thickness: 0.6,
            indent: indent,
            endIndent: 12,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ],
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
    required this.dividerDepth,
    required this.indentStep,
    required this.expanded,
    required this.showOriginalNames,
    required this.directAudioTracks,
    required this.onTap,
    required this.onPlayFolder,
  });

  final String rowKey;
  final TrackNode node;
  final int depth;
  final int dividerDepth;
  final double indentStep;
  final bool expanded;
  final bool showOriginalNames;
  final List<PlayableTrack> directAudioTracks;
  final VoidCallback onTap;
  final ValueChanged<List<PlayableTrack>> onPlayFolder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 复用文件行的主行样式（14sp / 1.3 行高 / onSurface）；
    // 文件夹是更高一层级的结构，标题字重比文件标题更重（w600 > w500）。
    final style = _mainTitleStyle(theme).copyWith(fontWeight: FontWeight.w600);
    return _TreeRowShell(
      dividerDepth: dividerDepth,
      indentStep: indentStep,
      dividerKey: ValueKey<String>('detail-row-divider-$rowKey'),
      child: InkWell(
        key: ValueKey<String>('detail-folder-row-$rowKey'),
        onTap: onTap,
        // 缩进步长随可见最深层级变化时平滑过渡（不跳变）。
        child: AnimatedPadding(
          duration: _indentAnimationDuration,
          curve: _indentAnimationCurve,
          // 与文件行共用上下 6dp 内边距 + 左侧缩进（行间距一致）。
          padding: _rowPadding(depth, indentStep),
          child: Row(
            // 行首文件夹图标在整行（主行 + 副行）中垂直居中。
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 层级只由缩进表达；用文件夹图标本身提示展开/收起，不使用箭头。
              // 展开 / 收起只切换图标形状，颜色保持一致，避免展开态过于抢眼。
              Icon(
                key: ValueKey<String>('detail-folder-icon-$rowKey'),
                expanded ? Icons.folder_open_rounded : Icons.folder_rounded,
                size: _folderIconSize,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              // 图标与文件夹名之间留出更舒展的间距；缩进步长同步为
              // 图标宽 + 间距，保证子项标题与父文件夹名左对齐。
              const SizedBox(width: _folderIconGap),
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
                    _FolderOverview(children: node.children, rowKey: rowKey),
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
                    // 不带外圈的播放键。
                    Icons.play_arrow_rounded,
                    size: 22,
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

/// 子项概览：按类型统计直接子项（音频/字幕/视频/图片/文本/文件夹）。
///
/// 子文件夹数量使用实心文件夹图标，并排在最后（语义上属于目录结构汇总）。
class _FolderOverview extends StatelessWidget {
  const _FolderOverview({required this.children, required this.rowKey});

  final List<TrackNode> children;

  /// 所属文件夹行 key，用于测试定位「最后一项」。
  final String rowKey;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) {
      return Text(
        '空目录',
        style: TextStyle(
          fontSize: 11.5,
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
    // 子文件夹概览放最后，并使用实心文件夹图标（与文件类型小图标区分）。
    final entries = <_OverviewEntry>[
      if (audios > 0)
        _OverviewEntry(icon: Icons.music_note_rounded, count: audios),
      if (subtitles > 0)
        _OverviewEntry(icon: Icons.subtitles_rounded, count: subtitles),
      if (videos > 0) _OverviewEntry(icon: Icons.movie_rounded, count: videos),
      if (images > 0) _OverviewEntry(icon: Icons.image_rounded, count: images),
      if (texts > 0)
        _OverviewEntry(icon: Icons.description_rounded, count: texts),
      if (folders > 0)
        _OverviewEntry(icon: Icons.folder_rounded, count: folders),
    ];
    // 可读文案与图标顺序保持一致：音频 · 字幕 · 视频 · 图片 · 文本 · 文件夹。
    final semanticsParts = <String>[
      if (audios > 0) '$audios 个音频',
      if (subtitles > 0) '$subtitles 个字幕',
      if (videos > 0) '$videos 个视频',
      if (images > 0) '$images 个图片',
      if (texts > 0) '$texts 个文本',
      if (folders > 0) '$folders 个文件夹',
    ];
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final textStyle = TextStyle(fontSize: 11.5, height: 1.2, color: color);
    return Semantics(
      label: semanticsParts.join(' · '),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var i = 0; i < entries.length; i++)
            Row(
              key: i == entries.length - 1
                  ? ValueKey<String>('detail-folder-overview-last-$rowKey')
                  : null,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  entries[i].icon,
                  size: 12,
                  color: color.withValues(alpha: 0.85),
                ),
                const SizedBox(width: 3),
                Text('${entries[i].count}', style: textStyle),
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
    required this.dividerDepth,
    required this.indentStep,
    required this.showOriginalNames,
    required this.selectionMode,
    required this.selected,
    required this.subtitleExt,
    required this.blurImagePreview,
    required this.onToggleSelection,
    required this.onPlayTrack,
    required this.onOpenDocument,
    required this.onOpenImage,
  });

  final TrackNode node;
  final PlayableTrack? track;
  final int depth;
  final int dividerDepth;
  final double indentStep;
  final bool showOriginalNames;
  final bool selectionMode;
  final bool selected;
  final String? subtitleExt;
  final bool blurImagePreview;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<PlayableTrack> onPlayTrack;
  final ValueChanged<TrackNode> onOpenDocument;
  final ValueChanged<TrackNode> onOpenImage;

  bool get _selectable => track != null || node.isScriptFile;

  void _handleTap(BuildContext context) {
    if (selectionMode) {
      if (_selectable) onToggleSelection(node.key);
      return;
    }
    if (track != null) {
      onPlayTrack(track!);
    } else if (node.isImage) {
      // 图片行有预览缩略图，点击行为仍打开图集。
      onOpenImage(node);
    } else if (node.isScriptFile) {
      onOpenDocument(node);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 主行（文件名）：更大/更重/更深；与副行形成明显层级差。
    // 字号/行高/颜色与文件夹行共用 [_mainTitleStyle]，仅字重更重。
    final style = _mainTitleStyle(theme).copyWith(
      fontWeight: selectionMode && selected ? FontWeight.w600 : FontWeight.w500,
    );
    return _TreeRowShell(
      dividerDepth: dividerDepth,
      indentStep: indentStep,
      dividerKey: ValueKey<String>('detail-row-divider-${node.key}'),
      child: Material(
        color: selected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
            : Colors.transparent,
        child: InkWell(
          key: ValueKey<String>('detail-file-row-${node.key}'),
          onTap: () => _handleTap(context),
          onLongPress: _selectable ? () => onToggleSelection(node.key) : null,
          // 缩进步长随可见最深层级变化时平滑过渡（不跳变）。
          child: AnimatedPadding(
            duration: _indentAnimationDuration,
            curve: _indentAnimationCurve,
            // 上下 6dp + 左侧缩进：与文件夹行共用 [_rowPadding]。
            padding: _rowPadding(depth, indentStep),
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
                // 图片文件：行首 40dp 圆角预览缩略图（懒加载 + 失败占位）。
                if (node.isImage) ...[
                  _ImagePreview(node: node, blur: blurImagePreview),
                  const SizedBox(width: 8),
                ],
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

/// 图片行预览缩略图：40dp 圆角、懒加载、失败/无地址时显示占位图。
///
/// 与图集共用同一套媒体地址解析与鉴权头（`resolveMediaUrl` + `authHeadersFor`），
/// 不把 token 拼进 URL；NSFW 作品按设置模糊。
class _ImagePreview extends StatelessWidget {
  const _ImagePreview({required this.node, required this.blur});

  final TrackNode node;
  final bool blur;

  static const double _size = 40;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final services = context.read<AppServices>();
    final url = services.api.resolveMediaUrl(
      node.mediaStreamUrl ?? node.mediaDownloadUrl,
    );
    final placeholderColor = theme.colorScheme.surfaceContainerHighest;
    Widget image;
    if (url.isEmpty) {
      image = ColoredBox(
        color: placeholderColor,
        child: Icon(
          Icons.broken_image_outlined,
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    } else {
      Widget cached = CachedNetworkImage(
        key: ValueKey<String>('detail-image-thumb-image-${node.key}'),
        imageUrl: url,
        httpHeaders: services.api.authHeadersFor(url),
        // 40dp * 2x 足够清晰，避免把原图整张读入内存。
        memCacheWidth: (_size * 2).round(),
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 120),
        placeholder: (_, __) => ColoredBox(color: placeholderColor),
        errorWidget: (_, __, ___) => ColoredBox(
          color: placeholderColor,
          child: Icon(
            Icons.broken_image_outlined,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
      if (blur) {
        cached = ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: cached,
        );
      }
      image = cached;
    }
    return Semantics(
      image: true,
      label: '图片预览 ${node.title}',
      child: SizedBox(
        key: ValueKey<String>('detail-image-thumb-${node.key}'),
        width: _size,
        height: _size,
        child: ClipRRect(borderRadius: BorderRadius.circular(6), child: image),
      ),
    );
  }
}

/// 文件灰字元信息行：小类型图标 + 大小/时长（音频：时长在前）+ 合并字幕后缀 +
/// 「已有 ASR 字幕」小图标 + 下载状态。
///
/// 小图标只出现在副行（约 12px、onSurfaceVariant；ASR / 已下载用 primary），
/// 文件名前不再放大类型图标；音频行顺序为
/// 「时长 · 大小 · 字幕图标 vtt · ASR 图标 · 下载状态」，其它类型保持「大小」在前；
/// 信息项之间统一用中点 `·` 分隔（合并字幕前也补中点）；合并显示的字幕扩展名
/// 不带前导点（`vtt` 而不是 `.vtt`）。图片/文本/音频均由副行图标区分类型。
///
/// ASR 图标只在「有效音频」上出现：同作品同主文件名、且未被「生效音频范围」
/// 排除（见 [AsrState.hasGeneratedSubtitleFor]）。下载状态与 ASR 图标都放在
/// 同一个 [Wrap] 内（跟随文字换行），不再单独贴在行尾右侧。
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
    final track = this.track;
    final sizeBytes = node.sizeBytes;
    final sizeLabel = sizeBytes != null && sizeBytes > 0
        ? FormatUtils.bytes(sizeBytes)
        : '—';
    final duration = track?.duration ?? Duration.zero;
    final durationLabel = duration.inSeconds > 0
        ? FormatUtils.duration(duration)
        : null;
    final ext = subtitleExt;
    // 只有音频且能定位到曲目时才订阅 ASR 状态；Selector 粒度 = 该曲目是否有字幕，
    // 避免 AsrState 其它通知（其它任务进度）导致整行重建。
    final showAsrIcon = node.isAudio && track != null
        ? context.select<AsrState, bool>(
            (state) => state.hasGeneratedSubtitleFor(track),
          )
        : false;
    // 音频：时长在文件大小之前；其它类型仍以大小在前。
    final parts = <String>[
      if (node.isAudio && durationLabel != null) durationLabel,
      sizeLabel,
      if (!node.isAudio && durationLabel != null) durationLabel,
    ];
    final metaStyle = theme.textTheme.labelSmall?.copyWith(
      color: color,
      fontSize: 11.5,
      height: 1.2,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Wrap(
            spacing: 4,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                _fileTypeIcon(node),
                key: ValueKey<String>('detail-file-meta-type-${node.key}'),
                size: 12,
                color: color,
              ),
              Text(parts.join(' · '), softWrap: true, style: metaStyle),
              if (ext != null && ext.isNotEmpty) ...[
                // 副信息项之间统一用中点分隔：字幕项前也补上 `·`。
                ExcludeSemantics(
                  child: Text('·', softWrap: false, style: metaStyle),
                ),
                Icon(
                  Icons.subtitles_rounded,
                  key: ValueKey<String>(
                    'detail-file-meta-subtitle-${node.key}',
                  ),
                  size: 12,
                  color: color,
                ),
                Text(ext, softWrap: false, style: metaStyle),
              ],
              // 「已有 ASR 字幕」状态小图标：接在合并字幕之后，只对有效音频显示。
              if (showAsrIcon)
                Tooltip(
                  message: '已有 ASR 字幕',
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    key: ValueKey<String>('detail-file-meta-asr-${node.key}'),
                    size: 12,
                    color: theme.colorScheme.primary,
                  ),
                ),
              // 下载状态与元信息同一行、跟随换行；未下载时渲染为 0 尺寸，
              // 保持 key 稳定（测试 / 无障碍定位），不额外占用可见宽度。
              if (track != null)
                _MetaDownloadStatus(
                  key: ValueKey<String>(
                    'detail-file-meta-download-${node.key}',
                  ),
                  track: track,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 副行小类型图标：音频音符 / 字幕 / 文本 / 图片 / 视频 / 普通文件。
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
    '.wma',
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
// 下载状态
// ---------------------------------------------------------------------------

/// 灰字行里的下载状态小图标（已下载 / 下载中 / 失败；未下载不显示）。
///
/// 内联在 [_FileMetaLine] 的元信息 [Wrap] 末尾（不再贴右边缘），由调用方传入
/// `detail-file-meta-download-<nodeKey>` 作为 key 以便测试定位。
class _MetaDownloadStatus extends StatelessWidget {
  const _MetaDownloadStatus({super.key, required this.track});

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
