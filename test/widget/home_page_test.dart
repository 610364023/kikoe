import 'package:flutter/material.dart'
    show BorderRadius, BoxDecoration, Container, Theme, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/theme/app_theme.dart';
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
    expect(find.text('搜索 RJ号 / 关键词 / 标签 / 声优'), findsOneWidget);
    // 第十五轮：热门 / 推荐信息流已移除，底部胶囊切换控件不再存在。
    expect(find.text('热门'), findsNothing);
    expect(find.text('推荐'), findsNothing);
    expect(find.text('最新'), findsNothing);
    expect(find.byKey(const ValueKey('home-tab-latest')), findsNothing);
    expect(find.byKey(const ValueKey('home-tab-popular')), findsNothing);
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

  testWidgets('首页信息流默认「最新收录」，并加载热门 / 推荐区块', (tester) async {
    await pumpHome(tester);
    expect(harness.api.workCalls, isNotEmpty);
    expect(
      harness.api.workCalls.every((call) => call.order == WorkOrder.createDate),
      isTrue,
      reason: '首页信息流默认与 asmr.one 一致，使用「最新收录」排序',
    );
    // asmr.one 首页默认显示热门 / 推荐区块（开关默认开启）。
    expect(harness.api.fetchPopularCalls, greaterThanOrEqualTo(1));
    expect(harness.api.fetchRecommendationsCalls, greaterThanOrEqualTo(1));
    expect(find.text('热门作品'), findsOneWidget);
    // 假数据下热门与推荐前 3 条相同，按 asmr.one 规则隐藏重复的推荐区块。
    expect(find.text('推荐作品'), findsNothing);
    expect(find.byKey(cardKey(TestData.work(0).id)), findsOneWidget);
    await drainImageCacheTimers(tester);
  });

  testWidgets('关闭个性化推荐后首页不再拉取热门 / 推荐', (tester) async {
    harness.settings.showPopularAtHome = false;
    harness.settings.showRecommendAtHome = false;
    await tester.pump(const Duration(milliseconds: 400));
    await pumpHome(tester);
    expect(harness.api.fetchPopularCalls, 0);
    expect(harness.api.fetchRecommendationsCalls, 0);
    expect(find.text('热门作品'), findsNothing);
    expect(find.text('推荐作品'), findsNothing);
    await drainImageCacheTimers(tester);
  });

  testWidgets('首页工具条可切换「仅字幕」并重建信息流', (tester) async {
    await pumpHome(tester);
    final callsBefore = harness.api.workCalls.length;
    await tester.tap(find.byKey(const ValueKey('feed-subtitle-chip')));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(harness.api.workCalls.length, greaterThan(callsBefore));
    expect(
      harness.api.workCalls.last.subtitleOnly,
      isTrue,
      reason: '「仅字幕」应作为 subtitle=1 传给作品列表接口',
    );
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
