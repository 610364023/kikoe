import 'package:flutter/material.dart'
    show
        BackdropFilter,
        CustomScrollView,
        Icons,
        Scrollable,
        ScrollableState,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/ui/common/work_cover.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';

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

  Future<void> pumpDetail(WidgetTester tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.seedWorkDetail(work);
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);
  }

  /// 文件列表滚动视图（页内 CustomScrollView，布局在固定头部下方）。
  final Finder listScrollable = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.byType(Scrollable),
  );

  Future<void> scrollDown(WidgetTester tester, {double dy = -600}) async {
    await tester.drag(find.byType(CustomScrollView), Offset(0, dy));
    await tester.pump();
    await pumpFrames(tester, count: 6);
  }

  testWidgets('作品详情渲染头部信息与文件列表', (tester) async {
    await pumpDetail(tester);

    expect(find.text(TestData.work(0).title), findsWidgets);
    expect(find.textContaining('无糖可乐'), findsWidgets);
    expect(find.text('播放全部'), findsOneWidget);
    // 第六轮：「下载全部」改为纯图标按钮（tooltip 保留）。
    expect(find.byTooltip('下载全部'), findsOneWidget);

    // 文件列表在头部下方：滚动到模式切换行验证原始模式，再滚动到曲目。
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('detail-mode-original')),
      250,
      scrollable: listScrollable,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('detail-mode-original')), findsOneWidget);
    await scrollDown(tester);
    expect(find.textContaining('Track1 第1轨'), findsWidgets);
    expect(find.textContaining('.vtt'), findsWidgets);
    // 标签位于固定头部：文件列表滚动后 widget 仍常驻（折叠不销毁）。
    expect(find.text('无糖可乐'), findsOneWidget);
  });

  testWidgets('点击「播放全部」把曲目交给播放器', (tester) async {
    final work = TestData.work(0);
    await pumpDetail(tester);

    await tester.tap(find.text('播放全部'));
    await tester.pump();
    await pumpFrames(tester, count: 6);

    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks.length, 3);
    expect(harness.playback.lastWork?.id, work.id);
    expect(harness.playback.current, isNotNull);
    // 从作品直接播放 → 清空播放来源。
    expect(harness.playbackSource.playlistName, isNull);
  });

  testWidgets('收藏按钮切换收藏状态', (tester) async {
    await pumpDetail(tester);
    expect(find.byIcon(Icons.favorite_border_rounded), findsWidgets);
    await tester.tap(find.byTooltip('收藏（长按收藏到歌单）'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await flushTimers(tester);

    expect(harness.collection.isFavorite(TestData.work(0).id), isTrue);
  });

  testWidgets('第六轮头部：封面+完整标题、标签无 #/DLsite、社团+声优合并、操作区圆形图标', (tester) async {
    await pumpDetail(tester);
    final work = TestData.work(0);

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text(work.title), findsWidgets);
    expect(find.textContaining('#'), findsNothing);
    expect(find.textContaining('DLsite'), findsNothing);
    expect(find.text('无糖可乐'), findsOneWidget);
    expect(find.textContaining('恋鈴桃歌'), findsWidgets);
    // 播放全部为文字主按钮；下载/收藏为纯图标按钮。
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('下载全部'), findsNothing);
    expect(find.byTooltip('下载全部'), findsOneWidget);
    expect(find.byTooltip('收藏（长按收藏到歌单）'), findsOneWidget);
  });

  testWidgets('第六轮标题：封面与标题并列、detail-title-toggle 可点击', (tester) async {
    await pumpDetail(tester);
    final work = TestData.work(0);

    expect(find.byKey(const ValueKey('detail-title-toggle')), findsOneWidget);
    expect(find.text(work.title), findsWidgets);
    final coverSize = tester.getSize(find.byType(WorkCover).first);
    expect(coverSize.width, closeTo(124, 1));
    await tester.tap(find.byKey(const ValueKey('detail-title-toggle')));
    await tester.pump();
    expect(find.text(work.title), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('固定头部折叠：滚动后评分/标签/操作行高度收起，回滚展开', (tester) async {
    await pumpDetail(tester);
    final work = TestData.work(0);
    final collapsible = find.byKey(const ValueKey('detail-header-collapsible'));
    expect(collapsible, findsOneWidget);
    final expandedHeight = tester.getSize(collapsible).height;
    expect(expandedHeight, greaterThan(80));
    // 初始：标签与播放按钮在固定头部可见可点。
    expect(find.text('无糖可乐'), findsOneWidget);
    expect(find.text('播放全部').hitTestable(), findsOneWidget);

    // 向上滚动：先半程验证连续折叠（高度介于 0 与原高度之间），再完全折叠。
    final position = tester.state<ScrollableState>(listScrollable).position;
    position.jumpTo(30);
    await tester.pump();
    await pumpFrames(tester, count: 2);
    final midHeight = tester.getSize(collapsible).height;
    expect(midHeight, greaterThan(0));
    expect(midHeight, lessThan(expandedHeight));
    position.jumpTo(300);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    final collapsedHeight = tester.getSize(collapsible).height;
    expect(collapsedHeight, lessThan(expandedHeight * 0.2));
    // 标签仍在固定头部常驻（折叠时隐藏但不销毁）。
    expect(find.text('无糖可乐'), findsOneWidget);
    // 折叠后播放全部不可点击（IgnorePointer + 高度 0）。
    expect(find.text('播放全部').hitTestable(), findsNothing);
    // 封面与标题常驻。
    expect(find.text(work.title), findsWidgets);

    // 回滚到顶部 → 平滑展开恢复。
    position.jumpTo(0);
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(tester.getSize(collapsible).height, closeTo(expandedHeight, 2));
    expect(find.text('播放全部').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('原始模式：完整文件树（含字幕/文档），文件夹可折叠，模式/名称切换为图标胶囊', (tester) async {
    await pumpDetail(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('detail-mode-original')),
      250,
      scrollable: listScrollable,
    );
    await tester.pump();

    // 默认无专门播放列表 → 原始模式；专辑段 disabled。
    expect(find.byKey(const ValueKey('detail-mode-original')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-mode-album')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-name-toggle')), findsOneWidget);
    // 默认展开偏好目录：先折叠/展开「音频」目录，再滚动到文件行验证。
    await tester.ensureVisible(find.text('音频').first);
    await tester.pump();
    await tester.tap(find.text('音频').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.textContaining('Track1 第1轨.mp3'), findsNothing);
    await tester.tap(find.text('音频').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('detail-file-row-1707990/1001')),
      250,
      scrollable: listScrollable,
    );
    await tester.pump();
    expect(find.textContaining('Track1 第1轨.mp3'), findsWidgets);
    // 并行任务的原始列表会把同名字幕合并进音频行（灰字显示 .vtt 后缀），
    // 这里只验证字幕已随音频行展示，不再断言独立的字幕文件名行。
    expect(find.text('.vtt'), findsWidgets);
    // 未展开的「插画」目录中的图片不可见。
    expect(find.text('封面.jpg'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('插画'),
      250,
      scrollable: listScrollable,
    );
    await tester.pump();
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await tester.scrollUntilVisible(
      find.text('封面.jpg'),
      250,
      scrollable: listScrollable,
    );
    await tester.pump();
    expect(find.text('封面.jpg'), findsOneWidget);
  });

  testWidgets('原始模式长按多选：显示操作栏并可退出', (tester) async {
    await pumpDetail(tester);
    await scrollDown(tester);

    await tester.longPress(
      find.byKey(const ValueKey('detail-file-row-1707990/1001')),
    );
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(find.text('全选'), findsWidgets);
    expect(
      find.byKey(const ValueKey('detail-create-playlist')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('detail-add-to-playlist')),
      findsOneWidget,
    );
    expect(find.byTooltip('下载所选'), findsOneWidget);

    await tester.tap(find.byTooltip('退出多选'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.text('已选 1 项'), findsNothing);
  });

  testWidgets('专辑模式：有专门播放列表时默认专辑，可播放列表条目', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.seedWorkDetail(work);
    final entry = PlaylistEntry.fromPlaybackTrack(TestData.playbackTrack());
    final playlist = (await tester.runAsync(
      () => harness.playlists.createPlaylist(
        name: '我的专辑列表',
        workId: work.id,
        workTitle: work.title,
        entries: [entry],
      ),
    ))!;
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);
    await scrollDown(tester);

    expect(find.text('我的专辑列表'), findsOneWidget);
    expect(
      find.byKey(ValueKey('album-playlist-${playlist.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('album-track-${playlist.id}-0')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(ValueKey('album-track-${playlist.id}-0')));
    await tester.pump();
    expect(harness.playback.calls, contains('playQueue'));
    expect(harness.playback.queue.length, 1);

    // 切回原始模式可看到完整文件树。
    await tester.tap(find.byKey(const ValueKey('detail-mode-original')));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.textContaining('Track1 第1轨.mp3'), findsWidgets);
  });

  testWidgets('加载失败显示错误重试', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.api.failWith = Exception('boom');
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);

    expect(find.textContaining('重试'), findsWidgets);
  });
}
