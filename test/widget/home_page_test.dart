import 'package:flutter/material.dart'
    show
        BackdropFilter,
        BorderRadius,
        BoxDecoration,
        Builder,
        Container,
        CustomScrollView,
        MediaQuery,
        RefreshIndicator,
        RefreshIndicatorState,
        Theme,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/core/theme/glass.dart';
import 'package:kikoe/ui/common/work_card.dart';
import 'package:kikoe/ui/common/work_cover.dart';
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

  testWidgets('首页：搜索卡片 / 仅最新信息流 / masonry 卡片（无阴影淡描边）', (tester) async {
    await pumpHome(tester);
    final work = TestData.work(0);

    expect(find.byKey(const ValueKey('home-search-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-leading')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-clear')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-submit')), findsNothing);
    expect(find.text('搜索'), findsOneWidget);
    // 热门 / 推荐已改为信息流数据源，不再有底部胶囊切换控件。
    expect(find.text('热门'), findsNothing);
    expect(find.text('推荐'), findsNothing);
    expect(find.text('最新'), findsNothing);
    expect(find.byKey(const ValueKey('home-tab-latest')), findsNothing);
    expect(find.byKey(const ValueKey('home-tab-popular')), findsNothing);
    // 信息流工具条：数据源 / 排序入口 + 随心听，不再有「仅字幕」筛选。
    expect(find.byKey(const ValueKey('feed-sort-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('feed-subtitle-chip')), findsNothing);
    expect(find.text('仅字幕'), findsNothing);
    expect(find.text('最新收录 · 降序'), findsOneWidget);
    expect(find.byKey(const ValueKey('feed-shuffle')), findsOneWidget);
    // 两个按钮为页面底部左右的浮动胶囊，不随信息流滚动。
    final viewSize = tester.view.physicalSize / tester.view.devicePixelRatio;
    final sortRect = tester.getRect(
      find.byKey(const ValueKey('feed-sort-button')),
    );
    final shuffleRect = tester.getRect(
      find.byKey(const ValueKey('feed-shuffle')),
    );
    expect(sortRect.left, lessThan(32), reason: '数据源/排序胶囊贴左下角');
    expect(sortRect.bottom, greaterThan(viewSize.height - 80));
    expect(shuffleRect.right, greaterThan(viewSize.width - 32));
    expect(shuffleRect.bottom, greaterThan(viewSize.height - 80));
    expect(shuffleRect.left, greaterThan(sortRect.right));
    expect(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byKey(const ValueKey('feed-sort-button')),
      ),
      findsNothing,
      reason: '浮动胶囊不应放进信息流滚动内容',
    );
    // 首页不再有布局切换/列表分支。
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsNothing);
    expect(find.byKey(ValueKey('work-row-${work.id}')), findsNothing);
    expect(find.byKey(cardKey(work.id)), findsOneWidget);
    expect(find.text(work.title), findsWidgets);
    final card = find.byKey(cardKey(work.id));
    // 卡片信息区展示：年龄分级等 pill 保持不变。
    expect(find.byType(WorkMetaPills), findsWidgets);
    // 第十五轮：卡片无阴影，改用淡描边 + 圆角 12。
    final scheme = Theme.of(tester.element(card)).colorScheme;
    final decorations = tester
        .widgetList<Container>(
          find.descendant(of: card, matching: find.byType(Container)),
        )
        .map((container) => container.decoration)
        .whereType<BoxDecoration>()
        .toList();
    expect(
      decorations.any(
        (decoration) => decoration.boxShadow?.isNotEmpty ?? false,
      ),
      isFalse,
      reason: '作品卡片不应再使用阴影',
    );
    final cardDecoration = decorations.firstWhere(
      (decoration) =>
          decoration.border != null &&
          decoration.borderRadius == BorderRadius.circular(AppRadius.md),
    );
    expect(cardDecoration.border!.top.width, 1);
    expect(cardDecoration.border!.top.color.a, closeTo(0.55, 0.01));
    // 封面不再叠加编号 / 日期徽章（改为信息区浅灰小字）。
    final cover = tester.widget<WorkCover>(
      find.descendant(of: card, matching: find.byType(WorkCover)),
    );
    expect(cover.showRjBadge, isFalse);
    expect(cover.showDateBadge, isFalse);
    expect(cover.borderRadius, 0);
    // 「全年龄」与普通标签一致的填充样式（无描边）。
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

  testWidgets('随机排序下拉刷新会重新随机（换 seed 并重新请求第 1 页）', (tester) async {
    harness.settings.updateHomeFeed(
      source: HomeFeedSource.latest,
      order: WorkOrder.random,
      sort: SortDirection.desc,
    );
    await pumpHome(tester);

    final initialCalls = harness.api.workCalls
        .where((call) => call.order == WorkOrder.random)
        .toList();
    expect(initialCalls, isNotEmpty);
    final beforeSeed = initialCalls.last.seed;
    final beforeCount = initialCalls.length;
    expect(beforeSeed, isNotNull);

    final indicator = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    indicator.show();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await pumpFrames(tester, count: 8);
    await tester.pump(const Duration(milliseconds: 600));

    final calls = harness.api.workCalls
        .where((call) => call.order == WorkOrder.random)
        .toList();
    expect(calls.length, greaterThan(beforeCount), reason: '刷新应重新请求');
    expect(calls.last.page, 1);
    expect(calls.last.seed, isNotNull);
    expect(calls.last.seed, isNot(beforeSeed), reason: '随机排序刷新必须换 seed');
    expect(tester.takeException(), isNull);
    await drainImageCacheTimers(tester);
    await flushTimers(tester);
  });

  testWidgets('首页信息流默认「最新收录」，不拉取热门 / 推荐区块', (tester) async {
    await pumpHome(tester);
    expect(harness.api.workCalls, isNotEmpty);
    expect(
      harness.api.workCalls.every((call) => call.order == WorkOrder.createDate),
      isTrue,
      reason: '首页信息流默认与 asmr.one 一致，使用「最新收录」排序',
    );
    // 热门 / 推荐不再是首页固定区块，只有用户主动切换数据源时才请求。
    expect(harness.api.fetchPopularCalls, 0);
    expect(harness.api.fetchRecommendationsCalls, 0);
    expect(find.text('热门作品'), findsNothing);
    expect(find.text('推荐作品'), findsNothing);
    expect(find.byKey(cardKey(TestData.work(0).id)), findsOneWidget);
    await drainImageCacheTimers(tester);
  });

  testWidgets('信息流面板可切换热门 / 推荐数据源并立即生效', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('feed-sort-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // 面板最上方是数据源选项：最新 / 热门 / 推荐。
    expect(find.byKey(const ValueKey('feed-source-latest')), findsOneWidget);
    expect(find.byKey(const ValueKey('feed-source-popular')), findsOneWidget);
    expect(find.byKey(const ValueKey('feed-source-recommend')), findsOneWidget);
    expect(find.text('热门作品'), findsOneWidget);
    expect(find.text('推荐作品'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('feed-source-popular')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(harness.api.fetchPopularCalls, greaterThanOrEqualTo(1));
    expect(harness.settings.homeFeedSource, HomeFeedSource.popular);
    // 面板仍在，工具条标签已切换为「热门作品」（面板 chip + 工具条）。
    expect(find.text('热门作品'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('feed-source-recommend')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(harness.api.fetchRecommendationsCalls, greaterThanOrEqualTo(1));
    expect(harness.settings.homeFeedSource, HomeFeedSource.recommend);

    // 切回最新作品：重新走普通作品接口，排序字段恢复可用。
    final workCallsBefore = harness.api.workCalls.length;
    await tester.tap(find.byKey(const ValueKey('feed-source-latest')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(harness.api.workCalls.length, greaterThan(workCallsBefore));
    expect(harness.settings.homeFeedSource, HomeFeedSource.latest);

    await tester.tap(find.byKey(const ValueKey('work-sort-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('最新收录 · 降序'), findsOneWidget);
    await drainImageCacheTimers(tester);
    await flushTimers(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('信息流排序面板按字段逐行展示，方向切换立即应用', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('feed-sort-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 每种排序字段只出现一行，不再同时列出「发售日期倒序 / 顺序」。
    expect(
      find.byKey(const ValueKey('work-sort-field-create_date')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('work-sort-field-release')),
      findsOneWidget,
    );
    expect(find.text('发售日期'), findsOneWidget);
    expect(find.text('发售日期倒序'), findsNothing);
    expect(find.text('发售日期顺序'), findsNothing);
    expect(find.text('最新收录 · 降序'), findsOneWidget);

    // 选择新字段：默认方向为该字段预设方向（发售日期 → 降序）。
    await tester.tap(find.byKey(const ValueKey('work-sort-field-release')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    var last = harness.api.workCalls.last;
    expect(last.order, WorkOrder.release);
    expect(last.sort, SortDirection.desc);

    // 选中行右侧的升序按钮：点击后立即以 asc 重新加载信息流。
    await tester.tap(find.byKey(const ValueKey('work-sort-direction-asc')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    last = harness.api.workCalls.last;
    expect(last.order, WorkOrder.release);
    expect(last.sort, SortDirection.asc);
    expect(harness.settings.defaultSort, SortDirection.asc);

    await tester.tap(find.byKey(const ValueKey('work-sort-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('发售日期 · 升序'), findsOneWidget);
    await drainImageCacheTimers(tester);
    await flushTimers(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页始终使用瀑布流卡片且无死布局切换按钮', (tester) async {
    await pumpHome(tester);

    expect(find.byKey(cardKey(TestData.work(0).id)), findsOneWidget);
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsNothing);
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

  testWidgets('首页浮动胶囊随毛玻璃开关与减少动态效果降级移除 BackdropFilter', (tester) async {
    AppEffects.glassEnabled = true;
    addTearDown(() => AppEffects.glassEnabled = true);

    await pumpHome(tester);
    final sortButton = find.byKey(const ValueKey('feed-sort-button'));
    final shuffleButton = find.byKey(const ValueKey('feed-shuffle'));
    expect(
      find.descendant(of: sortButton, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shuffleButton, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    harness.settings.enableGlassEffects = false;
    await tester.pump();
    expect(
      find.descendant(of: sortButton, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(
      find.descendant(of: shuffleButton, matching: find.byType(BackdropFilter)),
      findsNothing,
    );

    harness.settings.enableGlassEffects = true;
    await tester.pump();
    expect(
      find.descendant(of: sortButton, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    await tester.pumpWidget(
      harness.app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: const HomePage(),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);
    expect(
      find.descendant(of: sortButton, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    await flushTimers(tester);
  });
}
