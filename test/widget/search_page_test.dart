import 'package:flutter/material.dart' show TextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/state/work_list_controller.dart';
import 'package:kikoe/ui/search/search_page.dart';

import '../helpers/fake_search_state.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create(
      searchBuilder: (api, historyLimit) =>
          FakeSearchState(api: api, allWorks: TestData.works()),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpSearchPage(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const SearchPage()));
    await pumpFrames(tester, count: 8);
  }

  Future<void> submitViaUi(WidgetTester tester, String keyword) async {
    await tester.enterText(find.byType(TextField), keyword);
    await tester.pump();
    await tester.tap(find.text('搜索'));
    await tester.pump();
    await pumpFrames(tester, count: 8);
  }

  testWidgets('搜索页初始状态：搜索框与推荐内容', (tester) async {
    await pumpSearchPage(tester);

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('搜索作品、声优、标签或 RJ 号'), findsOneWidget);
    expect(find.text('发现好声音'), findsOneWidget);
    expect(find.textContaining('直接输入 RJ 编号'), findsOneWidget);
  });

  testWidgets('输入 RJ 编号显示提示，提交后展示结果与结果统计', (tester) async {
    await pumpSearchPage(tester);

    await tester.enterText(find.byType(TextField), 'RJ01707990');
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.text('RJ 号搜索'), findsOneWidget);
    expect(find.textContaining('检测到作品编号'), findsOneWidget);

    await submitViaUi(tester, 'RJ01707990');
    expect(find.textContaining('找到'), findsWidgets);
    expect(find.text(TestData.work(0).title), findsWidgets);
    expect(harness.search.history.first.keyword, 'RJ01707990');
  });

  testWidgets('输入关键词后防抖自动搜索', (tester) async {
    await pumpSearchPage(tester);

    await tester.enterText(find.byType(TextField), '雨夜咖啡馆');
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);

    expect(harness.search.keyword, '雨夜咖啡馆');
    expect(find.textContaining('找到'), findsWidgets);
  });

  testWidgets('没有结果时显示空状态', (tester) async {
    await pumpSearchPage(tester);
    await submitViaUi(tester, '不存在的关键词zzz');

    expect(find.text('没有找到相关作品'), findsOneWidget);
  });

  testWidgets('筛选栏可切换仅字幕 / 隐藏 R18', (tester) async {
    await pumpSearchPage(tester);
    await submitViaUi(tester, '雨夜咖啡馆');

    expect(find.text('仅字幕'), findsOneWidget);
    expect(find.text('隐藏 R18'), findsOneWidget);
    await tester.tap(find.text('仅字幕'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(harness.search.query.subtitleOnly, isTrue);

    await tester.tap(find.text('隐藏 R18'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(harness.search.query.hideNsfw, isTrue);
  });

  testWidgets('搜索历史可点击复搜', (tester) async {
    await pumpSearchPage(tester);
    await submitViaUi(tester, '耳かき');
    // 清空输入 → 回到发现页，历史 chip 可见。
    await tester.tap(find.byTooltip('清除'));
    await tester.pump();
    await pumpFrames(tester, count: 8);

    expect(find.text('耳かき'), findsWidgets);
    await tester.tap(find.text('耳かき').first);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(harness.search.keyword, '耳かき');
    expect(find.textContaining('找到'), findsWidgets);
  });

  testWidgets('种子查询（CategoryListPage 复用 SearchPage 的场景）', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(const SearchPage(
        initialKeyword: '雨夜咖啡馆',
        initialQuery: WorkQuery(keyword: '雨夜咖啡馆'),
      )),
    );
    await pumpFrames(tester, count: 12);

    expect(harness.search.keyword, '雨夜咖啡馆');
    expect(find.textContaining('找到'), findsWidgets);
  });
}
