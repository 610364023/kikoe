import 'dart:async';

import 'package:flutter/material.dart' show MaterialPageRoute, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/ui/navigation/app_routes.dart';
import 'package:kikoe/ui/shell/app_shell.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';

import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create(
      tagCatalogBuilder: (api) => FakeTagCatalog(api: api),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> openDetail(WidgetTester tester, Work work) async {
    await setPhoneSurface(tester);
    harness.seedWorkDetail(work);
    await tester.pumpWidget(harness.app(const AppShell()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    final navigator = AppRoutes.shellNavigatorKey.currentState!;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => WorkDetailPage(work: work)),
      ),
    );
    await tester.pump();
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);
  }

  Future<void> settleBackHome(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
    while (tester.takeException() != null) {}
  }

  testWidgets('点击社团 pill：回到首页并以 \$circle: 搜索', (tester) async {
    final work = TestData.work(0);
    await openDetail(tester, work);

    final pill = find.byKey(const ValueKey('detail-circle-pill'));
    expect(pill, findsOneWidget);
    await tester.ensureVisible(pill);
    await tester.pump();
    await tester.tap(pill);
    await settleBackHome(tester);

    expect(find.byType(WorkDetailPage), findsNothing);
    expect(
      harness.api.searchKeywords,
      contains(r'$circle:' + (work.circleName ?? '') + r'$'),
    );
    expect(find.text(work.displayCircle), findsWidgets);
  });

  testWidgets('点击声优 pill：回到首页并以 \$va: 搜索', (tester) async {
    final work = TestData.work(0);
    final va = work.vas.first;
    await openDetail(tester, work);

    final pill = find.byKey(ValueKey<String>('detail-va-pill-${va.id}'));
    expect(pill, findsOneWidget);
    await tester.ensureVisible(pill);
    await tester.pump();
    await tester.tap(pill);
    await settleBackHome(tester);

    expect(find.byType(WorkDetailPage), findsNothing);
    expect(harness.api.searchKeywords, contains(r'$va:' + va.name + r'$'));
    expect(find.text(va.name), findsWidgets);
  });
}
