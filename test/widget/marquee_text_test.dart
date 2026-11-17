import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/common/marquee_text.dart';

void main() {
  Future<void> pumpMarquee(
    WidgetTester tester,
    String text, {
    double width = 200,
    double edgeFadeWidth = 18,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: MarqueeText(text: text, edgeFadeWidth: edgeFadeWidth),
            ),
          ),
        ),
      ),
    );
    // 跑马灯在 postFrame 测量宽度，随后决定是否创建循环动画。
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  double translationXOf(WidgetTester tester) {
    final transform = tester.widget<Transform>(
      find
          .descendant(
            of: find.byType(MarqueeText),
            matching: find.byType(Transform),
          )
          .first,
    );
    return transform.transform.storage[12];
  }

  testWidgets('短文本：完整显示，不创建滚动动画与边缘渐隐', (tester) async {
    await pumpMarquee(tester, '短标题');
    expect(find.text('短标题'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(AnimatedBuilder),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(ShaderMask),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('超宽文本：创建横向滚动动画（pump 若干帧，不使用 settle）', (tester) async {
    await pumpMarquee(tester, '这是一个很长很长的标题需要横向滚动显示' * 4, width: 120);
    expect(find.byType(MarqueeText), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(AnimatedBuilder),
      ),
      findsOneWidget,
    );
    // 循环动画永不 settle，只手动 pump 若干帧验证不抛错。
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('超宽文本：左右边缘淡出淡入（ShaderMask 渐变遮罩）', (tester) async {
    await pumpMarquee(tester, '这是一个很长很长的标题需要横向滚动显示' * 4, width: 120);

    final masks = find.descendant(
      of: find.byType(MarqueeText),
      matching: find.byType(ShaderMask),
    );
    expect(masks, findsOneWidget);
    final mask = tester.widget<ShaderMask>(masks);
    expect(mask.blendMode, BlendMode.dstIn);
    // 渐变 shader 可正常创建（左右透明 → 中间不透明）。
    final shader = mask.shaderCallback(const Rect.fromLTWH(0, 0, 120, 20));
    expect(shader, isNotNull);
    // 边缘渐隐只包裹滚动内容（ClipRect），不影响静态文本。
    expect(
      find.descendant(of: masks, matching: find.byType(ClipRect)),
      findsOneWidget,
    );

    // 关闭边缘渐隐时不创建 ShaderMask。
    await pumpMarquee(
      tester,
      '这是一个很长很长的标题需要横向滚动显示' * 4,
      width: 120,
      edgeFadeWidth: 0,
    );
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(ShaderMask),
      ),
      findsNothing,
    );
  });

  testWidgets('滚动动画产生横向位移（手动 pump，不 settle）', (tester) async {
    await pumpMarquee(tester, '这是一个很长很长的标题需要横向滚动显示' * 4, width: 120);
    final positions = <double>[];
    // 停靠时间已延长（默认 3s），这里 pump 足够长时间观察滚动位移。
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      positions.add(translationXOf(tester));
    }
    expect(
      positions.any((value) => value < -1),
      isTrue,
      reason: '跑马灯应产生向左的横向位移',
    );
    expect(tester.takeException(), isNull);
  });

  test('停靠时隐藏左过渡：仅右侧渐隐；滚动时左右两侧渐隐', () {
    final parked = edgeFadeGradient(fadeFraction: 0.15, parked: true);
    expect(parked.colors.first, Colors.white, reason: '停靠时左侧不应透明');
    expect(parked.colors.last, Colors.transparent);
    expect(parked.stops, hasLength(parked.colors.length));

    final scrolling = edgeFadeGradient(fadeFraction: 0.15, parked: false);
    expect(scrolling.colors.first, Colors.transparent);
    expect(scrolling.colors.last, Colors.transparent);
    expect(scrolling.stops, hasLength(scrolling.colors.length));

    // 宽度未知 / 过窄时退化为不做渐隐。
    expect(edgeFadeFraction(width: 0, fadeWidth: 18), 0);
    expect(edgeFadeFraction(width: 40, fadeWidth: 18), closeTo(0.4, 1e-9));
  });

  testWidgets('默认停靠时间已延长（>= 3s）', (tester) async {
    await pumpMarquee(tester, '这是一个很长很长的标题需要横向滚动显示' * 4, width: 120);
    final marquee = tester.widget<MarqueeText>(find.byType(MarqueeText));
    expect(marquee.pauseDuration.inMilliseconds, greaterThanOrEqualTo(3000));
  });

  testWidgets('长文本始终被裁切在控件内：动画就绪前后都不越界', (tester) async {
    const longText = '这是一个非常非常长的标题需要在有限宽度内滚动显示而且绝不能越界';
    await pumpMarquee(tester, longText, width: 120);

    // Text 必须在 ClipRect 内（静态兜底或滚动内容都套裁切），防止文字画到
    // 控件之外（曾出现迷你播放器跑马灯失效时文字越界）。
    final clipAncestors = find.ancestor(
      of: find.text(longText).first,
      matching: find.byType(ClipRect),
    );
    expect(clipAncestors, findsWidgets);

    // 动画已启动后再推进若干帧，仍保持裁切且无异常。
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(
      find.ancestor(
        of: find.text(longText).last,
        matching: find.byType(ClipRect),
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('父级宽度从 0 变为有界宽度后仍能启动跑马灯', (tester) async {
    const longText = '这是一个非常非常长的标题需要在有限宽度内滚动显示而且绝不能越界';
    var width = 0.0;
    late StateSetter setWidth;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) {
                setWidth = setState;
                return SizedBox(
                  width: width,
                  child: const MarqueeText(text: longText),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 尺寸后置为有界宽度：应自动测量并创建滚动动画。
    setWidth(() => width = 200);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(AnimatedBuilder),
      ),
      findsOneWidget,
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('文本变化后重新测量，不残留旧动画', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 120,
              child: MarqueeText(text: '这是一个很长很长的标题需要横向滚动显示'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 300, child: MarqueeText(text: '短')),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('短'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(ShaderMask),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
