import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/playback_marker.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../../state/playback/playback_controller.dart' hide RepeatMode;
import '../../state/playback/playback_controller.dart'
    as playback
    show RepeatMode;
import '../../state/playback_source_state.dart';
import '../../state/user_reviews_state.dart';
import '../common/states.dart';
import '../navigation/app_routes.dart';
import 'lyric_source_sheet.dart';
import 'lyrics_fullscreen.dart';
import 'marker_menu.dart';
import 'player_common.dart';
import 'player_cover_area.dart';
import 'player_lyrics_preview.dart';
import 'player_queue_list.dart';
import 'player_scrub_overlay.dart';
import 'player_translated_text.dart';
import 'sleep_timer_sheet.dart';

/// 全屏播放页：**固定单屏布局，不滚动**。
///
/// 结构（参考用户另一客户端）：
/// 顶栏[返回 | 作品名 | 分享 / 更多] → 封面（完整比例，左右 -10s/+10s，
/// 左下 CV）→ 曲目标题 → 次级控件行[定时 / A-B / 收藏 / 词] →
/// 进度条（缓冲 + A-B 标记 + 拖动预览）→ 主控件行[队列 / 上一首 /
/// 播放暂停 / 下一首 / 循环]。
///
/// 返回键层级（见 `AppBack`）：
/// - 播放页由 [AppRoutes.openPlayer] 推到**根 Navigator**，返回键只作用于
///   播放页本身，绝不会弹出压在下面的 AppShell 页面；
/// - 队列页 / 歌词页是播放页内部的视图（不是独立路由）：系统返回先收起它们，
///   收起后 `canPop` 变 true，下一次返回由根 Navigator 关闭播放页；
/// - 顶栏返回键 / 歌词页关闭键表达「退出播放页」，始终直接关闭播放页，
///   不经过内部视图的收起流程。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});

  /// 打开播放页时直接进入沉浸式播放列表（迷你播放器「播放列表」键使用）。
  static bool openQueueOnStart = false;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

/// 更多菜单项。
enum _MoreAction { sleep, speed, volume, quality, mono }

/// 播放模式（列表单次 / 列表循环 / 单曲循环 / 列表随机）。
enum _QueueMode { once, all, one, shuffle }

_QueueMode _queueModeOf(PlaybackController controller) {
  if (controller.shuffleEnabled) return _QueueMode.shuffle;
  return switch (controller.repeatMode) {
    playback.RepeatMode.off => _QueueMode.once,
    playback.RepeatMode.all => _QueueMode.all,
    playback.RepeatMode.one => _QueueMode.one,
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
      await controller.setRepeatMode(playback.RepeatMode.off);
    case _QueueMode.all:
      if (controller.shuffleEnabled) await controller.toggleShuffle();
      await controller.setRepeatMode(playback.RepeatMode.all);
    case _QueueMode.one:
      if (controller.shuffleEnabled) await controller.toggleShuffle();
      await controller.setRepeatMode(playback.RepeatMode.one);
    case _QueueMode.shuffle:
      if (!controller.shuffleEnabled) await controller.toggleShuffle();
      await controller.setRepeatMode(playback.RepeatMode.all);
  }
}

