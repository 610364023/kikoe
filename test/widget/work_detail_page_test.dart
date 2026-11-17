import 'package:flutter/material.dart'
    show
        BackdropFilter,
        CustomScrollView,
        FontWeight,
        Icons,
        Scrollable,
        Text,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart' show Tag;
import 'package:kikoe/ui/common/work_cover.dart';
import 'package:kikoe/ui/work/detail_header.dart'
    show
        WorkDetailActions,
        WorkDetailHeader,
        WorkDetailMetaSection,
        WorkDetailTopBar;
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

  /// 足够长的文件列表（验证头部内容随页面一起滚动、不再固定）。
  List<TrackNode> manyAudioNodes() => <TrackNode>[
    TrackNode(
      type: 'folder',
      title: '音频',
      children: [
        for (var i = 1; i <= 20; i++)
          TrackNode(
            type: 'audio',
            hash: '1707990/${1000 + i}',
            title: 'Track$i 第$i轨.mp3',
            workId: 1707990,
            workNo: 'RJ01707990',
            workTitle: TestData.work(0).title,
            mediaStreamUrl: 'https://example.com/a$i.mp3',
            durationSeconds: 300.0 + i,
            sizeBytes: 7200000 + i,
          ),
      ],
    ),
  ];

  /// 构造一条根/子目录下的音频节点。
  TrackNode audioNode(String hash, String title) => TrackNode(
    type: 'audio',
    hash: hash,
    title: title,
    workId: 1707990,
    workNo: 'RJ01707990',
    workTitle: TestData.work(0).title,
    mediaStreamUrl: 'https://example.com/$hash.mp3',
    durationSeconds: 60,
    sizeBytes: 1024000,
  );

  Future<void> pumpDetail(WidgetTester tester, {List<TrackNode>? nodes}) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.seedWorkDetail(work, nodes: nodes);
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);
  }

  /// 详情页唯一的滚动视图（头部与文件列表共用）。
  final Finder detailScrollable = find.descendant(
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

    // 文件列表与头部同属一个滚动视图：滚动到模式切换行验证原始模式，再滚动到曲目。
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('detail-mode-original')),
      250,
      scrollable: detailScrollable,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('detail-mode-original')), findsOneWidget);
    await scrollDown(tester);
    expect(find.textContaining('Track1 第1轨'), findsWidgets);
    expect(find.textContaining('.vtt'), findsWidgets);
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
    // 开始播放不再弹提示遮挡操作。
    expect(find.textContaining('开始播放'), findsNothing);
    expect(find.textContaining('随机播放'), findsNothing);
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
    // 标题字号提升到 17（保持 w600 加粗、不截断）。
    final titleText = tester.widget<Text>(find.text(work.title).first);
    expect(titleText.style?.fontSize, 17);
    expect(titleText.style?.fontWeight, FontWeight.w600);
    expect(titleText.softWrap, isTrue);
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

  testWidgets('操作行位于基本信息/标签之后，随页面一起滚动（无固定头部分层）', (tester) async {
    await pumpDetail(tester, nodes: manyAudioNodes());

    // 顶部返回/更多、封面标题、基本信息/标签、操作行全部在同一个滚动视图中，
    // 不再有固定头部与下方列表的分层/独立滚动区。
    final scroll = find.byType(CustomScrollView);
    expect(scroll, findsOneWidget);
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailTopBar)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailHeader)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailMetaSection)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailActions)),
      findsOneWidget,
    );
    expect(find.byType(Scrollable), findsOneWidget);

    // 顺序：标题 → 评分销量（基本信息）→ 标签 → 播放全部/下载/收藏。
    final titleTop = tester
        .getTopLeft(find.byKey(const ValueKey('detail-title-toggle')))
        .dy;
    final ratingTop = tester.getTopLeft(find.textContaining('评分').first).dy;
    final tagTop = tester.getTopLeft(find.text('无糖可乐')).dy;
    final playTop = tester.getTopLeft(find.text('播放全部')).dy;
    expect(ratingTop, greaterThan(titleTop));
    expect(tagTop, greaterThan(ratingTop));
    expect(playTop, greaterThan(tagTop), reason: '操作行应位于基本信息与全部标签之后');

    // 上滑后头部内容随页面一起上移，不再固定常驻。
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pump();
    await pumpFrames(tester, count: 6);

    // 滚动后头部已完全离开视口（onstage 查找不到），说明没有固定头部常驻。
    expect(find.text('播放全部'), findsNothing);
    expect(find.text('无糖可乐'), findsNothing);
    expect(find.byTooltip('返回'), findsNothing);
    // 位置随页面上移（对已滚出视口的内容用 skipOffstage: false 定位）。
    final scrolledPlayTop = tester
        .getTopLeft(find.text('播放全部', skipOffstage: false))
        .dy;
    final scrolledTagTop = tester
        .getTopLeft(find.text('无糖可乐', skipOffstage: false))
        .dy;
    expect(scrolledPlayTop, lessThan(playTop), reason: '操作行随页面一起上移，不再固定常驻');
    expect(scrolledTagTop, lessThan(tagTop));
    expect(tester.takeException(), isNull);
  });

  testWidgets('原始模式：完整文件树（含字幕/文档），文件夹可折叠，模式/名称切换为图标胶囊', (tester) async {
    await pumpDetail(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('detail-mode-original')),
      250,
      scrollable: detailScrollable,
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
      scrollable: detailScrollable,
    );
    await tester.pump();
    expect(find.textContaining('Track1 第1轨.mp3'), findsWidgets);
    // 并行任务的原始列表会把同名字幕合并进音频行（灰字显示 .vtt 后缀），
    // 这里只验证字幕已随音频行展示，不再断言独立的字幕文件名行。
    expect(find.textContaining('.vtt'), findsWidgets);
    // 未展开的「插画」目录中的图片不可见。
    expect(find.text('封面.jpg'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('插画'),
      250,
      scrollable: detailScrollable,
    );
    await tester.pump();
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await tester.scrollUntilVisible(
      find.text('封面.jpg'),
      250,
      scrollable: detailScrollable,
    );
    await tester.pump();
    expect(find.text('封面.jpg'), findsOneWidget);
  });

  testWidgets('原始模式长按多选：显示操作栏并可退出', (tester) async {
    await pumpDetail(tester);
    final fileRow = find.byKey(const ValueKey('detail-file-row-1707990/1001'));
    await tester.scrollUntilVisible(fileRow, 250, scrollable: detailScrollable);
    await tester.pump();

    await tester.longPress(fileRow);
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

  testWidgets('点击根目录音频：播放队列=根目录全部直接音频，从该首开始且顺序同文件列表', (tester) async {
    final nodes = <TrackNode>[
      // 根目录直接音频（节点顺序与自然排序不同：Part2 → Part1 → Part3）。
      audioNode('1707990/4001', 'Part2 根目录.mp3'),
      audioNode('1707990/4002', 'Part1 根目录.mp3'),
      audioNode('1707990/4003', 'Part3 根目录.mp3'),
      TrackNode(
        type: 'folder',
        title: 'wav',
        children: <TrackNode>[
          audioNode('1707990/5001', 'Wav1.wav'),
          audioNode('1707990/5002', 'Wav2.wav'),
        ],
      ),
    ];
    await pumpDetail(tester, nodes: nodes);

    final row = find.byKey(const ValueKey('detail-file-row-1707990/4002'));
    await tester.scrollUntilVisible(row, 250, scrollable: detailScrollable);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    await pumpFrames(tester, count: 6);

    // 不再是单曲：队列 = 根目录的全部直接音频，顺序与文件列表一致。
    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks.map((t) => t.key).toList(), <String>[
      '1707990/4001',
      '1707990/4002',
      '1707990/4003',
    ]);
    // 从被点击的那首（Part1）开始播放。
    expect(harness.playback.currentIndex, 1);
    expect(harness.playback.current?.trackKey, '1707990/4002');
    expect(harness.playbackSource.playlistName, isNull);
  });

  testWidgets('点击子目录音频：播放队列=该子目录全部直接音频（文件顺序），字幕合并保留', (tester) async {
    final nodes = <TrackNode>[
      audioNode('1707990/4100', 'Root.mp3'),
      TrackNode(
        type: 'folder',
        title: 'mp3',
        children: <TrackNode>[
          // 节点顺序 B → A，与自然排序（A 在前）不同，验证按文件列表顺序组队列。
          audioNode('1707990/5101', 'B 第二轨.mp3'),
          audioNode('1707990/5102', 'A 第一轨.mp3'),
          TrackNode(
            type: 'text',
            hash: '1707990/6102',
            title: 'A 第一轨.mp3.vtt',
            workId: 1707990,
            workNo: 'RJ01707990',
            workTitle: TestData.work(0).title,
            mediaStreamUrl: 'https://example.com/1707990/6102',
            durationSeconds: 60,
            sizeBytes: 8000,
          ),
        ],
      ),
    ];
    await pumpDetail(tester, nodes: nodes);

    // 偏好目录 mp3 默认展开；点击该目录下第二首（A）。
    final row = find.byKey(const ValueKey('detail-file-row-1707990/5102'));
    await tester.scrollUntilVisible(row, 250, scrollable: detailScrollable);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    await pumpFrames(tester, count: 6);

    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks.map((t) => t.key).toList(), <String>[
      '1707990/5101',
      '1707990/5102',
    ]);
    expect(harness.playback.currentIndex, 1);
    expect(harness.playback.current?.trackKey, '1707990/5102');
    // 队列内 index 按队列重排，避免播放历史记录到全局排序位置。
    expect(harness.playback.lastTracks.map((t) => t.index).toList(), <int>[
      0,
      1,
    ]);
    // 字幕合并关系保留：A 第一轨 仍带合并的 .vtt 字幕。
    expect(harness.playback.lastTracks[1].hasSubtitle, isTrue);
    expect(harness.playback.lastTracks[1].subtitleUrl, isNotNull);
    expect(harness.playbackSource.playlistName, isNull);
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

  testWidgets('长标题 + 大量标签：头部不 overflow，可滚动到操作行并播放', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0).copyWith(
      title:
          '【简体中文版】这是一个很长很长的作品标题，用于验证详情页头部在极端长标题下'
          '不会溢出，并且仍然可以正常滚动查看全部信息与文件列表。',
      tags: [
        for (var i = 0; i < 40; i++) Tag(id: 9000 + i, name: '很长很长的中文标签名称$i'),
      ],
    );
    harness.seedWorkDetail(work);
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);

    expect(tester.takeException(), isNull);
    // 操作行被长标题/大量标签推到首屏之外，但仍可滚动到并点击播放。
    await tester.scrollUntilVisible(
      find.text('播放全部'),
      200,
      scrollable: detailScrollable,
    );
    await tester.pump();
    expect(find.text('播放全部').hitTestable(), findsOneWidget);
    await tester.tap(find.text('播放全部'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(harness.playback.calls, contains('playWork'));
    expect(tester.takeException(), isNull);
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
