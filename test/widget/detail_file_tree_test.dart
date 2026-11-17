// 详情页「原始模式」目录树测试：文件夹展开收起（chevron 提示）、子项概览
// Semantics、目录内排序（普通文件含图片 → 子目录）、字幕合并、目录播放按钮、
// 图片普通文件行（无卡片/图标）、深层目录缩进封顶且无 overflow。
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart'
    show
        CustomPaint,
        CustomScrollView,
        Icon,
        IconData,
        Icons,
        Scaffold,
        Theme,
        ValueChanged,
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

  Future<void> pumpTree(
    WidgetTester tester,
    List<TrackNode> nodes, {
    ValueChanged<TrackNode>? onOpenImage,
  }) async {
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
                onOpenImage: onOpenImage ?? (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 8);
  }

  Finder fileRow(String key) =>
      find.byKey(ValueKey<String>('detail-file-row-$key'));

  testWidgets('文件夹默认展开偏好目录，点击文件夹行可收起/展开（chevron 交互提示）', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 偏好目录 音频/mp3 默认展开：直接显示 3 条音频（字幕已合并）。
    expect(find.textContaining('Track1'), findsWidgets);
    expect(find.textContaining('Track3'), findsWidgets);
    // 插画目录默认收起：图片（普通文件行）不显示。
    expect(fileRow('1707990/3001'), findsNothing);

    // 点击「插画」文件夹行展开。
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(fileRow('1707990/3001'), findsOneWidget);

    // 文件夹行只用 chevron 提示可展开性（不再用 folder 图标）。
    final imageFolderChevron = find.byKey(
      ValueKey<String>('detail-folder-chevron-${folderKey(['音频', '插画'])}'),
    );
    expect(imageFolderChevron, findsOneWidget);
    expect(
      tester.widget<Icon>(imageFolderChevron).icon,
      Icons.expand_more_rounded,
    );

    // 再次点击收起。
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(fileRow('1707990/3001'), findsNothing);
    expect(
      tester.widget<Icon>(imageFolderChevron).icon,
      Icons.chevron_right_rounded,
    );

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
    // 文件夹行副行保留各类型小图标（chevron 结构不变）。
    Finder folderRow(List<String> path) =>
        find.byKey(ValueKey<String>('detail-folder-row-${folderKey(path)}'));
    expect(
      find.descendant(
        of: folderRow(['音频']),
        matching: find.byIcon(Icons.folder_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: folderRow(['音频', 'mp3']),
        matching: find.byIcon(Icons.music_note_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: folderRow(['音频', 'mp3']),
        matching: find.byIcon(Icons.subtitles_rounded),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('目录内渲染顺序：普通文件（图片与文本同样式）→ 子目录', (tester) async {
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

    double topOf(String key) => tester.getTopLeft(fileRow(key)).dy;

    final fileTop = topOf('1/root');
    final imageTop = topOf('1/pic');
    final docTop = topOf('1/doc');
    final folderTop = tester
        .getTopLeft(
          find.byKey(
            ValueKey<String>('detail-folder-row-${folderKey(['子目录'])}'),
          ),
        )
        .dy;
    expect(fileTop, lessThan(imageTop));
    expect(imageTop, lessThan(docTop));
    expect(docTop, lessThan(folderTop));

    // 图片行与普通文件同样式：没有图集卡片/缩略图；类型图标只保留在副行（12px 小图标）。
    final imageRow = fileRow('1/pic');
    expect(
      find.descendant(of: imageRow, matching: find.byType(CachedNetworkImage)),
      findsNothing,
    );
    final imageMeta = find.byKey(
      const ValueKey<String>('detail-file-meta-1/pic'),
    );
    expect(imageMeta, findsOneWidget);
    expect(
      find.descendant(
        of: imageMeta,
        matching: find.byIcon(Icons.image_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: imageRow, matching: find.byIcon(Icons.image_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: imageRow, matching: find.text('pic.jpg')),
      findsOneWidget,
    );
    // 文本行同样只在副行显示小 description 类型图标，文件名前没有大图标。
    final docRow = fileRow('1/doc');
    final docMeta = find.byKey(
      const ValueKey<String>('detail-file-meta-1/doc'),
    );
    expect(
      find.descendant(
        of: docMeta,
        matching: find.byIcon(Icons.description_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: docRow,
        matching: find.byIcon(Icons.description_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('副行元数据行：小类型图标（音频音符/字幕/文本/图片）尺寸与颜色', (tester) async {
    TrackNode audio(String hash, String title) => TrackNode(
      type: 'audio',
      hash: hash,
      title: title,
      workId: 1,
      workTitle: '作品',
      mediaStreamUrl: 'https://example.com/$hash.mp3',
      durationSeconds: 60,
      sizeBytes: 1024,
    );
    final nodes = <TrackNode>[
      audio('1/a', 'a.mp3'),
      // 同目录同名前缀字幕：合并进音频副行，在 .vtt 前显示字幕小图标。
      TrackNode(
        type: 'text',
        hash: '1/sub',
        title: 'a.vtt',
        workId: 1,
        workTitle: '作品',
        mediaStreamUrl: 'https://example.com/a.vtt',
        sizeBytes: 64,
      ),
      TrackNode(
        type: 'text',
        hash: '1/doc',
        title: 'readme.txt',
        workId: 1,
        mediaStreamUrl: 'https://example.com/readme.txt',
        sizeBytes: 32,
      ),
      TrackNode(
        type: 'image',
        hash: '1/pic',
        title: 'pic.jpg',
        workId: 1,
        mediaStreamUrl: 'https://example.com/pic.jpg',
        sizeBytes: 2048,
      ),
    ];
    await pumpTree(tester, nodes);

    final scheme = Theme.of(tester.element(fileRow('1/a'))).colorScheme;
    Icon iconOf(String key, IconData data) {
      final finder = find.byKey(ValueKey<String>(key));
      expect(finder, findsOneWidget);
      final icon = tester.widget<Icon>(finder);
      expect(icon.icon, data);
      expect(icon.size, 12);
      expect(icon.color, scheme.onSurfaceVariant);
      return icon;
    }

    // 音频副行：音符类型图标 + 合并字幕小图标（位于 .vtt 前）。
    final audioMeta = find.byKey(
      const ValueKey<String>('detail-file-meta-1/a'),
    );
    iconOf('detail-file-meta-type-1/a', Icons.music_note_rounded);
    iconOf('detail-file-meta-subtitle-1/a', Icons.subtitles_rounded);
    expect(
      find.descendant(of: audioMeta, matching: find.textContaining('.vtt')),
      findsOneWidget,
    );
    final subtitleIconCenter = tester.getCenter(
      find.byKey(const ValueKey<String>('detail-file-meta-subtitle-1/a')),
    );
    final extTextCenter = tester.getCenter(
      find.descendant(of: audioMeta, matching: find.textContaining('.vtt')),
    );
    expect(
      (subtitleIconCenter.dy - extTextCenter.dy).abs(),
      lessThan(1.5),
      reason: '副行小图标与文字基线（垂直中心）对齐',
    );
    // 文件名前没有大类型图标：整行只保留副行里的 2 个小图标。
    expect(
      find.descendant(of: fileRow('1/a'), matching: find.byType(Icon)),
      findsNWidgets(2),
    );

    // 文本副行：description 小图标。
    iconOf('detail-file-meta-type-1/doc', Icons.description_rounded);
    // 图片副行：image 小图标。
    iconOf('detail-file-meta-type-1/pic', Icons.image_rounded);
  });

  testWidgets('同目录字幕合并：音频副行出现 .vtt 与字幕小图标，字幕行不再独立', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 字幕 1707990/2001 不再有独立行。
    expect(fileRow('1707990/2001'), findsNothing);
    // 音频 1707990/1001 的灰字副行包含合并的 .vtt。
    final meta = find.byKey(
      const ValueKey<String>('detail-file-meta-1707990/1001'),
    );
    expect(meta, findsOneWidget);
    expect(
      find.descendant(of: meta, matching: find.textContaining('.vtt')),
      findsOneWidget,
    );
    // 副行恢复字幕类型小图标（12px，位于 .vtt 前）。
    final subtitleIcon = tester.widget<Icon>(
      find.byKey(
        const ValueKey<String>('detail-file-meta-subtitle-1707990/1001'),
      ),
    );
    expect(subtitleIcon.icon, Icons.subtitles_rounded);
    expect(subtitleIcon.size, 12);
    // 音频副行恢复音符小图标；文件名前不再有大的 music_note 类型图标。
    final typeIcon = tester.widget<Icon>(
      find.byKey(const ValueKey<String>('detail-file-meta-type-1707990/1001')),
    );
    expect(typeIcon.icon, Icons.music_note_rounded);
    expect(typeIcon.size, 12);
    // 整行图标都在副行内：不会重新出现文件名前的类型大图标。
    expect(
      find.descendant(of: fileRow('1707990/1001'), matching: find.byType(Icon)),
      findsNWidgets(2),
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

  testWidgets('图片文件为普通文件行：无卡片/类型图标外观，点击仍打开图集', (tester) async {
    TrackNode? openedImage;
    await pumpTree(
      tester,
      TestData.trackNodes(),
      onOpenImage: (node) => openedImage = node,
    );
    await tester.tap(find.text('插画'));
    await tester.pump();
    await pumpFrames(tester, count: 6);

    final row = fileRow('1707990/3001');
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('封面.jpg')),
      findsOneWidget,
    );
    // 不再使用图片卡片/缩略图，也不保留旧 image-card key；
    // 类型小图标只保留在副行（12px、onSurfaceVariant），文件名前没有大图标。
    expect(
      find.byKey(const ValueKey<String>('detail-image-card-1707990/3001')),
      findsNothing,
    );
    expect(
      find.descendant(of: row, matching: find.byType(CachedNetworkImage)),
      findsNothing,
    );
    final meta = find.byKey(
      const ValueKey<String>('detail-file-meta-1707990/3001'),
    );
    expect(
      find.descendant(of: meta, matching: find.byIcon(Icons.image_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.byType(Icon)),
      findsOneWidget,
    );

    // 点击普通图片行仍交由上层打开图集（行为保留，外观不再是卡片）。
    await tester.tap(row);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(openedImage?.key, '1707990/3001');
  });

  testWidgets('8 层深层目录：缩进封顶、无树形引导线且无 overflow', (tester) async {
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

    // 深层音频行可见，且没有布局 overflow 异常。
    expect(tester.takeException(), isNull);
    expect(find.textContaining('deep'), findsWidgets);
    expect(fileRow('9/1'), findsOneWidget);

    // 树形引导线已移除：文件行/文件夹行外壳不再用 CustomPaint 自绘树线
    // （行内 IconButton 等框架组件自身的 CustomPaint 不受影响）。
    expect(
      find.ancestor(of: fileRow('9/1'), matching: find.byType(CustomPaint)),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('detail-folder-row-L1')),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );

    // 层级仅由缩进表达，且缩进在 6 层后封顶：L2（第 7 层）与 L1（第 8 层）左偏移相同。
    final l8Left = tester.getTopLeft(find.text('L8')).dx;
    final l2Left = tester.getTopLeft(find.text('L2')).dx;
    final l1Left = tester.getTopLeft(find.text('L1')).dx;
    expect(l2Left, greaterThan(l8Left));
    expect(l1Left, closeTo(l2Left, 0.01));
  });
}
