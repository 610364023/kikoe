import 'package:flutter/material.dart'
    show
        BackdropFilter,
        CustomScrollView,
        FontWeight,
        Icons,
        Offset,
        Scrollable,
        Size,
        Text,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart' show Tag;
import 'package:kikoe/ui/common/work_cover.dart';
import 'package:kikoe/ui/home/category_list_page.dart';
import 'package:kikoe/ui/work/detail_header.dart'
    show
        WorkDetailActions,
        WorkDetailFixedHeader,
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

  /// 足够长的文件列表（验证固定头部下方列表可独立滚动）。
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

  /// 详情页内容滚动视图（固定头部下方；头部不参与滚动）。
  final Finder detailScrollable = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.byType(Scrollable),
  );

  Future<void> scrollList(WidgetTester tester, {double dy = -600}) async {
    await tester.drag(find.byType(CustomScrollView), Offset(0, dy));
    await tester.pump();
    await pumpFrames(tester, count: 6);
  }

  Future<void> ensureInList(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: detailScrollable);
    await tester.pump();
  }

  testWidgets('作品详情：固定头部 + 下方滚动区渲染文件列表', (tester) async {
    await pumpDetail(tester);

    expect(find.text(TestData.work(0).title), findsWidgets);
    expect(find.textContaining('无糖可乐'), findsWidgets);
    // 固定区：返回/更多行 + 封面与标题。
    expect(find.byType(WorkDetailFixedHeader), findsOneWidget);
    expect(find.byType(WorkDetailTopBar), findsOneWidget);
    expect(find.byType(WorkDetailHeader), findsOneWidget);

    // 操作行位于滚动区内，滚动后可见。
    await ensureInList(tester, find.text('播放全部'));
    expect(find.text('播放全部'), findsOneWidget);
    // 第六轮：「下载全部」改为纯图标按钮（tooltip 保留）。
    expect(find.byTooltip('下载全部'), findsOneWidget);

    // 文件列表与基本信息同属固定区下方的滚动视图。
    await ensureInList(
      tester,
      find.byKey(const ValueKey('detail-mode-original')),
    );
    expect(find.byKey(const ValueKey('detail-mode-original')), findsOneWidget);
    await ensureInList(tester, find.textContaining('Track1 第1轨'));
    expect(find.textContaining('Track1 第1轨'), findsWidgets);
    expect(find.textContaining('.vtt'), findsWidgets);
  });

  testWidgets('点击「播放全部」把曲目交给播放器', (tester) async {
    final work = TestData.work(0);
    await pumpDetail(tester);

    await ensureInList(tester, find.text('播放全部'));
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
    final favorite = find.byTooltip('收藏（长按收藏到歌单）');
    await ensureInList(tester, favorite);
    await tester.tap(favorite);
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
    await ensureInList(tester, find.text('播放全部'));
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

  testWidgets('固定区常驻：文件列表滚动后返回/封面/标题仍可见且位置不变', (tester) async {
    await pumpDetail(tester, nodes: manyAudioNodes());

    // 固定区不在滚动视图内；评分/标签/操作行在滚动视图内。
    final scroll = find.byType(CustomScrollView);
    expect(scroll, findsOneWidget);
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailTopBar)),
      findsNothing,
    );
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailHeader)),
      findsNothing,
    );
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailMetaSection)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: scroll, matching: find.byType(WorkDetailActions)),
      findsOneWidget,
    );
    expect(find.byType(WorkDetailFixedHeader), findsOneWidget);
    // 除固定头部内部（仅极长标题时才滚动）与列表外，没有第二个整页滚动视图。
    expect(
      find.descendant(of: scroll, matching: find.byType(Scrollable)),
      findsOneWidget,
    );

    final header = find.byType(WorkDetailFixedHeader);
    final headerHeight = tester.getSize(header).height;
    final backTop = tester.getTopLeft(find.byTooltip('返回')).dy;
    final titleTop = tester
        .getTopLeft(find.byKey(const ValueKey('detail-title-toggle')))
        .dy;
    final coverTop = tester.getTopLeft(find.byType(WorkCover).first).dy;
    final playTop = tester.getTopLeft(find.text('播放全部')).dy;

    // 上滑文件列表：固定区内容完全不动。
    await scrollList(tester);
    expect(tester.getSize(header).height, closeTo(headerHeight, 0.5));
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('detail-title-toggle')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.getTopLeft(find.byTooltip('返回')).dy, closeTo(backTop, 0.5));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('detail-title-toggle'))).dy,
      closeTo(titleTop, 0.5),
    );
    expect(
      tester.getTopLeft(find.byType(WorkCover).first).dy,
      closeTo(coverTop, 0.5),
    );
    // 评分/标签/操作行随列表滚出（不属于固定区）。
    expect(find.text('播放全部'), findsNothing);
    expect(find.text('无糖可乐'), findsNothing);
    expect(playTop, greaterThan(headerHeight));
    expect(tester.takeException(), isNull);
  });

  testWidgets('原始模式：完整文件树（含字幕/文档），文件夹可折叠，模式/名称切换为图标胶囊', (tester) async {
    await pumpDetail(tester);
    await ensureInList(
      tester,
      find.byKey(const ValueKey('detail-mode-original')),
    );

    // 默认无专门播放列表 → 原始模式；专辑段 disabled。
    expect(find.byKey(const ValueKey('detail-mode-original')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-mode-album')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-name-toggle')), findsOneWidget);
    // 默认展开偏好目录：先折叠/展开「音频」目录，再滚动到文件行验证。
    await ensureInList(tester, find.text('音频').first);
    await tester.ensureVisible(find.text('音频').first);
    await tester.pump();
    await tester.tap(find.text('音频').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.textContaining('Track1 第1轨.mp3'), findsNothing);
    await tester.tap(find.text('音频').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);

    await ensureInList(
      tester,
      find.byKey(const ValueKey('detail-file-row-1707990/1001')),
    );
    expect(find.textContaining('Track1 第1轨.mp3'), findsWidgets);
    // 并行任务的原始列表会把同名字幕合并进音频行（灰字显示 .vtt 后缀），
    // 这里只验证字幕已随音频行展示，不再断言独立的字幕文件名行。
    expect(find.textContaining('.vtt'), findsWidgets);
    // 未展开的「插画」目录中的图片不可见（含预览缩略图）。
    expect(find.text('封面.jpg'), findsNothing);
    expect(
      find.byKey(const ValueKey('detail-image-thumb-1707990/3001')),
      findsNothing,
    );
    await ensureInList(tester, find.text('插画'));
    await tester.pump();
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    // 展开后图片行带行首预览缩略图。
    expect(
      find.byKey(const ValueKey('detail-image-thumb-1707990/3001')),
      findsOneWidget,
    );
    await ensureInList(tester, find.text('封面.jpg'));
    expect(find.text('封面.jpg'), findsOneWidget);
    await drainImageCacheTimers(tester);
  });

  testWidgets('原始模式长按多选：显示操作栏并可退出', (tester) async {
    await pumpDetail(tester);
    final fileRow = find.byKey(const ValueKey('detail-file-row-1707990/1001'));
    await ensureInList(tester, fileRow);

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
    await ensureInList(tester, row);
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
    await ensureInList(tester, row);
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
    await scrollList(tester);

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
    await ensureInList(
      tester,
      find.byKey(const ValueKey('detail-mode-original')),
    );
    await tester.tap(find.byKey(const ValueKey('detail-mode-original')));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.textContaining('Track1 第1轨.mp3'), findsWidgets);
  });

  testWidgets('长标题 + 大量标签：固定头部不 overflow，可滚动到操作行并播放', (tester) async {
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
    // 固定区返回/标题始终在。
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('detail-title-toggle')).hitTestable(),
      findsOneWidget,
    );
    // 操作行被长标题/大量标签推到首屏之外（在滚动区内），仍可滚动到并点击播放。
    await ensureInList(tester, find.text('播放全部'));
    expect(find.text('播放全部').hitTestable(), findsOneWidget);
    await tester.tap(find.text('播放全部'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(harness.playback.calls, contains('playWork'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏 + 超长标题：固定区高度受限不溢出，返回键仍常驻可点', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pump();

    final work = TestData.work(
      0,
    ).copyWith(title: List<String>.filled(20, '超长小屏标题').join(''));
    harness.seedWorkDetail(work);
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);

    expect(tester.takeException(), isNull);
    // 固定区高度受屏幕约束（不会占满整屏把列表挤没）。
    final headerHeight = tester
        .getSize(find.byType(WorkDetailFixedHeader))
        .height;
    expect(headerHeight, lessThan(350));
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    expect(find.byType(CustomScrollView), findsOneWidget);
    // 滚动列表后返回键仍在原位。
    final backTop = tester.getTopLeft(find.byTooltip('返回')).dy;
    await scrollList(tester, dy: -300);
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.byTooltip('返回')).dy, closeTo(backTop, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击作品标签 pill：跳转分类列表页并按标签 DSL 搜索', (tester) async {
    await pumpDetail(tester);
    final tag = TestData.work(0).tags.first; // 原始名「标签0」，中文名「中文标签0」
    final pill = find.byKey(ValueKey<String>('detail-tag-pill-${tag.id}'));
    await ensureInList(tester, pill);
    expect(pill, findsOneWidget);
    await tester.tap(pill);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    // 打开分类列表页，标题为标签本地化名。
    expect(find.byType(CategoryListPage), findsOneWidget);
    expect(find.text('中文标签0'), findsWidgets);
    // 搜索关键词为标签原始名拼成的 ASMR One DSL。
    expect(harness.api.searchKeywords, contains(r'$tag:标签0$'));
    expect(harness.api.searchKeywords.single, r'$tag:标签0$');
  });

  testWidgets('加载失败显示错误重试', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.api.failWith = Exception('boom');
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);

    expect(find.textContaining('重试'), findsWidgets);
    // 固定头部仍展示作品标题与返回键。
    expect(find.byTooltip('返回'), findsOneWidget);
    expect(find.text(work.title), findsWidgets);
  });
}
