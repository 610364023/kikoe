// 详情页「原始模式」目录树测试：文件夹图标展开/收起、展开/收起高度动画、
// 子项概览（实心文件夹图标排最后）、目录内排序（普通文件含图片 → 子目录）、
// 字幕合并（扩展名不带点）、目录播放按钮、图片行预览缩略图、主/副行文字层级、
// 文件夹行与文件行行距/对齐一致且目录标题字重更重、文件夹图标垂直居中、
// 副信息项中点分隔、分隔线取相邻两行较浅层（线长更长者）、按可见最深层级
// 自适应缩进步长（浅树固定 30dp / 深树相对缩进 90/最深层级，切换有动画）。
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart'
    show
        BorderRadius,
        ClipRRect,
        CustomPaint,
        CustomScrollView,
        Divider,
        EdgeInsets,
        FontWeight,
        Icon,
        IconData,
        Icons,
        Padding,
        Scaffold,
        Size,
        SizeTransition,
        Text,
        Theme,
        ValueChanged,
        ValueKey,
        Widget,
        Wrap;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/services/work/work_file_plan.dart';
import 'package:kikoe/state/downloads_state.dart';
import 'package:kikoe/ui/work/detail_original_list.dart'
    show treeIndentStepForDepth;
import 'package:kikoe/ui/work/track_list.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_downloads_state.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

