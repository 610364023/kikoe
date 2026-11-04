import 'package:flutter/material.dart'
    show BoxDecoration, BorderRadius, Container, Offset, Theme, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/ui/common/work_card.dart';
import 'package:kikoe/ui/home/home_page.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';

import '../helpers/fake_search_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create(
      searchBuilder: (api, historyLimit) =>
          FakeSearchState(api: api, allWorks: TestData.works()),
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
    await drainImageCacheTimers(tester);
  }

  ValueKey<String> cardKey(int id) => ValueKey('work-card-$id');

  testWidgets('首页：搜索卡片 / 底部三排序（最新/热门/推荐）/ masonry 卡片', (tester) async {
    await pumpHome(tester);
    final work = TestData.work(0);

    expect(find.byKey(const ValueKey('home-search-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-leading')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-clear')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-submit')), findsNothing);
    expect(find.text('搜索 RJ号 / 关键词 / 标签 / 声优'), findsOneWidget);
    // 信息流切换已改为底部悬浮胶囊（最新/热门/推荐）。
    expect(find.text('最新'), findsOneWidget);
    expect(find.text('热门'), findsOneWidget);
    expect(find.text('推荐'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-tab-latest')), findsOneWidget);
    // 首页不再有布局切换/列表分支。
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsNothing);
    expect(find.byKey(ValueKey('work-row-${work.id}')), findsNothing);
    expect(find.byKey(cardKey(work.id)), findsOneWidget);
    expect(find.text(work.title), findsWidgets);
    final card = find.byKey(cardKey(work.id));
    // 第五轮：荣誉/标签/社团/声优合并为同一尺寸彩色 pill（WorkMetaPills）。
    expect(find.byType(WorkMetaPills), findsWidgets);
    // 第十四轮：作品卡片增加轻阴影，保持无描边圆角。
    final scheme = Theme.of(tester.element(card)).colorScheme;
    final cardDecoration = tester
        .widgetList<Container>(
          find.descendant(of: card, matching: find.byType(Container)),
        )
        .map((container) => container.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((decoration) => decoration.boxShadow?.isNotEmpty ?? false);
    expect(cardDecoration.boxShadow, isNotEmpty);
    expect(cardDecoration.boxShadow!.first.blurRadius, 12);
    expect(cardDecoration.boxShadow!.first.offset, const Offset(0, 4));
    expect(cardDecoration.borderRadius, BorderRadius.circular(AppRadius.md));
    // 第十四轮：「全年龄」与普通标签一致的填充样式（无描边）。
    final agePillText = find.descendant(of: card, matching: find.text('全年龄'));
    expect(agePillText, findsOneWidget);
    final agePillBox = tester.widget<Container>(
      find.ancestor(of: agePillText, matching: find.byType(Container)).first,
    );
    final agePillDecoration = agePillBox.decoration! as BoxDecoration;
    expect(agePillDecoration.border, isNull);
    expect(agePillDecoration.color, scheme.surfaceContainerHighest);
    expect(
      find.descendant(of: card, matching: find.textContaining('#')),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('DLsite')),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('CV：')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换排序 Tab：最新/热门 走 fetchWorks，推荐 走 fetchRecommendations', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(harness.api.workCalls.first.order, WorkOrder.release);

    await tester.tap(find.text('热门'));
    await pumpFrames(tester, count: 8);
    expect(
      harness.api.workCalls.any((c) => c.order == WorkOrder.dlCount),
      isTrue,
    );

    await tester.tap(find.text('推荐'));
    await pumpFrames(tester, count: 8);
    expect(harness.api.fetchRecommendationsCalls, greaterThan(0));
    // IndexedStack 常驻三个信息流，同一作品可能在多页中存在。
    expect(find.byKey(cardKey(TestData.work(0).id)), findsWidgets);
    await drainImageCacheTimers(tester);
  });

  testWidgets('全局布局设置不影响首页：始终 masonry 卡片', (tester) async {
    harness.settings.workLayout = WorkLayout.list;
    await tester.pump(const Duration(milliseconds: 400));
    await pumpHome(tester);

    expect(find.byKey(cardKey(TestData.work(0).id)), findsOneWidget);
    expect(
      find.byKey(ValueKey('work-row-${TestData.work(0).id}')),
      findsNothing,
    );
    await flushTimers(tester);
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

  testWidgets('首页加载失败显示错误重试', (tester) async {
    harness.api.failWith = Exception('boom');
    await pumpHome(tester);
    expect(find.textContaining('重试'), findsWidgets);
  });
}
