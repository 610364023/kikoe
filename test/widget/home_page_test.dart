import 'package:flutter/material.dart' show Icons, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/ui/home/home_page.dart';
import 'package:kikoe/ui/search/search_page.dart';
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

  Future<void> pumpHome(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(harness.app(const HomePage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
  }

  ValueKey<String> cardKey(int id) => ValueKey('work-card-$id');

  testWidgets('首页渲染品牌 / 三排序 / 布局切换 / 搜索入口与卡片信息流', (tester) async {
    await pumpHome(tester);
    final work = TestData.work(0);

    expect(find.text('Kikoe'), findsOneWidget);
    // 三段排序切换。
    expect(find.text('最新'), findsOneWidget);
    expect(find.text('热门'), findsOneWidget);
    expect(find.text('高分'), findsOneWidget);
    // 布局切换与搜索入口。
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsOneWidget);
    expect(find.byTooltip('搜索'), findsOneWidget);
    // 卡片信息流：Key 与完整标题。
    expect(find.byKey(cardKey(work.id)), findsOneWidget);
    expect(find.text(work.title), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换排序 Tab 触发对应 order 的分页请求', (tester) async {
    await pumpHome(tester);
    expect(harness.api.workCalls.first.order, WorkOrder.release);

    await tester.tap(find.text('热门'));
    await pumpFrames(tester, count: 8);
    expect(
      harness.api.workCalls.any((c) => c.order == WorkOrder.dlCount),
      isTrue,
    );

    await tester.tap(find.text('高分'));
    await pumpFrames(tester, count: 8);
    expect(
      harness.api.workCalls.any((c) => c.order == WorkOrder.rate),
      isTrue,
    );
    expect(find.byKey(cardKey(TestData.work(0).id)), findsOneWidget);
  });

  testWidgets('布局切换为列表后渲染 WorkListRow 并持久化设置', (tester) async {
    await pumpHome(tester);
    final listIcon = find.descendant(
      of: find.byKey(const ValueKey('work-layout-toggle')),
      matching: find.byIcon(Icons.view_agenda_outlined),
    );
    await tester.tap(listIcon);
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await flushTimers(tester);

    expect(harness.settings.workLayout, WorkLayout.list);
    expect(
      find.byKey(ValueKey('work-row-${TestData.work(0).id}')),
      findsOneWidget,
    );
    expect(find.byKey(cardKey(TestData.work(0).id)), findsNothing);
  });

  testWidgets('首页隐藏 NSFW 设置过滤作品流', (tester) async {
    harness.settings.hideNsfwInHome = true;
    await tester.pump(const Duration(milliseconds: 400));
    await pumpHome(tester);

    final nsfw = TestData.work(1, nsfw: true);
    expect(find.byKey(cardKey(nsfw.id)), findsNothing);
    expect(find.byKey(cardKey(TestData.work(0).id)), findsOneWidget);
    await flushTimers(tester);
  });

  testWidgets('点击作品卡片进入详情页', (tester) async {
    await pumpHome(tester);
    final work = TestData.work(0);

    await tester.tap(find.byKey(cardKey(work.id)));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 6);

    expect(find.byType(WorkDetailPage), findsOneWidget);
    expect(find.textContaining(work.title), findsWidgets);
  });

  testWidgets('点击搜索入口进入搜索页', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byTooltip('搜索'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);

    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.text('RJ号 / 关键词 / 标签 / 声优'), findsOneWidget);
  });

  testWidgets('首页加载失败显示错误重试', (tester) async {
    harness.api.failWith = Exception('boom');
    await pumpHome(tester);
    expect(find.textContaining('重试'), findsWidgets);
  });
}
