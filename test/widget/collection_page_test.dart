import 'package:flutter/material.dart'
    show
        AppBar,
        BackdropFilter,
        BoxDecoration,
        BoxShadow,
        DecoratedBox,
        EdgeInsets,
        Scrollable,
        ScrollableState,
        TextField,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/ui/library/collection_page.dart';
import 'package:kikoe/ui/library/library_work_grid.dart';

import '../helpers/settle.dart';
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

  testWidgets('资料库三个 Tab 的空状态', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text('资料库'), findsWidgets);
    expect(find.byTooltip('下载管理'), findsWidgets);
    expect(find.byKey(const ValueKey('work-layout-toggle')), findsNothing);
    // 第六轮：TabBar 改为 PillSegmented（key library-tab-0/1/2）。
    expect(find.byKey(const ValueKey('library-tab-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-tab-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-tab-2')), findsOneWidget);
    // 第十九轮：切换控件移出 AppBar，改为底部浮动常驻胶囊。
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const ValueKey('library-tab-0')),
      ),
      findsNothing,
    );
    final floatingFinder = find.byKey(const ValueKey('library-tab-floating'));
    expect(floatingFinder, findsOneWidget);
    // 底部浮动切换不再有阴影：任何祖先 DecoratedBox 都不应带 BoxShadow。
    for (final element
        in find
            .ancestor(of: floatingFinder, matching: find.byType(DecoratedBox))
            .evaluate()) {
      final decoration = (element.widget as DecoratedBox).decoration;
      if (decoration is BoxDecoration) {
        expect(decoration.boxShadow ?? const <BoxShadow>[], isEmpty);
      }
    }
    final floatingRect = tester.getRect(floatingFinder);
    // 浮动胶囊为半透明玻璃：始终模糊（BackdropFilter），着色不透明度 < 0.7。
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('library-tab-floating')),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(of: floatingFinder, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    final decorated = tester.widget<DecoratedBox>(floatingFinder);
    final floatingColor = (decorated.decoration as BoxDecoration).color;
    expect(floatingColor, isNotNull);
    expect(floatingColor!.a, lessThan(0.7));
    expect(floatingRect.bottom, greaterThan(844 - 80));
    expect(floatingRect.bottom, lessThanOrEqualTo(844));
    expect(floatingRect.center.dx, closeTo(390 / 2, 1));
    expect(find.text('全部收藏'), findsWidgets);
    expect(find.text('还没有收藏'), findsOneWidget);
    // 空态不被底部浮动胶囊遮挡。
    expect(
      tester.getRect(find.text('还没有收藏')).bottom,
      lessThan(floatingRect.top),
    );

    await tester.tap(find.byKey(const ValueKey('library-tab-1')));
    await pumpFrames(tester, count: 6);
    // 第六轮：播放列表 Tab 改为专门播放列表管理。
    expect(find.text('还没有播放列表'), findsOneWidget);
    expect(find.text('把多个作品里的文件收集成列表，可跨作品组合、随时调整顺序'), findsOneWidget);
    expect(find.byKey(const ValueKey('playlist-create')), findsOneWidget);
    // 播放列表空态同样在浮动胶囊之上。
    expect(
      tester.getRect(find.text('还没有播放列表')).bottom,
      lessThan(tester.getRect(floatingFinder).top),
    );

    await tester.tap(find.byKey(const ValueKey('library-tab-2')));
    await pumpFrames(tester, count: 6);
    expect(find.text('暂无播放记录'), findsOneWidget);
    expect(
      tester.getRect(find.text('暂无播放记录')).bottom,
      lessThan(tester.getRect(floatingFinder).top),
    );
  });

  testWidgets('底部浮动切换：内容滚动后仍常驻，三个 Tab 可切换', (tester) async {
    await setPhoneSurface(tester);
    // 12 个收藏让收藏网格可滚动。
    await tester.runAsync(() async {
      for (var i = 0; i < 12; i++) {
        await harness.collection.toggleFavorite(TestData.work(i));
      }
    });
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);
    await flushTimers(tester);

    final floatingFinder = find.byKey(const ValueKey('library-tab-floating'));
    expect(floatingFinder, findsOneWidget);
    final gridFinder = find.byType(LibraryWorkGrid);
    // 网格底部留白小于胶囊高度：滚动到底时最后一行会部分位于半透明胶囊之后，
    // 形成「浮在内容上」的效果（而非底部固定条）。
    final grid = tester.widget<LibraryWorkGrid>(gridFinder);
    expect((grid.padding as EdgeInsets).bottom, greaterThanOrEqualTo(24));
    expect((grid.padding as EdgeInsets).bottom, lessThan(46));

    final beforeTop = tester.getRect(floatingFinder).top;
    final beforeBottom = tester.getRect(floatingFinder).bottom;
    final scrollableFinder = find.descendant(
      of: gridFinder,
      matching: find.byType(Scrollable),
    );
    expect(scrollableFinder, findsOneWidget);

    await tester.drag(scrollableFinder, const Offset(0, -500));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    final position = tester.state<ScrollableState>(scrollableFinder).position;
    expect(position.pixels, greaterThan(0), reason: '网格应已滚动');

    // 滚动后浮动胶囊仍可见且位置不变（不随内容滚动）。
    expect(floatingFinder, findsOneWidget);
    expect(
      (tester.getRect(floatingFinder).top - beforeTop).abs(),
      lessThan(0.1),
    );
    expect(
      (tester.getRect(floatingFinder).bottom - beforeBottom).abs(),
      lessThan(0.1),
    );

    // 滚动后三个 Tab 仍可通过浮动胶囊切换。
    await tester.tap(find.byKey(const ValueKey('library-tab-1')));
    await pumpFrames(tester, count: 6);
    expect(find.text('还没有播放列表'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-tab-2')));
    await pumpFrames(tester, count: 6);
    expect(find.text('暂无播放记录'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-tab-0')));
    await pumpFrames(tester, count: 6);
    expect(find.byType(LibraryWorkGrid), findsOneWidget);
    await flushTimers(tester);
  });

  testWidgets('收藏的作品显示在收藏网格', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    await harness.collection.toggleFavorite(work);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text(work.title), findsWidgets);
    expect(find.text('还没有收藏'), findsNothing);
    await flushTimers(tester);
  });

  testWidgets('播放历史显示最近播放与进度', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    await harness.collection.recordHistory(
      TestData.historyEntry(forWork: work),
    );
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);
    // 让 CollectionState 的 300ms 合并写入定时器落地。
    await flushTimers(tester);

    await tester.tap(find.byKey(const ValueKey('library-tab-2')));
    await pumpFrames(tester, count: 6);
    expect(find.textContaining('最近播放 · 1 条'), findsWidgets);
    expect(find.text(work.title), findsWidgets);
  });

  testWidgets('新建收藏夹并切换为当前收藏夹', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    // 第四轮：点「收藏」Tab 顶部标题（默认「全部收藏」）打开收藏夹菜单。
    await tester.tap(find.text('全部收藏').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('新建收藏夹').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '我的测试收藏夹');
    await tester.tap(find.text('创建'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await flushTimers(tester);

    expect(find.text('我的测试收藏夹'), findsWidgets);
    expect(harness.collection.playlists.length, 1);
    expect(find.text('收藏夹还是空的'), findsOneWidget);
  });

  testWidgets('播放列表 Tab 展示专门播放列表并可进入详情播放', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    final track = TestData.playbackTrack();
    final playlist = (await tester.runAsync(
      () => harness.playlists.createPlaylist(
        name: '我的测试列表',
        workId: work.id,
        workTitle: work.title,
        entries: [PlaylistEntry.fromPlaybackTrack(track)],
      ),
    ))!;
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    await tester.tap(find.byKey(const ValueKey('library-tab-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    expect(
      find.byKey(ValueKey('playlist-card-${playlist.id}')),
      findsOneWidget,
    );
    expect(find.text('我的测试列表'), findsWidgets);
    expect(find.textContaining('1 条 · '), findsOneWidget);

    await tester.tap(find.text('我的测试列表').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.byKey(const ValueKey('playlist-entry-0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('playlist-play-all')));
    await tester.pump();
    expect(harness.playback.calls, contains('playQueue'));
    expect(harness.playback.queue.length, 1);
  });
}
