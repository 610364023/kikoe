import 'package:flutter/material.dart'
    show
        AnimatedContainer,
        BorderRadius,
        BoxDecoration,
        Builder,
        Divider,
        FocusManager,
        ListTile,
        MediaQuery,
        Scrollable,
        Size,
        TextField,
        TextInputAction,
        TextScaler,
        ValueKey;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/ui/home/home_page.dart';

import '../helpers/fake_search_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;
  late FakeSearchState search;

  setUp(() async {
    harness = await TestHarness.create(
      searchBuilder: (api, historyLimit) => search = FakeSearchState(
        api: api,
        allWorks: TestData.works(),
        initialHistory: const [r'$tag:耳かき$', '旧关键词'],
      ),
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

  Future<void> focusSearch(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('home-search-field')));
    await tester.pump();
    await pumpFrames(tester, count: 4);
  }

  String inputText(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const ValueKey('home-search-field')))
      .controller!
      .text;

  Finder panelFinder() => find.byKey(const ValueKey('home-search-panel'));

  /// 高级搜索面板自己的滚动容器（首页搜索框内部的横向 Scrollable 在台下，
  /// 不能再用 `find.byType(Scrollable).first` 猜测顺序）。
  Finder advancedScrollable() => find.descendant(
    of: find.byKey(const ValueKey('advanced-search-list')),
    matching: find.byType(Scrollable),
  );

  /// 排序面板自己的滚动容器。
  Finder sortPanelScrollable() => find.descendant(
    of: find.byKey(const ValueKey('work-sort-list')),
    matching: find.byType(Scrollable),
  );

  BorderRadius barRadius(WidgetTester tester) {
    final container = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('home-search-bar')),
    );
    return (container.decoration! as BoxDecoration).borderRadius!
        as BorderRadius;
  }

  Future<void> unfocus(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await pumpFrames(tester, count: 2);
  }

  Future<void> dismissHistory(WidgetTester tester, String keyword) async {
    await tester.drag(
      find.byKey(ValueKey('home-history-$keyword')),
      const Offset(-400, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('聚焦展开预选词面板：紧凑行/分割线/左侧清除 X/筛选与高级搜索', (tester) async {
    await pumpHome(tester);

    // 未进入搜索态：左侧是搜索图标，没有提交按钮/清除按钮。
    expect(find.byKey(const ValueKey('home-search-leading')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-clear')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-submit')), findsNothing);

    await focusSearch(tester);

    // 面板内容：历史行（无标题、无删除 X），点按 key 保留。
    expect(find.text('搜索历史'), findsNothing);
    expect(find.text('热门标签'), findsNothing);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);
    expect(
      find.byKey(const ValueKey(r'home-history-$tag:耳かき$')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('home-history-delete-旧关键词')),
      findsNothing,
    );

    // 自定义紧凑行 + 行间细分割线；不再是 ListTile。
    final panel = panelFinder();
    expect(panel, findsOneWidget);
    expect(
      find.descendant(of: panel, matching: find.byType(ListTile)),
      findsNothing,
    );
    final dividerFinder = find.descendant(
      of: panel,
      matching: find.byWidgetPredicate(
        (widget) => widget is Divider && widget.thickness == 0.6,
      ),
    );
    expect(dividerFinder, findsOneWidget);

    // 左侧图标变为清除 X，右侧提交箭头出现，筛选/高级搜索仍可见。
    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-leading')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-submit')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-filter')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-advanced')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-cancel')), findsNothing);

    // 搜索卡片为 16dp 圆角；预选框不再是小浮层，而是铺满整块信息流区域
    // （左右到屏幕边缘、底部到页面底部，与卡片之间留 8 的间距）。
    expect(barRadius(tester).bottomLeft, AppRadius.radiusLg.bottomLeft);
    final panelRect = tester.getRect(panel);
    final barRect = tester.getRect(
      find.byKey(const ValueKey('home-search-bar')),
    );
    expect((panelRect.top - barRect.bottom - 8).abs(), lessThanOrEqualTo(1.0));
    expect(panelRect.left, 0);
    expect(panelRect.right, 390);
    expect(panelRect.bottom, 844);

    // 关闭面板（左侧 X）后卡片保持不变。
    await tester.tap(find.byKey(const ValueKey('home-search-clear')));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(barRadius(tester).bottomLeft, AppRadius.radiusLg.bottomLeft);
  });

  testWidgets('失焦不自动收起；失焦后点击历史/联想仍生效', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);

    // 失焦后面板仍然保留。
    await unfocus(tester);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);

    // 失焦状态下点击历史行：仍然转 token 并提交搜索。
    await tester.tap(find.byKey(const ValueKey('home-history-旧关键词')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery?.keyword, '旧关键词');
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);

    // 清空回首页后再次失焦，点击联想也仍然生效。
    await tester.tap(find.byKey(const ValueKey('home-search-clear')));
    await pumpFrames(tester, count: 6);
    await focusSearch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsOneWidget);
    await unfocus(tester);
    await tester.tap(find.byKey(const ValueKey('home-suggest-tag:耳かき')));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsNothing);
  });

  testWidgets('左侧 X：面板展开/搜索结果时出现，点击清空并回到首页信息流', (tester) async {
    final work = TestData.work(0);
    await pumpHome(tester);

    await focusSearch(tester);
    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      work.title,
    );
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery?.keyword, work.title);
    expect(find.byKey(ValueKey('work-card-${work.id}')), findsWidgets);
    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-submit')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-search-clear')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(search.hasResults, isFalse);
    expect(inputText(tester), isEmpty);
    expect(find.byKey(const ValueKey('home-search-clear')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-leading')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-submit')), findsNothing);
    // 回到首页信息流（作品卡片；热门/推荐信息流与悬浮分段已移除）。
    expect(find.byKey(ValueKey('work-card-${work.id}')), findsWidgets);
    expect(find.byKey(const ValueKey('home-tab-latest')), findsNothing);
  });

  testWidgets('全屏预选框覆盖信息流：点击空白区域不收起', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);
    expect(panelFinder(), findsOneWidget);

    // 历史行下方的大片空白属于预选框本身，点击既不收起也不误触信息流。
    await tester.tapAt(const Offset(195, 700));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(panelFinder(), findsOneWidget);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);
  });

  testWidgets('系统返回：先收起全屏预选框，不退出页面', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);
    expect(panelFinder(), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(panelFinder(), findsNothing);
    expect(find.byKey(const ValueKey('home-search-leading')), findsOneWidget);
  });

  testWidgets('无搜索历史时聚焦：全屏预选框显示空态', (tester) async {
    await search.clearHistory();
    await pumpHome(tester);
    await focusSearch(tester);

    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);
    expect(panelFinder(), findsOneWidget);
    expect(find.text('输入关键词开始搜索'), findsOneWidget);
    expect(find.text('支持 RJ号 · 关键词 · 标签 · 声优'), findsOneWidget);
    expect(barRadius(tester).bottomLeft, AppRadius.radiusLg.bottomLeft);
  });

  testWidgets('历史行左滑 Dismissible 删除', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);

    await dismissHistory(tester, '旧关键词');
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsNothing);
    expect(search.history.any((e) => e.keyword == '旧关键词'), isFalse);
    // 其余历史行仍在。
    expect(
      find.byKey(const ValueKey(r'home-history-$tag:耳かき$')),
      findsOneWidget,
    );
  });

  testWidgets('输入联想时下方同时展示「搜索历史」区域，历史行可点击', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);

    // 联想结果仍在。
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-suggest-circle:耳元工作室')),
      findsOneWidget,
    );

    // 第十九轮：联想态下联想结果下方始终展示搜索历史区域。
    expect(find.byKey(const ValueKey('home-history-header')), findsOneWidget);
    expect(find.text('搜索历史'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);
    expect(
      find.byKey(const ValueKey(r'home-history-$tag:耳かき$')),
      findsOneWidget,
    );
    // 历史区位于联想结果下方。
    expect(
      tester.getRect(find.byKey(const ValueKey('home-history-header'))).top,
      greaterThanOrEqualTo(
        tester
            .getRect(find.byKey(const ValueKey('home-suggest-circle:耳元工作室')))
            .bottom,
      ),
    );

    // 历史行点击行为保持：回填关键词并提交搜索。
    await tester.tap(find.byKey(const ValueKey('home-history-旧关键词')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery?.keyword, '旧关键词');
    expect(panelFinder(), findsNothing);
  });

  testWidgets('联想态可左滑删除历史行；历史清空后隐藏历史区', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.text('搜索历史'), findsOneWidget);

    await dismissHistory(tester, '旧关键词');
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsNothing);
    expect(search.history.any((e) => e.keyword == '旧关键词'), isFalse);
    expect(find.text('搜索历史'), findsOneWidget, reason: '还剩一条历史');
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsOneWidget);

    await dismissHistory(tester, r'$tag:耳かき$');
    expect(find.text('搜索历史'), findsNothing);
    expect(find.byKey(const ValueKey('home-history-header')), findsNothing);
    expect(search.history, isEmpty);
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsOneWidget);
  });

  testWidgets('无搜索历史时联想态不出现历史区', (tester) async {
    await search.clearHistory();
    await pumpHome(tester);
    await focusSearch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);

    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsOneWidget);
    expect(find.text('搜索历史'), findsNothing);
    expect(find.byKey(const ValueKey('home-history-header')), findsNothing);
  });

  testWidgets('联想为空但有历史时仍展示历史区', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '旧',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);

    // 「旧」匹配不到任何标签 / 社团 / 声优联想，但历史仍需展示。
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsNothing);
    expect(find.text('没有匹配的标签 / 社团 / 声优，可直接回车搜索'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-history-header')), findsOneWidget);
    expect(find.text('搜索历史'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);
  });

  testWidgets('输入联想 → 选中标签 token；提交为 DSL；左侧 X 回首页', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsOneWidget);
    // 联想项展示用户语言（中文），不是日语原文「耳かき」。
    expect(find.text('掏耳'), findsOneWidget);
    expect(find.text('耳かき'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('home-suggest-tag:耳かき')));
    await tester.pump();
    await pumpFrames(tester, count: 4);

    // token chip 使用友好名，输入框清空；选中联想后显式收起面板。
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsOneWidget);
    expect(find.text('掏耳'), findsOneWidget);
    expect(inputText(tester), isEmpty);
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery?.keyword, r'$tag:耳かき$');
    // 结果头部也展示用户语言。
    expect(find.text('「掏耳」'), findsOneWidget);

    // 左侧 X 清空并回到信息流。
    await tester.tap(find.byKey(const ValueKey('home-search-clear')));
    await pumpFrames(tester, count: 8);
    expect(find.byKey(const ValueKey('home-search-clear')), findsNothing);
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsNothing);
    expect(inputText(tester), isEmpty);
    // 热门/推荐信息流与底部悬浮分段已移除，回到首页只看到最新流卡片。
    expect(find.text('最新'), findsNothing);
    expect(find.text('热门'), findsNothing);
    expect(find.byKey(const ValueKey('work-card-1707990')), findsWidgets);
  });

  testWidgets('内嵌标签可点击删除，历史 DSL 点击转标签并搜索', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    // 点击含 DSL 的搜索历史 → 转成内嵌 token 并提交搜索。
    // 历史行与 token 均展示用户语言（中文「掏耳」而非日语「耳かき」）。
    expect(find.text('「掏耳」'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey(r'home-history-$tag:耳かき$')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsOneWidget);
    expect(find.text('掏耳'), findsOneWidget);
    expect(search.lastQuery?.keyword, r'$tag:耳かき$');
    expect(find.byKey(const ValueKey('home-search-clear')), findsOneWidget);

    // 点击标签上的 × 删除 token，回到未搜索状态。
    await tester.tap(find.byTooltip('删除标签'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-clear')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-leading')), findsOneWidget);
  });

  testWidgets('输入联想 → 添加内嵌标签 → backspace 删除最后一个标签', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await tester.tap(find.byKey(const ValueKey('home-suggest-tag:耳かき')));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsOneWidget);

    // 输入框获得焦点时，backspace 删除最后一个内嵌标签（best-effort）。
    await focusSearch(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsNothing);
  });

  testWidgets('选中标签后：输入行保持单行，标签收在卡片底部独立行', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await tester.tap(find.byKey(const ValueKey('home-suggest-tag:耳かき')));
    await tester.pump();
    await pumpFrames(tester, count: 4);

    final barRect = tester.getRect(
      find.byKey(const ValueKey('home-search-bar')),
    );
    final fieldRect = tester.getRect(
      find.byKey(const ValueKey('home-search-field')),
    );
    final chipRect = tester.getRect(
      find.byKey(const ValueKey('home-token-tag:耳かき')),
    );
    // 卡片高度 = 输入行 50 + 细分隔线 + 标签行 44，不再被标签撑成多行。
    expect(barRect.height, lessThan(105));
    // 标签在输入框下方的独立行内，不再和输入框/提示语抢同一行。
    expect(chipRect.top, greaterThanOrEqualTo(fieldRect.bottom));
    expect(chipRect.left, greaterThan(barRect.left));
    expect(chipRect.right, lessThan(barRect.right));
  });

  testWidgets('搜索筛选面板可打开并取消', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.tap(find.byKey(const ValueKey('home-search-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('筛选'), findsWidgets);
    expect(find.text('仅中文字幕'), findsOneWidget);
    expect(find.text('隐藏 NSFW（R18）内容'), findsOneWidget);
    expect(find.text('应用'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('仅中文字幕'), findsNothing);
  });

  testWidgets('筛选面板支持随机排序：字段 + 方向选择后随搜索生效', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    // 先发起一次搜索，应用筛选时才会重新提交查询。
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '雨',
    );
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery, isNotNull);

    await tester.tap(find.byKey(const ValueKey('home-search-filter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('筛选'), findsWidgets);
    // 排序展示为「字段 · 方向」。
    expect(find.text('最新收录 · 降序'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('filter-sort')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 排序面板每字段一行；随机排序不提供方向切换。
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('work-sort-field-random')),
      100,
      scrollable: sortPanelScrollable(),
    );
    await tester.tap(find.byKey(const ValueKey('work-sort-field-random')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('work-sort-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('随机排序'), findsWidgets);

    await tester.tap(find.text('应用'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery?.order, WorkOrder.random);
    expect(search.lastQuery?.sort, SortDirection.desc);
  });

  testWidgets('高级搜索面板可打开、选择排序并取消', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.tap(find.byKey(const ValueKey('home-search-advanced')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('高级搜索'), findsWidgets);
    expect(find.text('应用并搜索'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    // 首屏预选框展开时首页信息流仍在台下，工具条同样展示默认排序文案。
    expect(find.text('最新收录 · 降序'), findsWidgets);

    // 高级搜索共用「字段 + 方向」排序面板：切换为升序后展示组合文案。
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('advanced-sort')),
      100,
      scrollable: advancedScrollable(),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('advanced-sort')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('work-sort-field-create_date')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('work-sort-field-create_date')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('work-sort-direction-asc')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('work-sort-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('最新收录 · 升序'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('评分下限'),
      150,
      scrollable: advancedScrollable(),
    );
    expect(find.text('评分下限'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('语言'),
      200,
      scrollable: advancedScrollable(),
    );
    expect(find.text('语言'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('高级搜索'), findsNothing);
  });

  testWidgets('高级搜索的评分 / 年龄 / 语言筛选会拼接为 DSL 并提交', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '雨',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('home-search-advanced')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    Future<void> tapChip(String title, String value) async {
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('advanced-filter-$title-$value')),
        200,
        scrollable: advancedScrollable(),
      );
      await tester.tap(find.byKey(ValueKey('advanced-filter-$title-$value')));
      await tester.pump();
    }

    await tapChip('评分下限', '4.7');
    await tapChip('年龄分级', 'general');
    await tapChip('语言', 'JPN');
    // 「应用并搜索」在固定底栏，不随列表滚动。
    await tester.tap(find.text('应用并搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);

    final keyword = search.lastQuery?.keyword ?? '';
    expect(keyword, contains(r'$rate:4.7$'));
    expect(keyword, contains(r'$age:general$'));
    expect(keyword, contains(r'$lang:JPN$'));
    expect(keyword, contains('雨'));
  });

  testWidgets('1.8x 字体缩放下搜索框、词条行与联想行不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(
      harness.app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: const HomePage(),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
    expect(tester.takeException(), isNull);

    await focusSearch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('home-suggest-tag:耳かき')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-suggest-circle:耳元工作室')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('home-suggest-tag:耳かき')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳机',
    );
    await pumpFrames(tester, count: 4);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('home-token-tag:耳かき')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('home-token-tag:耳かき'))).height,
      greaterThanOrEqualTo(32),
    );
  });

  testWidgets('同名标签与声优并存时联想行与已选词条不发生 ValueKey 冲突', (tester) async {
    (harness.tagCatalog as FakeTagCatalog).seed(
      suggestions: const [
        TagSuggestion(name: '同名词条', type: TagSuggestionType.tag, count: 12),
        TagSuggestion(name: '同名词条', type: TagSuggestionType.va, count: 8),
      ],
    );

    await pumpHome(tester);
    await focusSearch(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '同名',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('home-suggest-tag:同名词条')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-suggest-va:同名词条')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-suggest-tag:同名词条')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '同名',
    );
    await pumpFrames(tester, count: 4);

    await tester.tap(find.byKey(const ValueKey('home-suggest-va:同名词条')));
    await pumpFrames(tester, count: 4);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('home-token-tag:同名词条')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-token-va:同名词条')), findsOneWidget);
  });
}
