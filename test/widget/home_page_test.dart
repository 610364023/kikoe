import 'package:flutter/material.dart' show CustomScrollView;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/home/home_page.dart';
import 'package:kikoe/ui/search/search_page.dart';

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

  testWidgets('首页渲染品牌顶栏、账号状态胶囊与四条作品流', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const HomePage()));
    await pumpFrames(tester, count: 10);

    expect(find.text('Kikoe'), findsOneWidget);
    expect(find.text('Kikoeru / ASMR One'), findsOneWidget);
    expect(find.text('匿名浏览'), findsOneWidget);

    expect(find.text('最新发布'), findsOneWidget);
    expect(find.text('热门作品'), findsOneWidget);
    // 下方两条轨道需要滚动后才进入视口。
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('高评分'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('有中文字幕'), findsOneWidget);
    // 作品卡片使用了 fake 数据中的标题。
    expect(find.text(TestData.works().first.title), findsWidgets);
  });

  testWidgets('首页隐藏 NSFW 设置对作品流生效', (tester) async {
    harness.settings.hideNsfwInHome = true;
    await tester.pumpWidget(harness.app(const HomePage()));
    await pumpFrames(tester, count: 10);

    final nsfwTitle = TestData.work(1, nsfw: true).title;
    expect(find.text(nsfwTitle), findsNothing);
    expect(find.text(TestData.work(0).title), findsWidgets);
    await flushTimers(tester);
  });

  testWidgets('点击搜索入口进入搜索页', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const HomePage()));
    await pumpFrames(tester, count: 6);

    await tester.tap(find.byTooltip('搜索'));
    await tester.pump();
    await pumpFrames(tester, count: 8);

    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.text('搜索作品、声优、标签或 RJ 号'), findsOneWidget);
  });
}
