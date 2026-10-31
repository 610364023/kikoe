import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/playback_track.dart';
import '../../state/app_settings.dart';
import '../../state/playback/playback_controller.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import 'ab_loop_sheet.dart';
import 'player_common.dart';
import 'queue_sheet.dart';
import 'sleep_timer_sheet.dart';

/// 全屏播放页：模糊封面背景、歌词（自动滚动 / 点击跳转）、进度（缓冲、A-B 标记）、
/// 播放控制、循环 / 随机 / 倍速 / 音量 / 定时关闭、队列入口与 ASR 歌词生成。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  PlaybackController? _controller;
  String? _lastErrorShown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = context.read<PlaybackController>();
    if (!identical(_controller, controller)) {
      _controller?.removeListener(_handleControllerEvent);
      _controller = controller;
      controller.addListener(_handleControllerEvent);
    }
  }

  void _handleControllerEvent() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final message = controller.errorMessage;
    if (controller.hasError && message != null && message != _lastErrorShown) {
      _lastErrorShown = message;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showSnack(context, message, error: true);
      });
    }
    if (!controller.hasError) _lastErrorShown = null;
  }

  @override
  void dispose() {
    _controller?.removeListener(_handleControllerEvent);
    super.dispose();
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

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _PlayerBackground(track: track),
          SafeArea(
            child: Column(
              children: [
                _PlayerTopBar(controller: controller),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 760) {
                        return _buildWide(context, controller, constraints);
                      }
                      return _buildNarrow(context, controller, constraints);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWide(
    BuildContext context,
    PlaybackController controller,
    BoxConstraints constraints,
  ) {
    final coverSize = math
        .min(constraints.maxHeight * 0.66, 380.0)
        .clamp(160.0, 380.0)
        .toDouble();
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 1020,
          maxHeight: constraints.maxHeight,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 4, 32, 12),
          child: Row(
            children: [
              _CoverPanel(controller: controller, size: coverSize),
              const SizedBox(width: 40),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TrackInfo(controller: controller),
                    const SizedBox(height: 10),
                    Expanded(
                      child: _LyricsPanel(
                        controller: controller,
                        height: null,
                        onGenerateAsr: () => _openAsrSheet(context, controller),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (controller.hasError)
                      _ErrorBanner(controller: controller),
                    _ProgressSection(controller: controller),
                    _ControlsRow(controller: controller),
                    _ToolsRow(controller: controller),
                    _AbLoopSummary(controller: controller),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNarrow(
    BuildContext context,
    PlaybackController controller,
    BoxConstraints constraints,
  ) {
    final coverSize = math
        .min(constraints.maxWidth * 0.62, 300.0)
        .clamp(140.0, 300.0)
        .toDouble();
    final lyricsHeight = (constraints.maxHeight * 0.30).clamp(120.0, 280.0);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: math.max(constraints.maxHeight - 26, 0),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 4),
            Center(
              child: _CoverPanel(controller: controller, size: coverSize),
            ),
            const SizedBox(height: 18),
            _TrackInfo(controller: controller),
            const SizedBox(height: 8),
            _LyricsPanel(
              controller: controller,
              height: lyricsHeight,
              onGenerateAsr: () => _openAsrSheet(context, controller),
            ),
            const SizedBox(height: 4),
            if (controller.hasError) _ErrorBanner(controller: controller),
            _ProgressSection(controller: controller),
            _ControlsRow(controller: controller),
            _ToolsRow(controller: controller),
            _AbLoopSummary(controller: controller),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 背景 / 顶栏
// -----------------------------------------------------------------------------

class _PlayerBackground extends StatelessWidget {
  const _PlayerBackground({required this.track});

  final PlaybackTrack track;

  @override
  Widget build(BuildContext context) {
    final cover = trackCoverUrl(context, track);
    final placeholder = const ColoredBox(color: Color(0xFF15151A));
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
                Colors.black.withValues(alpha: 0.38),
                Colors.black.withValues(alpha: 0.72),
                Colors.black.withValues(alpha: 0.94),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PlayerTopBar extends StatelessWidget {
  const _PlayerTopBar({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    final workTitle = controller.currentWork?.title ?? track?.workTitle ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: '收起',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 30,
              color: Colors.white,
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '正在播放',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white70,
                    letterSpacing: 1.2,
                  ),
                ),
                if (workTitle.isNotEmpty)
                  Text(
                    workTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white54,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: '播放队列',
            onPressed: () => unawaited(showQueueSheet(context)),
            icon: const Icon(Icons.queue_music_rounded, color: Colors.white),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
            onSelected: (value) {
              switch (value) {
                case 'sleep':
                  unawaited(showSleepTimerSheet(context));
                case 'ab':
                  unawaited(showAbLoopSheet(context));
                case 'speed':
                  unawaited(_showSpeedSheet(context, controller));
                case 'volume':
                  unawaited(_showVolumeDialog(context, controller));
                case 'quality':
                  unawaited(_showQualityInfoDialog(context, controller));
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'sleep',
                child: _MenuRow(icon: Icons.bedtime_rounded, label: '定时关闭'),
              ),
              PopupMenuItem(
                value: 'ab',
                child: _MenuRow(icon: Icons.repeat_rounded, label: 'A-B 循环'),
              ),
              PopupMenuItem(
                value: 'speed',
                child: _MenuRow(icon: Icons.speed_rounded, label: '播放速度'),
              ),
              PopupMenuItem(
                value: 'volume',
                child: _MenuRow(icon: Icons.volume_up_rounded, label: '音量'),
              ),
              PopupMenuItem(
                value: 'quality',
                child: _MenuRow(
                  icon: Icons.high_quality_rounded,
                  label: '音质与缓存',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 封面 / 曲目信息
// -----------------------------------------------------------------------------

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

class _CoverPanel extends StatelessWidget {
  const _CoverPanel({required this.controller, required this.size});

  final PlaybackController controller;
  final double size;

  @override
  Widget build(BuildContext context) {
    final track = controller.current;
    final busy = controller.isLoading || controller.isBuffering;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 36,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PlayerCoverImage(
            url: track == null ? null : trackCoverUrl(context, track),
            borderRadius: 24,
            iconSize: size * 0.22,
          ),
          if (busy)
            Positioned(
              right: 14,
              bottom: 14,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Colors.black45,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TrackInfo extends StatelessWidget {
  const _TrackInfo({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    if (track == null) return const SizedBox.shrink();
    final work = controller.currentWork;
    final subtitle = track.groupPath.isEmpty
        ? track.workTitle
        : '${track.workTitle} · ${track.groupPath}';
    final extra = work == null
        ? ''
        : [
            if (work.vaNames.isNotEmpty) work.vaNames,
            if (work.displayCircle.isNotEmpty) work.displayCircle,
          ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          track.trackTitle,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
        ),
        if (extra.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            extra,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.white38),
          ),
        ],
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 歌词
// -----------------------------------------------------------------------------

class _LyricsPanel extends StatelessWidget {
  const _LyricsPanel({
    required this.controller,
    required this.height,
    required this.onGenerateAsr,
  });

  final PlaybackController controller;
  final double? height;
  final VoidCallback onGenerateAsr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lyric = controller.lyric;
    final hasLyric = lyric != null && lyric.cues.isNotEmpty;
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (hasLyric)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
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
                )
              else
                const SizedBox.shrink(),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onGenerateAsr,
                icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                label: const Text('生成 ASR 歌词'),
              ),
            ],
          ),
          Expanded(
            child: (lyric == null || lyric.cues.isEmpty)
                ? _EmptyLyrics(onGenerateAsr: onGenerateAsr)
                : (lyric.isSynced
                      ? _SyncedLyricsView(controller: controller)
                      : _PlainLyricsView(controller: controller)),
          ),
        ],
      ),
    );
  }
}

class _EmptyLyrics extends StatelessWidget {
  const _EmptyLyrics({required this.onGenerateAsr});

  final VoidCallback onGenerateAsr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 40,
              color: Colors.white.withValues(alpha: 0.32),
            ),
            const SizedBox(height: 8),
            Text(
              '暂无歌词',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '可以为当前曲目生成 ASR 歌词',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white38),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onGenerateAsr,
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: const Text('生成 ASR 歌词'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncedLyricsView extends StatefulWidget {
  const _SyncedLyricsView({required this.controller});

  final PlaybackController controller;

  @override
  State<_SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends State<_SyncedLyricsView> {
  static const double _itemExtent = 58;

  final ScrollController _scrollController = ScrollController();
  int _lastIndex = -2;
  Object? _lastLyric;
  DateTime _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleAutoScroll(int index) {
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (DateTime.now().isBefore(_userScrollUntil)) return;
      final position = _scrollController.position;
      final target =
          (index * _itemExtent -
                  position.viewportDimension / 2 +
                  _itemExtent / 2)
              .clamp(0.0, position.maxScrollExtent);
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lyric = widget.controller.lyric;
    if (lyric == null) return const SizedBox.shrink();
    if (!identical(_lastLyric, lyric)) {
      _lastLyric = lyric;
      _lastIndex = -2;
    }
    final currentIndex = lyric.indexAt(widget.controller.position);
    if (currentIndex != _lastIndex) {
      _lastIndex = currentIndex;
      _scheduleAutoScroll(currentIndex);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          _userScrollUntil = DateTime.now().add(const Duration(seconds: 3));
        }
        return false;
      },
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0.0, 0.12, 0.88, 1.0],
        ).createShader(rect),
        child: ListView.builder(
          controller: _scrollController,
          itemExtent: _itemExtent,
          padding: const EdgeInsets.symmetric(vertical: 6),
          itemCount: lyric.cues.length,
          itemBuilder: (context, index) {
            final cue = lyric.cues[index];
            final active = index == currentIndex;
            final style =
                (active
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.bodyMedium)
                    ?.copyWith(
                      color: active
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.52),
                      fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                      fontSize: active ? 19 : 16,
                      height: 1.3,
                    );
            return InkWell(
              onTap: () => unawaited(widget.controller.seek(cue.start)),
              child: Center(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  style: style ?? const TextStyle(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      cue.text,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PlainLyricsView extends StatelessWidget {
  const _PlainLyricsView({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lyric = controller.lyric;
    if (lyric == null) return const SizedBox.shrink();
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: lyric.cues.length,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Text(
          lyric.cues[index].text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: Colors.white.withValues(alpha: 0.72),
            height: 1.5,
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 进度 / 控制 / 工具
// -----------------------------------------------------------------------------

class _ProgressSection extends StatefulWidget {
  const _ProgressSection({required this.controller});

  final PlaybackController controller;

  @override
  State<_ProgressSection> createState() => _ProgressSectionState();
}

class _ProgressSectionState extends State<_ProgressSection> {
  bool _dragging = false;
  Duration _dragValue = Duration.zero;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final totalMs = math.max(controller.duration.inMilliseconds, 1000);
    final total = Duration(milliseconds: totalMs);
    final bufferedMs = controller.bufferedPosition.inMilliseconds
        .clamp(0, totalMs)
        .toDouble();
    final current = _dragging ? _dragValue : controller.position;
    final valueMs = current.inMilliseconds.clamp(0, totalMs).toDouble();
    final loop = controller.abLoop;

    double ratio(Duration value) =>
        (value.inMilliseconds / totalMs).clamp(0.0, 1.0);

    return Column(
      children: [
        SizedBox(
          height: 38,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final usable = math.max(constraints.maxWidth - 32, 1.0);
              return Stack(
                alignment: Alignment.center,
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      secondaryActiveTrackColor: Colors.white54,
                      thumbColor: Colors.white,
                      overlayColor: Colors.white24,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 16,
                      ),
                    ),
                    child: Slider(
                      min: 0,
                      max: totalMs.toDouble(),
                      value: valueMs,
                      secondaryTrackValue: bufferedMs,
                      onChangeStart: (value) {
                        setState(() {
                          _dragging = true;
                          _dragValue = Duration(milliseconds: value.round());
                        });
                      },
                      onChanged: (value) {
                        setState(() {
                          _dragging = true;
                          _dragValue = Duration(milliseconds: value.round());
                        });
                      },
                      onChangeEnd: (value) {
                        final target = Duration(milliseconds: value.round());
                        setState(() {
                          _dragging = false;
                          _dragValue = Duration.zero;
                        });
                        unawaited(controller.seek(target));
                      },
                    ),
                  ),
                  if (loop.hasA)
                    Positioned(
                      left: 16 + ratio(loop.a!) * usable - 1.5,
                      child: _AbMarker(enabled: loop.enabled),
                    ),
                  if (loop.b != null)
                    Positioned(
                      left: 16 + ratio(loop.b!) * usable - 1.5,
                      child: _AbMarker(enabled: loop.enabled),
                    ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Text(
                FormatUtils.duration(current),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white70,
                ),
              ),
              const Spacer(),
              if (controller.isBuffering)
                Text(
                  '缓冲中…',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white54,
                  ),
                ),
              Text(
                FormatUtils.duration(total),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ],
    );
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
        height: 14,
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

class _ControlsRow extends StatelessWidget {
  const _ControlsRow({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeColor = theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _CircleIconButton(
            icon: Icons.shuffle_rounded,
            tooltip: '随机播放',
            active: controller.shuffleEnabled,
            activeColor: activeColor,
            onPressed: () => unawaited(controller.toggleShuffle()),
          ),
          _SkipButton(
            icon: Icons.skip_previous_rounded,
            tooltip: '上一首',
            onPressed: () => unawaited(controller.previous()),
          ),
          _PlayPauseButton(controller: controller),
          _SkipButton(
            icon: Icons.skip_next_rounded,
            tooltip: '下一首',
            onPressed: () => unawaited(controller.next()),
          ),
          _CircleIconButton(
            icon: controller.repeatMode == RepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            tooltip: '循环：${controller.repeatMode.label}',
            active: controller.repeatMode != RepeatMode.off,
            activeColor: activeColor,
            onPressed: () => unawaited(_cycleRepeat(controller)),
          ),
        ],
      ),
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

class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final busy = controller.isLoading || controller.isBuffering;
    return GestureDetector(
      onTap: () => unawaited(controller.togglePlay()),
      child: Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Center(
          child: busy
              ? const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: Colors.black54,
                  ),
                )
              : Icon(
                  controller.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 44,
                  color: Colors.black87,
                ),
        ),
      ),
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 38,
      color: Colors.white,
      icon: Icon(icon),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.activeColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 26,
        color: active ? (activeColor ?? Colors.white) : Colors.white54,
      ),
    );
  }
}

class _ToolsRow extends StatelessWidget {
  const _ToolsRow({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final sleep = controller.sleepTimer;
    final loop = controller.abLoop;
    final speed = controller.speed;
    final speedLabel = speed == speed.roundToDouble()
        ? '${speed.toInt()}x'
        : '${speed}x';
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        PlayerToolButton(
          icon: Icons.bedtime_rounded,
          label: sleep.isActive ? sleep.label : '定时',
          active: sleep.isActive,
          onTap: () => unawaited(showSleepTimerSheet(context)),
        ),
        PlayerToolButton(
          icon: Icons.linear_scale_rounded,
          label: loop.isComplete ? 'A-B' : 'A-B',
          active: loop.enabled,
          onTap: () => unawaited(showAbLoopSheet(context)),
        ),
        PlayerToolButton(
          icon: Icons.speed_rounded,
          label: speedLabel,
          active: (speed - 1.0).abs() > 0.01,
          onTap: () => unawaited(_showSpeedSheet(context, controller)),
        ),
        PlayerToolButton(
          icon: Icons.volume_up_rounded,
          label: '音量',
          onTap: () => unawaited(_showVolumeDialog(context, controller)),
        ),
      ],
    );
  }
}

class _AbLoopSummary extends StatelessWidget {
  const _AbLoopSummary({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final loop = controller.abLoop;
    if (loop.a == null && loop.b == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    String stamp(Duration? value) =>
        value == null ? '--:--' : FormatUtils.duration(value);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.repeat_rounded,
            size: 14,
            color: Colors.white.withValues(alpha: 0.54),
          ),
          const SizedBox(width: 4),
          Text(
            'A ${stamp(loop.a)} / B ${stamp(loop.b)}'
            '${loop.enabled ? ' · 已启用' : ' · 未启用'}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.54),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              controller.errorMessage ?? '播放出错',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: () => unawaited(controller.play()),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 面板 / 弹窗
// -----------------------------------------------------------------------------

Future<void> _openAsrSheet(
  BuildContext context,
  PlaybackController controller,
) async {
  final track = controller.current;
  if (track == null) return;
  final work = workForTrack(track, controller.currentWork);
  final playable = playableTrackFor(work, track);
  await showAsrSheet(context, work: work, track: playable);
  if (!context.mounted) return;
  await controller.reloadLyric();
  if (!context.mounted) return;
  if (controller.lyric == null) {
    showSnack(context, '暂未获取到歌词，可稍后重试');
  } else {
    showSnack(context, '歌词已更新');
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
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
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
  final source = (track.localPath != null && track.localPath!.isNotEmpty)
      ? '本地文件'
      : '网络流';
  final rows = <String>[
    '音质偏好：${settings.preferLowQuality ? '压缩（省流）' : '原声'}',
    '边听边缓存：${settings.enableStreamCache ? '已开启' : '已关闭'}',
    '曲目音质标记：${track.quality == 'low' ? '压缩' : '原声'}',
    '当前来源：$source',
    '作品：${track.workTitle}',
    if (track.groupPath.isNotEmpty) '分组：${track.groupPath}',
    if (track.localPath != null && track.localPath!.isNotEmpty)
      '本地路径：${track.localPath}',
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
