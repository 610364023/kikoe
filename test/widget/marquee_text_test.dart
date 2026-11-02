import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/common/marquee_text.dart';

void main() {
  Future<void> pumpMarquee(
    WidgetTester tester,
    String text, {
    double width = 200,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: MarqueeText(text: text),
            ),
          ),
        ),
      ),
    );
    // 跑马灯在 postFrame 测量宽度，随后决定是否创建循环动画。
    await tester.pump();
    await tester.pump();
  }

  testWidgets('短文本：完整显示且不创建滚动动画', (tester) async {
    await pumpMarquee(tester, '短标题');
    expect(find.text('短标题'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(AnimatedBuilder),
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
    expect(tester.takeException(), isNull);
  });
}
