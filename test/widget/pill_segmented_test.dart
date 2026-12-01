import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/common/pill_widgets.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('分段点击回调、禁用态忽略点击与纯图标分段', (tester) async {
    final changes = <int>[];
    await tester.pumpWidget(
      _wrap(
        PillSegmented<int>(
          keyPrefix: 'seg',
          segments: const [
            PillSegment<int>(value: 0, label: '启用'),
            PillSegment<int>(value: 1, label: '禁用', enabled: false),
            PillSegment<int>(value: 2, icon: Icons.album),
          ],
          selected: 0,
          onChanged: changes.add,
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>('seg-0')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('seg-2')), findsOneWidget);

    await tester.tap(find.text('禁用'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(changes, isEmpty);

    await tester.tap(find.byIcon(Icons.album));
    await tester.pumpAndSettle();
    expect(changes, [2]);

    await tester.tap(find.text('启用'));
    await tester.pumpAndSettle();
    expect(changes, [2, 0]);
  });
}
