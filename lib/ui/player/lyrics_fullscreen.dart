import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/utils/format_utils.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../services/translation/translation_models.dart';
import '../../state/playback/playback_controller.dart';
import '../translation/translation_scope.dart';
import 'lyric_source_sheet.dart';
import 'player_common.dart';

/// 歌词模式的主区域：**左对齐**、当前行高亮、自动滚动跟随。
///
/// - 顶部小条：歌词来源标签 + 重新生成 ASR 入口；
/// - 点击歌词行 → seek 到该行时间；
/// - 自动跟随时隐藏每行时间；用户自由滑动后停止跟随，行末显示时间并出现
///   「回到跟随滚动」按钮；恢复播放时自动回到跟随；
/// - 当前行下方细进度条展示「当前行 → 下一行」的时间进度；
/// - 无歌词时显示空态与「生成 ASR 歌词」按钮。
class FullLyricsView extends StatefulWidget {
  const FullLyricsView({super.key, required this.controller});

  final PlaybackController controller;

  @override
  State<FullLyricsView> createState() => _FullLyricsViewState();
}

class _FullLyricsViewState extends State<FullLyricsView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = <int, GlobalKey>{};

  bool _following = true;
  int _lastFollowIndex = -2;
  Object? _lastLyric;
  Object? _translationRequestedFor;
  bool _lastPlaying = false;
  bool _generating = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int index) =>
      _itemKeys.putIfAbsent(index, () => GlobalKey());

  // ---------------------------------------------------------------------------
  // ASR
  // ---------------------------------------------------------------------------

  Future<void> _generateAsr() async {
    if (_generating || widget.controller.current == null) return;
    setState(() => _generating = true);
    try {
      await generateAsrForCurrentTrack(context, widget.controller);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  // ---------------------------------------------------------------------------
  // 跟随滚动
  // ---------------------------------------------------------------------------

  void _scheduleFollowScroll(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_following) return;
      final itemContext = _itemKeys[index]?.currentContext;
      if (itemContext == null) return;
      Scrollable.ensureVisible(
        itemContext,
        alignment: 0.45,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _enableFollow() {
    if (_following) return;
    setState(() {
      _following = true;
      _lastFollowIndex = -2;
    });
  }

  void _stopFollow() {
    if (!_following) return;
    setState(() => _following = false);
  }

  // ---------------------------------------------------------------------------
  // 翻译（TranslationController 由 settings-platform 提供，未接入时自动跳过）
  // ---------------------------------------------------------------------------

  void _scheduleTranslationRequest(SubtitleDocument lyric) {
    if (identical(_translationRequestedFor, lyric)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!identical(widget.controller.lyric, lyric)) return;
      if (identical(_translationRequestedFor, lyric)) return;
      if (!isTranslationAvailable(context, TranslationScene.lyrics)) return;
      final translation = maybeTranslationController(context, listen: false);
      if (translation == null) return;
      _translationRequestedFor = lyric;
      final lines = lyric.cues.map((cue) => cue.text).toList(growable: false);
      unawaited(
        translation.translateLines(lines).then((_) {
          if (mounted) setState(() {});
        }),
      );
    });
  }

  String? _translationFor(String text) {
    final translation = maybeTranslationController(context);
    if (translation == null) return null;
    final cached = translation.cached(text, TranslationScene.lyrics);
    if (cached == null) return null;
    final trimmed = cached.trim();
    if (trimmed.isEmpty || trimmed == text.trim()) return null;
    return trimmed;
  }

  // ---------------------------------------------------------------------------
  // build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final lyric = controller.lyric;
    final hasLyric = lyric != null && lyric.cues.isNotEmpty;
    final theme = Theme.of(context);

    // 恢复播放时自动回到跟随。
    final playing = controller.isPlaying;
    if (playing && !_lastPlaying && !_following) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.isPlaying) _enableFollow();
      });
    }
    _lastPlaying = playing;

    if (!identical(_lastLyric, lyric)) {
      _lastLyric = lyric;
      _lastFollowIndex = -2;
    }
    if (hasLyric) _scheduleTranslationRequest(lyric);

    return Container(
      key: const Key('lyrics-fullscreen'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSourceRow(context, controller, hasLyric),
          Expanded(
            child: Stack(
              children: [
                if (!hasLyric)
                  _buildEmpty(context)
                else if (lyric.isSynced)
                  _buildSynced(context, controller, lyric)
                else
                  _buildPlain(context, controller, lyric),
                if (!_following)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 8,
                    child: Center(
                      child: FilledButton.tonalIcon(
                        key: const Key('lyrics-follow-button'),
                        onPressed: _enableFollow,
                        icon: const Icon(
                          Icons.vertical_align_center_rounded,
                          size: 18,
                        ),
                        label: const Text('回到跟随滚动'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              _following ? '自动跟随歌词滚动' : '已暂停跟随 · 点击上方按钮恢复自动跟随',
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.24),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceRow(
    BuildContext context,
    PlaybackController controller,
    bool hasLyric,
  ) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 0, 2),
      child: Row(
        children: [
          if (hasLyric)
            Container(
              key: const Key('lyrics-source'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                lyricSourceLabel(controller.lyricSource),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white70,
                ),
              ),
            ),
          const Spacer(),
          if (_generating)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              ),
            )
          else
            IconButton(
              key: const Key('lyrics-generate-asr'),
              tooltip: '生成 ASR 歌词',
              visualDensity: VisualDensity.compact,
              onPressed: () => unawaited(_generateAsr()),
              icon: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white70,
                size: 20,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSynced(
    BuildContext context,
    PlaybackController controller,
    SubtitleDocument lyric,
  ) {
    final currentIndex = lyric.indexAt(controller.position);
    if (_following && currentIndex != _lastFollowIndex) {
      _lastFollowIndex = currentIndex;
      _scheduleFollowScroll(currentIndex);
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          if (_following) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _stopFollow();
            });
          }
        }
        return false;
      },
      child: ListView.builder(
        controller: _scrollController,
        padding: EdgeInsets.only(
          left: 2,
          right: 4,
          top: 8,
          bottom: _following ? 16 : 56,
        ),
        itemCount: lyric.cues.length,
        itemBuilder: (context, index) => KeyedSubtree(
          key: _keyFor(index),
          child: _buildCue(context, controller, lyric, index, currentIndex),
        ),
      ),
    );
  }

  Widget _buildCue(
    BuildContext context,
    PlaybackController controller,
    SubtitleDocument lyric,
    int index,
    int currentIndex,
  ) {
    final theme = Theme.of(context);
    final cue = lyric.cues[index];
    final active = index == currentIndex;
    final position = controller.position;
    final nextStart = index + 1 < lyric.cues.length
        ? lyric.cues[index + 1].start
        : null;
    double? progress;
    if (active && nextStart != null && nextStart > cue.start) {
      final span = (nextStart - cue.start).inMilliseconds;
      if (span > 0) {
        progress = ((position - cue.start).inMilliseconds / span).clamp(
          0.0,
          1.0,
        );
      }
    }
    final textStyle = (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
      color: active
          ? Colors.white
          : Colors.white.withValues(alpha: _following ? 0.46 : 0.58),
      fontSize: active ? 19 : 17.5,
      height: 1.22,
      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
      shadows: active
          ? [
              Shadow(
                color: theme.colorScheme.primary.withValues(alpha: 0.42),
                blurRadius: 12,
              ),
            ]
          : null,
    );

    final text = Text(
      cue.text,
      textAlign: TextAlign.left,
      softWrap: true,
      style: textStyle,
    );
    final translation = _translationFor(cue.text);
    final lineContent = translation == null
        ? text
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              text,
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  translation,
                  textAlign: TextAlign.left,
                  softWrap: true,
                  style: textStyle.copyWith(
                    fontSize: (textStyle.fontSize ?? 18) - 5.5,
                    color: Colors.white.withValues(alpha: 0.42),
                    fontWeight: FontWeight.w400,
                    height: 1.25,
                    shadows: null,
                  ),
                ),
              ),
            ],
          );

    return InkWell(
      key: ValueKey<String>('lyrics-line-$index'),
      onTap: () => unawaited(controller.seek(cue.start)),
      child: Padding(
        padding: const EdgeInsets.only(left: 8, right: 4, top: 5, bottom: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_following)
              lineContent
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: lineContent),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      FormatUtils.duration(cue.end),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.32),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    width: 150,
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 2,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlain(
    BuildContext context,
    PlaybackController controller,
    SubtitleDocument lyric,
  ) {
    final theme = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.only(left: 10, right: 12, top: 8, bottom: 16),
      itemCount: lyric.cues.length,
      itemBuilder: (context, index) => InkWell(
        key: ValueKey<String>('lyrics-line-$index'),
        onTap: () => unawaited(controller.seek(lyric.cues[index].start)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            lyric.cues[index].text,
            textAlign: TextAlign.left,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 17.5,
              height: 1.22,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 34,
              color: Colors.white.withValues(alpha: 0.22),
            ),
            const SizedBox(height: 8),
            Text(
              '暂无歌词',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.white.withValues(alpha: 0.42),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              key: const Key('lyrics-empty-asr'),
              onPressed: _generating ? null : () => unawaited(_generateAsr()),
              icon: _generating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(_generating ? '正在打开…' : '生成 ASR 歌词'),
            ),
          ],
        ),
      ),
    );
  }
}
