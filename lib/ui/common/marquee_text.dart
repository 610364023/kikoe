import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 单行自动横向滚动文本（跑马灯）。
///
/// 适用场景：**纵向空间无法拓展**、标题又绝不能截断/换行的地方
/// （如迷你播放器的曲目名/灰字作品名、播放页顶部作品标题）。
///
/// - 文本宽度不超过可用宽度时：普通静态单行文本，不滚动；
/// - 超出时：停顿 [pauseDuration] 后向左匀速滚动，循环无缝衔接，并在
///   左右两侧做淡入淡出过渡（[edgeFadeWidth]），避免文字被生硬切断；
/// - 文本 / 样式变化时重新测量并从起点开始。
///
/// 说明：刻意不使用 `LayoutBuilder`，以保证可安全放在 `IntrinsicHeight`
/// （迷你播放器）等依赖固有尺寸的布局中。
class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    this.style,
    this.textAlign = TextAlign.left,
    this.velocity = 26,
    this.gap = 56,
    this.pauseDuration = const Duration(seconds: 2),
    this.edgeFadeWidth = 18,
  });

  final String text;
  final TextStyle? style;
  final TextAlign textAlign;

  /// 滚动速度（逻辑像素 / 秒）。
  final double velocity;

  /// 循环时两段文本之间的空白间距（逻辑像素）。
  final double gap;

  /// 每轮滚动开始前的停顿时间。
  final Duration pauseDuration;

  /// 左右边缘淡出/淡入过渡的宽度（逻辑像素）；0 表示不做边缘渐隐。
  final double edgeFadeWidth;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  double _availableWidth = 0;
  double _textWidth = 0;
  double _textHeight = 16;
  String _measuredText = '';
  TextStyle? _measuredStyle;
  bool _needsScroll = false;

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.velocity != widget.velocity ||
        oldWidget.gap != widget.gap ||
        oldWidget.pauseDuration != widget.pauseDuration) {
      _measuredText = '';
      _measuredStyle = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  double _measureText(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    _textHeight = painter.height <= 0 ? 16 : painter.height;
    return painter.width;
  }

  void _restartAnimation() {
    _controller?.dispose();
    _controller = null;
    if (!_needsScroll) return;
    final distance = _textWidth + widget.gap;
    final travelMs = (distance / math.max(widget.velocity, 1) * 1000).round();
    final pauseMs = widget.pauseDuration.inMilliseconds;
    final totalMs = math.max(travelMs + pauseMs, 1000);
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
    );
    _controller = controller..repeat();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? DefaultTextStyle.of(context).style;
    if (_measuredText != widget.text || _measuredStyle != style) {
      _measuredText = widget.text;
      _measuredStyle = style;
      _textWidth = _measureText(context, style);
      _needsScroll = _availableWidth > 0 && _textWidth > _availableWidth + 0.5;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _restartAnimation();
      });
    }

    // 记录自身可用宽度（父级需提供有界宽度：Expanded / SizedBox(width: ∞)）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final size = context.size;
      if (size == null) return;
      final width = size.width;
      if ((width - _availableWidth).abs() <= 0.5) return;
      _availableWidth = width;
      final need = _textWidth > _availableWidth + 0.5 && _availableWidth > 0;
      if (need != _needsScroll) {
        setState(() => _needsScroll = need);
        _restartAnimation();
      }
    });

    final textWidget = Text(
      widget.text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: style,
      textAlign: widget.textAlign,
    );
    final alignment = switch (widget.textAlign) {
      TextAlign.center => Alignment.center,
      TextAlign.right || TextAlign.end => Alignment.centerRight,
      _ => Alignment.centerLeft,
    };
    final controller = _controller;
    // 固定高度 + 占满可用宽度：避免在 Column/IntrinsicHeight 等布局中产生
    // 无限尺寸（Expanded / SizedBox 提供有界宽度）。
    final Widget content;
    if (!_needsScroll || controller == null) {
      content = Align(alignment: alignment, child: textWidget);
    } else {
      final pauseFraction =
          widget.pauseDuration.inMilliseconds /
          controller.duration!.inMilliseconds;
      final distance = _textWidth + widget.gap;
      final scrolling = ClipRect(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final t = controller.value;
            final progress = t <= pauseFraction
                ? 0.0
                : (t - pauseFraction) / (1 - pauseFraction);
            return Transform.translate(
              offset: Offset(-distance * progress, 0),
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    textWidget,
                    SizedBox(width: widget.gap),
                    textWidget,
                  ],
                ),
              ),
            );
          },
        ),
      );
      content = _withEdgeFade(scrolling);
    }
    return SizedBox(
      width: double.infinity,
      height: _textHeight,
      child: content,
    );
  }

  /// 左右边缘淡出淡入：滚动文字进出视口时平滑过渡，不再生硬截断。
  ///
  /// 用 [ShaderMask] + 水平 [LinearGradient]（`dstIn`）实现，仅影响滚动状态；
  /// 静态短文本保持原样，避免边缘发灰。
  Widget _withEdgeFade(Widget child) {
    final fadeWidth = widget.edgeFadeWidth;
    if (fadeWidth <= 0) return child;
    return ShaderMask(
      key: const Key('marquee-edge-fade'),
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) {
        final width = rect.width;
        // 宽度未知 / 过窄时退化为不做边缘渐隐，避免整段文字被裁没。
        final fadeFraction = width <= 0
            ? 0.0
            : (fadeWidth / width).clamp(0.0, 0.4);
        if (fadeFraction <= 0) {
          return const LinearGradient(
            colors: [Colors.white, Colors.white],
          ).createShader(rect);
        }
        return LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: const [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, fadeFraction, 1 - fadeFraction, 1],
        ).createShader(rect);
      },
      child: child,
    );
  }
}
