// 资料库：收藏页 = 我的评价 / 五个进度 / 歌单（账号）；播放列表 = 本地文件顺序表。
import 'package:flutter/material.dart'
    show
        AppBar,
        BackdropFilter,
        BoxDecoration,
        BoxShadow,
        Builder,
        CircularProgressIndicator,
        DecoratedBox,
        MediaQuery,
        Size,
        TextField,
        TextScaler,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/theme/glass.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/data/models/server_playlist.dart';
import 'package:kikoe/ui/common/work_card.dart';
import 'package:kikoe/ui/library/collection_page.dart';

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

  RemoteReview review(int index, {String? progress}) =>
      RemoteReview(work: TestData.work(index), progress: progress);

  Future<void> pumpLibrary(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);
  }

  Future<void> login(WidgetTester tester) async {
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await drainImageCacheTimers(tester);
    await flushTimers(tester);
  }

  testWidgets('三个 Tab 的空状态与浮动切换', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text('资料库'), findsWidgets);
    expect(find.byTooltip('下载管理'), findsWidgets);
    expect(find.byKey(const ValueKey('library-tab-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-tab-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-tab-2')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const ValueKey('library-tab-0')),
      ),
      findsNothing,
    );
    final floatingFinder = find.byKey(const ValueKey('library-tab-floating'));
    expect(floatingFinder, findsOneWidget);
    for (final element
        in find
            .ancestor(of: floatingFinder, matching: find.byType(DecoratedBox))
            .evaluate()) {
      final decoration = (element.widget as DecoratedBox).decoration;
      if (decoration is BoxDecoration) {
        expect(decoration.boxShadow ?? const <BoxShadow>[], isEmpty);
      }
    }
    expect(
      find.ancestor(of: floatingFinder, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    final decorated = tester.widget<DecoratedBox>(floatingFinder);
    final floatingColor = (decorated.decoration as BoxDecoration).color;
    expect(floatingColor, isNotNull);
    expect(floatingColor!.a, lessThan(0.7));
    final floatingRect = tester.getRect(floatingFinder);
    expect(floatingRect.bottom, greaterThan(844 - 80));

    // 收藏 = 账号「我的评价」：未登录展示登录提示（不再有本地收藏夹）。
    expect(find.byKey(const ValueKey('review-login-required')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-scope-local')), findsNothing);
    expect(find.text('全部收藏'), findsNothing);
    expect(
      tester
          .getRect(find.byKey(const ValueKey('review-login-required')))
          .bottom,
      lessThan(floatingRect.top),
    );

    await tester.tap(find.byKey(const ValueKey('library-tab-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await pumpFrames(tester, count: 6);
    // 播放列表 Tab = 原来的「专门播放列表」管理（只含本地文件顺序表）。
    expect(find.text('还没有播放列表'), findsOneWidget);
    expect(find.byKey(const ValueKey('playlist-create')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-tab-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    // 收藏页范围：五个进度 + 同一行的「歌单」。
    expect(find.byKey(const ValueKey('library-scope-reviews')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('library-scope-playlists')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('library-scope-listening')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('library-tab-2')));
    await pumpFrames(tester, count: 6);
    expect(find.text('暂无播放记录'), findsOneWidget);
  });

  testWidgets('收藏页以卡片流展示账号「我的评价」并支持进度范围筛选', (tester) async {
    await login(tester);
    harness.api.myReviews = [review(0, progress: 'listening'), review(1)];
    await pumpLibrary(tester);

    expect(harness.api.fetchMyReviewsCalls, greaterThan(0));
    expect(harness.api.fetchMyReviewsCallsDetailed.first.filter, isNull);
    expect(find.byType(WorkCard), findsNWidgets(2));
    expect(find.text(TestData.work(0).title), findsWidgets);
    expect(find.byKey(const ValueKey('review-list')), findsOneWidget);
    await finish(tester);

    // 切「在听」范围：按 filter=listening 重新加载。
    final chip = find.byKey(const ValueKey('library-scope-listening'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);
    expect(harness.api.fetchMyReviewsCallsDetailed.last.filter, 'listening');

    // 长按评价卡片打开评价面板。
    await tester.longPress(find.byType(WorkCard).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('review-save')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('空态：登录后我的评价无记录时提示去详情页评分', (tester) async {
    await login(tester);
    await pumpLibrary(tester);
    expect(find.byKey(const ValueKey('review-empty')), findsOneWidget);
    expect(find.text('还没有评价过作品'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('账号歌单：收藏页「歌单」范围展示、切换与新建（沿用收藏页样式）', (tester) async {
    await login(tester);
    harness.api.serverPlaylists = [
      const ServerPlaylist(
        id: '__SYS_PLAYLIST_LIKED',
        name: '__SYS_PLAYLIST_LIKED',
        worksCount: 0,
      ),
      const ServerPlaylist(id: 'pl-1', name: '我的收藏列表', worksCount: 2),
    ];
    harness.api.playlistWorks = {
      '__SYS_PLAYLIST_LIKED': const [],
      'pl-1': [TestData.work(0), TestData.work(1)],
    };
    await pumpLibrary(tester);
    await tester.tap(find.byKey(const ValueKey('library-scope-playlists')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);

    // 系统歌单显示中文名；默认选中第一个（我喜欢的，空）。
    expect(find.text('我喜欢的'), findsOneWidget);
    expect(find.text('0 个作品'), findsOneWidget);
    expect(find.text('歌单还是空的'), findsOneWidget);
    // 空歌单不能反复触发加载（不得在「正在加载」与空态之间来回跳）。
    await pumpFrames(tester, count: 12);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('歌单还是空的'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // 数量小字贴右，并与歌单名垂直居中。
    final titleRect = tester.getRect(find.text('我喜欢的'));
    final countRect = tester.getRect(find.text('0 个作品'));
    expect((titleRect.center.dy - countRect.center.dy).abs(), lessThan(1.5));
    expect(countRect.right, greaterThan(300));

    // 下拉切到「我的收藏列表」：作品直接以卡片流展示在当前页。
    await tester.tap(find.byKey(const ValueKey('account-playlist-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('account-playlist-pl-1')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);
    expect(find.text('我的收藏列表'), findsWidgets);
    expect(find.byType(WorkCard), findsNWidgets(2));

    // 新建账号歌单（服务端）。
    await tester.tap(find.byKey(const ValueKey('account-playlist-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('account-playlist-new')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '新建的账号列表');
    await tester.tap(find.text('创建'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await pumpFrames(tester, count: 8);
    expect(harness.api.createdPlaylists.last.name, '新建的账号列表');
    await finish(tester);
  });

  testWidgets('播放列表 Tab：本地文件顺序表展示并进入详情播放', (tester) async {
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
    await pumpLibrary(tester);
    await tester.tap(find.byKey(const ValueKey('library-tab-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await pumpFrames(tester, count: 6);
    expect(find.text('账号歌单'), findsNothing);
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

  testWidgets('播放历史显示最近播放与进度', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    await harness.collection.recordHistory(
      TestData.historyEntry(forWork: work),
    );
    await tester.pumpWidget(harness.app(const CollectionPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);
    await flushTimers(tester);

    await tester.tap(find.byKey(const ValueKey('library-tab-2')));
    await pumpFrames(tester, count: 6);
    expect(find.textContaining('最近播放 · 1 条'), findsWidgets);
    expect(find.text(work.title), findsWidgets);
  });

  testWidgets('资料库浮动切换随毛玻璃开关降级且大字号下自适应留白不溢出', (tester) async {
    AppEffects.glassEnabled = true;
    addTearDown(() => AppEffects.glassEnabled = true);

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      harness.app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: const CollectionPage(),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);
    await flushTimers(tester);

    expect(tester.takeException(), isNull);
    final floatingTab = find.byKey(const ValueKey('library-tab-floating'));
    expect(floatingTab, findsOneWidget);
    expect(
      find.ancestor(of: floatingTab, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    harness.settings.enableGlassEffects = false;
    await tester.pump();
    expect(
      find.ancestor(of: floatingTab, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    await flushTimers(tester);
  });
}
