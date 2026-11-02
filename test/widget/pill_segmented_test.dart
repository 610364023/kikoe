import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/common/pill_widgets.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('点击分段回调对应选中值', (tester) async {
    final changes = <int>[];
    await tester.pumpWidget(
      _wrap(
        PillSegmented<int>(
          segments: const [
            PillSegment<int>(value: 0, label: '全部'),
            PillSegment<int>(value: 1, label: '未听'),
            PillSegment<int>(value: 2, label: '已听'),
          ],
          selected: 0,
          onChanged: changes.add,
        ),
      ),
    );

    await tester.tap(find.text('未听'));
    await tester.pumpAndSettle();
    expect(changes, [1]);

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(changes, [1, 0]);
  });

  testWidgets('disabled 分段不可点击，其余分段正常', (tester) async {
    final changes = <int>[];
    await tester.pumpWidget(
      _wrap(
        PillSegmented<int>(
          segments: const [
            PillSegment<int>(value: 0, label: '启用'),
            PillSegment<int>(value: 1, label: '禁用', enabled: false),
          ],
          selected: 0,
          onChanged: changes.add,
        ),
      ),
    );

    await tester.tap(find.text('禁用'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(changes, isEmpty);

    await tester.tap(find.text('启用'));
    await tester.pumpAndSettle();
    expect(changes, [0]);
  });

  testWidgets('keyPrefix 为每个分段生成稳定 ValueKey', (tester) async {
    await tester.pumpWidget(
      _wrap(
        PillSegmented<int>(
          keyPrefix: 'detail-mode',
          segments: const [
            PillSegment<int>(value: 0, label: '列表'),
            PillSegment<int>(value: 1, label: '专辑'),
          ],
          selected: 0,
          onChanged: (_) {},
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>('detail-mode-0')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('detail-mode-1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('detail-mode-2')), findsNothing);
  });

  testWidgets('未提供 keyPrefix 时不生成前缀 key', (tester) async {
    await tester.pumpWidget(
      _wrap(
        PillSegmented<int>(
          segments: const [PillSegment<int>(value: 0, label: '列表')],
          selected: 0,
          onChanged: (_) {},
        ),
      ),
    );

    expect(find.byType(PillSegmented<int>), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('detail-mode-0')), findsNothing);
  });

  testWidgets('纯图标分段无 label 也可点击', (tester) async {
    final changes = <int>[];
    await tester.pumpWidget(
      _wrap(
        PillSegmented<int>(
          segments: const [
            PillSegment<int>(value: 0, icon: Icons.audiotrack),
            PillSegment<int>(value: 1, icon: Icons.album),
          ],
          selected: 0,
          onChanged: changes.add,
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.album));
    await tester.pumpAndSettle();
    expect(changes, [1]);
  });
}
