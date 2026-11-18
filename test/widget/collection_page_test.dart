// 资料库：收藏 = 账号「我的评价」（卡片流），播放列表 = 账号播放列表 + 本地歌单。
import 'package:flutter/material.dart'
    show
        AppBar,
        BackdropFilter,
        BoxDecoration,
        BoxShadow,
        DecoratedBox,
        TextField,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/data/models/server_playlist.dart';
import 'package:kikoe/ui/common/work_card.dart';
import 'package:kikoe/ui/library/collection_page.dart';
import 'package:kikoe/ui/library/server_playlist_detail_page.dart';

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

  RemoteReview review(int index, {String? progress}) => RemoteReview(
    work: TestData.work(index),
    progress: progress,
  );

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
      tester.getRect(find.byKey(const ValueKey('review-login-required'))).bottom,
      lessThan(floatingRect.top),
    );

    await tester.tap(find.byKey(const ValueKey('library-tab-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await pumpFrames(tester, count: 6);
    // 播放列表 Tab 只包含本地文件顺序表；账号歌单在收藏页「歌单」标签。
    expect(find.text('本地播放列表'), findsOneWidget);
    expect(find.text('账号歌单'), findsNothing);
    expect(find.byKey(const ValueKey('local-playlist-empty')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-tab-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-favorites-view-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-favorites-view-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-tab-2')));
    await pumpFrames(tester, count: 6);
    expect(find.text('暂无播放记录'), findsOneWidget);
  });

  testWidgets('收藏页以卡片流展示账号「我的评价」并支持进度范围筛选', (tester) async {
    await login(tester);
    harness.api.myReviews = [review(0), review(1)];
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
    await settleRealAsync(tester, ms: 40);
    expect(
      harness.api.fetchMyReviewsCallsDetailed.last.filter,
      'listening',
    );
    await finish(tester);
  });

  testWidgets('账号播放列表：展示、新建，并可进入卡片流详情', (tester) async {
    await login(tester);
    harness.api.serverPlaylists = [
      const ServerPlaylist(id: 'pl-1', name: '我的收藏列表', worksCount: 2),
    ];
    harness.api.playlistWorks = {
      'pl-1': [TestData.work(0), TestData.work(1)],
    };
    await pumpLibrary(tester);
    await tester.tap(find.byKey(const ValueKey('library-favorites-view-1')));
    await tester.pump();
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);

    expect(
      find.byKey(const ValueKey('server-playlist-pl-1')),
      findsOneWidget,
    );
    expect(find.text('我的收藏列表'), findsOneWidget);
    expect(find.textContaining('2 个作品'), findsOneWidget);

    // 新建账号播放列表（服务端）。
    await tester.tap(
      find.byKey(const ValueKey('library-server-playlist-create')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '新建的账号列表');
    await tester.tap(find.text('创建'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await pumpFrames(tester, count: 8);
    expect(harness.api.createdPlaylists.last.name, '新建的账号列表');
    await flushTimers(tester);

    // 进入详情：作品以卡片流展示。
    await tester.tap(find.text('我的收藏列表'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);
    expect(find.byType(ServerPlaylistDetailPage), findsOneWidget);
    expect(find.byType(WorkCard), findsNWidgets(2));
  });

  testWidgets('本地歌单仍保留：展示并进入详情播放', (tester) async {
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
}
