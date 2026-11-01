import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/playback_marker.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/work.dart';
import '../../state/app_settings.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import 'lyric_source_sheet.dart';
import 'lyrics_fullscreen.dart';
import 'marker_menu.dart';
import 'player_common.dart';
import 'queue_sheet.dart';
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

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

/// 更多菜单项。
enum _MoreAction { sleep, speed, volume, shuffle, lyricSource, quality }

class _PlayerPageState extends State<PlayerPage> {
  PlaybackController? _controller;
  String? _lastErrorShown;
  bool _lyricsMode = false;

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
    if (controller.current == null && _lyricsMode) {
      setState(() => _lyricsMode = false);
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
    super.dispose();
  }

  void _openLyrics() {
    if (_lyricsMode) return;
    setState(() => _lyricsMode = true);
  }

  void _closeLyrics() {
    if (!_lyricsMode) return;
    setState(() => _lyricsMode = false);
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

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final track = controller.current;
    if (track == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('正在播放')),
        body: const EmptyState(
          icon: Icons.music_note_rounded,
          title: '暂无播放内容',
          subtitle: '去作品详情页选择曲目开始播放',
        ),
      );
    }

    return PopScope(
      canPop: !_lyricsMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _lyricsMode) _closeLyrics();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _PlayerBackground(track: track),
            SafeArea(
              child: Column(
                children: [
                  _lyricsMode
                      ? _buildLyricsTopBar(context, controller)
                      : _buildTopBar(context, controller),
                  Expanded(
                    child: _lyricsMode
                        ? _buildLyricsBody(context, controller)
                        : _buildCoverBody(context, controller),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 顶栏
  // ---------------------------------------------------------------------------

  Widget _buildTopBar(BuildContext context, PlaybackController controller) {
    final theme = Theme.of(context);
    final title =
        controller.currentWork?.title ?? controller.current?.workTitle ?? '';
    return SizedBox(
      height: 46,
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
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            key: const Key('player-share'),
            tooltip: '分享',
            onPressed: () => unawaited(_showShareSheet(context, controller)),
            icon: const Icon(
              Icons.share_outlined,
              color: Colors.white70,
              size: 21,
            ),
          ),
          PopupMenuButton<_MoreAction>(
            key: const Key('player-more'),
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
            onSelected: (action) =>
                _handleMoreAction(context, controller, action),
            itemBuilder: (context) => _buildMoreMenuItems(controller),
          ),
        ],
      ),
    );
  }

  /// 歌词模式顶栏：收起按钮 + 封面缩略图 + 曲目/作品名 + 更多。
  Widget _buildLyricsTopBar(
    BuildContext context,
    PlaybackController controller,
  ) {
    final theme = Theme.of(context);
    final track = controller.current;
    final workTitle = controller.currentWork?.title ?? track?.workTitle ?? '';
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          IconButton(
            key: const Key('lyrics-close'),
            tooltip: '收起歌词',
            onPressed: _closeLyrics,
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
                Text(
                  track?.trackTitle ?? '歌词',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (workTitle.isNotEmpty)
                  Text(
                    workTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white54,
                    ),
                  ),
              ],
            ),
          ),
          PopupMenuButton<_MoreAction>(
            key: const Key('player-more'),
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
            onSelected: (action) =>
                _handleMoreAction(context, controller, action),
            itemBuilder: (context) => _buildMoreMenuItems(controller),
          ),
        ],
      ),
    );
  }

  List<PopupMenuEntry<_MoreAction>> _buildMoreMenuItems(
    PlaybackController controller,
  ) {
    return [
      const PopupMenuItem(
        value: _MoreAction.sleep,
        child: _MenuRow(icon: Icons.bedtime_rounded, label: '定时关闭'),
      ),
      const PopupMenuItem(
        value: _MoreAction.speed,
        child: _MenuRow(icon: Icons.speed_rounded, label: '播放速度'),
      ),
      const PopupMenuItem(
        value: _MoreAction.volume,
        child: _MenuRow(icon: Icons.volume_up_rounded, label: '音量'),
      ),
      PopupMenuItem(
        value: _MoreAction.shuffle,
        child: _MenuRow(
          icon: controller.shuffleEnabled
              ? Icons.shuffle_on_rounded
              : Icons.shuffle_rounded,
          label: controller.shuffleEnabled ? '随机播放（已开启）' : '随机播放',
        ),
      ),
      const PopupMenuItem(
        value: _MoreAction.lyricSource,
        child: _MenuRow(icon: Icons.subtitles_rounded, label: '选择字幕'),
      ),
      const PopupMenuItem(
        value: _MoreAction.quality,
        child: _MenuRow(icon: Icons.high_quality_rounded, label: '音质与缓存'),
      ),
    ];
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
      case _MoreAction.shuffle:
        unawaited(controller.toggleShuffle());
      case _MoreAction.lyricSource:
        unawaited(showLyricSourceSheet(context, controller));
      case _MoreAction.quality:
        unawaited(_showQualityInfoDialog(context, controller));
    }
  }

  // ---------------------------------------------------------------------------
  // 主体（固定单屏，无滚动）
  // ---------------------------------------------------------------------------

  /// 默认封面模式：顶栏 → 封面（真实比例最大化、左右滑动微调进度）→
  /// 曲目大字 + 完整作品名 → 歌词预览（2~3 行，靠下）→
  /// 次级行（定时 / A-B / 收藏）→ 进度条 → 主控件行。整页固定不滚动。
  Widget _buildCoverBody(BuildContext context, PlaybackController controller) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 600;
        final lyric = controller.lyric;
        final hasLyric = lyric != null && lyric.cues.isNotEmpty;
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 6 : 10),
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, coverConstraints) {
                    _coverAreaHeight = coverConstraints.maxHeight;
                    return GestureDetector(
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
                    );
                  },
                ),
              ),
              SizedBox(height: compact ? 6 : 10),
              _TrackHeading(controller: controller, compact: compact),
              SizedBox(height: compact ? 4 : 8),
              if (hasLyric)
                SizedBox(
                  key: const Key('player-lyrics-preview-area'),
                  height: compact ? 62 : 76,
                  child: _LyricsPreview(
                    controller: controller,
                    onTap: _openLyrics,
                  ),
                )
              else
                _NoLyricsHint(compact: compact, controller: controller),
              SizedBox(height: compact ? 2 : 6),
              Container(
                key: _bottomControlsKey,
                child: Column(
                  key: const Key('player-bottom-controls'),
                  children: [
                    _SecondaryActionsRow(controller: controller),
                    SizedBox(height: compact ? 2 : 6),
                    _ProgressRow(controller: controller),
                    SizedBox(height: compact ? 2 : 4),
                    _MainControlsRow(controller: controller, compact: compact),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 歌词模式：顶栏（缩略封面+标题）→ 歌词占满主要区域（左对齐）→
  /// 完整控制栏（次级行 / 进度 / 主控件）。收起/返回退出。
  Widget _buildLyricsBody(BuildContext context, PlaybackController controller) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 600;
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 6 : 10),
          child: Column(
            children: [
              Expanded(child: FullLyricsView(controller: controller)),
              SizedBox(height: compact ? 2 : 6),
              _SecondaryActionsRow(controller: controller),
              SizedBox(height: compact ? 2 : 6),
              _ProgressRow(controller: controller),
              SizedBox(height: compact ? 2 : 4),
              _MainControlsRow(controller: controller, compact: compact),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 分享 / 更多面板
  // ---------------------------------------------------------------------------

  Future<void> _showShareSheet(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final track = controller.current;
    if (track == null) return;
    final work = workForTrack(track, controller.currentWork);
    final shareText = [
      track.trackTitle,
      '${work.title}${track.groupPath.isEmpty ? '' : ' · ${track.groupPath}'}',
      if (track.workNo.isNotEmpty) track.workNo,
    ].join('\n');
    await showModalBottomSheet<void>(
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
              child: Text('分享', style: Theme.of(context).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.copy_all_rounded),
              title: const Text('复制曲目信息'),
              subtitle: Text(
                shareText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () {
                unawaited(Clipboard.setData(ClipboardData(text: shareText)));
                Navigator.of(sheetContext).pop();
                showSnack(context, '已复制曲目信息');
              },
            ),
            if (track.workNo.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.tag_rounded),
                title: const Text('复制作品编号'),
                subtitle: Text(track.workNo),
                onTap: () {
                  unawaited(
                    Clipboard.setData(ClipboardData(text: track.workNo)),
                  );
                  Navigator.of(sheetContext).pop();
                  showSnack(context, '已复制作品编号');
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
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

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 20), const SizedBox(width: 10), Text(label)],
    );
  }
}

// -----------------------------------------------------------------------------
// 封面区（真实比例完整显示 + 左下 CV + 状态角标）
// -----------------------------------------------------------------------------

class _CoverArea extends StatelessWidget {
  const _CoverArea({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final track = controller.current;
    final work = track == null
        ? controller.currentWork
        : workForTrack(track, controller.currentWork);
    final coverNames =
        work?.vas
            .map((va) => va.name.trim())
            .where((name) => name.isNotEmpty)
            .toList() ??
        const <String>[];
    final cvLabel = coverNames.isEmpty
        ? ''
        : 'CV：${coverNames.take(3).join(' / ')}';
    final status = _statusLabel(controller);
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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _CoverImage(url: url),
                  if (cvLabel.isNotEmpty) ...[
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 64,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.62),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 8,
                      child: Text(
                        cvLabel,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          shadows: [
                            Shadow(color: Colors.black87, blurRadius: 6),
                            Shadow(color: Colors.black54, blurRadius: 2),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (status != null)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          status,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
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
  }

  String? _statusLabel(PlaybackController controller) {
    if (controller.hasError) return '播放失败';
    if (controller.isLoading) return '加载中';
    if (controller.isBuffering) return '缓冲中';
    if (!controller.isPlaying && controller.position > Duration.zero) {
      return '已暂停 ${FormatUtils.duration(controller.position)}';
    }
    return null;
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

class _TrackHeading extends StatelessWidget {
  const _TrackHeading({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    if (track == null) return const SizedBox.shrink();
    final subtitle = track.groupPath.isEmpty
        ? track.workTitle
        : '${track.workTitle} · ${track.groupPath}';
    return Column(
      children: [
        Text(
          track.trackTitle,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: compact ? 19 : 22,
            height: 1.22,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          softWrap: true,
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: compact ? 11.5 : 12.5,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 歌词预览（默认封面模式）与无歌词提示
// -----------------------------------------------------------------------------

/// 封面模式下的歌词预览：显示当前行附近 2~3 行（整体靠下），
/// 当前行高亮；点击进入歌词模式。
class _LyricsPreview extends StatelessWidget {
  const _LyricsPreview({required this.controller, required this.onTap});

  final PlaybackController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lyric = controller.lyric;
    if (lyric == null || lyric.cues.isEmpty) return const SizedBox.shrink();
    final cues = lyric.cues;
    final synced = lyric.isSynced;
    final currentIndex = synced ? lyric.indexAt(controller.position) : -1;

    return LayoutBuilder(
      builder: (context, constraints) {
        const lineExtent = 28.0;
        final maxLines = (constraints.maxHeight / lineExtent).floor().clamp(
          2,
          3,
        );
        final total = math.min(maxLines, cues.length);
        var start = 0;
        if (synced && currentIndex >= 0) {
          start = (currentIndex - total ~/ 2).clamp(
            0,
            math.max(cues.length - total, 0),
          );
        }
        final lines = <Widget>[];
        for (var offset = 0; offset < total; offset++) {
          final index = start + offset;
          final cue = cues[index];
          final active = synced && index == currentIndex;
          lines.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(
                cue.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: active
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.42),
                  fontSize: active ? 16 : 14,
                  height: 1.3,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          );
        }
        return InkWell(
          key: const Key('player-lyrics-preview'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: lines,
          ),
        );
      },
    );
  }
}

/// 无歌词时的紧凑提示（不占用大面积空白）。
/// 无歌词时的空态：不显示提示文案，只保留一个很小的 ASR 歌词入口。
class _NoLyricsHint extends StatelessWidget {
  const _NoLyricsHint({required this.compact, required this.controller});

  final bool compact;
  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: compact ? 32 : 38,
      child: Center(
        child: TextButton.icon(
          key: const Key('player-lyrics-empty'),
          onPressed: controller.current == null
              ? null
              : () =>
                    unawaited(generateAsrForCurrentTrack(context, controller)),
          style: TextButton.styleFrom(
            foregroundColor: Colors.white.withValues(alpha: 0.55),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.symmetric(
              horizontal: 10,
              vertical: compact ? 2 : 4,
            ),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(
            Icons.auto_awesome_rounded,
            size: compact ? 14 : 16,
            color: Colors.white.withValues(alpha: 0.4),
          ),
          label: Text(
            '生成 ASR 歌词',
            style: theme.textTheme.labelSmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.45),
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryActionsRow extends StatelessWidget {
  const _SecondaryActionsRow({required this.controller});

  final PlaybackController controller;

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
            onLongPress: () =>
                unawaited(handleAbButtonLongPress(context, controller)),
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
// 进度条（缓冲 + A-B 标记 + 拖动预览）
// -----------------------------------------------------------------------------

class _ProgressRow extends StatefulWidget {
  const _ProgressRow({required this.controller});

  final PlaybackController controller;

  @override
  State<_ProgressRow> createState() => _ProgressRowState();
}

class _ProgressRowState extends State<_ProgressRow> {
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
                const trackInset = 18.0;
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
                        left: trackInset + ratio(loop.a!) * usable,
                        width: math.max(
                          (ratio(loop.b!) - ratio(loop.a!)) * usable,
                          1.0,
                        ),
                        child: IgnorePointer(
                          child: Container(
                            height: 5,
                            decoration: BoxDecoration(
                              color: Colors.orangeAccent.withValues(alpha: 0.3),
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
                        left: trackInset + ratio(loop.a!) * usable - 1.5,
                        child: _AbMarker(enabled: loop.enabled),
                      ),
                    if (loop.b != null)
                      Positioned(
                        left: trackInset + ratio(loop.b!) * usable - 1.5,
                        child: _AbMarker(enabled: loop.enabled),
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
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
  const _AbMarker({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 3,
        height: 13,
        decoration: BoxDecoration(
          color: enabled
              ? Colors.orangeAccent
              : Colors.orangeAccent.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 主控件行：队列 / 上一首 / 播放暂停 / 下一首 / 循环
// -----------------------------------------------------------------------------

class _MainControlsRow extends StatelessWidget {
  const _MainControlsRow({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skipSize = compact ? 30.0 : 34.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _MainIconButton(
          key: const Key('player-queue'),
          icon: Icons.queue_music_rounded,
          tooltip: '播放队列',
          onTap: () => unawaited(showQueueSheet(context)),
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
          icon: controller.repeatMode == RepeatMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          tooltip: '循环：${controller.repeatMode.label}',
          active: controller.repeatMode != RepeatMode.off,
          activeColor: theme.colorScheme.primary,
          onTap: () => unawaited(_cycleRepeat(controller)),
        ),
      ],
    );
  }

  Future<void> _cycleRepeat(PlaybackController controller) async {
    final next = switch (controller.repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    await controller.setRepeatMode(next);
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
    this.activeColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double iconSize;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: iconSize,
      visualDensity: VisualDensity.compact,
      color: active ? (activeColor ?? Colors.white) : Colors.white,
      icon: Icon(icon),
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
        child: Container(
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
            child: busy
                ? SizedBox(
                    width: size * 0.34,
                    height: size * 0.34,
                    child: const CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Colors.black54,
                    ),
                  )
                : Icon(
                    controller.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: size * 0.56,
                    color: Colors.black87,
                  ),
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
