import 'package:flutter/material.dart'
    show Icons, ListTile, SwitchListTile, TextField, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/ui/search/search_page.dart';

import '../helpers/fake_search_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;
  late FakeSearchState search;
  late FakeTagCatalog catalog;

  setUp(() async {
    harness = await TestHarness.create(
      searchBuilder: (api, historyLimit) =>
          search = FakeSearchState(api: api, allWorks: TestData.works()),
      tagCatalogBuilder: (api) => catalog = FakeTagCatalog(api: api),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpSearch(WidgetTester tester, {String? initialKeyword}) async {
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(
      harness.app(SearchPage(initialKeyword: initialKeyword)),
    );
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
  }

  Future<void> submitSearch(WidgetTester tester, String keyword) async {
    await tester.enterText(find.byType(TextField), keyword);
    await tester.pump();
    await tester.tap(find.byTooltip('搜索'));
    await pumpFrames(tester, count: 8);
  }

  testWidgets('搜索页初始浏览态：搜索框 / 热门标签', (tester) async {
    await pumpSearch(tester);

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('RJ号 / 关键词 / 标签 / 声优'), findsOneWidget);
    expect(find.text('热门标签'), findsOneWidget);
    expect(find.text('ASMR'), findsOneWidget);
    expect(find.text('掏耳'), findsOneWidget);
    expect(find.byTooltip('筛选'), findsOneWidget);
  });

  testWidgets('空目录且无历史时显示引导文案', (tester) async {
    catalog.seed(suggestions: const [], ready: false);
    await pumpSearch(tester);

    expect(find.text('输入关键词、RJ 号或标签开始搜索'), findsOneWidget);
    expect(find.text('热门标签'), findsNothing);
  });

  testWidgets('输入关键词显示 TagCatalog 联想浮层并可点击填充 DSL', (tester) async {
    await pumpSearch(tester);

    await tester.enterText(find.byType(TextField), '耳');
    await tester.pump();
    await pumpFrames(tester, count: 4);

    // 浮层内容：标签 / 社团 / 声优。
    expect(find.text('掏耳'), findsWidgets);
    expect(find.text('耳元工作室'), findsOneWidget);
    expect(find.text('标签'), findsWidgets);
    expect(find.text('社团'), findsWidgets);

    await tester.tap(find.widgetWithText(ListTile, '掏耳').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, r'$tag:耳かき$');
    expect(search.lastQuery?.keyword, r'$tag:耳かき$');
  });

  testWidgets('提交关键词后展示结果统计 / 卡片与布局切换', (tester) async {
    final work = TestData.work(0);
    await pumpSearch(tester);
    await submitSearch(tester, work.title);

    expect(find.textContaining('个结果'), findsOneWidget);
    expect(find.byKey(ValueKey('work-card-${work.id}')), findsWidgets);
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsOneWidget);

    // 切换为列表布局。
    final listIcon = find.descendant(
      of: find.byKey(const ValueKey('work-layout-toggle')),
      matching: find.byIcon(Icons.view_agenda_outlined),
    );
    await tester.tap(listIcon);
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await flushTimers(tester);

    expect(harness.settings.workLayout, WorkLayout.list);
    expect(find.byKey(ValueKey('work-row-${work.id}')), findsWidgets);
  });

  testWidgets('无结果时显示空状态与提示', (tester) async {
    await pumpSearch(tester);
    await submitSearch(tester, '不存在的关键词zzz');

    expect(find.text('没有找到相关作品'), findsOneWidget);
    expect(find.text('换个关键词或编号试试'), findsOneWidget);
  });

  testWidgets('筛选面板可设置仅字幕并应用查询', (tester) async {
    await pumpSearch(tester);
    await submitSearch(tester, TestData.work(0).title);

    await tester.tap(find.byTooltip('筛选'));
    await pumpFrames(tester, count: 8);

    expect(find.text('排序字段'), findsOneWidget);
    expect(find.text('排序方向'), findsOneWidget);
    expect(find.text('仅字幕'), findsOneWidget);
    expect(find.text('隐藏 R18'), findsOneWidget);

    await tester.tap(find.widgetWithText(SwitchListTile, '仅字幕'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('应用'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('应用'));
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);

    expect(search.lastQuery?.subtitleOnly, isTrue);
  });

  testWidgets('搜索历史 chip 可复搜，支持确认清空', (tester) async {
    final work = TestData.work(0);
    await pumpSearch(tester);
    await submitSearch(tester, work.title);

    // 清空输入回到浏览态，历史 chip 出现。
    await tester.tap(find.byTooltip('清除'));
    await pumpFrames(tester, count: 6);
    expect(find.text('搜索历史'), findsOneWidget);

    await tester.tap(find.text(work.title).first);
    await pumpFrames(tester, count: 8);
    expect(search.lastQuery?.keyword, work.title);

    // 再次清空输入 → 清空历史（确认对话框）。
    await tester.tap(find.byTooltip('清除'));
    await pumpFrames(tester, count: 6);
    await tester.tap(find.text('清空'));
    await pumpFrames(tester, count: 6);
    expect(find.text('清空搜索历史'), findsOneWidget);
    await tester.tap(find.text('清空').last);
    await pumpFrames(tester, count: 6);

    expect(find.text('搜索历史'), findsNothing);
    expect(search.history, isEmpty);
  });

  testWidgets('种子查询自动提交并展示结果', (tester) async {
    final work = TestData.work(0);
    await pumpSearch(tester, initialKeyword: work.title);

    expect(search.searchCalls, greaterThan(0));
    expect(find.textContaining('个结果'), findsOneWidget);
    expect(find.byKey(ValueKey('work-card-${work.id}')), findsWidgets);
  });

  testWidgets('筛选重置按钮恢复默认条件', (tester) async {
    await pumpSearch(tester);
    await submitSearch(tester, TestData.work(0).title);

    await tester.tap(find.byTooltip('筛选'));
    await pumpFrames(tester, count: 8);
    await tester.tap(find.widgetWithText(SwitchListTile, '仅字幕'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('应用'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('应用'));
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    expect(search.lastQuery?.subtitleOnly, isTrue);

    await tester.tap(find.byTooltip('筛选'));
    await pumpFrames(tester, count: 8);
    await tester.tap(find.text('重置'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('应用'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('应用'));
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    expect(search.lastQuery?.subtitleOnly, isFalse);
  });
}
