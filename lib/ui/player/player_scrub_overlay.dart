import 'package:flutter/material.dart';

import '../../core/utils/format_utils.dart';
import '../../state/playback/playback_controller.dart';

/// 进度拖动的刻度间距（每个刻度对应的逻辑像素）。
const double kScrubTickSpacing = 14;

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
  bool shouldRepaint(covariant PlayerScrubRulerPainter oldDelegate) =>
      oldDelegate.dx != dx ||
      oldDelegate.tickSpacing != tickSpacing ||
      oldDelegate.color != color ||
      oldDelegate.highlight != highlight;
}
