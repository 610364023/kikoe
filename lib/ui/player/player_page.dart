import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../data/models/playback_marker.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_models.dart';
import '../../state/app_settings.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/playback_source_state.dart';
import '../../state/search_state.dart';
import '../common/marquee_text.dart';
import '../common/states.dart';
import '../navigation/app_routes.dart';
import '../translation/translated_text.dart';
import '../translation/translation_scope.dart';
import 'lyric_source_sheet.dart';
import 'lyrics_fullscreen.dart';
import 'marker_menu.dart';
import 'player_common.dart';
import 'sleep_timer_sheet.dart';

/// 全屏播放页：**固定单屏布局，不滚动**。
///
/// 结构（参考用户另一客户端）：
/// 顶栏[返回 | 作品名 | 分享 / 更多] → 封面（完整比例，左右 -10s/+10s，
/// 左下 CV）→ 曲目标题 → 次级控件行[定时 / A-B / 收藏 / 词] →
/// 进度条（缓冲 + A-B 标记 + 拖动预览）→ 主控件行[队列 / 上一首 /
/// 播放暂停 / 下一首 / 循环]。
///
/// 点「词」进入覆盖式全屏歌词；系统返回会先收回歌词再退出播放页。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});

  /// 打开播放页时直接进入沉浸式播放列表（迷你播放器「播放列表」键使用）。
  static bool openQueueOnStart = false;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

/// 更多菜单项。
enum _MoreAction { sleep, speed, volume, quality }

/// 播放模式（列表单次 / 列表循环 / 单曲循环 / 列表随机）。
enum _QueueMode { once, all, one, shuffle }

_QueueMode _queueModeOf(PlaybackController controller) {
  if (controller.shuffleEnabled) return _QueueMode.shuffle;
  return switch (controller.repeatMode) {
    RepeatMode.off => _QueueMode.once,
    RepeatMode.all => _QueueMode.all,
    RepeatMode.one => _QueueMode.one,
  };
}

IconData _queueModeIcon(_QueueMode mode) => switch (mode) {
  _QueueMode.once => Icons.playlist_play_rounded,
  _QueueMode.all => Icons.repeat_rounded,
  _QueueMode.one => Icons.repeat_one_rounded,
  _QueueMode.shuffle => Icons.shuffle_rounded,
};

String _queueModeLabel(_QueueMode mode) => switch (mode) {
  _QueueMode.once => '列表单次',
  _QueueMode.all => '列表循环',
  _QueueMode.one => '单曲循环',
  _QueueMode.shuffle => '列表随机',
};

Future<void> _cycleQueueMode(PlaybackController controller) async {
  final next = _QueueMode
      .values[(_queueModeOf(controller).index + 1) % _QueueMode.values.length];
  switch (next) {
    case _QueueMode.once:
      if (controller.shuffleEnabled) await controller.toggleShuffle();
      await controller.setRepeatMode(RepeatMode.off);
    case _QueueMode.all:
      if (controller.shuffleEnabled) await controller.toggleShuffle();
      await controller.setRepeatMode(RepeatMode.all);
    case _QueueMode.one:
      if (controller.shuffleEnabled) await controller.toggleShuffle();
      await controller.setRepeatMode(RepeatMode.one);
    case _QueueMode.shuffle:
      if (!controller.shuffleEnabled) await controller.toggleShuffle();
      await controller.setRepeatMode(RepeatMode.all);
  }
}