/// 一段可写入本地 ASR 缓存的字幕（用于构造「已有 ASR 字幕」状态）。
SubtitleDocument asrDocument() => SubtitleDocument(
  cues: <SubtitleCue>[
    SubtitleCue(
      start: Duration.zero,
      end: const Duration(seconds: 2),
      text: '第一句 ASR 字幕',
    ),
    SubtitleCue(
      start: const Duration(seconds: 3),
      end: const Duration(seconds: 5),
      text: '第二句 ASR 字幕',
    ),
  ],
  format: SubtitleFormat.lrc,
  sourceLabel: 'ASR 生成',
);

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  String folderKey(List<String> path) => path.join('\u0000');

  /// 等待目录展开 / 收起动画（180ms）结束并完成一帧布局。
  Future<void> settleExpand(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
  }

  Future<void> pumpTree(
    WidgetTester tester,
    List<TrackNode> nodes, {
    ValueChanged<TrackNode>? onOpenImage,
    DownloadsState? downloads,
    Size? surfaceSize,
  }) async {
    await setPhoneSurface(tester);
    if (surfaceSize != null) {
      tester.view.physicalSize = surfaceSize;
      await tester.pump();
    }
    final work = TestData.work(0);
    final tracks = TrackTreeParser.parse(work, nodes);
    final plan = WorkFilePlan.build(
      nodes: nodes,
      tracks: tracks,
      preferLossless: false,
    );
    Widget home = Scaffold(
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
    );
    if (downloads != null) {
      // 就近覆盖 DownloadsState：只有这副行图标相关用例需要注入假下载状态，
      // 不改变 TestHarness 默认依赖（其 DownloadsState 未初始化、无已下载作品）。
      home = ChangeNotifierProvider<DownloadsState>.value(
        value: downloads,
        child: home,
      );
    }
    await tester.pumpWidget(harness.app(home));
    await pumpFrames(tester, count: 8);
  }

  Finder fileRow(String key) =>
      find.byKey(ValueKey<String>('detail-file-row-$key'));

  Finder folderRow(List<String> path) =>
      find.byKey(ValueKey<String>('detail-folder-row-${folderKey(path)}'));

  Finder folderIcon(List<String> path) =>
      find.byKey(ValueKey<String>('detail-folder-icon-${folderKey(path)}'));

  Finder metaAsrIcon(String key) =>
      find.byKey(ValueKey<String>('detail-file-meta-asr-$key'));

  Finder metaDownloadStatus(String key) =>
      find.byKey(ValueKey<String>('detail-file-meta-download-$key'));

  group('treeIndentStepForDepth：按可见最深层级计算整表缩进步长', () {
    test('可见最深层级 <= 3 时保持固定 30dp', () {
      for (var maxDepth = 0; maxDepth <= 3; maxDepth++) {
        expect(treeIndentStepForDepth(maxDepth), 30.0);
      }
    });

    test('可见最深层级 > 3 时步长 = 3×30 / 最深层级', () {
      expect(treeIndentStepForDepth(4), closeTo(22.5, 1e-9));
      expect(treeIndentStepForDepth(5), closeTo(18, 1e-9));
      expect(treeIndentStepForDepth(6), closeTo(15, 1e-9));
      expect(treeIndentStepForDepth(8), closeTo(11.25, 1e-9));
    });

    test('深树最深层绝对额外缩进恒为 90dp，且步长始终为正、有限', () {
      for (var maxDepth = 4; maxDepth <= 80; maxDepth++) {
        final step = treeIndentStepForDepth(maxDepth);
        expect(step, greaterThan(0));
        expect(step.isFinite, isTrue);
        expect(step.isNaN, isFalse);
        expect(maxDepth * step, closeTo(90, 1e-9));
      }
    });
  });

  testWidgets('文件夹用文件夹图标提示展开/收起（不再使用 chevron 箭头）', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 偏好目录 音频/mp3 默认展开：直接显示 3 条音频（字幕已合并）。
    expect(find.textContaining('Track1'), findsWidgets);
    expect(find.textContaining('Track3'), findsWidgets);
    // 插画目录默认收起：图片（普通文件行）不显示。
    expect(fileRow('1707990/3001'), findsNothing);

    // 展开的「音频」目录显示打开文件夹图标，收起的「插画」目录显示闭合图标。
    expect(
      tester.widget<Icon>(folderIcon(['音频'])).icon,
      Icons.folder_open_rounded,
    );
    expect(
      tester.widget<Icon>(folderIcon(['音频', '插画'])).icon,
      Icons.folder_rounded,
    );
    // 展开 / 收起只切换图标形状：两种状态使用同一颜色（onSurfaceVariant），
    // 展开态不再用 primary 高亮。
    final scheme = Theme.of(tester.element(folderIcon(['音频']))).colorScheme;
    expect(
      tester.widget<Icon>(folderIcon(['音频'])).color,
      scheme.onSurfaceVariant,
    );
    final collapsedIconColor = tester
        .widget<Icon>(folderIcon(['音频', '插画']))
        .color;
    expect(collapsedIconColor, scheme.onSurfaceVariant);
    // 整个列表不再出现 chevron 箭头。
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
    expect(find.byIcon(Icons.expand_more_rounded), findsNothing);

    // 点击「插画」文件夹行展开：图标切换为打开状态，颜色保持不变。
    await tester.tap(find.text('插画'));
    await settleExpand(tester);
    expect(fileRow('1707990/3001'), findsOneWidget);
    expect(
      tester.widget<Icon>(folderIcon(['音频', '插画'])).icon,
      Icons.folder_open_rounded,
    );
    expect(
      tester.widget<Icon>(folderIcon(['音频', '插画'])).color,
      collapsedIconColor,
    );

    // 再次点击收起：图标切回闭合状态。
    await tester.tap(find.text('插画'));
    await settleExpand(tester);
    expect(fileRow('1707990/3001'), findsNothing);
    expect(
      tester.widget<Icon>(folderIcon(['音频', '插画'])).icon,
      Icons.folder_rounded,
    );

    // mp3 文件夹可收起（音频行消失）。
    await tester.tap(find.text('mp3'));
    await settleExpand(tester);
    expect(find.textContaining('Track1'), findsNothing);
    await drainImageCacheTimers(tester);
  });

  testWidgets('文件夹行展示子项概览 Semantics（类型 + 数量）', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTree(tester, TestData.trackNodes());

    // mp3 目录直接子项：3 音频 + 3 字幕。
    expect(find.bySemanticsLabel(RegExp('3 个音频')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('3 个字幕')), findsWidgets);
    // 根「音频」目录直接子项：2 个文件夹。
    expect(find.bySemanticsLabel(RegExp('2 个文件夹')), findsWidgets);
    // 文件夹行副行保留各类型小图标；子文件夹图标为实心且排在最后。
    expect(
      find.descendant(
        of: folderRow(['音频']),
        matching: find.byIcon(Icons.folder_open_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: folderRow(['音频']),
        matching: find.byIcon(Icons.folder_outlined),
      ),
      findsNothing,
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
    final lastMixed = find.byKey(
      ValueKey<String>('detail-folder-overview-last-${folderKey(['音频'])}'),
    );
    expect(
      find.descendant(
        of: lastMixed,
        matching: find.byIcon(Icons.folder_rounded),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('子文件夹概览使用实心图标且排在音频等类型之后', (tester) async {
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
        title: '混合目录',
        children: <TrackNode>[
          audio('1/mixed-a', 'mixed.mp3'),
          TrackNode(
            type: 'folder',
            title: '子目录',
            children: <TrackNode>[audio('1/sub-a', 'sub.mp3')],
          ),
        ],
      ),
    ];
    await pumpTree(tester, nodes);

    final mixedRow = folderRow(['混合目录']);
    final lastItem = find.byKey(
      ValueKey<String>('detail-folder-overview-last-${folderKey(['混合目录'])}'),
    );
    expect(
      find.descendant(
        of: lastItem,
        matching: find.byIcon(Icons.folder_rounded),
      ),
      findsOneWidget,
    );
    // 实心文件夹图标排在音频音符图标之后（x 更靠右）。
    final audioIcon = find.descendant(
      of: mixedRow,
      matching: find.byIcon(Icons.music_note_rounded),
    );
    final folderOverviewIcon = find.descendant(
      of: lastItem,
      matching: find.byIcon(Icons.folder_rounded),
    );
    expect(
      tester.getCenter(folderOverviewIcon).dx,
      greaterThan(tester.getCenter(audioIcon).dx),
    );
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

    // 图片行在行首显示预览缩略图；类型小图标只保留在副行。
    final imageRow = fileRow('1/pic');
    final imageMeta = find.byKey(
      const ValueKey<String>('detail-file-meta-1/pic'),
    );
    expect(
      find.descendant(of: imageRow, matching: find.byType(CachedNetworkImage)),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('detail-image-thumb-1/pic')),
      findsOneWidget,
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
      find.descendant(of: imageRow, matching: find.text('pic.jpg')),
      findsOneWidget,
    );
    // 文本行只在副行显示小 description 类型图标，文件名前没有大图标。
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
    await drainImageCacheTimers(tester);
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

    // 音频副行：音符类型图标 + 合并字幕小图标（位于 vtt 前）。
    final audioMeta = find.byKey(
      const ValueKey<String>('detail-file-meta-1/a'),
    );
    iconOf('detail-file-meta-type-1/a', Icons.music_note_rounded);
    iconOf('detail-file-meta-subtitle-1/a', Icons.subtitles_rounded);
    // 合并字幕扩展名不带前导点：显示 `vtt`，不再出现 `.vtt`。
    expect(
      find.descendant(of: audioMeta, matching: find.text('vtt')),
      findsOneWidget,
    );
    expect(find.textContaining('.vtt'), findsNothing);
    // 音频副信息顺序：时长 · 大小 · 字幕图标 vtt。
    final audioMetaText = tester.widget<Text>(
      find
          .descendant(of: audioMeta, matching: find.textContaining(' · '))
          .first,
    );
    final audioMetaValue = audioMetaText.data ?? '';
    expect(audioMetaValue, contains('01:00'));
    expect(audioMetaValue, contains('1.00 KB'));
    expect(
      audioMetaValue.indexOf('01:00'),
      lessThan(audioMetaValue.indexOf('1.00 KB')),
      reason: '音频行时长应排在文件大小之前',
    );
    // 字幕项前也有中点分隔：大小文字 → `·` → 字幕图标 → vtt。
    final separator = find.descendant(of: audioMeta, matching: find.text('·'));
    expect(separator, findsOneWidget);
    final separatorCenter = tester.getCenter(separator);
    final partsRight = tester
        .getTopRight(
          find
              .descendant(of: audioMeta, matching: find.textContaining(' · '))
              .first,
        )
        .dx;
    final subtitleIconCenter = tester.getCenter(
      find.byKey(const ValueKey<String>('detail-file-meta-subtitle-1/a')),
    );
    final extTextCenter = tester.getCenter(
      find.descendant(of: audioMeta, matching: find.text('vtt')),
    );
    expect(partsRight, lessThan(separatorCenter.dx));
    expect(separatorCenter.dx, lessThan(subtitleIconCenter.dx));
    expect(subtitleIconCenter.dx, lessThan(extTextCenter.dx));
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

    // 文本副行：description 小图标（大小在前，无时长）。
    iconOf('detail-file-meta-type-1/doc', Icons.description_rounded);
    final docMeta = find.byKey(
      const ValueKey<String>('detail-file-meta-1/doc'),
    );
    expect(
      find.descendant(of: docMeta, matching: find.text('32 B')),
      findsOneWidget,
    );
    // 图片副行：image 小图标（大小在前）。
    iconOf('detail-file-meta-type-1/pic', Icons.image_rounded);
    await drainImageCacheTimers(tester);
  });

  testWidgets('同目录字幕合并：音频副行出现 vtt 与字幕小图标，字幕行不再独立', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 字幕 1707990/2001 不再有独立行。
    expect(fileRow('1707990/2001'), findsNothing);
    // 音频 1707990/1001 的灰字副行包含合并的字幕扩展名（不带前导点）。
    final meta = find.byKey(
      const ValueKey<String>('detail-file-meta-1707990/1001'),
    );
    expect(meta, findsOneWidget);
    expect(
      find.descendant(of: meta, matching: find.text('vtt')),
      findsOneWidget,
    );
    expect(find.textContaining('.vtt'), findsNothing);
    // 字幕信息前有中点分隔，且字幕小图标位于 `vtt` 之前。
    expect(find.descendant(of: meta, matching: find.text('·')), findsOneWidget);
    final subtitleIconFinder = find.byKey(
      const ValueKey<String>('detail-file-meta-subtitle-1707990/1001'),
    );
    expect(
      find
          .descendant(of: meta, matching: find.textContaining(' · '))
          .evaluate()
          .length,
      1,
    );
    final subtitleIcon = tester.widget<Icon>(subtitleIconFinder);
    expect(subtitleIcon.icon, Icons.subtitles_rounded);
    expect(subtitleIcon.size, 12);
    expect(
      tester.getCenter(subtitleIconFinder).dx,
      lessThan(
        tester
            .getCenter(find.descendant(of: meta, matching: find.text('vtt')))
            .dx,
      ),
    );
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

  testWidgets('文件夹播放按钮：不带外圈的播放键，播放该目录直接音频子项', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 根「音频」目录没有直接音频 → 无播放按钮。
    final rootFolder = folderKey(['音频']);
    expect(
      find.byKey(ValueKey<String>('detail-folder-play-$rootFolder')),
      findsNothing,
    );

    // mp3 目录有 3 个直接音频 → 有播放按钮，图标为无外圈播放键。
    final mp3Folder = folderKey(['音频', 'mp3']);
    final playButton = find.byKey(
      ValueKey<String>('detail-folder-play-$mp3Folder'),
    );
    expect(playButton, findsOneWidget);
    expect(find.byTooltip('播放该目录音频'), findsWidgets);
    final playIcon = tester.widget<Icon>(
      find.descendant(of: playButton, matching: find.byType(Icon)),
    );
    expect(playIcon.icon, Icons.play_arrow_rounded);
    expect(find.byIcon(Icons.play_circle_outline_rounded), findsNothing);

    await tester.tap(playButton);
    await tester.pump();
    await pumpFrames(tester, count: 6);

    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks.length, 3);
    expect(harness.playback.current, isNotNull);
    expect(harness.playback.current!.trackKey, '1707990/1001');
    expect(harness.playbackSource.playlistName, isNull);
  });

  testWidgets('图片文件行：行首 40dp 圆角预览缩略图，缩进与目录层级对齐', (tester) async {
    await pumpTree(tester, TestData.trackNodes());
    await tester.tap(find.text('插画'));
    await settleExpand(tester);

    final thumb = find.byKey(
      const ValueKey<String>('detail-image-thumb-1707990/3001'),
    );
    expect(thumb, findsOneWidget);
    expect(tester.getSize(thumb), const Size(40, 40));
    // 圆角小图。
    final clip = tester.widget<ClipRRect>(
      find.descendant(of: thumb, matching: find.byType(ClipRRect)),
    );
    expect(clip.borderRadius, BorderRadius.circular(6));
    // 懒加载走 CachedNetworkImage（失败时显示占位图标）。
    expect(
      find.descendant(of: thumb, matching: find.byType(CachedNetworkImage)),
      findsOneWidget,
    );
    // 预览图在行首：与上级文件夹名（缩进 + 图标 + 间距）左对齐。
    final thumbLeft = tester.getTopLeft(thumb).dx;
    final folderNameLeft = tester.getTopLeft(find.text('插画')).dx;
    expect(thumbLeft, closeTo(folderNameLeft, 0.01));
    // 文件名/副行在预览图右侧。
    final imageRow = fileRow('1707990/3001');
    expect(
      tester.getTopLeft(find.text('封面.jpg')).dx,
      greaterThan(tester.getTopRight(thumb).dx),
    );
    expect(
      find.descendant(of: imageRow, matching: find.text('封面.jpg')),
      findsOneWidget,
    );
    await drainImageCacheTimers(tester);
  });

  testWidgets('图片行点击仍打开图集（预览缩略图不改变点击行为）', (tester) async {
    TrackNode? openedImage;
    await pumpTree(
      tester,
      TestData.trackNodes(),
      onOpenImage: (node) => openedImage = node,
    );
    await tester.tap(find.text('插画'));
    await settleExpand(tester);

    final row = fileRow('1707990/3001');
    expect(row, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('detail-image-card-1707990/3001')),
      findsNothing,
    );
    await tester.tap(row);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(openedImage?.key, '1707990/3001');
    await drainImageCacheTimers(tester);
  });

  testWidgets('文件主行与副信息行在字号/字重/颜色上有明显区分', (tester) async {
    final nodes = <TrackNode>[
      TrackNode(
        type: 'audio',
        hash: '1/a',
        title: 'a.mp3',
        workId: 1,
        workTitle: '作品',
        mediaStreamUrl: 'https://example.com/a.mp3',
        durationSeconds: 60,
        sizeBytes: 1024,
      ),
    ];
    await pumpTree(tester, nodes);

    final row = fileRow('1/a');
    final scheme = Theme.of(tester.element(row)).colorScheme;
    final mainText = tester.widget<Text>(
      find.descendant(of: row, matching: find.text('a.mp3')),
    );
    expect(mainText.style?.fontSize, 14);
    expect(mainText.style?.fontWeight, FontWeight.w500);
    expect(mainText.style?.color, scheme.onSurface);
    expect(mainText.softWrap, isTrue);

    final meta = find.byKey(const ValueKey<String>('detail-file-meta-1/a'));
    final metaText = tester.widget<Text>(
      find.descendant(of: meta, matching: find.textContaining(' · ')),
    );
    expect(metaText.style?.fontSize, 11.5);
    expect(metaText.style?.color, scheme.onSurfaceVariant);
  });

  testWidgets('文件夹行复用文件行行距/对齐：目录标题字重更重、图标整行垂直居中', (tester) async {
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
      TrackNode(
        type: 'folder',
        title: '目录',
        children: <TrackNode>[
          TrackNode(
            type: 'image',
            hash: '1/pic',
            title: 'pic.jpg',
            workId: 1,
            mediaStreamUrl: 'https://example.com/pic.jpg',
            sizeBytes: 2048,
          ),
        ],
      ),
    ];
    await pumpTree(tester, nodes);
    await tester.tap(find.text('目录'));
    await settleExpand(tester);

    final file = fileRow('1/a');
    final folder = folderRow(['目录']);
    expect(file, findsOneWidget);
    expect(folder, findsOneWidget);

    EdgeInsets paddingOf(Finder row) {
      final finder = find.descendant(of: row, matching: find.byType(Padding));
      expect(finder, findsOneWidget);
      return tester.widget<Padding>(finder).padding as EdgeInsets;
    }

    // 上下内边距与文件行一致（左侧按各自缩进）。
    final filePadding = paddingOf(file);
    final folderPadding = paddingOf(folder);
    expect(filePadding.top, 6);
    expect(filePadding.bottom, 6);
    expect(folderPadding.top, filePadding.top);
    expect(folderPadding.bottom, filePadding.bottom);
    expect(folderPadding.left, filePadding.left);
    // 主行 + 副行的结构相同，整行高度也一致。
    expect(
      tester.getSize(folder).height,
      closeTo(tester.getSize(file).height, 0.01),
    );

    // 主行字号/行高/颜色一致，文件夹（目录）标题字重比文件标题更重。
    final fileTitle = tester.widget<Text>(
      find.descendant(of: file, matching: find.text('a.mp3')),
    );
    final folderTitle = tester.widget<Text>(
      find.descendant(of: folder, matching: find.text('目录')),
    );
    expect(folderTitle.style?.fontSize, fileTitle.style?.fontSize);
    expect(folderTitle.style?.height, fileTitle.style?.height);
    expect(folderTitle.style?.color, fileTitle.style?.color);
    expect(fileTitle.style?.fontWeight, FontWeight.w500);
    expect(folderTitle.style?.fontWeight, FontWeight.w600);
    expect(
      folderTitle.style!.fontWeight!.value,
      greaterThan(fileTitle.style!.fontWeight!.value),
      reason: '目录属于更高层级，标题字重应大于文件行',
    );

    // 行首文件夹图标在整行（含副行）中垂直居中，不再顶部对齐。
    final iconCenter = tester.getCenter(folderIcon(['目录']));
    final rowCenter = tester.getCenter(folder);
    expect(
      (iconCenter.dy - rowCenter.dy).abs(),
      lessThan(1.5),
      reason: '文件夹图标应与整行内容垂直居中',
    );

    // 图片行与文件/文件夹行共用同一套分隔线缩进规则：
    // 父目录行(0) → 图片行(1) 取较浅的父层；图片行是最后一行按自身层级收尾。
    Divider dividerOf(String key) => tester.widget<Divider>(
      find.byKey(ValueKey<String>('detail-row-divider-$key')),
    );
    expect(dividerOf(folderKey(['目录'])).indent, 16);
    expect(dividerOf('1/pic').indent, 16 + 30);
    await drainImageCacheTimers(tester);
  });

  testWidgets('分隔线缩进取相邻两行中较浅的一层（线长取两行中更长者）', (tester) async {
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
      // 根目录放 3 条音频，成为「偏好版本目录」→ 「目录」默认收起，需先展开。
      audio('1/root-a', 'root-a.mp3'),
      audio('1/root-b', 'root-b.mp3'),
      audio('1/root-c', 'root-c.mp3'),
      TrackNode(
        type: 'folder',
        title: '目录',
        children: <TrackNode>[
          audio('1/child-a', 'child-a.mp3'),
          audio('1/child-b', 'child-b.mp3'),
        ],
      ),
      TrackNode(type: 'folder', title: '空目录'),
    ];
    await pumpTree(tester, nodes);
    // 偏好目录为根目录：文件夹默认收起，先展开。
    await tester.tap(find.text('目录'));
    await settleExpand(tester);

    Divider dividerOf(String key) => tester.widget<Divider>(
      find.byKey(ValueKey<String>('detail-row-divider-$key')),
    );
    const baseIndent = 16.0;
    const indentStep = 30.0;

    // 行序列：root-a(0) → root-b(0) → root-c(0) → 目录(0) →
    // child-a(1) → child-b(1) → 空目录(0)。
    // 根文件 → 根文件：两行都在第 0 层。
    expect(dividerOf('1/root-a').indent, baseIndent);
    // 根文件 → 根文件夹：两行都在第 0 层。
    expect(dividerOf('1/root-c').indent, baseIndent);
    // 父文件夹行（0 层）之后是子文件（1 层）：取较浅的父层（线更长），
    // 父行下方分隔线覆盖父行且不进入子行缩进区。
    expect(dividerOf(folderKey(['目录'])).indent, baseIndent);
    // 两个同层子文件之间：取第 1 层。
    expect(dividerOf('1/child-a').indent, baseIndent + indentStep);
    // 子文件（1 层）→ 下一个根文件夹（0 层）：仍取较浅的根层，
    // 让子行下方的分隔线也能覆盖子行。
    expect(dividerOf('1/child-b').indent, baseIndent);
    // 最后一行没有下一行，按自身层级收尾。
    expect(dividerOf(folderKey(['空目录'])).indent, baseIndent);
  });

  testWidgets('8 层深层目录：相对缩进（每层 90/8=11.25dp）、无树形引导线且无 overflow', (
    tester,
  ) async {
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

    // 可见最深层级 8 → 相对步长 90/8 = 11.25dp，各层等距递增、不再封顶：
    // L8(第 0 层) → L2(第 6 层) → L1(第 7 层)，相邻层差恒为 11.25dp。
    final deepestStep = treeIndentStepForDepth(8);
    expect(deepestStep, closeTo(11.25, 1e-9));
    final l8Left = tester.getTopLeft(find.text('L8')).dx;
    final l2Left = tester.getTopLeft(find.text('L2')).dx;
    final l1Left = tester.getTopLeft(find.text('L1')).dx;
    expect(l2Left - l8Left, closeTo(6 * deepestStep, 0.01));
    expect(l1Left - l2Left, closeTo(deepestStep, 0.01));
    expect(l1Left, greaterThan(l2Left));
    // 最深行（第 8 层）内容左缩进 = 16 + 90 = 106。
    expect(tester.getTopLeft(find.text('deep.mp3')).dx, closeTo(16 + 90, 0.01));
  });

  testWidgets('目录行展开 / 收起有高度动画（SliverAnimatedList + SizeTransition）', (
    tester,
  ) async {
    await pumpTree(tester, TestData.trackNodes());
    final imageRow = fileRow('1707990/3001');
    expect(imageRow, findsNothing);

    // 展开：行被插入并随动画逐步长高（量 SizeTransition 外壳高度）。
    await tester.tap(find.text('插画'));
    await tester.pump();
    expect(imageRow, findsOneWidget);
    Finder animatedRow() => find
        .ancestor(of: imageRow, matching: find.byType(SizeTransition))
        .first;
    final startHeight = tester.getSize(animatedRow()).height;
    await tester.pump(const Duration(milliseconds: 90));
    final midHeight = tester.getSize(animatedRow()).height;
    await tester.pump(const Duration(milliseconds: 160));
    final endHeight = tester.getSize(animatedRow()).height;
    expect(startHeight, lessThan(endHeight));
    expect(midHeight, greaterThan(startHeight));
    expect(endHeight, greaterThan(midHeight));
    expect(endHeight, greaterThan(0));

    // 收起：行先收缩（动画期间仍在），动画结束后才移除。
    await tester.tap(find.text('插画'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(imageRow, findsOneWidget);
    expect(tester.getSize(animatedRow()).height, greaterThan(0));
    await settleExpand(tester);
    expect(imageRow, findsNothing);
    await drainImageCacheTimers(tester);
  });

  testWidgets('深层目录（6 层）：整表相对缩进每层 15dp、最深层额外缩进 90dp', (tester) async {
    TrackNode audio(String hash, String title) => TrackNode(
      type: 'audio',
      hash: hash,
      title: title,
      workId: 9,
      workTitle: '深层',
      mediaStreamUrl: 'https://example.com/$hash.mp3',
      durationSeconds: 30,
    );
    TrackNode folder(String title, List<TrackNode> children) =>
        TrackNode(type: 'folder', title: title, children: children);
    final nodes = <TrackNode>[
      folder('L0', [
        folder('L1', [
          folder('L2', [
            folder('L3', [
              folder('L4', [
                folder('L5', [audio('9/deep', 'deep.mp3')]),
              ]),
            ]),
          ]),
        ]),
      ]),
    ];
    await pumpTree(tester, nodes);

    // 偏好目录 L5（直接含音频）默认展开整条链路：可见最深层级 6 → 步长 15。
    expect(find.text('deep.mp3'), findsOneWidget);
    final relativeStep = treeIndentStepForDepth(6);
    expect(relativeStep, closeTo(15, 1e-9));

    double folderNameLeft(String title) =>
        tester.getTopLeft(find.text(title)).dx;
    // 相邻两层文件夹名左偏移差 = 相对缩进步长 15dp（L0..L5 共 6 层文件夹）。
    for (var depth = 0; depth < 5; depth++) {
      final current = folderNameLeft('L$depth');
      final next = folderNameLeft('L${depth + 1}');
      expect(
        next - current,
        closeTo(relativeStep, 0.01),
        reason: '第 ${depth + 1} 层与第 $depth 层应使用同一步长',
      );
    }
    // 根层文件夹名左偏移 = 基础缩进 16 + 图标 20 + 间距 10。
    expect(folderNameLeft('L0'), closeTo(16 + 30, 0.01));

    // 最深文件行（第 6 层）内容左缩进 = 根层 16 + 3 个固定步长（90）= 106。
    expect(tester.getTopLeft(find.text('deep.mp3')).dx, closeTo(16 + 90, 0.01));
    final deepestPadding = find.descendant(
      of: fileRow('9/deep'),
      matching: find.byType(Padding),
    );
    expect(deepestPadding, findsOneWidget);
    expect(
      (tester.widget<Padding>(deepestPadding).padding as EdgeInsets).left,
      closeTo(16 + 90, 0.01),
    );

    // 分隔线使用同一步长：L5 行下方取较浅层（5）→ 16 + 5×15；最后一行按
    // 自身层级收尾 → 16 + 6×15 = 106。
    Divider dividerOf(String key) => tester.widget<Divider>(
      find.byKey(ValueKey<String>('detail-row-divider-$key')),
    );
    expect(
      dividerOf(folderKey(['L0', 'L1', 'L2', 'L3', 'L4', 'L5'])).indent,
      closeTo(16 + 5 * 15, 0.01),
    );
    expect(dividerOf('9/deep').indent, closeTo(16 + 90, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('浅层目录（可见最深层级 <= 3）：仍使用固定 30dp 缩进', (tester) async {
    await pumpTree(tester, TestData.trackNodes());

    // 偏好目录 音频/mp3 默认展开：可见最深层级 2 → 固定步长 30dp。
    final rootLeft = tester.getTopLeft(find.text('音频')).dx;
    final mp3Left = tester.getTopLeft(find.text('mp3')).dx;
    expect(rootLeft, closeTo(16 + 30, 0.01));
    expect(mp3Left - rootLeft, closeTo(30, 0.01));

    // 展开「插画」：最深仍为第 2 层，图片行预览图左缩进 = 16 + 2×30，
    // 与第 1 层文件夹名（缩进 + 图标 + 间距）左对齐。
    await tester.tap(find.text('插画'));
    await settleExpand(tester);
    final thumbLeft = tester
        .getTopLeft(
          find.byKey(const ValueKey<String>('detail-image-thumb-1707990/3001')),
        )
        .dx;
    expect(thumbLeft, closeTo(16 + 2 * 30, 0.01));
    expect(thumbLeft, closeTo(tester.getTopLeft(find.text('插画')).dx, 0.01));
    await drainImageCacheTimers(tester);
  });

  testWidgets('可见最深层级变化时缩进步长在 180ms 内平滑过渡（不跳变）', (tester) async {
    TrackNode audio(String hash, String title) => TrackNode(
      type: 'audio',
      hash: hash,
      title: title,
      workId: 9,
      workTitle: '深层',
      mediaStreamUrl: 'https://example.com/$hash.mp3',
      durationSeconds: 30,
    );
    TrackNode folder(String title, List<TrackNode> children) =>
        TrackNode(type: 'folder', title: title, children: children);
    final nodes = <TrackNode>[
      folder('L0', [
        folder('L1', [
          folder('L2', [
            folder('L3', [
              audio('9/a', 'a.mp3'),
              folder('L4', [audio('9/b', 'b.mp3')]),
            ]),
          ]),
        ]),
      ]),
    ];
    await pumpTree(tester, nodes);

    // 偏好目录 L3（直接含音频）：可见最深层级 4 → 步长 90/4 = 22.5。
    expect(find.text('b.mp3'), findsNothing);
    double folderNameLeft(String title) =>
        tester.getTopLeft(find.text(title)).dx;
    expect(folderNameLeft('L1'), closeTo(16 + 22.5 + 30, 0.01));
    expect(folderNameLeft('L2') - folderNameLeft('L1'), closeTo(22.5, 0.01));

    Divider dividerOf(String key) => tester.widget<Divider>(
      find.byKey(ValueKey<String>('detail-row-divider-$key')),
    );
    final l2DividerKey = folderKey(['L0', 'L1', 'L2']);
    expect(dividerOf(l2DividerKey).indent, closeTo(16 + 2 * 22.5, 0.01));

    // 展开 L4：可见最深层级 5 → 新步长 90/5 = 18，整表缩进平滑收缩。
    await tester.tap(find.text('L4'));
    await tester.pump();
    expect(find.text('b.mp3'), findsOneWidget);
    final oldL2Left = 16 + 2 * 22.5 + 30;
    final newL2Left = 16 + 2 * 18 + 30;
    // 约 90ms（动画中点）时缩进介于旧 / 新步长之间，而不是直接跳到新位置。
    await tester.pump(const Duration(milliseconds: 90));
    final midL2Left = folderNameLeft('L2');
    expect(midL2Left, lessThan(oldL2Left));
    expect(midL2Left, greaterThan(newL2Left));
    // 分隔线缩进同样在过渡中，动画结束后与新步长一致。
    final midDividerIndent = dividerOf(l2DividerKey).indent;
    expect(midDividerIndent, lessThan(16 + 2 * 22.5));
    expect(midDividerIndent, greaterThan(16 + 2 * 18));

    // 180ms 动画结束后整表使用新步长 18dp。
    await tester.pump(const Duration(milliseconds: 200));
    expect(folderNameLeft('L0'), closeTo(16 + 30, 0.01));
    expect(folderNameLeft('L1'), closeTo(16 + 18 + 30, 0.01));
    expect(folderNameLeft('L2'), closeTo(newL2Left, 0.01));
    expect(dividerOf(l2DividerKey).indent, closeTo(16 + 2 * 18, 0.01));
    expect(tester.takeException(), isNull);
  });

  // ---------------------------------------------------------------------------
  // 副行状态小图标：「已有 ASR 字幕」/ 下载状态内联
  // ---------------------------------------------------------------------------

  testWidgets('音频副行：已完成 ASR 任务显示「已有 ASR 字幕」小图标（其它曲目/其它作品不显示）', (tester) async {
    await tester.runAsync(() async {
      // 当前作品 + 该主文件名音频已有 ASR 任务（status = done）。
      await harness.asr.importLyrics(
        workId: 1707990,
        workTitle: TestData.work(0).title,
        trackTitle: 'Track1 第1轨',
        document: asrDocument(),
      );
      // 其它作品里与当前作品 Track2 同主文件名的曲目生成过 ASR：
      // 作品 id 不匹配，不能串到当前详情页。
      await harness.asr.importLyrics(
        workId: 1707992,
        workTitle: TestData.work(2).title,
        trackTitle: 'Track2 第2轨',
        document: asrDocument(),
      );
    });
    await pumpTree(tester, TestData.trackNodes());

    final asrIcon = metaAsrIcon('1707990/1001');
    expect(asrIcon, findsOneWidget);
    final icon = tester.widget<Icon>(asrIcon);
    expect(icon.icon, Icons.graphic_eq_rounded);
    expect(icon.size, 12);
    // 与「已下载」同属状态图标，使用 primary 强调色。
    expect(icon.color, Theme.of(tester.element(asrIcon)).colorScheme.primary);
    // Tooltip 文案 + 位于副信息 Wrap 内、合并字幕 `vtt` 之后。
    expect(find.byTooltip('已有 ASR 字幕'), findsOneWidget);
    expect(
      find.ancestor(of: asrIcon, matching: find.byType(Wrap)),
      findsOneWidget,
    );
    final meta = find.byKey(
      const ValueKey<String>('detail-file-meta-1707990/1001'),
    );
    expect(find.descendant(of: meta, matching: asrIcon), findsOneWidget);
    final vttRight = tester
        .getTopRight(find.descendant(of: meta, matching: find.text('vtt')))
        .dx;
    expect(tester.getCenter(asrIcon).dx, greaterThan(vttRight));

    // 没有 ASR 的音频（同作品其它主文件名 / 其它作品同名任务）都不显示图标。
    expect(metaAsrIcon('1707990/1002'), findsNothing);
    expect(metaAsrIcon('1707990/1003'), findsNothing);
  });

  testWidgets('音频副行：ASR 生效范围排除的同主文件名变种不显示小图标', (tester) async {
    final nodes = <TrackNode>[
      TrackNode(
        type: 'audio',
        hash: '1/mp3',
        title: 'Track1 第1轨.mp3',
        workId: 1707990,
        workTitle: '作品',
        mediaStreamUrl: 'https://example.com/a.mp3',
        durationSeconds: 60,
        sizeBytes: 1024,
      ),
      TrackNode(
        type: 'audio',
        hash: '1/wav',
        title: 'Track1 第1轨.wav',
        workId: 1707990,
        workTitle: '作品',
        mediaStreamUrl: 'https://example.com/a.wav',
        durationSeconds: 60,
        sizeBytes: 2048,
      ),
    ];
    await tester.runAsync(() async {
      await harness.asr.importLyrics(
        workId: 1707990,
        workTitle: TestData.work(0).title,
        trackTitle: 'Track1 第1轨',
        document: asrDocument(),
      );
      // 生效音频范围只保留 mp3 变种：wav 变种虽然是同主文件名也不应显示。
      final updated = await harness.asr.updateScope(
        workId: 1707990,
        lyricKey: 'track1 第1轨',
        includedTrackKeys: const <String>['1/mp3'],
      );
      expect(updated, isTrue);
      await harness.asr.refreshSubtitleEntries();
    });
    expect(harness.asr.subtitleEntriesLoaded, isTrue);

    await pumpTree(tester, nodes);
    expect(metaAsrIcon('1/mp3'), findsOneWidget);
    expect(metaAsrIcon('1/wav'), findsNothing);
    expect(find.byTooltip('已有 ASR 字幕'), findsOneWidget);
  });

  testWidgets('音频副行：字幕列表已加载但没有同 key 条目时回退到已完成任务', (tester) async {
    final nodes = <TrackNode>[
      TrackNode(
        type: 'audio',
        hash: '1/job-only',
        title: 'Track9 第9轨.mp3',
        workId: 1707990,
        workTitle: '作品',
        mediaStreamUrl: 'https://example.com/job-only.mp3',
        durationSeconds: 60,
        sizeBytes: 1024,
      ),
    ];
    await tester.runAsync(() async {
      await harness.asr.importLyrics(
        workId: 1707990,
        workTitle: TestData.work(0).title,
        trackTitle: 'Track9 第9轨',
        document: asrDocument(),
      );
      // 模拟字幕文件被编辑/删除：扫描列表里没有该条目，但任务记录仍为已完成。
      await harness.services.lyricCache.deleteAsr(1707990, 'track9 第9轨');
      await harness.asr.refreshSubtitleEntries();
      expect(harness.asr.subtitleEntriesLoaded, isTrue);
      expect(
        harness.asr.subtitleEntries.where(
          (entry) => entry.workId == 1707990 && entry.lyricKey == 'track9 第9轨',
        ),
        isEmpty,
      );
    });

    await pumpTree(tester, nodes);
    expect(metaAsrIcon('1/job-only'), findsOneWidget);
  });

  testWidgets('音频副行：已下载图标内联在灰字 Wrap 内（不再贴行尾右侧）', (tester) async {
    final downloads = FakeDownloadsState(
      harness.services,
      fakeDownloadedWorks: [TestData.downloadedWork()],
    );
    addTearDown(downloads.dispose);
    // 用加宽的行面：布局与字体度量无关，任何测试字体下副行内容都不会填满整行，
    // 才能稳定断言「下载图标跟随内容而非贴行尾右对齐」。
    await pumpTree(
      tester,
      TestData.trackNodes(),
      downloads: downloads,
      surfaceSize: const Size(1000, 844),
    );

    // 状态图标整体位于副信息 Wrap 内（与类型/字幕图标同一行内联内容）。
    final meta = find.byKey(
      const ValueKey<String>('detail-file-meta-1707990/1001'),
    );
    final download = metaDownloadStatus('1707990/1001');
    expect(download, findsOneWidget);
    expect(find.descendant(of: meta, matching: download), findsOneWidget);
    expect(
      find.ancestor(of: download, matching: find.byType(Wrap)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: download,
        matching: find.byIcon(Icons.download_done_rounded),
      ),
      findsOneWidget,
    );
    // 位置：仍在合并字幕 vtt 之后，但离行尾有明显留白（不再贴右边缘）。
    final vttRight = tester
        .getTopRight(find.descendant(of: meta, matching: find.text('vtt')))
        .dx;
    final iconRect = tester.getRect(download);
    final metaRect = tester.getRect(meta);
    expect(iconRect.left, greaterThan(vttRight));
    expect(iconRect.right, lessThan(metaRect.right - 80));

    // row 1002 同样已下载 → 两枚「已下载」图标；row 1003 未下载不显示。
    expect(metaDownloadStatus('1707990/1002'), findsOneWidget);
    expect(find.byIcon(Icons.download_done_rounded), findsNWidgets(2));
    final notDownloaded = metaDownloadStatus('1707990/1003');
    expect(notDownloaded, findsOneWidget);
    expect(
      find.descendant(
        of: notDownloaded,
        matching: find.byIcon(Icons.download_done_rounded),
      ),
      findsNothing,
    );
  });
}