class _PlayerPageState extends State<PlayerPage>
    with SingleTickerProviderStateMixin {
  PlaybackController? _controller;
  String? _lastErrorShown;
  bool _lyricsMode = false;
  bool _queueMode = false;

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
      // 队列清空后保留沉浸式队列页以展示空态；歌词页回到封面。
      if (_lyricsMode) {
        setState(() {
          _lyricsMode = false;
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
        _lyricsSwipe.value = 0;
        _lyricsSwipeSign = 1;
        _lyricsDragAccum = 0;
      }
    });
  }

  /// 退出播放页（只关闭根 Navigator 上的播放页路由）。
  ///
  /// 播放页内部视图（队列 / 歌词）不是独立页面，顶栏返回与歌词页关闭按钮
  /// 都表达「退出播放页」，因此这里显式 `pop` 根 Navigator、绕过 [PopScope]
  /// 的内层收起逻辑；不会经由内部 Navigator 或 AppShell 页面处理。
  void _exitPlayerPage(BuildContext context) {
    Navigator.of(context, rootNavigator: true).pop();
  }

  /// 系统返回：先收起播放页内部视图（队列 → 歌词），再让根 Navigator 关闭播放页。
  ///
  /// 队列 / 歌词收起后 [PopScope.canPop] 变 true，返回事件不再被拦截，
  /// 下一次返回直接关闭播放页本身。
  void _handleSystemBack() {
    if (_queueMode) {
      setState(() => _queueMode = false);
      return;
    }
    if (!_lyricsMode) return;
    if (_lyricsSwipe.value < 1) {
      _lyricsSwipe.value = 1;
      return;
    }
    setState(() => _lyricsMode = false);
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
    final ticks = (dx / kScrubTickSpacing).round();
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
    late Widget bodyContent;
    if (_queueMode) {
      bodyContent = SafeArea(
        child: Column(
          children: [
            _buildQueueTopBar(context, controller),
            Expanded(child: _buildQueueBody(context, controller)),
          ],
        ),
      );
    } else {
      bodyContent = SafeArea(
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

    // 队列页 ↔ 播放主体切换：淡入 + 轻微水平滑入，避免整块界面瞬间跳变。
    final body = AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.expand,
        children: [...previousChildren, if (currentChild != null) currentChild],
      ),
      transitionBuilder: (child, animation) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.06, 0),
              end: Offset.zero,
            ).animate(curve),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey<String>(_queueMode ? 'queue' : 'player'),
        child: bodyContent,
      ),
    );

    final content = Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (track != null)
            PlayerBackground(track: track)
          else
            const ColoredBox(color: Color(0xFF15151A)),
          body,
        ],
      ),
    );
    // 播放页整体使用沉浸式暗色主题：浅色 App 下弹层/对话框也不再呈现亮白底。
    final themed = Theme(data: _immersiveTheme(context), child: content);

    final overlayOpen = _queueMode;
    final lyricsOpen = _lyricsMode;
    final hasInnerLayer = overlayOpen || lyricsOpen;
    Widget page;
    if (overlayOpen || _lyricsSwipe.value > 0.001) {
      page = themed;
    } else {
      // 封面模式下支持下滑手势退出播放页（上滑进入由路由负责）。
      final height = MediaQuery.sizeOf(context).height;
      page = AnimatedSlide(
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

    // 系统返回键：先收起播放页内部视图（队列 → 歌词），再退出播放页。
    // 播放页压在根 Navigator 上，返回事件不可能作用到下面的 AppShell 页面。
    return PopScope(
      canPop: !hasInnerLayer,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleSystemBack();
      },
      child: page,
    );
  }

  /// 播放页沉浸式暗色主题（浅色模式下的弹层/对话框也保持暗色）。
  ///
  /// 播放页会随进度以约 4.5Hz 重建；ColorScheme.fromSeed 开销较大，
  /// 这里按基础主题缓存，避免每帧重新生成配色。
  ColorScheme? _immersiveBaseScheme;
  ThemeData? _immersiveThemeCache;

  ThemeData _immersiveTheme(BuildContext context) {
    final base = Theme.of(context);
    final cached = _immersiveThemeCache;
    if (cached != null && identical(_immersiveBaseScheme, base.colorScheme)) {
      return cached;
    }
    final scheme = ColorScheme.fromSeed(
      seedColor: base.colorScheme.primary,
      brightness: Brightness.dark,
    );
    final theme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      textTheme: base.textTheme,
      primaryTextTheme: base.primaryTextTheme,
    );
    _immersiveBaseScheme = base.colorScheme;
    _immersiveThemeCache = theme;
    return theme;
  }

  // ---------------------------------------------------------------------------
  // 顶栏
  // ---------------------------------------------------------------------------

  /// 封面模式顶栏：仅保留操作按钮（返回 / 更多），不再显示标题。
  ///
  /// 标题信息由封面区下方的标题行与歌词页顶部的两行标题承担。
  Widget _buildTopBar(BuildContext context, PlaybackController controller) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Row(
        children: [
          IconButton(
            key: const Key('player-back'),
            tooltip: '返回',
            // 顶栏返回 = 退出播放页，不先经过内部视图收起流程。
            onPressed: () => _exitPlayerPage(context),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const Spacer(),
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

  /// 歌词模式顶栏：仅保留操作按钮（退出播放页 / 更多）。
  ///
  /// 歌词页顶部的封面缩略图与两行标题已下移到歌词内容层，随歌词页一起
  /// 参与左右切换/跟手滑动（见 [_buildLyricsMiddle]）。
  Widget _buildLyricsTopBar(
    BuildContext context,
    PlaybackController controller,
  ) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Row(
        children: [
          IconButton(
            key: const Key('lyrics-close'),
            tooltip: '退出播放页',
            // 歌词页关闭键 = 退出播放页：绕过 PopScope 的内层收起拦截，
            // 只关闭根 Navigator 上的播放页。
            onPressed: () => _exitPlayerPage(context),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const Spacer(),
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

  List<(IconData, String, _MoreAction)> _moreMenuItems(
    PlaybackController controller,
  ) {
    return [
      const (Icons.bedtime_rounded, '睡眠模式', _MoreAction.sleep),
      const (Icons.speed_rounded, '播放速度', _MoreAction.speed),
      const (Icons.volume_up_rounded, '音量', _MoreAction.volume),
      const (Icons.high_quality_rounded, '音质与缓存', _MoreAction.quality),
      (
        Icons.call_merge_rounded,
        controller.monoChannelEnabled ? '关闭合并声道' : '合并声道',
        _MoreAction.mono,
      ),
    ];
  }

  /// 沉浸式更多菜单：暗色圆角面板 + 普通遮罩（不做全屏模糊）。
  Future<void> _showMoreMenu(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final theme = Theme.of(context);
    final action = await showGeneralDialog<_MoreAction>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '更多',
      barrierColor: Colors.black.withValues(alpha: 0.32),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, __) {
        return Align(
          alignment: Alignment.topRight,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: 50, right: 12),
              child: Material(
                key: const Key('player-more-menu'),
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
                          onTap: () => Navigator.of(dialogContext).pop(item.$3),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(item.$1, size: 19, color: Colors.white70),
                                const SizedBox(width: 10),
                                Text(
                                  item.$2,
                                  style: theme.textTheme.bodyMedium?.copyWith(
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
      case _MoreAction.mono:
        if (controller.current != null) {
          unawaited(controller.toggleMonoChannel());
        }
    }
  }

  // ---------------------------------------------------------------------------
  // 主体（固定单屏，无滚动）
  // ---------------------------------------------------------------------------

  /// 封面模式的中间内容区（仅此区域参与歌词切换滑动）。
  ///
  /// 用自定义布局先量出标题行高度，再按真实比例确定封面的高度与宽度：
  /// 有/无歌词使用同一宽度上限与同一高度计算方式，因此封面宽度一致（取
  /// 无歌词时较大的那个宽度）。有歌词时封面与标题行之间留出固定间距；
  /// 无歌词时剩余空间按 1:1:1 分配（封面之上 : 封面与标题行之间 : 标题行
  /// 之下），标题行上下 padding 相同、整体视觉居中。
  /// 底部控制栏由 [_buildFixedBottomControls] 单独固定渲染。
  Widget _buildCoverMiddle(
    BuildContext context,
    PlaybackController controller, {
    required bool compact,
  }) {
    final lyric = controller.lyric;
    final hasLyric = lyric != null && lyric.cues.isNotEmpty;
    final track = controller.current;
    // 有歌词时：封面与标题行之间 / 标题行与歌词预览之间的间距。
    final headingTopGap = compact ? 8.0 : 12.0;
    final headingBottomGap = compact ? 4.0 : 6.0;
    final coverUrl = track == null ? null : trackCoverUrl(context, track);
    final heading = AnimatedSwitcher(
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
    );

    return PlayerAspectCover(
      url: coverUrl,
      builder: (context, ratio) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: CustomMultiChildLayout(
          delegate: _CoverPageLayout(
            hasLyric: hasLyric,
            headingTopGap: headingTopGap,
            headingBottomGap: headingBottomGap,
            aspectRatio: ratio,
          ),
          children: [
            LayoutId(
              id: _CoverPageLayout.coverId,
              child: _buildCoverWindow(context, controller),
            ),
            LayoutId(id: _CoverPageLayout.headingId, child: heading),
            if (hasLyric)
              LayoutId(
                id: _CoverPageLayout.previewId,
                child: Container(
                  key: const Key('player-lyrics-preview-area'),
                  alignment: Alignment.center,
                  child: PlayerLyricsPreview(
                    controller: controller,
                    onTap: _openLyrics,
                  ),
                ),
              ),
          ],
        ),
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
                    PlayerCoverArea(controller: controller),
                    if (_scrubbing)
                      IgnorePointer(
                        child: PlayerScrubOverlay(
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
  ///
  /// 顶部标题区（左侧封面缩略图 + 两行标题：作品名 / 文件名）属于歌词页
  /// 内容，与歌词控件一起作为一个页面参与左右切换/跟手滑动。
  Widget _buildLyricsMiddle(
    BuildContext context,
    PlaybackController controller, {
    required bool compact,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 2 : 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LyricsHeading(controller: controller, compact: compact),
          SizedBox(height: compact ? 4 : 6),
          Expanded(child: FullLyricsView(controller: controller)),
        ],
      ),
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
            onOpenMarkers: () =>
                unawaited(showMarkerManagerSheet(context, controller)),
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
              Expanded(
                child: PlayerQueueList(
                  queue: controller.queue,
                  currentIndex: controller.currentIndex,
                  onPlay: (index) => unawaited(controller.playAt(index)),
                  onRemove: (index) => unawaited(controller.removeAt(index)),
                  onMenu: (index) =>
                      unawaited(_showQueueItemMenu(context, controller, index)),
                  // ReorderableListView 的 newIndex 是「移除前」的插入位；
                  // PlaybackController.move 内部负责向下移动时减 1。
                  onReorder: (oldIndex, newIndex) =>
                      unawaited(controller.move(oldIndex, newIndex)),
                ),
              ),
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
              PlayerTranslatedText(
                text: track.trackTitle,
                scene: TranslationScene.fileName,
                textAlign: TextAlign.left,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              PlayerTranslatedText(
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
            child: Material(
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

/// 歌词页顶部第一行标题：播放列表名优先（来自专门播放列表时），否则作品标题。
///
/// 第 20 轮起不再使用单行跑马灯：改为普通可换行文本（`softWrap`、行数不限、
/// 不截断、不横向滚动），长作品名 / 列表名完整换行显示。
class _PlayerTopTitle extends StatelessWidget {
  const _PlayerTopTitle({
    required this.workTitle,
    this.playlistName,
    this.style,
    this.textAlign = TextAlign.center,
  });

  /// 作品标题（已由 [cleanPlayerWorkTitle] 清洗）。
  final String workTitle;

  /// 来自专门播放列表时的列表名；非空时优先显示。
  final String? playlistName;

  final TextStyle? style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final name = playlistName;
    if (name != null && name.isNotEmpty) {
      return Text(
        name,
        key: const Key('player-playlist-title'),
        textAlign: textAlign,
        softWrap: true,
        style: style,
      );
    }
    // 作品名保留译文能力：marquee: false → 普通换行文本（softWrap + 不限行）。
    return PlayerTranslatedText(
      key: const Key('player-work-title-bar'),
      text: workTitle,
      scene: TranslationScene.title,
      textAlign: textAlign,
      marquee: false,
      style: style,
    );
  }
}

/// 歌词页顶部的标题区：两行标题（作品名 / 播放列表名在文件名上方）。
///
/// 与歌词列表同属歌词页内容层，随页面左右切换一起移动。
/// - 第一行作品名：不再跑马灯，改为可换行普通文本（来自专门播放列表时显示
///   列表名），完整换行显示；
/// - 第二行文件名：加大字号并完整换行显示（不跑马灯、不左右滚动、不截断），
///   长文件名换行为多行时标题区高度自适应，歌词区相应下移。
class _LyricsHeading extends StatelessWidget {
  const _LyricsHeading({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    final workTitle = cleanPlayerWorkTitle(
      controller.currentWork?.title ?? track?.workTitle ?? '',
    );
    final source = context.watch<PlaybackSourceState>();
    final playlistName = source.fromPlaylist ? source.playlistName : null;
    final showTopTitle = playlistName != null || workTitle.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTopTitle) ...[
          _PlayerTopTitle(
            workTitle: workTitle,
            playlistName: playlistName,
            textAlign: TextAlign.left,
            style: (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
              color: Colors.white54,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 1),
        ],
        // 文件名：走「完整换行」路径（marquee: false → softWrap + maxLines 不限），
        // 字号较原 titleSmall（14sp）加大，长文件名多行时由外层 Column 自适应高度。
        PlayerTranslatedText(
          key: const Key('lyrics-track-title'),
          text: track?.trackTitle ?? '歌词',
          scene: TranslationScene.fileName,
          textAlign: TextAlign.left,
          marquee: false,
          style: (theme.textTheme.titleSmall ?? const TextStyle()).copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: compact ? 16 : 17,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

/// 封面页中间内容的布局：先量标题行，再据此决定封面可用高度。
///
/// 有歌词：封面 → 间距 → 标题行 → 间距 → 歌词预览（占满剩余）。
/// 无歌词：封面之上、封面与标题行之间、标题行之下按 1:1:1 分配剩余空间，
/// 标题行上下 padding 相同、整体视觉居中。
class _CoverPageLayout extends MultiChildLayoutDelegate {
  _CoverPageLayout({
    required this.hasLyric,
    required this.headingTopGap,
    required this.headingBottomGap,
    required this.aspectRatio,
  });

  final bool hasLyric;
  final double headingTopGap;
  final double headingBottomGap;

  /// 封面真实宽高比（宽 / 高）。
  final double aspectRatio;

  static const int coverId = 0;
  static const int headingId = 1;
  static const int previewId = 2;

  @override
  void performLayout(Size size) {
    final width = size.width;
    // 先量标题行：宽度撑满、高度自适应（长标题可换行）。
    final headingSize = layoutChild(
      headingId,
      BoxConstraints.tightFor(width: width),
    );

    // 封面：按真实比例由完整宽度算出理想高度；高度不足时整体等比收窄。
    // 有/无歌词使用同一高度上限（预留同一份标题行间距），因此宽度一致。
    final gapReserve = headingTopGap + headingBottomGap;
    final maxCoverHeight = math.max(
      0.0,
      size.height - headingSize.height - gapReserve,
    );
    final coverHeight = math.min(width / aspectRatio, maxCoverHeight);
    layoutChild(
      coverId,
      BoxConstraints(minWidth: width, maxWidth: width, maxHeight: coverHeight),
    );

    if (hasLyric) {
      positionChild(coverId, Offset.zero);
      final headingTop = coverHeight + headingTopGap;
      positionChild(headingId, Offset(0, headingTop));
      final previewTop = headingTop + headingSize.height + headingBottomGap;
      final previewHeight = math.max(0.0, size.height - previewTop);
      layoutChild(
        previewId,
        BoxConstraints.tightFor(width: width, height: previewHeight),
      );
      positionChild(previewId, Offset(0, previewTop));
      return;
    }

    // 无歌词：剩余空间按 1:1:1 分配（封面之上 : 封面与标题行之间 : 标题行
    // 之下），标题行上下 padding 相同、整体视觉居中。
    final leftover = math.max(
      0.0,
      size.height - coverHeight - headingSize.height,
    );
    final unit = leftover / 3;
    positionChild(coverId, Offset(0, unit));
    positionChild(headingId, Offset(0, unit + coverHeight + unit));
  }

  @override
  bool shouldRelayout(covariant _CoverPageLayout oldDelegate) =>
      oldDelegate.hasLyric != hasLyric ||
      oldDelegate.headingTopGap != headingTopGap ||
      oldDelegate.headingBottomGap != headingBottomGap ||
      oldDelegate.aspectRatio != aspectRatio;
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
        PlayerTranslatedText(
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
        PlayerTranslatedText(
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
    final reviews = context.watch<UserReviewsState>();
    final work = track == null
        ? null
        : workForTrack(track, controller.currentWork);
    final isFavorite = work != null && reviews.isMarked(work);
    final sleep = controller.sleepTimer;
    final loop = controller.abLoop;
    final monoEnabled = controller.monoChannelEnabled;

    return SizedBox(
      height: 44,
      child: Row(
        children: [
          _RoundAction(
            key: const Key('player-sleep'),
            icon: Icons.bedtime_rounded,
            tooltip: '睡眠模式',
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
            tooltip: isFavorite ? '取消收藏（在听）' : '收藏并标记为在听',
            active: isFavorite,
            activeColor: Colors.amber,
            onTap: () => unawaited(_toggleFavorite(context, work, isFavorite)),
          ),
          const Spacer(),
          if (monoEnabled) ...[
            _RoundAction(
              key: const Key('player-mono-channel'),
              icon: Icons.call_merge_rounded,
              tooltip: '关闭合并声道',
              active: true,
              onTap: () => unawaited(controller.setMonoChannelEnabled(false)),
            ),
            const SizedBox(width: 2),
          ],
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
              // 播放页压在根 Navigator（全屏无底栏）上：直接 push 详情会让详情页
              // 脱离 AppShell、没有底部控制栏。先关闭播放页，再把详情压回内部
              // Navigator，保持底栏与迷你播放器常驻。
              final rootNavigator = Navigator.of(context, rootNavigator: true);
              unawaited(() async {
                final popped = await rootNavigator.maybePop();
                // 未真正关闭（例如内层浮层拦截）时不把详情压在播放页下面。
                if (!popped) return;
                await AppRoutes.openWorkOnShell(work);
              }());
            },
          ),
        ],
      ),
    );
  }

  static Future<void> _toggleFavorite(
    BuildContext context,
    Work? work,
    bool marked,
  ) async {
    if (work == null) return;
    if (!context.read<AuthState>().isLoggedIn) {
      showSnack(context, '请先登录后再收藏', error: true);
      return;
    }
    final error = await context.read<UserReviewsState>().toggleListening(work);
    if (!context.mounted) return;
    if (error != null) {
      showSnack(context, error, error: true);
      return;
    }
    showSnack(context, marked ? '已取消收藏（在听）' : '已收藏，进度标记为在听');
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
