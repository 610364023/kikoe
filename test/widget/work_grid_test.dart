import 'package:flutter/material.dart'
    show Center, CustomScrollView, Scaffold, Size, SizedBox, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/common/work_grid.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> setWideTabletSurface(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('WorkGrid 宽屏窄容器下按父约束宽度而非屏幕宽度分列', (tester) async {
    await setWideTabletSurface(tester);
    final works = TestData.works(count: 6);

    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 640,
              child: WorkGrid(works: works, onTapWork: (_) {}),
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 6);
    await settleRealAsync(tester, ms: 60);
    await drainImageCacheTimers(tester);

    // 屏幕 1200dp 对应 5 列，但父容器 400dp 应按 2 列排布。
    final r0 = tester.getRect(find.byKey(ValueKey('work-card-${works[0].id}')));
    final r1 = tester.getRect(find.byKey(ValueKey('work-card-${works[1].id}')));
    final r2 = tester.getRect(find.byKey(ValueKey('work-card-${works[2].id}')));
    expect(r1.top, closeTo(r0.top, 1.0));
    expect(r1.left, greaterThan(r0.right));
    expect(r2.top, greaterThan(r0.bottom));
    expect(r2.left, closeTo(r0.left, 1.0));
  });

  testWidgets('WorkSliverGrid 宽屏窄容器下按 crossAxisExtent 分列', (tester) async {
    await setWideTabletSurface(tester);
    final works = TestData.works(count: 6);

    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 640,
              child: CustomScrollView(
                slivers: [WorkSliverGrid(works: works, onTapWork: (_) {})],
              ),
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 6);
    await settleRealAsync(tester, ms: 60);
    await drainImageCacheTimers(tester);

    final r0 = tester.getRect(find.byKey(ValueKey('work-card-${works[0].id}')));
    final r1 = tester.getRect(find.byKey(ValueKey('work-card-${works[1].id}')));
    final r2 = tester.getRect(find.byKey(ValueKey('work-card-${works[2].id}')));
    expect(r1.top, closeTo(r0.top, 1.0));
    expect(r1.left, greaterThan(r0.right));
    expect(r2.top, greaterThan(r0.bottom));
    expect(r2.left, closeTo(r0.left, 1.0));
  });
}
