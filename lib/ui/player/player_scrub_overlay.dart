import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../state/playback/playback_controller.dart';

/// 进度拖动的刻度间距（每个刻度对应的逻辑像素）。
const double kScrubTickSpacing = 14;

/// 【实验保留】封面区左右滑动微调进度容器。
///
/// 因封面左右滑动与全屏/歌词横向切换存在手势冲突，当前未挂载到
/// `PlayerPage` 封面窗口（封面区保持零手势开销）；
/// **恢复条件**：解决封面横向拖动与切换手势竞技场冲突后，用本组件包裹
/// `PlayerCoverArea` 并传入底栏区域查询回调 `bottomControlsRect` 即可。
///
/// 注意：分区高度直接在手势回调中读取自身 `RenderBox.size.height`，不在
/// `LayoutBuilder.builder` 里写状态字段。
class CoverScrubHost extends StatefulWidget {
  const CoverScrubHost({
    super.key,
    required this.controller,
    required this.child,
    this.bottomControlsRect,
  });

  final PlaybackController controller;
  final Widget child;
  final Rect? Function()? bottomControlsRect;

  @override
  State<CoverScrubHost> createState() => _CoverScrubHostState();
}

class _CoverScrubHostState extends State<CoverScrubHost> {
  static const List<int> _zoneSeconds = <int>[1, 5, 15];
  static const List<String> _zoneLabels = <String>[
    '精细 · 1 秒/格',
    '标准 · 5 秒/格',
    '快速 · 15 秒/格',
  ];

  bool _scrubbing = false;
  Duration _original = Duration.zero;
  Duration _target = Duration.zero;
  bool _wasPlaying = false;
  double _startDx = 0;
  double _dx = 0;
  int _zone = 1;
  DateTime _lastPreviewAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _previewToken = 0;

  int _zoneForOffset(double localY) {
    final renderBox = context.findRenderObject();
    final height = renderBox is RenderBox && renderBox.hasSize
        ? renderBox.size.height
        : 1.0;
    final ratio = (localY / math.max(height, 1.0)).clamp(0.0, 0.999);
    if (ratio < 1 / 3) return 0;
    if (ratio < 2 / 3) return 1;
    return 2;
  }

  void _startScrub(DragStartDetails details) {
    if (_scrubbing) return;
    final controller = widget.controller;
    _wasPlaying = controller.isPlaying;
    _original = controller.position;
    _target = _original;
    _startDx = details.globalPosition.dx;
    _dx = 0;
    _zone = _zoneForOffset(details.localPosition.dy);
    _scrubbing = true;
    if (_wasPlaying) unawaited(controller.pause());
    unawaited(HapticFeedback.selectionClick());
    setState(() {});
  }

  void _updateScrub(DragUpdateDetails details) {
    if (!_scrubbing) return;
    final controller = widget.controller;
    final zone = _zoneForOffset(details.localPosition.dy);
    final dx = details.globalPosition.dx - _startDx;
    final ticks = (dx / kScrubTickSpacing).round();
    final total = controller.duration;
    var target = _original + Duration(seconds: ticks * _zoneSeconds[zone]);
    if (target < Duration.zero) target = Duration.zero;
    if (total > Duration.zero && target > total) target = total;
    if (dx == _dx && zone == _zone) return;
    setState(() {
      _dx = dx;
      _zone = zone;
      _target = target;
    });
    _maybePreviewScrub();
  }

  void _maybePreviewScrub() {
    final now = DateTime.now();
    if (now.difference(_lastPreviewAt).inMilliseconds < 300) return;
    _lastPreviewAt = now;
    final token = ++_previewToken;
    final target = _target;
    final controller = widget.controller;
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

  void _finishScrub(DragEndDetails details) {
    if (!_scrubbing) return;
    _previewToken++;
    final bottomRect = widget.bottomControlsRect?.call();
    final cancelled =
        bottomRect != null && bottomRect.contains(details.globalPosition);
    final target = cancelled ? _original : _target;
    setState(() => _scrubbing = false);
    final controller = widget.controller;
    unawaited(controller.seek(target));
    if (_wasPlaying) unawaited(controller.play());
    unawaited(HapticFeedback.lightImpact());
  }

  void _cancelScrub() {
    if (!_scrubbing) return;
    _previewToken++;
    setState(() => _scrubbing = false);
    final controller = widget.controller;
    unawaited(controller.seek(_original));
    if (_wasPlaying) unawaited(controller.play());
  }

  String _formatDelta(Duration value) {
    if (value == Duration.zero) return '±00:00';
    final sign = value.isNegative ? '-' : '+';
    return '$sign${FormatUtils.duration(value.abs())}';
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: _startScrub,
      onHorizontalDragUpdate: _updateScrub,
      onHorizontalDragEnd: _finishScrub,
      onHorizontalDragCancel: _cancelScrub,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_scrubbing)
            IgnorePointer(
              child: PlayerScrubOverlay(
                controller: widget.controller,
                dx: _dx,
                zoneLabel: _zoneLabels[_zone],
                target: _target,
                original: _original,
                deltaLabel: _formatDelta(_target - _original),
              ),
            ),
        ],
      ),
    );
  }
}

/// 拖动进度时的全屏覆盖层：大号时间差 + 刻度尺 + 操作提示。
class PlayerScrubOverlay extends StatelessWidget {
  const PlayerScrubOverlay({
    super.key,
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
            painter: PlayerScrubRulerPainter(
              dx: dx,
              tickSpacing: kScrubTickSpacing,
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
                    borderRadius: AppRadius.radiusPill,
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
                color: Colors.white.withValues(alpha: 0.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 顶部刻度尺：中心白线 + 随手势横移的细刻度。
class PlayerScrubRulerPainter extends CustomPainter {
  const PlayerScrubRulerPainter({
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
    final y = size.height * 0.24;
    final shift = dx % tickSpacing;
    final tickPaint = Paint()..strokeWidth = 1.1;

    for (var x = centerX - 180 + shift; x <= centerX + 180; x += tickSpacing) {
      final distance = (x - centerX).abs() / 180;
      if (distance > 1) continue;
      final index = ((x - centerX - dx) / tickSpacing).round();
      final major = index % 5 == 0;
      final alpha = (1 - distance) * (major ? 0.55 : 0.25);
      tickPaint.color = color.withValues(alpha: alpha);
      final height = major ? 13.0 : 7.0;
      canvas.drawLine(
        Offset(x, y - height / 2),
        Offset(x, y + height / 2),
        tickPaint,
      );
    }

    final indicatorPaint = Paint()
      ..color = highlight
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(centerX, y - 11),
      Offset(centerX, y + 11),
      indicatorPaint,
    );
  }

  @override
  bool shouldRepaint(covariant PlayerScrubRulerPainter oldDelegate) =>
      oldDelegate.dx != dx ||
      oldDelegate.color != color ||
      oldDelegate.highlight != highlight;
}
