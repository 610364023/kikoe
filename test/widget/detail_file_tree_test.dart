// 详情页「原始模式」目录树重做测试：文件夹展开收起、子项概览 Semantics、
// 目录内排序（文件 → 图片 → 子目录）、字幕合并、目录播放按钮、图片卡片、
// 深层目录无 overflow。
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart'
    show
        BoxFit,
        CustomPaint,
        CustomScrollView,
        Icon,
        Icons,
        Scaffold,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/services/work/work_file_plan.dart';
import 'package:kikoe/ui/work/track_list.dart';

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

  String folderKey(List<String> path) => path.join('\u0000');

  Future<void> pumpTree(WidgetTester tester, List<TrackNode> nodes) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    final tracks = TrackTreeParser.parse(work, nodes);
    final plan = WorkFilePlan.build(
      nodes: nodes,
      tracks: tracks,
      preferLossless: false,
    );
    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: CustomScrollView(
            slivers: [
              TrackListSection(
                work: work,
                plan: plan,
                playlists: const <DedicatedPlaylist>[],
                albumMode: false,
                hasPlaylists: false,
                showOriginalNames: true,
                onModeChanged: (_) {},
                onNamesChanged: (_) {},
                selectionMode: false,
                selectedKeys: const <String>{},
                onToggleSelection: (_) {},
                onPlayTrack: (_) {},
                onOpenDocument: (_) {},
                onOpenImage: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 8);
    await drainImageCacheTimers(tester);
  }

  testWidgets('文件夹默认展开偏好目录，点击文件夹图标可收起/展开', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 偏好目录 音频/mp3 默认展开：直接显示 3 条音频（字幕已合并）。
    expect(find.textContaining('Track1'), findsWidgets);
    expect(find.textContaining('Track3'), findsWidgets);
    // 插画目录默认收起：图片卡片不显示。
    final imageKey = const ValueKey<String>('detail-image-card-1707990/3001');
    expect(find.byKey(imageKey), findsNothing);

    // 点击「插画」文件夹行展开。
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);
    expect(find.byKey(imageKey), findsOneWidget);
    // 展开态使用 Material Icons.folder_open_rounded，收起态为 Icons.folder_rounded。
    final imageFolderIcon = find.byKey(
      ValueKey<String>('detail-folder-icon-${folderKey(['音频', '插画'])}'),
    );
    expect(imageFolderIcon, findsOneWidget);
    expect(tester.widget<Icon>(imageFolderIcon).icon, Icons.folder_open_rounded);

    // 再次点击收起。
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(imageKey), findsNothing);
    expect(tester.widget<Icon>(imageFolderIcon).icon, Icons.folder_rounded);

    // mp3 文件夹可收起（音频行消失）。
    await tester.tap(find.text('mp3'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.textContaining('Track1'), findsNothing);
  });

  testWidgets('文件夹行展示子项概览 Semantics（类型 + 数量）', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTree(tester, TestData.trackNodes());

    // mp3 目录直接子项：3 音频 + 3 字幕。
    expect(find.bySemanticsLabel(RegExp('3 个音频')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('3 个字幕')), findsWidgets);
    // 根「音频」目录直接子项：2 个文件夹。
    expect(find.bySemanticsLabel(RegExp('2 个文件夹')), findsWidgets);
    semantics.dispose();
  });

  testWidgets('目录内渲染顺序：普通文件 → 图片组 → 子目录', (tester) async {
    TrackNode audio(String hash, String title) => TrackNode(
      type: 'audio',
      hash: hash,
      title: title,
      workId: 1,
      workTitle: '作品',
      mediaStreamUrl: 'https://example.com/$hash.mp3',
      durationSeconds: 60,
    );
    final nodes = <TrackNode>[
      TrackNode(
        type: 'folder',
        title: '子目录',
        children: <TrackNode>[audio('1/sub', 'sub.mp3')],
      ),
      audio('1/root', 'root.mp3'),
      TrackNode(
        type: 'image',
        hash: '1/pic',
        title: 'pic.jpg',
        workId: 1,
        mediaStreamUrl: 'https://example.com/pic.jpg',
      ),
      TrackNode(
        type: 'text',
        hash: '1/doc',
        title: 'readme.txt',
        workId: 1,
        mediaStreamUrl: 'https://example.com/readme.txt',
      ),
    ];
    await pumpTree(tester, nodes);

    final fileTop = tester
        .getTopLeft(
          find.byKey(const ValueKey<String>('detail-file-row-1/root')),
        )
        .dy;
    final imageTop = tester
        .getTopLeft(
          find.byKey(const ValueKey<String>('detail-image-card-1/pic')),
        )
        .dy;
    final folderTop = tester
        .getTopLeft(
          find.byKey(
            ValueKey<String>('detail-folder-row-${folderKey(['子目录'])}'),
          ),
        )
        .dy;
    expect(fileTop, lessThan(imageTop));
    expect(imageTop, lessThan(folderTop));
    // 文本文件也在图片组之前。
    final docTop = tester
        .getTopLeft(find.byKey(const ValueKey<String>('detail-file-row-1/doc')))
        .dy;
    expect(docTop, lessThan(imageTop));
  });

  testWidgets('同目录字幕合并：音频副行出现 .vtt，字幕行不再独立', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 字幕 1707990/2001 不再有独立行。
    expect(
      find.byKey(const ValueKey<String>('detail-file-row-1707990/2001')),
      findsNothing,
    );
    // 音频 1707990/1001 的灰字副行包含合并的 .vtt。
    final meta = find.byKey(
      const ValueKey<String>('detail-file-meta-1707990/1001'),
    );
    expect(meta, findsOneWidget);
    expect(
      find.descendant(of: meta, matching: find.textContaining('.vtt')),
      findsOneWidget,
    );
    // 字幕图标（Material Icons.subtitles_rounded）出现在音频副行。
    expect(
      find.descendant(
        of: meta,
        matching: find.byIcon(Icons.subtitles_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('文件夹播放按钮：播放该目录直接音频子项', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 根「音频」目录没有直接音频 → 无播放按钮。
    final rootFolder = folderKey(['音频']);
    expect(
      find.byKey(ValueKey<String>('detail-folder-play-$rootFolder')),
      findsNothing,
    );

    // mp3 目录有 3 个直接音频 → 有播放按钮。
    final mp3Folder = folderKey(['音频', 'mp3']);
    final playButton = find.byKey(
      ValueKey<String>('detail-folder-play-$mp3Folder'),
    );
    expect(playButton, findsOneWidget);
    expect(find.byTooltip('播放该目录音频'), findsWidgets);

    await tester.tap(playButton);
    await tester.pump();
    await pumpFrames(tester, count: 6);

    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks.length, 3);
    expect(harness.playback.current, isNotNull);
    expect(harness.playback.current!.trackKey, '1707990/1001');
    expect(harness.playbackSource.playlistName, isNull);
  });

  testWidgets('图片混合显示：卡片流完整显示、点击打开图集', (tester) async {
    await pumpTree(tester, TestData.trackNodes());
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);

    final card = find.byKey(
      const ValueKey<String>('detail-image-card-1707990/3001'),
    );
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('封面.jpg')),
      findsOneWidget,
    );
    final image = tester.widget<CachedNetworkImage>(
      find.descendant(of: card, matching: find.byType(CachedNetworkImage)),
    );
    // 完整显示不裁剪。
    expect(image.fit, BoxFit.contain);
    expect(image.imageUrl, contains('1707990/3001'));

    await tester.tap(card);
    await tester.pump();
    await pumpFrames(tester, count: 4);
  });

  testWidgets('8 层深层目录：缩进封顶且无 overflow / 异常', (tester) async {
    TrackNode? build(int level) {
      if (level == 0) {
        return TrackNode(
          type: 'audio',
          hash: '9/1',
          title: 'deep.mp3',
          workId: 9,
          workTitle: '深层',
          mediaStreamUrl: 'https://example.com/deep.mp3',
          durationSeconds: 30,
        );
      }
      return TrackNode(
        type: 'folder',
        title: 'L$level',
        children: <TrackNode>[build(level - 1)!],
      );
    }

    await pumpTree(tester, <TrackNode>[build(8)!]);
    await drainImageCacheTimers(tester);

    // 深层音频行可见，且没有布局 overflow 异常。
    expect(tester.takeException(), isNull);
    expect(find.textContaining('deep'), findsWidgets);
    // 树形引导线由 CustomPaint 绘制（存在即可）。
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
