import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../../core/utils/format_utils.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../services/translation/translation_models.dart';
import '../../state/playback/playback_controller.dart';
import '../translation/translation_scope.dart';

/// 歌词模式主区域：左对齐、当前行高亮、自动滚动跟随。
///
/// - 进入歌词模式后**立即跟随滚动**到当前行（列表懒加载时自动向下扫描）；
/// - 点击歌词行 → seek；
/// - 自由滑动后停止跟随，行末显示结束时间，最底部出现不显眼的
///   「回到跟随滚动」灰色小按钮；恢复播放时自动回到跟随；
/// - 当前行下方细进度条展示「当前行 → 下一行」的时间进度；
/// - 无歌词时只显示极简空态，不提供生成 ASR 的入口。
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
  int _pendingFollowIndex = -1;
  int _followRetries = 0;
  Object? _lastLyric;
  Object? _translationRequestedFor;
  bool _lastPlaying = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int index) =>
      _itemKeys.putIfAbsent(index, () => GlobalKey());

  // ---------------------------------------------------------------------------
  // 自动跟随
  // ---------------------------------------------------------------------------

  /// 进入歌词模式 / 切歌 / 回到跟随时滚动到当前行。
  ///
  /// 列表是懒加载的：目标行尚未构建时，先滚动列表再重试，避免「进入后
  /// 不跟随」的问题。
  void _scheduleFollow(int index) {
    if (index < 0 || _pendingFollowIndex == index) return;
    _pendingFollowIndex = index;
    _followRetries = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _performFollow(index));
  }

  void _performFollow(int index) {
    if (!mounted || !_following) {
      _pendingFollowIndex = -1;
      return;
    }
    final lyric = widget.controller.lyric;
    if (lyric == null || index >= lyric.cues.length) {
      _pendingFollowIndex = -1;
      return;
    }
    final itemContext = _itemKeys[index]?.currentContext;
    if (itemContext != null) {
      _lastFollowIndex = index;
      _pendingFollowIndex = -1;
      Scrollable.ensureVisible(
        itemContext,
        alignment: 0.45,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    if (!_scrollController.hasClients || _followRetries >= 24) {
      _pendingFollowIndex = -1;
      return;
    }
    _followRetries++;
    final position = _scrollController.position;
    final max = position.maxScrollExtent;
    final current = position.pixels;
    double next;
    if (_followRetries == 1) {
      // 先按行号比例估算目标位置，通常 1~2 帧即可命中；估算偏差时再逐屏扫描。
      final count = math.max(lyric.cues.length - 1, 1);
      next = (max * (index / count)).clamp(0.0, max);
    } else {
      next = math.min(max, current + position.viewportDimension * 0.8);
      if (next <= current && current >= max - 1) {
        _pendingFollowIndex = -1;
        return;
      }
    }
    // 懒加载扫描也用动画滚动（不瞬跳）；动画结束后继续重试直到目标行构建完成。
    unawaited(
      _scrollController
          .animateTo(
            next,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (!mounted) return;
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _performFollow(index),
            );
          }),
    );
  }

  void _enableFollow() {
    if (_following) return;
    setState(() {
      _following = true;
      _lastFollowIndex = -2;
      _pendingFollowIndex = -1;
      _followRetries = 0;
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
      _pendingFollowIndex = -1;
      _followRetries = 0;
    }
    if (hasLyric) _scheduleTranslationRequest(lyric);

    return Container(
      key: const Key('lyrics-fullscreen'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                if (!hasLyric)
                  _buildEmpty(context)
                else if (lyric.isSynced)
                  _withEdgeFade(_buildSynced(context, controller, lyric))
                else
                  _withEdgeFade(_buildPlain(context, controller, lyric)),
                if (!_following)
                  Positioned(
                    right: 12,
                    bottom: 8,
                    child: Material(
                      // 不透明暗色圆底：避免下方歌词文字透出影响可读性。
                      color: const Color(0xF2000000),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      elevation: 2,
                      child: IconButton(
                        key: const Key('lyrics-follow-button'),
                        tooltip: '回到跟随滚动',
                        onPressed: _enableFollow,
                        icon: Icon(
                          Icons.vertical_align_center_rounded,
                          size: 20,
                          color: Colors.white.withValues(alpha: 0.92),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 顶部/底部边缘渐隐，滚动时歌词从渐变中淡入淡出。
  Widget _withEdgeFade(Widget child) {
    return ShaderMask(
      key: const Key('lyrics-edge-fade'),
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: [0.0, 0.055, 0.945, 1.0],
      ).createShader(rect),
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }

  Widget _buildSynced(
    BuildContext context,
    PlaybackController controller,
    SubtitleDocument lyric,
  ) {
    final currentIndex = lyric.isSynced
        ? lyric.indexAt(controller.position)
        : -1;
    if (_following && currentIndex >= 0 && currentIndex != _lastFollowIndex) {
      _scheduleFollow(currentIndex);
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
          bottom: _following ? 16 : 46,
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
    final nextStart = index + 1 < lyric.cues.length
        ? lyric.cues[index + 1].start
        : null;
    final showProgress = active && nextStart != null && nextStart > cue.start;
    final textStyle = (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
      color: active
          ? Colors.white
          : Colors.white.withValues(alpha: _following ? 0.46 : 0.58),
      fontSize: active ? 19 : 17.5,
      height: 1.4,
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

    final translationStyle = textStyle.copyWith(
      fontSize: (textStyle.fontSize ?? 18) - 5.5,
      color: Colors.white.withValues(alpha: 0.42),
      fontWeight: FontWeight.w400,
      height: 1.32,
      shadows: null,
    );

    // 当前行切换：颜色/字重/缩放使用隐式动画平滑过渡，避免生硬跳变。
    final text = AnimatedScale(
      scale: active ? 1.0 : 0.965,
      alignment: Alignment.centerLeft,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        style: textStyle,
        textAlign: TextAlign.left,
        child: Text(cue.text, textAlign: TextAlign.left, softWrap: true),
      ),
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
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  style: translationStyle,
                  textAlign: TextAlign.left,
                  child: Text(
                    translation,
                    textAlign: TextAlign.left,
                    softWrap: true,
                  ),
                ),
              ),
            ],
          );

    return InkWell(
      key: ValueKey<String>('lyrics-line-$index'),
      onTap: () => unawaited(controller.seek(cue.start)),
      child: Padding(
        padding: const EdgeInsets.only(left: 8, right: 4, top: 9, bottom: 9),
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
            if (showProgress)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    width: 150,
                    child: _SmoothLineProgress(
                      controller: controller,
                      cue: cue,
                      nextStart: nextStart,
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
      padding: const EdgeInsets.only(left: 10, right: 12, top: 10, bottom: 18),
      itemCount: lyric.cues.length,
      itemBuilder: (context, index) => InkWell(
        key: ValueKey<String>('lyrics-line-$index'),
        onTap: () => unawaited(controller.seek(lyric.cues[index].start)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Text(
            lyric.cues[index].text,
            textAlign: TextAlign.left,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 17.5,
              height: 1.4,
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
      child: Text(
        '暂无歌词',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: Colors.white.withValues(alpha: 0.34),
        ),
      ),
    );
  }
}

/// 当前行进度条：以 Ticker 在帧间平滑推进，避免随播放器位置回调跳动。
class _SmoothLineProgress extends StatefulWidget {
  const _SmoothLineProgress({
    required this.controller,
    required this.cue,
    required this.nextStart,
    required this.color,
  });

  final PlaybackController controller;
  final SubtitleCue cue;
  final Duration? nextStart;
  final Color color;

  @override
  State<_SmoothLineProgress> createState() => _SmoothLineProgressState();
}

class _SmoothLineProgressState extends State<_SmoothLineProgress>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final Stopwatch _watch = Stopwatch();
  Duration _anchorPosition = Duration.zero;
  Duration? _cueStart;
  Duration _lastRawPosition = Duration.zero;
  bool _buffering = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _resync(force: true);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _watch.stop();
    super.dispose();
  }

  void _onTick(Duration _) {
    if (mounted) setState(() {});
  }

  void _startTicker() {
    if (!_ticker.isActive) _ticker.start();
  }

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
  }

  /// 把本地平滑时钟与播放器位置对齐（切行/暂停/拖动进度时强制对齐）。
  ///
  /// 缓冲（isBuffering/isLoading）或位置回退/大跳变时冻结进度，避免进度条
  /// 随播放器位置回调来回跳动；缓冲结束后再重新锚定到真实位置。
  void _resync({bool force = false}) {
    final controller = widget.controller;
    final position = controller.position;
    final playing = controller.isPlaying;
    final buffering = controller.isBuffering || controller.isLoading;
    final cueChanged = _cueStart != widget.cue.start;
    if (cueChanged) _cueStart = widget.cue.start;

    final predicted = _anchorPosition + _watch.elapsed;
    final regressed = position < _lastRawPosition;
    final jumped =
        (position - predicted).abs() > const Duration(milliseconds: 1200);
    _lastRawPosition = position;

    if (buffering) {
      // 冻结：不推进本地时钟，也不跟随抖动的 position。
      _buffering = true;
      _watch.stop();
      _stopTicker();
      if (force || cueChanged) {
        _anchorPosition = position;
        _watch.reset();
      }
      return;
    }

    if (_buffering) {
      // 缓冲结束：以真实位置重新锚定，进度条从当前位置继续。
      _buffering = false;
      _anchorPosition = position;
      _watch.reset();
      if (playing) {
        _watch.start();
        _startTicker();
      } else {
        _stopTicker();
      }
      return;
    }

    if (force || cueChanged || !playing || regressed || jumped) {
      _anchorPosition = position;
      _watch.reset();
      if (playing) {
        _watch.start();
        _startTicker();
      } else {
        _stopTicker();
      }
      return;
    }

    final drift = (position - predicted).abs();
    if (drift > const Duration(milliseconds: 400)) {
      // 位置跳变（seek / 播放速率变化）：重新锚定，避免进度条漂移。
      _anchorPosition = position;
      _watch
        ..reset()
        ..start();
    }
    if (playing) _startTicker();
  }

  double _progress() {
    final next = widget.nextStart;
    if (next == null) return 0;
    final span = (next - widget.cue.start).inMilliseconds;
    if (span <= 0) return 0;
    final position = _anchorPosition + _watch.elapsed;
    return ((position - widget.cue.start).inMilliseconds / span).clamp(
      0.0,
      1.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    _resync();
    return LinearProgressIndicator(
      value: _progress(),
      minHeight: 2,
      backgroundColor: Colors.white.withValues(alpha: 0.12),
      color: widget.color,
    );
  }
}
