import 'package:flutter/material.dart' show TextField, TextInputAction, ValueKey;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('聚焦搜索框显示预选词：历史 / 热门标签 / 筛选 / 高级搜索', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    // 第六轮：建议面板查询为空时只显示搜索历史（无标题、无热门标签）。
    expect(find.text('搜索历史'), findsNothing);
    expect(find.text('热门标签'), findsNothing);
    expect(find.byKey(const ValueKey('home-history-旧关键词')), findsOneWidget);
    expect(
      find.byKey(const ValueKey(r'home-history-$tag:耳かき$')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('home-history-delete-旧关键词')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('home-search-filter')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-advanced')), findsOneWidget);
  });

  testWidgets('输入联想 → 选中标签 token；提交为 DSL；取消回到信息流', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '耳',
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-suggest-耳かき')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-suggest-耳かき')));
    await tester.pump();
    await pumpFrames(tester, count: 4);

    // token chip 使用友好名，输入框清空。
    expect(find.byKey(const ValueKey('home-token-耳かき')), findsOneWidget);
    expect(inputText(tester), isEmpty);

    // 选中预选词会触发 onTapOutside 失焦；重新聚焦输入框后走键盘搜索动作（右上角变为取消按钮）。
    await tester.tap(find.byKey(const ValueKey('home-search-field')));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery?.keyword, r'$tag:耳かき$');
    expect(find.byKey(const ValueKey('home-search-cancel')), findsOneWidget);

    // 取消搜索回到首页信息流。
    await tester.tap(find.byKey(const ValueKey('home-search-cancel')));
    await pumpFrames(tester, count: 8);
    expect(find.byKey(const ValueKey('home-search-cancel')), findsNothing);
    expect(find.text('最新'), findsOneWidget);
    expect(inputText(tester), isEmpty);
  });

  testWidgets('文本搜索显示结果卡片，取消后恢复信息流', (tester) async {
    final work = TestData.work(0);
    await pumpHome(tester);
    await focusSearch(tester);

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
    expect(find.byKey(const ValueKey('home-search-cancel')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-search-cancel')));
    await pumpFrames(tester, count: 8);
    expect(find.text('最新'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search-cancel')), findsNothing);
  });

  testWidgets('内嵌标签可点击删除，历史 DSL 点击转标签并搜索', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    // 点击含 DSL 的搜索历史 → 转成内嵌 token 并提交搜索。
    await tester.tap(find.byKey(const ValueKey(r'home-history-$tag:耳かき$')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(find.byKey(const ValueKey('home-token-耳かき')), findsOneWidget);
    expect(search.lastQuery?.keyword, r'$tag:耳かき$');
    expect(find.byKey(const ValueKey('home-search-cancel')), findsOneWidget);

    // 点击标签上的 × 删除 token，回到未搜索状态。
    await tester.tap(find.byTooltip('删除标签'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const ValueKey('home-token-耳かき')), findsNothing);
    expect(find.byKey(const ValueKey('home-search-cancel')), findsNothing);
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
    await tester.tap(find.byKey(const ValueKey('home-suggest-耳かき')));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-token-耳かき')), findsOneWidget);

    // 输入框获得焦点时，backspace 删除最后一个内嵌标签（best-effort）。
    await tester.tap(find.byKey(const ValueKey('home-search-field')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const ValueKey('home-token-耳かき')), findsNothing);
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

  testWidgets('高级搜索面板可打开并取消', (tester) async {
    await pumpHome(tester);
    await focusSearch(tester);

    await tester.tap(find.byKey(const ValueKey('home-search-advanced')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('高级搜索'), findsWidgets);
    expect(find.text('应用并搜索'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('高级搜索'), findsNothing);
  });
}
