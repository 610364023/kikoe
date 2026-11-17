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
/// - **停靠（停顿在起点）时只保留右侧渐隐**：左侧透明过渡会把起始字符压暗，
///   停靠期间隐藏左过渡，滚动时再恢复左右两侧渐隐；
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
    this.pauseDuration = const Duration(milliseconds: 3000),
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
      // 渐隐遮罩需要跟随动画状态变化（停靠时隐藏左过渡），因此放在
      // AnimatedBuilder 内重建；结构仍是 ShaderMask > ClipRect > 滚动内容。
      content = AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final t = controller.value;
          final parked = t <= pauseFraction;
          final progress = parked
              ? 0.0
              : (t - pauseFraction) / (1 - pauseFraction);
          final scrolling = ClipRect(
            child: Transform.translate(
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
            ),
          );
          return _withEdgeFade(scrolling, parked: parked);
        },
      );
    }
    return SizedBox(
      width: double.infinity,
      height: _textHeight,
      child: content,
    );
  }

  /// 左右边缘淡出淡入的渐变遮罩。
  ///
  /// - [parked] 为 true（停顿在起点）：**只保留右侧渐隐**，左侧保持不透明，
  ///   避免文字起始字符被淡出；
  /// - 滚动中：左右两侧都渐隐。
  Widget _withEdgeFade(Widget child, {required bool parked}) {
    final fadeWidth = widget.edgeFadeWidth;
    if (fadeWidth <= 0) return child;
    return ShaderMask(
      key: const Key('marquee-edge-fade'),
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) {
        final fadeFraction = edgeFadeFraction(
          width: rect.width,
          fadeWidth: fadeWidth,
        );
        return edgeFadeGradient(
          fadeFraction: fadeFraction,
          parked: parked,
        ).createShader(rect);
      },
      child: child,
    );
  }
}

/// 边缘渐隐宽度占比：宽度未知 / 过窄时退化为 0（不做渐隐）。
double edgeFadeFraction({required double width, required double fadeWidth}) {
  if (width <= 0) return 0;
  return (fadeWidth / width).clamp(0.0, 0.4);
}

/// 跑马灯边缘渐隐渐变。
///
/// [parked]（停靠在起点）时左侧不透明、仅右侧淡出；滚动时为左右两侧淡出。
LinearGradient edgeFadeGradient({
  required double fadeFraction,
  required bool parked,
}) {
  if (fadeFraction <= 0) {
    return const LinearGradient(colors: [Colors.white, Colors.white]);
  }
  if (parked) {
    // 停靠：左侧保持完整，只在右边缘淡出。
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: const [Colors.white, Colors.white, Colors.transparent],
      stops: [0, 1 - fadeFraction, 1],
    );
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
  );
}