class _PlayerPageState extends State<PlayerPage>
    with SingleTickerProviderStateMixin {
  PlaybackController? _controller;
  String? _lastErrorShown;
  bool _lyricsMode = false;
  bool _queueMode = false;
  bool _markersMode = false;

  /// 歌词页切换进度：0=封面控件层，1=歌词控件层。
  /// 背景固定不动，仅两套控件层平移/淡入淡出。
  late final AnimationController _lyricsSwipe;

  /// 当前滑动方向（1=向右滑出歌词、-1=向左滑出歌词）与累计位移。
  int _lyricsSwipeSign = 1;
  double _lyricsDragAccum = 0;

  // 播放页下滑退出手势。
  double _pageDragOffset = 0;
  bool _pageDragging = false;

  // 封面区左右滑动微调进度。
  final GlobalKey _bottomControlsKey = GlobalKey();
  double _coverAreaHeight = 1;
  bool _scrubbing = false;
  Duration _scrubOriginal = Duration.zero;
  Duration _scrubTarget = Duration.zero;
  bool _scrubWasPlaying = false;
  double _scrubStartDx = 0;
  double _scrubDx = 0;
  int _scrubZone = 1;
  DateTime _lastPreviewAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _previewToken = 0;

  static const double _scrubTickSpacing = 14;
  static const List<int> _scrubZoneSeconds = <int>[1, 5, 15];
  static const List<String> _scrubZoneLabels = <String>[
    '精细 · 1 秒/格',
    '标准 · 5 秒/格',
    '快速 · 15 秒/格',
  ];

  @override
  void initState() {
    super.initState();
    _lyricsSwipe = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 0,
    );
    if (PlayerPage.openQueueOnStart) {
      PlayerPage.openQueueOnStart = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _queueMode = true);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = context.read<PlaybackController>();
    if (!identical(_controller, controller)) {
      _controller?.removeListener(_handleControllerEvent);
      _controller = controller;
      controller.addListener(_handleControllerEvent);
      // 进入页面时控制器可能已处于错误状态，补一次检查以弹出 SnackBar。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _handleControllerEvent();
      });
    }
  }

  void _handleControllerEvent() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    if (controller.current == null) {
      // 队列清空后保留沉浸式队列页以展示空态；歌词/标记页回到封面。
      if (_lyricsMode || _markersMode) {
        setState(() {
          _lyricsMode = false;
          _markersMode = false;
          _lyricsSwipe.value = 0;
          _lyricsSwipeSign = 1;
          _lyricsDragAccum = 0;
        });
      }
    }
    final message = controller.errorMessage;
    if (controller.hasError && message != null && message != _lastErrorShown) {
      _lastErrorShown = message;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(message),
              duration: const Duration(seconds: 5),
              action: SnackBarAction(
                label: '重试',
                onPressed: () => unawaited(controller.play()),
              ),
            ),
          );
      });
    }
    if (!controller.hasError) _lastErrorShown = null;
  }

  @override
  void dispose() {
    _controller?.removeListener(_handleControllerEvent);
    _lyricsSwipe.dispose();
    super.dispose();
  }

  void _openLyrics() {
    if (_lyricsMode) return;
    setState(() {
      _lyricsMode = true;
      _queueMode = false;
      _markersMode = false;
      _lyricsSwipeSign = 1;
      _lyricsDragAccum = 0;
      // 进入歌词页不做整段滑入动画：两套控件层仅在滑动返回时按进度交叉淡化，
      // 避免进入瞬间出现两份可点击控件与重复 Key。
      _lyricsSwipe.value = 1;
    });
  }

  void _toggleQueueMode() {
    setState(() {
      _queueMode = !_queueMode;
      if (_queueMode) {
        _lyricsMode = false;
        _markersMode = false;
        _lyricsSwipe.value = 0;
        _lyricsSwipeSign = 1;
        _lyricsDragAccum = 0;
      }
    });
  }

  void _openMarkersMode() {
    setState(() {
      _markersMode = true;
      _queueMode = false;
      _lyricsMode = false;
      _lyricsSwipe.value = 0;
      _lyricsSwipeSign = 1;
      _lyricsDragAccum = 0;
    });
  }

  void _closeMarkersMode() {
    if (!_markersMode) return;
    setState(() => _markersMode = false);
  }

  // ---------------------------------------------------------------------------
  // 歌词页左右滑动（仅歌词控件层跟手，背景固定）
  // ---------------------------------------------------------------------------

  void _onLyricsDragUpdate(DragUpdateDetails details, double width) {
    if (!_lyricsMode || width <= 0) return;
    final dx = details.delta.dx;
    if (dx.abs() < 0.01) return;
    if (_lyricsDragAccum == 0) {
      // 首次移动决定滑出方向：右滑歌词向右滑出，左滑向左滑出。
      _lyricsSwipeSign = dx > 0 ? 1 : -1;
    }
    _lyricsDragAccum += dx;
    final traveled = (_lyricsSwipeSign * _lyricsDragAccum).clamp(0.0, width);
    _lyricsSwipe.value = 1 - traveled / width;
  }

  Future<void> _onLyricsDragEnd(double velocity, double width) async {
    if (!_lyricsMode) return;
    final progress = _lyricsSwipe.value;
    final shouldClose = progress < 0.72 || velocity * _lyricsSwipeSign > 600;
    if (shouldClose) {
      await _lyricsSwipe.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
      if (!mounted) return;
      setState(() {
        _lyricsMode = false;
        _lyricsSwipeSign = 1;
        _lyricsDragAccum = 0;
      });
    } else {
      await _lyricsSwipe.animateTo(
        1,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
      _lyricsSwipeSign = 1;
      _lyricsDragAccum = 0;
    }
  }

  // ---------------------------------------------------------------------------
  // 封面区左右滑动微调进度
  // ---------------------------------------------------------------------------

  int _zoneForOffset(double localY) {
    final ratio = (localY / math.max(_coverAreaHeight, 1)).clamp(0.0, 0.999);
    if (ratio < 1 / 3) return 0;
    if (ratio < 2 / 3) return 1;
    return 2;
  }

  void _startScrub(PlaybackController controller, DragStartDetails details) {
    if (_scrubbing) return;
    _scrubWasPlaying = controller.isPlaying;
    _scrubOriginal = controller.position;
    _scrubTarget = _scrubOriginal;
    _scrubStartDx = details.globalPosition.dx;
    _scrubDx = 0;
    _scrubZone = _zoneForOffset(details.localPosition.dy);
    _scrubbing = true;
    if (_scrubWasPlaying) unawaited(controller.pause());
    unawaited(HapticFeedback.selectionClick());
    setState(() {});
  }

  void _updateScrub(PlaybackController controller, DragUpdateDetails details) {
    if (!_scrubbing) return;
    final zone = _zoneForOffset(details.localPosition.dy);
    final dx = details.globalPosition.dx - _scrubStartDx;
    final ticks = (dx / _scrubTickSpacing).round();
    final total = controller.duration;
    final adjust = Duration(seconds: ticks * _scrubZoneSeconds[zone]);
    var target = _scrubOriginal + adjust;
    if (target < Duration.zero) target = Duration.zero;
    if (total > Duration.zero && target > total) target = total;
    if (dx == _scrubDx && zone == _scrubZone) return;
    setState(() {
      _scrubDx = dx;
      _scrubZone = zone;
      _scrubTarget = target;
    });
    _maybePreviewScrub(controller);
  }

  /// 拖动中约每 300ms 做一次「seek + 短暂播放」的实时音频预览。
  void _maybePreviewScrub(PlaybackController controller) {
    final now = DateTime.now();
    if (now.difference(_lastPreviewAt).inMilliseconds < 300) return;
    _lastPreviewAt = now;
    final token = ++_previewToken;
    final target = _scrubTarget;
    unawaited(() async {
      try {
        await controller.seek(target);
        if (!mounted || !_scrubbing || token != _previewToken) return;
        await controller.play();
      } catch (_) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (!mounted || !_scrubbing || token != _previewToken) return;
      await controller.pause();
    }());
  }

  void _finishScrub(PlaybackController controller, DragEndDetails details) {
    if (!_scrubbing) return;
    _previewToken++;
    final bottomRect = _bottomControlsRect();
    final cancelled =
        bottomRect != null && bottomRect.contains(details.globalPosition);
    final target = cancelled ? _scrubOriginal : _scrubTarget;
    _scrubbing = false;
    setState(() {});
    unawaited(controller.seek(target));
    if (_scrubWasPlaying) unawaited(controller.play());
    unawaited(HapticFeedback.lightImpact());
  }

  void _cancelScrub(PlaybackController controller) {
    if (!_scrubbing) return;
    _previewToken++;
    _scrubbing = false;
    setState(() {});
    unawaited(controller.seek(_scrubOriginal));
    if (_scrubWasPlaying) unawaited(controller.play());
  }

  Rect? _bottomControlsRect() {
    final bottomContext = _bottomControlsKey.currentContext;
    if (bottomContext == null) return null;
    final renderObject = bottomContext.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  String _formatScrubDelta(Duration value) {
    if (value == Duration.zero) return '±00:00';
    final sign = value.isNegative ? '-' : '+';
    return '$sign${FormatUtils.duration(value.abs())}';
  }

  // ---------------------------------------------------------------------------
  // 页面下滑退出（配合 AppRoutes 的上滑进入路由）
  // ---------------------------------------------------------------------------

  Future<void> _endPageDrag(BuildContext context, double velocityY) async {
    final height = MediaQuery.sizeOf(context).height;
    final shouldPop = _pageDragOffset > height * 0.16 || velocityY > 700;
    if (!shouldPop) {
      setState(() {
        _pageDragging = false;
        _pageDragOffset = 0;
      });
      return;
    }
    // 保持手指拖出的位移，交给路由反向动画继续下滑，避免回弹抖动。
    setState(() => _pageDragging = false);
    final navigator = Navigator.of(context);
    final popped = await navigator.maybePop();
    if (!popped && mounted) {
      setState(() => _pageDragOffset = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final track = controller.current;
    if (track == null && !_queueMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('正在播放')),
        body: const EmptyState(
          icon: Icons.music_note_rounded,
          title: '暂无播放内容',
          subtitle: '去作品详情页选择曲目开始播放',
        ),
      );
    }

    // 背景固定不动；顶栏仅交叉淡化；中间内容区才参与滑动；底部控制栏固定单实例。
    late final Widget body;
    if (_queueMode) {
      body = SafeArea(
        child: Column(
          children: [
            _buildQueueTopBar(context, controller),
            Expanded(child: _buildQueueBody(context, controller)),
          ],
        ),
      );
    } else if (_markersMode) {
      body = SafeArea(
        child: Column(
          children: [
            _buildMarkersTopBar(context, controller),
            Expanded(child: _buildMarkersBody(context, controller)),
          ],
        ),
      );
    } else {
      body = SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 650;
            return Column(
              children: [
                // 顶栏：封面/歌词顶栏交叉淡化，不做位移动画。
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: _lyricsMode ? 1 : 0),
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  builder: (context, fade, _) {
                    return Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        if (fade < 0.999)
                          IgnorePointer(
                            ignoring: fade > 0.001,
                            child: Opacity(
                              opacity: (1 - fade).clamp(0.0, 1.0),
                              child: _buildTopBar(context, controller),
                            ),
                          ),
                        if (fade > 0.001)
                          Opacity(
                            opacity: fade.clamp(0.0, 1.0),
                            child: _buildLyricsTopBar(context, controller),
                          ),
                      ],
                    );
                  },
                ),
                // 仅中间内容区（封面主体 ↔ 歌词主体）跟手滑动/淡出淡入。
                Expanded(
                  child: AnimatedBuilder(
                    animation: _lyricsSwipe,
                    builder: (context, _) {
                      final t = _lyricsSwipe.value.clamp(0.0, 1.0);
                      final width = MediaQuery.sizeOf(context).width;
                      return GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (details) =>
                            _onLyricsDragUpdate(details, width),
                        onHorizontalDragEnd: (details) => unawaited(
                          _onLyricsDragEnd(details.primaryVelocity ?? 0, width),
                        ),
                        onHorizontalDragCancel: () =>
                            unawaited(_onLyricsDragEnd(0, width)),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (t < 0.999)
                              Positioned.fill(
                                child: IgnorePointer(
                                  ignoring: t >= 0.999,
                                  child: Opacity(
                                    opacity: (1 - t).clamp(0.0, 1.0),
                                    child: Transform.translate(
                                      offset: Offset(
                                        -24 * t * _lyricsSwipeSign,
                                        0,
                                      ),
                                      child: _buildCoverMiddle(
                                        context,
                                        controller,
                                        compact: compact,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (t > 0.001)
                              Positioned.fill(
                                child: IgnorePointer(
                                  ignoring: t <= 0.001,
                                  child: Opacity(
                                    opacity: t.clamp(0.0, 1.0),
                                    child: Transform.translate(
                                      offset: Offset(
                                        (1 - t) * width * _lyricsSwipeSign,
                                        0,
                                      ),
                                      child: _buildLyricsMiddle(
                                        context,
                                        controller,
                                        compact: compact,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                // 底部控制栏：单实例、固定不动，不参与切换动画。
                _buildFixedBottomControls(
                  context,
                  controller,
                  compact: compact,
                ),
              ],
            );
          },
        ),
      );
    }

    final content = Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (track != null)
            _PlayerBackground(track: track)
          else
            const ColoredBox(color: Color(0xFF15151A)),
          body,
        ],
      ),
    );
    // 播放页整体使用沉浸式暗色主题：浅色 App 下弹层/对话框也不再呈现亮白底。
    final themed = Theme(data: _immersiveTheme(context), child: content);

    if (_queueMode || _markersMode) return themed;
    // 歌词层可见/切换中时不接管纵向手势，避免影响歌词滚动。
    if (_lyricsSwipe.value > 0.001) return themed;

    // 封面模式下支持下滑手势退出播放页（上滑进入由路由负责）。
    final height = MediaQuery.sizeOf(context).height;
    return AnimatedSlide(
      offset: Offset(0, (_pageDragOffset / height).clamp(0.0, 1.0)),
      duration: _pageDragging
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: (_) => setState(() => _pageDragging = true),
        onVerticalDragUpdate: (details) {
          final delta = details.delta.dy;
          if (delta <= 0 && _pageDragOffset <= 0) return;
          setState(() {
            _pageDragOffset = math.max(0, _pageDragOffset + delta);
          });
        },
        onVerticalDragCancel: () => _endPageDrag(context, 0),
        onVerticalDragEnd: (details) =>
            _endPageDrag(context, details.primaryVelocity ?? 0),
        child: themed,
      ),
    );
  }

  /// 播放页沉浸式暗色主题（浅色模式下的弹层/对话框也保持暗色）。
  ThemeData _immersiveTheme(BuildContext context) {
    final base = Theme.of(context);
    final scheme = ColorScheme.fromSeed(
      seedColor: base.colorScheme.primary,
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      textTheme: base.textTheme,
      primaryTextTheme: base.primaryTextTheme,
    );
  }

  // ---------------------------------------------------------------------------
  // 顶栏
  // ---------------------------------------------------------------------------

  Widget _buildTopBar(BuildContext context, PlaybackController controller) {
    final theme = Theme.of(context);
    final title = cleanPlayerWorkTitle(
      controller.currentWork?.title ?? controller.current?.workTitle ?? '',
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Row(
        children: [
          IconButton(
            key: const Key('player-back'),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          Expanded(
            child: _PlayerTopTitle(
              workTitle: title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            key: const Key('player-more'),
            tooltip: '更多',
            onPressed: () => unawaited(_showMoreMenu(context, controller)),
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  /// 歌词模式顶栏：退出播放页 / 缩略封面 + 标题 / 更多。
  Widget _buildLyricsTopBar(
    BuildContext context,
    PlaybackController controller,
  ) {
    final theme = Theme.of(context);
    final track = controller.current;
    final workTitle = cleanPlayerWorkTitle(
      controller.currentWork?.title ?? track?.workTitle ?? '',
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Row(
        children: [
          IconButton(
            key: const Key('lyrics-close'),
            tooltip: '退出播放页',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(width: 2),
          PlayerCoverThumb(
            url: track == null ? null : trackCoverUrl(context, track),
            size: 34,
            borderRadius: 6,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PlayerTranslatedText(
                  text: track?.trackTitle ?? '歌词',
                  scene: TranslationScene.fileName,
                  textAlign: TextAlign.left,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (workTitle.isNotEmpty)
                  _PlayerTranslatedText(
                    text: workTitle,
                    scene: TranslationScene.title,
                    textAlign: TextAlign.left,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white54,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: const Key('player-more'),
            tooltip: '更多',
            onPressed: () => unawaited(_showMoreMenu(context, controller)),
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 沉浸式顶栏 / 更多菜单（暗色模糊层，浅色模式下不突兀）
  // ---------------------------------------------------------------------------

  Widget _buildQueueTopBar(
    BuildContext context,
    PlaybackController controller,
  ) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Row(
        children: [
          IconButton(
            key: const Key('player-queue-close'),
            tooltip: '收起播放列表',
            onPressed: _toggleQueueMode,
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          Expanded(
            child: Text(
              '播放列表',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildMarkersTopBar(
    BuildContext context,
    PlaybackController controller,
  ) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Row(
        children: [
          IconButton(
            key: const Key('marker-panel-close'),
            tooltip: '收起标记列表',
            onPressed: _closeMarkersMode,
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          Expanded(
            child: Text(
              '播放标记',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  List<(IconData, String, _MoreAction)> _moreMenuItems(
    PlaybackController controller,
  ) {
    return const [
      (Icons.bedtime_rounded, '定时关闭', _MoreAction.sleep),
      (Icons.speed_rounded, '播放速度', _MoreAction.speed),
      (Icons.volume_up_rounded, '音量', _MoreAction.volume),
      (Icons.high_quality_rounded, '音质与缓存', _MoreAction.quality),
    ];
  }

  /// 沉浸式更多菜单：高斯模糊遮罩 + 暗色圆角面板（替代原生 PopupMenu）。
  Future<void> _showMoreMenu(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final theme = Theme.of(context);
    final action = await showGeneralDialog<_MoreAction>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '更多',
      barrierColor: Colors.black.withValues(alpha: 0.22),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, __) {
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: const ColoredBox(color: Color(0x22000000)),
                ),
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 50, right: 12),
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.86),
                    elevation: 0,
                    borderRadius: BorderRadius.circular(18),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final item in _moreMenuItems(controller))
                            InkWell(
                              key: Key('player-more-${item.$3.name}'),
                              onTap: () =>
                                  Navigator.of(dialogContext).pop(item.$3),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 11,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      item.$1,
                                      size: 19,
                                      color: Colors.white70,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      item.$2,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: Colors.white,
                                            fontSize: 14,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );
    if (action != null && context.mounted) {
      _handleMoreAction(context, controller, action);
    }
  }

  void _handleMoreAction(
    BuildContext context,
    PlaybackController controller,
    _MoreAction action,
  ) {
    switch (action) {
      case _MoreAction.sleep:
        unawaited(showSleepTimerSheet(context));
      case _MoreAction.speed:
        unawaited(_showSpeedSheet(context, controller));
      case _MoreAction.volume:
        unawaited(_showVolumeDialog(context, controller));
      case _MoreAction.quality:
        unawaited(_showQualityInfoDialog(context, controller));
    }
  }

  // ---------------------------------------------------------------------------
  // 主体（固定单屏，无滚动）
  // ---------------------------------------------------------------------------

  /// 封面模式的中间内容区（仅此区域参与歌词切换滑动）。
  ///
  /// 封面（真实比例，有字幕时略缩小）→ 曲目标题 → 字幕预览。
  /// 底部控制栏由 [_buildFixedBottomControls] 单独固定渲染。
  Widget _buildCoverMiddle(
    BuildContext context,
    PlaybackController controller, {
    required bool compact,
  }) {
    final lyric = controller.lyric;
    final hasLyric = lyric != null && lyric.cues.isNotEmpty;
    final track = controller.current;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        children: [
          Expanded(
            flex: hasLyric ? 4 : 7,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: hasLyric ? (compact ? 6 : 12) : 0,
                vertical: compact ? 0 : 2,
              ),
              child: _buildCoverWindow(context, controller),
            ),
          ),
          SizedBox(height: compact ? 4 : 6),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.06),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: KeyedSubtree(
              key: ValueKey<String>(track?.trackKey ?? 'none'),
              child: _TrackHeading(controller: controller, compact: compact),
            ),
          ),
          if (hasLyric) ...[
            SizedBox(height: compact ? 2 : 4),
            Expanded(
              flex: 5,
              child: Container(
                key: const Key('player-lyrics-preview-area'),
                alignment: Alignment.center,
                child: _LyricsPreview(
                  controller: controller,
                  onTap: _openLyrics,
                ),
              ),
            ),
          ] else
            SizedBox(height: compact ? 6 : 10),
        ],
      ),
    );
  }

  /// 封面窗口：按真实比例完整显示；切歌时做淡入+缩放过渡。
  ///
  /// 本轮**暂时禁用**封面左右滑动微调（实现保留，外层用 [IgnorePointer]
  /// 关闭手势），恢复时去掉 IgnorePointer 即可。
  Widget _buildCoverWindow(
    BuildContext context,
    PlaybackController controller,
  ) {
    final track = controller.current;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey<String>(track?.trackKey ?? 'none'),
        child: LayoutBuilder(
          builder: (context, coverConstraints) {
            _coverAreaHeight = coverConstraints.maxHeight;
            return IgnorePointer(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (details) =>
                    _startScrub(controller, details),
                onHorizontalDragUpdate: (details) =>
                    _updateScrub(controller, details),
                onHorizontalDragEnd: (details) =>
                    _finishScrub(controller, details),
                onHorizontalDragCancel: () => _cancelScrub(controller),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _CoverArea(controller: controller),
                    if (_scrubbing)
                      IgnorePointer(
                        child: _ScrubOverlay(
                          controller: controller,
                          dx: _scrubDx,
                          zoneLabel: _scrubZoneLabels[_scrubZone],
                          target: _scrubTarget,
                          original: _scrubOriginal,
                          deltaLabel: _formatScrubDelta(
                            _scrubTarget - _scrubOriginal,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 歌词模式的中间内容区（仅此区域参与歌词切换滑动）。
  Widget _buildLyricsMiddle(
    BuildContext context,
    PlaybackController controller, {
    required bool compact,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 2 : 4),
      child: FullLyricsView(controller: controller),
    );
  }

  /// 封面/歌词模式共享的固定底部控制栏（单实例，不参与切换动画）。
  Widget _buildFixedBottomControls(
    BuildContext context,
    PlaybackController controller, {
    required bool compact,
  }) {
    return Container(
      key: _bottomControlsKey,
      padding: EdgeInsets.fromLTRB(18, compact ? 0 : 2, 18, compact ? 6 : 10),
      child: Column(
        key: const Key('player-bottom-controls'),
        mainAxisSize: MainAxisSize.min,
        children: [
          _SecondaryActionsRow(
            controller: controller,
            onOpenMarkers: _openMarkersMode,
          ),
          SizedBox(height: compact ? 2 : 6),
          _ProgressRow(controller: controller),
          SizedBox(height: compact ? 2 : 4),
          _MainControlsRow(
            controller: controller,
            compact: compact,
            queueActive: _queueMode,
            onToggleQueue: _toggleQueueMode,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 沉浸式播放列表（替换主体界面，非弹窗）
  // ---------------------------------------------------------------------------

  Widget _buildQueueBody(BuildContext context, PlaybackController controller) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 600;
        final track = controller.current;
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 6 : 10),
          child: Column(
            children: [
              if (track != null)
                _buildQueueNowPlaying(context, controller, track),
              SizedBox(height: compact ? 4 : 8),
              Expanded(child: _buildQueueList(context, controller)),
              SizedBox(height: compact ? 2 : 6),
              _ProgressRow(controller: controller),
              SizedBox(height: compact ? 2 : 4),
              _MainControlsRow(
                controller: controller,
                compact: compact,
                queueActive: true,
                onToggleQueue: _toggleQueueMode,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildQueueNowPlaying(
    BuildContext context,
    PlaybackController controller,
    PlaybackTrack track,
  ) {
    final theme = Theme.of(context);
    final mode = _queueModeOf(controller);
    return Row(
      children: [
        PlayerCoverThumb(
          url: trackCoverUrl(context, track),
          size: 46,
          borderRadius: 8,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PlayerTranslatedText(
                text: track.trackTitle,
                scene: TranslationScene.fileName,
                textAlign: TextAlign.left,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              _PlayerTranslatedText(
                text: cleanPlayerWorkTitle(track.workTitle),
                scene: TranslationScene.title,
                textAlign: TextAlign.left,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white54,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          key: const Key('player-queue-mode'),
          tooltip: '播放模式：${_queueModeLabel(mode)}（点击切换）',
          onPressed: () => unawaited(_cycleQueueMode(controller)),
          icon: Icon(_queueModeIcon(mode), color: Colors.white70),
        ),
      ],
    );
  }

  Widget _buildQueueList(BuildContext context, PlaybackController controller) {
    final queue = controller.queue;
    final currentIndex = controller.currentIndex;
    if (queue.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Text(
          '队列是空的\n从作品详情页添加曲目后会显示在这里',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.white38,
            height: 1.6,
          ),
        ),
      );
    }
    return ListView(
      key: const Key('player-queue-list'),
      padding: EdgeInsets.zero,
      children: [
        _QueueSectionLabel(
          label: '当前播放队列 · ${queue.length} 首',
          action: TextButton(
            key: const Key('player-queue-clear'),
            onPressed: () => unawaited(_confirmClearQueue(context, controller)),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white54,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            ),
            child: const Text('清空', style: TextStyle(fontSize: 11.5)),
          ),
        ),
        for (var index = 0; index < queue.length; index++) ...[
          _buildQueueItem(
            context,
            controller,
            queue[index],
            index,
            active: index == currentIndex,
          ),
          if (index != queue.length - 1)
            Divider(
              height: 1,
              thickness: 1,
              color: Colors.white.withValues(alpha: 0.08),
            ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildQueueItem(
    BuildContext context,
    PlaybackController controller,
    PlaybackTrack track,
    int index, {
    required bool active,
  }) {
    final theme = Theme.of(context);
    return Dismissible(
      key: ValueKey<String>('queue-dismiss-$index-${track.trackKey}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => unawaited(controller.removeAt(index)),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.32),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white70),
      ),
      child: ListTile(
        key: Key('player-queue-item-$index'),
        onTap: () => unawaited(controller.playAt(index)),
        contentPadding: const EdgeInsets.only(left: 6, right: 0),
        visualDensity: VisualDensity.compact,
        titleAlignment: ListTileTitleAlignment.top,
        leading: SizedBox(
          width: 24,
          child: Center(
            child: active
                ? Icon(
                    Icons.equalizer_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  )
                : Text(
                    '${index + 1}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white38,
                    ),
                  ),
          ),
        ),
        title: Text(
          track.trackTitle,
          softWrap: true,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: active ? theme.colorScheme.primary : Colors.white,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            fontSize: 14.5,
            height: 1.3,
          ),
        ),
        subtitle: MarqueeText(
          key: Key('player-queue-work-title-$index'),
          text: track.workTitle,
          velocity: 20,
          style: theme.textTheme.labelSmall?.copyWith(
            color: Colors.white38,
            height: 1.3,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              FormatUtils.duration(track.duration),
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white38,
              ),
            ),
            IconButton(
              key: Key('player-queue-item-more-$index'),
              tooltip: '更多操作',
              onPressed: () =>
                  unawaited(_showQueueItemMenu(context, controller, index)),
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQueueItemMenu(
    BuildContext context,
    PlaybackController controller,
    int index,
  ) async {
    if (index < 0 || index >= controller.queue.length) return;
    final baseTheme = Theme.of(context);
    final dark = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: baseTheme.colorScheme.primary,
        brightness: Brightness.dark,
      ),
      textTheme: baseTheme.textTheme,
    );
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      showDragHandle: false,
      builder: (_) => Theme(
        data: dark,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.82),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      key: const Key('player-queue-menu-next'),
                      leading: const Icon(Icons.playlist_play_rounded),
                      title: const Text('下一首播放'),
                      onTap: () => Navigator.of(context).pop('next'),
                    ),
                    ListTile(
                      key: const Key('player-queue-menu-up'),
                      enabled: index > 0,
                      leading: const Icon(Icons.arrow_upward_rounded),
                      title: const Text('上移'),
                      onTap: () => Navigator.of(context).pop('up'),
                    ),
                    ListTile(
                      key: const Key('player-queue-menu-down'),
                      enabled: index < controller.queue.length - 1,
                      leading: const Icon(Icons.arrow_downward_rounded),
                      title: const Text('下移'),
                      onTap: () => Navigator.of(context).pop('down'),
                    ),
                    ListTile(
                      key: const Key('player-queue-menu-remove'),
                      leading: const Icon(Icons.delete_outline_rounded),
                      title: const Text('从队列移除'),
                      onTap: () => Navigator.of(context).pop('remove'),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final queue = controller.queue;
    if (index < 0 || index >= queue.length) return;
    switch (action) {
      case 'next':
        final track = queue[index];
        await controller.removeAt(index);
        await controller.addNext(track);
      case 'up':
        await controller.move(index, index - 1);
      case 'down':
        await controller.move(index, index + 2);
      case 'remove':
        await controller.removeAt(index);
    }
  }

  Future<void> _confirmClearQueue(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.black.withValues(alpha: 0.9),
        title: const Text('清空播放队列'),
        content: const Text('将停止播放并移除队列中的全部曲目，确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('player-queue-clear-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.clearQueue();
  }

  // ---------------------------------------------------------------------------
  // 沉浸式标记列表（替换主体界面，非弹窗）
  // ---------------------------------------------------------------------------

  Widget _buildMarkersBody(
    BuildContext context,
    PlaybackController controller,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: MarkerManagerPanel(controller: controller),
    );
  }

  Future<void> _showSpeedSheet(
    BuildContext context,
    PlaybackController controller,
  ) {
    const speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Text(
                '播放速度',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            for (final speed in speeds)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(speed == 1.0 ? '1.0x（正常）' : '${speed}x'),
                trailing: (controller.speed - speed).abs() < 0.01
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  unawaited(controller.setSpeed(speed));
                  Navigator.of(sheetContext).pop();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showVolumeDialog(
    BuildContext context,
    PlaybackController controller,
  ) {
    var value = controller.volume;
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('音量'),
          content: Row(
            children: [
              const Icon(Icons.volume_mute_rounded),
              Expanded(
                child: Slider(
                  value: value,
                  onChanged: (next) {
                    setState(() => value = next);
                    unawaited(controller.setVolume(next));
                  },
                ),
              ),
              Text('${(value * 100).round()}%'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQualityInfoDialog(
    BuildContext context,
    PlaybackController controller,
  ) {
    final track = controller.current;
    if (track == null) return Future<void>.value();
    final settings = context.read<AppSettings>();
    final isLocal = track.localPath != null && track.localPath!.isNotEmpty;
    final rows = <String>[
      '音质偏好：${settings.preferLowQuality ? '压缩（省流）' : '原声'}',
      '边听边缓存：${settings.enableStreamCache ? '已开启' : '已关闭'}',
      '曲目音质标记：${track.quality == 'low' ? '压缩' : '原声'}',
      '当前来源：${isLocal ? '本地文件' : '网络流'}',
      '作品：${track.workTitle}',
      if (track.groupPath.isNotEmpty) '分组：${track.groupPath}',
      if (isLocal) '本地路径：${track.localPath}',
    ];
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('音质与缓存'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(row),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 背景 / 菜单行
// -----------------------------------------------------------------------------

class _PlayerBackground extends StatelessWidget {
  const _PlayerBackground({required this.track});

  final PlaybackTrack track;

  @override
  Widget build(BuildContext context) {
    final cover = trackCoverUrl(context, track);
    const placeholder = ColoredBox(color: Color(0xFF15151A));
    return Stack(
      fit: StackFit.expand,
      children: [
        if (cover != null && cover.isNotEmpty)
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 42, sigmaY: 42),
            child: CachedNetworkImage(
              imageUrl: cover,
              fit: BoxFit.cover,
              placeholder: (_, __) => placeholder,
              errorWidget: (_, __, ___) => placeholder,
            ),
          )
        else
          placeholder,
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.42),
                Colors.black.withValues(alpha: 0.74),
                Colors.black.withValues(alpha: 0.94),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 封面区（真实比例完整显示，无角标 / 无 CV 叠层）
// -----------------------------------------------------------------------------

class _CoverArea extends StatelessWidget {
  const _CoverArea({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final track = controller.current;
    final url = track == null ? null : trackCoverUrl(context, track);

    // 按封面真实宽高比在可用区域内最大化（Center + AspectRatio 不会产生白边）。
    return PlayerAspectCover(
      key: const Key('player-cover'),
      url: url,
      builder: (context, ratio) => Center(
        child: AspectRatio(
          key: const Key('player-cover-box'),
          aspectRatio: ratio,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 30,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _CoverImage(url: url),
            ),
          ),
        ),
      ),
    );
  }
}

/// 封面图片（使用外层 [AspectRatio] 的尺寸，BoxFit.cover 精确铺满）。
class _CoverImage extends StatelessWidget {
  const _CoverImage({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: Colors.white.withValues(alpha: 0.06),
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: 40,
        color: Colors.white.withValues(alpha: 0.2),
      ),
    );
    final imageUrl = url;
    if (imageUrl == null || imageUrl.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: imageUrl,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, __) => placeholder,
      errorWidget: (_, __, ___) => placeholder,
    );
  }
}

// -----------------------------------------------------------------------------
// 曲目信息
// -----------------------------------------------------------------------------

/// 播放页展示作品标题时移除【】中的冗余标注（如「【简体中文版】」「【KU100录音】」）。
String cleanPlayerWorkTitle(String title) {
  final cleaned = title
      .replaceAll(RegExp(r'【[^】]*】'), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  return cleaned.isEmpty ? title.trim() : cleaned;
}

/// 播放页顶栏标题：播放列表名优先（来自专门播放列表时），否则作品标题。
///
/// 单行自动横向滚动（纵向空间固定，不换行、不截断）。
class _PlayerTopTitle extends StatelessWidget {
  const _PlayerTopTitle({required this.workTitle, this.style});

  final String workTitle;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final source = context.watch<PlaybackSourceState>();
    if (source.fromPlaylist) {
      return MarqueeText(
        key: const Key('player-playlist-title'),
        text: source.playlistName!,
        style: style,
        textAlign: TextAlign.center,
      );
    }
    return _PlayerTranslatedText(
      key: const Key('player-work-title-bar'),
      text: workTitle,
      scene: TranslationScene.title,
      textAlign: TextAlign.center,
      marquee: true,
      style: style,
    );
  }
}

/// 播放页标题/作品名的「译文优先」文本。
///
/// - 曲目名使用 [TranslationScene.fileName]，作品名使用 [TranslationScene.title]；
/// - 设置 [AppSettings.playerTitleTranslation] 关闭时始终显示原文；
/// - 翻译未就绪 / 未配置 Key / 场景关闭时显示原文，就绪后由
///   [AutoTranslatedText] 的监听自动更新为译文；翻译失败回退原文；
/// - [marquee] 为 true 时用单行横向滚动展示（用于顶栏等固定高度场景）。
class _PlayerTranslatedText extends StatefulWidget {
  const _PlayerTranslatedText({
    super.key,
    required this.text,
    required this.scene,
    this.style,
    this.textAlign = TextAlign.center,
    this.marquee = false,
  });

  final String text;
  final TranslationScene scene;
  final TextStyle? style;
  final TextAlign textAlign;
  final bool marquee;

  @override
  State<_PlayerTranslatedText> createState() => _PlayerTranslatedTextState();
}

class _PlayerTranslatedTextState extends State<_PlayerTranslatedText> {
  String? _resolved;
  String? _requestedKey;

  void _scheduleTranslation(TranslationController translation, String key) {
    if (_requestedKey == key) return;
    _requestedKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final value = await translation.translate(widget.text, widget.scene);
        if (!mounted) return;
        final trimmed = value?.trim();
        if (trimmed != null && trimmed.isNotEmpty) {
          setState(() => _resolved = trimmed);
        }
      } catch (_) {
        // 失败回退原文。
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = context.watch<AppSettings>().playerTitleTranslation;
    final translation = maybeTranslationController(context);
    final usable =
        enabled &&
        translation != null &&
        translation.ready &&
        translation.enabled &&
        translation.configured &&
        translation.isSceneEnabled(widget.scene);

    if (!widget.marquee) {
      if (!usable) {
        return Text(
          widget.text,
          style: widget.style,
          textAlign: widget.textAlign,
          overflow: TextOverflow.visible,
          softWrap: true,
        );
      }
      return AutoTranslatedText(
        text: widget.text,
        scene: widget.scene,
        style: widget.style,
        textAlign: widget.textAlign,
        overflow: TextOverflow.visible,
      );
    }

    var display = widget.text;
    if (usable) {
      final key =
          '${widget.scene.value}|${translation.targetLanguage.code}|${widget.text}';
      final cached = translation.cached(widget.text, widget.scene)?.trim();
      final value = (cached == null || cached.isEmpty ? _resolved : cached)
          ?.trim();
      if (value != null && value.isNotEmpty && value != widget.text) {
        display = value;
      } else if ((cached == null || cached.isEmpty) && _requestedKey != key) {
        _scheduleTranslation(translation, key);
      }
    }
    return MarqueeText(
      text: display,
      style: widget.style,
      textAlign: widget.textAlign,
    );
  }
}

class _TrackHeading extends StatelessWidget {
  const _TrackHeading({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    if (track == null) return const SizedBox.shrink();
    final workTitle = cleanPlayerWorkTitle(track.workTitle);
    final path = track.groupPath.trim();
    return Column(
      children: [
        // 曲目名：完整显示不截断（可换行）。
        _PlayerTranslatedText(
          key: const Key('player-track-title'),
          text: track.trackTitle,
          scene: TranslationScene.fileName,
          textAlign: TextAlign.center,
          style: (theme.textTheme.titleLarge ?? const TextStyle()).copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: compact ? 19 : 22,
            height: 1.22,
          ),
        ),
        const SizedBox(height: 2),
        // 作品标题一行、文件路径另起一行（小灰字）。
        _PlayerTranslatedText(
          key: const Key('player-work-title'),
          text: workTitle,
          scene: TranslationScene.title,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: compact ? 11.5 : 12.5,
            height: 1.3,
          ),
        ),
        if (path.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              path,
              key: const Key('player-path'),
              textAlign: TextAlign.center,
              softWrap: true,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.38),
                fontSize: compact ? 10 : 10.5,
                height: 1.2,
              ),
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 字幕区（默认封面模式，有字幕时显示当前行 ±1）
// -----------------------------------------------------------------------------

/// 封面模式下的字幕：当前行 + 上下若干行（5 行，空间足够时 7 行），
/// 上下边界渐隐、按距离做轻微纵深/缩放，切行时整体上下滚动过渡。
/// 点击进入歌词模式。
class _LyricsPreview extends StatefulWidget {
  const _LyricsPreview({required this.controller, required this.onTap});

  final PlaybackController controller;
  final VoidCallback onTap;

  @override
  State<_LyricsPreview> createState() => _LyricsPreviewState();
}

class _LyricsPreviewState extends State<_LyricsPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  int? _renderedCenter;
  int? _previousCenter;
  int _direction = 1;

  static const double _travel = 34;

  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  void _syncCenter(int center) {
    final rendered = _renderedCenter;
    if (rendered == center) return;
    _previousCenter = rendered;
    _direction = rendered == null || center >= rendered ? 1 : -1;
    _renderedCenter = center;
    if (rendered == null) {
      _transition.value = 1;
    } else {
      _transition.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lyric = widget.controller.lyric;
    if (lyric == null || lyric.cues.isEmpty) return const SizedBox.shrink();
    final cues = lyric.cues;
    var center = lyric.isSynced ? lyric.indexAt(widget.controller.position) : 0;
    if (center < 0) center = 0;
    if (center >= cues.length) center = cues.length - 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final radius = height >= 252
            ? 3
            : height >= 160
            ? 2
            : 1;
        _syncCenter(center);

        return GestureDetector(
          key: const Key('player-lyrics-preview'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: ShaderMask(
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: [0, 0.18, 0.82, 1],
            ).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: AnimatedBuilder(
              animation: _transition,
              builder: (context, _) {
                final t = Curves.easeOutCubic.transform(
                  _transition.value.clamp(0.0, 1.0),
                );
                final previous = _previousCenter;
                return Stack(
                  alignment: Alignment.center,
                  fit: StackFit.expand,
                  children: [
                    if (previous != null)
                      _buildBlock(
                        context,
                        cues,
                        previous,
                        radius,
                        opacity: 1 - t,
                        translateY: -_direction * _travel * t,
                      ),
                    _buildBlock(
                      context,
                      cues,
                      _renderedCenter ?? center,
                      radius,
                      opacity: previous == null ? 1 : t,
                      translateY: previous == null
                          ? 0
                          : _direction * _travel * (1 - t),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildBlock(
    BuildContext context,
    List<SubtitleCue> cues,
    int center,
    int radius, {
    required double opacity,
    required double translateY,
  }) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, translateY),
        child: LayoutBuilder(
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: SizedBox(
              width: constraints.maxWidth,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var offset = -radius; offset <= radius; offset++)
                    _buildLine(context, cues, center + offset, offset, radius),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLine(
    BuildContext context,
    List<SubtitleCue> cues,
    int index,
    int offset,
    int radius,
  ) {
    final theme = Theme.of(context);
    if (index < 0 || index >= cues.length) {
      return SizedBox(height: radius >= 3 ? 30 : 32);
    }
    final active = offset == 0;
    final depth = (offset / (radius == 0 ? 1 : radius)).clamp(-1.0, 1.0);
    final lineOpacity = active
        ? 1.0
        : (1 - depth.abs() * 0.52).clamp(0.28, 1.0);
    final scale = 1 - depth.abs() * 0.06;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.0012)
        ..rotateX(depth * 0.10)
        ..scale(scale),
      child: Opacity(
        opacity: lineOpacity,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: active ? 4 : 3),
          child: Text(
            cues[index].text,
            textAlign: TextAlign.center,
            softWrap: true,
            style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
              color: active
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.52),
              fontSize: active ? 19.5 : 16,
              height: 1.38,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              // 歌词预览不要任何文字阴影。
              shadows: null,
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryActionsRow extends StatelessWidget {
  const _SecondaryActionsRow({
    required this.controller,
    required this.onOpenMarkers,
  });

  final PlaybackController controller;
  final VoidCallback onOpenMarkers;

  @override
  Widget build(BuildContext context) {
    final track = controller.current;
    final collection = context.watch<CollectionState>();
    final work = track == null
        ? null
        : workForTrack(track, controller.currentWork);
    final isFavorite = work != null && collection.isFavorite(work.id);
    final sleep = controller.sleepTimer;
    final loop = controller.abLoop;

    return SizedBox(
      height: 44,
      child: Row(
        children: [
          _RoundAction(
            key: const Key('player-sleep'),
            icon: Icons.bedtime_rounded,
            tooltip: '定时关闭',
            active: sleep.isActive,
            badge: _sleepBadge(sleep),
            onTap: () => unawaited(showSleepTimerSheet(context)),
          ),
          const SizedBox(width: 2),
          _RoundAction(
            key: const Key('player-ab-loop'),
            icon: Icons.linear_scale_rounded,
            tooltip: _abTooltip(loop),
            active: loop.enabled,
            badge: loop.isComplete ? 'A-B' : (loop.a != null ? 'A' : null),
            onTap: () => _cycleAbLoop(context),
            onLongPress: () => unawaited(
              handleAbButtonLongPress(
                context,
                controller,
                onOpenManager: onOpenMarkers,
              ),
            ),
          ),
          const SizedBox(width: 2),
          _RoundAction(
            key: const Key('player-favorite'),
            icon: isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
            tooltip: isFavorite ? '取消收藏' : '收藏',
            active: isFavorite,
            activeColor: Colors.amber,
            onTap: () => unawaited(_toggleFavorite(context, collection, work)),
          ),
          const Spacer(),
          _RoundAction(
            key: const Key('player-lyric-source'),
            icon: Icons.subtitles_rounded,
            tooltip: '选择字幕',
            active: controller.hasLyric,
            onTap: () => unawaited(showLyricSourceSheet(context, controller)),
          ),
          const SizedBox(width: 2),
          _RoundAction(
            key: const Key('player-work-detail'),
            icon: Icons.album_rounded,
            tooltip: '作品详情',
            onTap: () {
              if (track == null) return;
              final work = workForTrack(track, controller.currentWork);
              unawaited(
                Navigator.of(
                  context,
                  rootNavigator: true,
                ).push(AppRoutes.workDetail(work)),
              );
            },
          ),
        ],
      ),
    );
  }

  static Future<void> _toggleFavorite(
    BuildContext context,
    CollectionState collection,
    Work? work,
  ) async {
    if (work == null) return;
    final added = await collection.toggleFavorite(work);
    if (!context.mounted) return;
    showSnack(context, added ? '已收藏' : '已取消收藏');
  }

  /// A-B 按钮单击状态循环：初始 → 标记 A → 标记 B 并循环 → 取消。
  void _cycleAbLoop(BuildContext context) {
    final loop = controller.abLoop;
    if (loop.a == null && loop.b == null) {
      controller.setLoopPointA(controller.position);
      showSnack(
        context,
        '已标记 A 点 ${FormatUtils.duration(controller.position)}',
      );
      return;
    }
    if (loop.a != null && loop.b == null) {
      final aPoint = loop.a!;
      controller.setLoopPointB(controller.position);
      final updated = controller.abLoop;
      if (updated.isComplete) {
        controller.setAbLoopEnabled(true);
        showSnack(context, '已标记 B 点，开始 A-B 循环');
      } else {
        showSnack(
          context,
          'B 点需在 A 点 ${FormatUtils.duration(aPoint)} 之后',
          error: true,
        );
      }
      return;
    }
    controller.clearAbLoop();
    showSnack(context, '已取消 A-B 循环');
  }

  /// 长按：标记命名保存 / 标记管理（由 marker_menu 处理）。
  static String _abTooltip(AbLoopState loop) {
    if (loop.isComplete) {
      return loop.enabled ? '取消 A-B 循环（长按管理标记）' : '开启 A-B 循环（长按管理标记）';
    }
    if (loop.a != null) return '标记 B 点（长按保存标记点）';
    return '标记 A 点（长按标记管理）';
  }

  static String? _sleepBadge(SleepTimerState sleep) {
    if (!sleep.isActive) return null;
    if (sleep.mode == SleepTimerMode.endOfTrack) return '曲末';
    final remaining = sleep.remaining;
    if (remaining == null) return '定时';
    if (remaining.inHours > 0) return '${remaining.inHours}h';
    if (remaining.inMinutes > 0) return '${remaining.inMinutes}m';
    return '${remaining.inSeconds}s';
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.onLongPress,
    this.active = false,
    this.activeColor,
    this.badge,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool active;
  final Color? activeColor;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active ? (activeColor ?? Colors.white) : Colors.white70;
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        onLongPress: onLongPress,
        radius: 22,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: active ? 0.16 : 0.07),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              if (badge != null)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge!,
                      style: TextStyle(
                        color: theme.colorScheme.onPrimary,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 沉浸式播放列表分节标题
// -----------------------------------------------------------------------------

class _QueueSectionLabel extends StatelessWidget {
  const _QueueSectionLabel({required this.label, this.action});

  final String label;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 0, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white38,
                letterSpacing: 0.3,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 进度条（缓冲 + A-B 标记 + 拖动预览）
// -----------------------------------------------------------------------------

class _ProgressRow extends StatefulWidget {
  const _ProgressRow({required this.controller});

  final PlaybackController controller;

  @override
  State<_ProgressRow> createState() => _ProgressRowState();
}

class _ProgressRowState extends State<_ProgressRow> {
  /// Slider 轨道真实内边距：overlayRadius(14)*2/2 = 14。
  static const double _sliderTrackInset = 14.0;

  bool _dragging = false;
  Duration _dragValue = Duration.zero;
  PlaybackMarker? _snappedMarker;

  @override
  Widget build(BuildContext context) {
    // 标记变化（新增/删除/重命名）时刷新进度条上的标记与吸附信息。
    return ListenableBuilder(
      listenable: widget.controller.markerStore,
      builder: (context, _) => _buildRow(context),
    );
  }

  Widget _buildRow(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final totalMs = math.max(controller.duration.inMilliseconds, 1);
    final displayed = _dragging ? _dragValue : controller.position;
    final valueMs = displayed.inMilliseconds.clamp(0, totalMs).toDouble();
    final bufferedMs = controller.bufferedPosition.inMilliseconds
        .clamp(0, totalMs)
        .toDouble();
    final loop = controller.abLoop;
    final markers = controller.markers;

    double ratio(Duration value) =>
        (value.inMilliseconds / totalMs).clamp(0.0, 1.0);

    final timeStyle = theme.textTheme.bodySmall?.copyWith(
      color: Colors.white.withValues(alpha: 0.66),
      fontSize: 11,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return SizedBox(
      height: 40,
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              FormatUtils.duration(displayed),
              textAlign: TextAlign.left,
              style: timeStyle,
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                const trackInset = _sliderTrackInset;
                final usable = math.max(width - trackInset * 2, 1.0);
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    // 用户标记：时间段用色带，时间点用细竖线。
                    for (final marker in markers)
                      if (marker.isSegment)
                        Positioned(
                          key: Key('progress-marker-${marker.id}'),
                          left: trackInset + ratio(marker.start) * usable,
                          width: math.max(
                            (ratio(marker.end!) - ratio(marker.start)) * usable,
                            1.0,
                          ),
                          child: IgnorePointer(
                            child: Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.tertiary.withValues(
                                  alpha: 0.35,
                                ),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        )
                      else
                        Positioned(
                          key: Key('progress-marker-${marker.id}'),
                          left: trackInset + ratio(marker.start) * usable - 1.0,
                          child: IgnorePointer(
                            child: Container(
                              width: 2,
                              height: 10,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.tertiary.withValues(
                                  alpha: 0.8,
                                ),
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ),
                        ),
                    if (loop.isComplete)
                      Positioned(
                        key: const Key('progress-ab-band'),
                        left: trackInset + ratio(loop.a!) * usable,
                        width: math.max(
                          (ratio(loop.b!) - ratio(loop.a!)) * usable,
                          1.0,
                        ),
                        child: IgnorePointer(
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: Colors.orangeAccent.withValues(
                                alpha: 0.28,
                              ),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white.withValues(
                          alpha: 0.22,
                        ),
                        secondaryActiveTrackColor: Colors.white.withValues(
                          alpha: 0.45,
                        ),
                        thumbColor: Colors.white,
                        overlayColor: Colors.white24,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                      ),
                      child: Slider(
                        key: const Key('player-seek'),
                        min: 0,
                        max: totalMs.toDouble(),
                        value: valueMs,
                        secondaryTrackValue: bufferedMs,
                        onChangeStart: _updateDrag,
                        onChanged: _updateDrag,
                        onChangeEnd: (value) {
                          final target = _snappedMarker == null
                              ? Duration(milliseconds: value.round())
                              : _dragValue;
                          setState(() {
                            _dragging = false;
                            _dragValue = Duration.zero;
                            _snappedMarker = null;
                          });
                          unawaited(controller.seek(target));
                        },
                      ),
                    ),
                    if (loop.a != null)
                      Positioned(
                        key: const Key('progress-ab-a'),
                        left: trackInset + ratio(loop.a!) * usable - 7,
                        top: 0,
                        bottom: 0,
                        child: _AbMarker(
                          enabled: loop.enabled,
                          label: 'A',
                          color: Colors.amber,
                        ),
                      ),
                    if (loop.b != null)
                      Positioned(
                        key: const Key('progress-ab-b'),
                        left: trackInset + ratio(loop.b!) * usable - 7,
                        top: 0,
                        bottom: 0,
                        child: _AbMarker(
                          enabled: loop.enabled,
                          label: 'B',
                          color: Colors.orangeAccent,
                        ),
                      ),
                    if (_snappedMarker != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '吸附「${_snappedMarker!.name}」',
                                softWrap: true,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.tertiary,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              FormatUtils.duration(Duration(milliseconds: totalMs)),
              textAlign: TextAlign.right,
              style: timeStyle,
            ),
          ),
        ],
      ),
    );
  }

  /// 拖动 seek 时吸附到 ±500ms 内的标记点/时间段端点。
  void _updateDrag(double value) {
    final raw = Duration(milliseconds: value.round());
    final snap = _snapToMarker(raw);
    final snapped = snap?.$2;
    if (snapped?.id != _snappedMarker?.id) {
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() {
      _dragging = true;
      _dragValue = snap?.$1 ?? raw;
      _snappedMarker = snapped;
    });
  }

  (Duration, PlaybackMarker)? _snapToMarker(Duration raw) {
    const maxDistanceMs = 500;
    final rawMs = raw.inMilliseconds;
    var bestDistance = maxDistanceMs + 1;
    Duration? bestTime;
    PlaybackMarker? bestMarker;
    for (final marker in widget.controller.markers) {
      final candidates = <Duration>[
        marker.start,
        if (marker.isSegment) marker.end!,
      ];
      for (final candidate in candidates) {
        final distance = (candidate.inMilliseconds - rawMs).abs();
        if (distance > maxDistanceMs || distance >= bestDistance) continue;
        bestDistance = distance;
        bestTime = candidate;
        bestMarker = marker;
      }
    }
    if (bestMarker == null || bestTime == null) return null;
    return (bestTime, bestMarker);
  }
}

class _AbMarker extends StatelessWidget {
  const _AbMarker({
    required this.enabled,
    required this.label,
    required this.color,
  });

  final bool enabled;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final effective = enabled ? color : color.withValues(alpha: 0.45);
    return IgnorePointer(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
              decoration: BoxDecoration(
                color: effective,
                borderRadius: BorderRadius.circular(3),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 2,
                  ),
                ],
              ),
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.black87,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
            Container(
              width: 2,
              height: 10,
              decoration: BoxDecoration(
                color: effective,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 主控件行：队列 / 上一首 / 播放暂停 / 下一首 / 循环
// -----------------------------------------------------------------------------

class _MainControlsRow extends StatelessWidget {
  const _MainControlsRow({
    required this.controller,
    required this.compact,
    required this.onToggleQueue,
    this.queueActive = false,
  });

  final PlaybackController controller;
  final bool compact;
  final VoidCallback onToggleQueue;
  final bool queueActive;

  @override
  Widget build(BuildContext context) {
    final skipSize = compact ? 30.0 : 34.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _MainIconButton(
          key: const Key('player-queue'),
          icon: queueActive
              ? Icons.queue_music_rounded
              : Icons.queue_music_outlined,
          tooltip: queueActive ? '收起播放列表' : '播放队列',
          active: queueActive,
          onTap: onToggleQueue,
        ),
        _MainIconButton(
          key: const Key('player-previous'),
          icon: Icons.skip_previous_rounded,
          tooltip: '上一首',
          iconSize: skipSize,
          onTap: () => unawaited(controller.previous()),
        ),
        _PlayPauseButton(controller: controller, compact: compact),
        _MainIconButton(
          key: const Key('player-next'),
          icon: Icons.skip_next_rounded,
          tooltip: '下一首',
          iconSize: skipSize,
          onTap: () => unawaited(controller.next()),
        ),
        _MainIconButton(
          key: const Key('player-repeat'),
          icon: _queueModeIcon(_queueModeOf(controller)),
          tooltip: '播放模式：${_queueModeLabel(_queueModeOf(controller))}（点击切换）',
          onTap: () => unawaited(_cycleQueueMode(controller)),
        ),
      ],
    );
  }
}

class _MainIconButton extends StatelessWidget {
  const _MainIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconSize = 24,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double iconSize;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final placeholder = iconSize + 18;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: iconSize,
      visualDensity: VisualDensity.compact,
      color: Colors.white,
      // active/inactive 使用完全相同的固定占位，避免高亮圆导致图标横向位移。
      icon: SizedBox(
        width: placeholder,
        height: placeholder,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (active)
              Container(
                width: iconSize + 10,
                height: iconSize + 10,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                ),
              ),
            Icon(
              icon,
              size: iconSize,
              color: active ? Colors.black : Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 62.0 : 74.0;
    final busy = controller.isLoading || controller.isBuffering;
    return Tooltip(
      message: controller.isPlaying ? '暂停' : '播放',
      child: GestureDetector(
        key: const Key('player-play-pause'),
        onTap: () => unawaited(controller.togglePlay()),
        child: SizedBox(
          width: size + 12,
          height: size + 12,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 缓冲中：围绕播放/暂停键的环形进度（不再用角标文字）。
              if (busy)
                SizedBox(
                  width: size + 10,
                  height: size + 10,
                  child: const CircularProgressIndicator(
                    strokeWidth: 3,
                    color: Colors.white70,
                  ),
                ),
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    controller.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: size * 0.56,
                    color: Colors.black87,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 封面区左右滑动微调进度：拖动遮罩 + 自定义刻度尺
// -----------------------------------------------------------------------------

class _ScrubOverlay extends StatelessWidget {
  const _ScrubOverlay({
    required this.controller,
    required this.dx,
    required this.zoneLabel,
    required this.target,
    required this.original,
    required this.deltaLabel,
  });

  final PlaybackController controller;
  final double dx;
  final String zoneLabel;
  final Duration target;
  final Duration original;
  final String deltaLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      key: const Key('player-scrub-overlay'),
      behavior: HitTestBehavior.opaque,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: Colors.black.withValues(alpha: 0.44)),
          CustomPaint(
            painter: _ScrubRulerPainter(
              dx: dx,
              tickSpacing: _PlayerPageState._scrubTickSpacing,
              color: Colors.white,
              highlight: theme.colorScheme.primary,
            ),
          ),
          Positioned(
            left: 14,
            right: 14,
            top: 10,
            child: Row(
              children: [
                Text(
                  '左右拖动微调进度',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
                const Spacer(),
                Text(
                  '松手提交',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  deltaLabel,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 30,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    shadows: const [
                      Shadow(color: Colors.black87, blurRadius: 10),
                      Shadow(color: Colors.black54, blurRadius: 3),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${FormatUtils.duration(target)} / '
                  '${FormatUtils.duration(controller.duration)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 12.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    zoneLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 10,
            child: Text(
              '手指越靠上越精细 · 拖到底部控制栏松手可取消',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.4),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 刻度尺：以中心为零位，随横向拖动量滚动；每 5 格加长刻度。
class _ScrubRulerPainter extends CustomPainter {
  const _ScrubRulerPainter({
    required this.dx,
    required this.tickSpacing,
    required this.color,
    required this.highlight,
  });

  final double dx;
  final double tickSpacing;
  final Color color;
  final Color highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final centerY = size.height / 2;
    final phase = dx % tickSpacing;
    final paint = Paint();
    final maxTicks = (size.width / tickSpacing).ceil() + 2;
    for (var k = -maxTicks; k <= maxTicks; k++) {
      final x = centerX + phase + k * tickSpacing;
      if (x < -tickSpacing || x > size.width + tickSpacing) continue;
      final tickIndex = ((x - centerX - dx) / tickSpacing).round();
      final major = tickIndex % 5 == 0;
      paint
        ..color = color.withValues(alpha: major ? 0.55 : 0.22)
        ..strokeWidth = major ? 1.4 : 1.0;
      final height = major ? 18.0 : 9.0;
      canvas.drawLine(
        Offset(x, centerY - height / 2),
        Offset(x, centerY + height / 2),
        paint,
      );
    }
    // 中心零位标记。
    final centerPaint = Paint()
      ..color = highlight
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(centerX, centerY - 13),
      Offset(centerX, centerY + 13),
      centerPaint,
    );
    canvas.drawCircle(Offset(centerX, centerY - 18), 3, centerPaint);
  }

  @override
  bool shouldRepaint(covariant _ScrubRulerPainter oldDelegate) =>
      oldDelegate.dx != dx ||
      oldDelegate.tickSpacing != tickSpacing ||
      oldDelegate.color != color ||
      oldDelegate.highlight != highlight;
}
