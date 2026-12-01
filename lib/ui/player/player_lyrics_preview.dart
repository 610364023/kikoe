import 'package:flutter/material.dart';

import '../../core/utils/subtitle_parser.dart';
import '../../state/playback/playback_controller.dart';

/// 封面模式下的歌词预览：显示当前句及上下各 1–3 行，切换时带纵深滚动。
class PlayerLyricsPreview extends StatefulWidget {
  const PlayerLyricsPreview({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final PlaybackController controller;
  final VoidCallback onTap;

  @override
  State<PlayerLyricsPreview> createState() => _PlayerLyricsPreviewState();
}

class _PlayerLyricsPreviewState extends State<PlayerLyricsPreview>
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
  void initState() {
    super.initState();
    widget.controller.positionListenable.addListener(_onPositionChanged);
  }

  @override
  void didUpdateWidget(covariant PlayerLyricsPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.positionListenable.removeListener(
        _onPositionChanged,
      );
      widget.controller.positionListenable.addListener(_onPositionChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.positionListenable.removeListener(_onPositionChanged);
    _transition.dispose();
    super.dispose();
  }

  void _onPositionChanged() {
    final lyric = widget.controller.lyric;
    if (lyric == null || lyric.cues.isEmpty || !lyric.isSynced || !mounted) {
      return;
    }
    final nextCenter = lyric
        .indexAt(widget.controller.position)
        .clamp(0, lyric.cues.length - 1);
    if (nextCenter != _renderedCenter) {
      setState(() {});
    }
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

        return RepaintBoundary(
          child: GestureDetector(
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
