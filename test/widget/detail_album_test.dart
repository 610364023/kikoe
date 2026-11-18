import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/ui/work/detail_album_list.dart';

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

  final work = TestData.work(0);
  final defaultTracks = TestData.playableTracks(forWork: work);

  List<PlaylistEntry> entries() => [
    PlaylistEntry(
      workId: work.id,
      workTitle: work.title,
      workNo: work.nsfw ? 'RJ00000000' : 'RJ00000000',
      trackKey: '${work.id}/custom-0',
      trackTitle: '自定义曲目 A',
      url: 'https://example.com/a.mp3',
      duration: const Duration(seconds: 61),
    ),
    PlaylistEntry(
      workId: work.id,
      workTitle: work.title,
      workNo: work.nsfw ? 'RJ00000000' : 'RJ00000000',
      trackKey: '${work.id}/custom-1',
      trackTitle: '自定义曲目 B',
      url: 'https://example.com/b.mp3',
      duration: const Duration(seconds: 62),
    ),
  ];

  DedicatedPlaylist playlist() => DedicatedPlaylist(
    id: 'pl-1',
    name: '我的专辑列表',
    workId: work.id,
    workTitle: work.title,
    entries: entries(),
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  Future<void> pumpAlbum(
    WidgetTester tester, {
    required List<PlayableTrack> tracks,
    required List<DedicatedPlaylist> playlists,
  }) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: SingleChildScrollView(
            child: AlbumPlaylistList(
              work: work,
              defaultTracks: tracks,
              playlists: playlists,
              showOriginalNames: true,
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 6);
    await settleRealAsync(tester, ms: 40);
  }

  testWidgets('无命名播放列表时仍显示默认列表：无序号条目、无标题行、可播放', (tester) async {
    await pumpAlbum(tester, tracks: defaultTracks, playlists: const []);

    expect(defaultTracks, isNotEmpty);
    for (var i = 0; i < defaultTracks.length; i++) {
      final row = find.byKey(ValueKey<String>('album-default-track-$i'));
      expect(row, findsOneWidget);
      // 默认列表不显示序号：行内不存在「1.」「2.」等编号文本。
      expect(
        find.descendant(of: row, matching: find.text('${i + 1}.')),
        findsNothing,
      );
    }
    // 默认列表无标题行 / 播放全部 / 更多菜单，也不出现空状态。
    expect(find.text('默认列表'), findsNothing);
    expect(find.text('暂无播放列表'), findsNothing);
    expect(find.textContaining(' 项'), findsNothing);
    expect(find.byIcon(Icons.play_circle_fill_rounded), findsNothing);
    expect(find.byIcon(Icons.more_vert_rounded), findsNothing);

    // 点击第 2 条：播放整个默认列表并定位到该条。
    harness.playbackSource.setPlaylistName('旧列表');
    await tester.tap(
      find.byKey(const ValueKey<String>('album-default-track-1')),
    );
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks, defaultTracks);
    expect(harness.playback.currentIndex, 1);
    expect(harness.playbackSource.playlistName, isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('有命名播放列表时默认列表置顶、命名卡片在其下', (tester) async {
    final named = playlist();
    await pumpAlbum(tester, tracks: defaultTracks, playlists: [named]);

    expect(
      find.byKey(const ValueKey<String>('album-default-track-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey<String>('album-playlist-${named.id}')),
      findsOneWidget,
    );
    expect(find.text(named.name), findsOneWidget);
    expect(find.text('我的专辑列表'), findsOneWidget);
    final defaultTop = tester
        .getTopLeft(find.byKey(const ValueKey<String>('album-default-track-0')))
        .dy;
    final cardTop = tester
        .getTopLeft(find.byKey(ValueKey<String>('album-playlist-${named.id}')))
        .dy;
    expect(defaultTop, lessThan(cardTop));

    // 命名列表条目点击仍从该条播放，并记录播放来源列表名。
    await tester.tap(find.byKey(ValueKey<String>('album-track-${named.id}-1')));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(harness.playback.calls, contains('playQueue'));
    expect(harness.playback.queue.length, 2);
    expect(harness.playback.currentIndex, 1);
    expect(harness.playbackSource.playlistName, named.name);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('默认列表无序号且标题左对齐；命名列表保留序号（字号 15、灰色、基线对齐）', (
    tester,
  ) async {
    final named = playlist();
    await pumpAlbum(tester, tracks: defaultTracks, playlists: [named]);

    // 默认列表：不显示序号；标题与下方命名列表卡片标题左边缘对齐。
    final defaultRow = find.byKey(
      const ValueKey<String>('album-default-track-0'),
    );
    expect(defaultRow, findsOneWidget);
    expect(
      find.descendant(of: defaultRow, matching: find.text('1.')),
      findsNothing,
    );
    final defaultTitleLeft = tester
        .getTopLeft(find.text(defaultTracks.first.title))
        .dx;
    final cardTitleLeft = tester.getTopLeft(find.text(named.name)).dx;
    expect(defaultTitleLeft, cardTitleLeft);

    // 无序号行的行高与命名列表序号行一致（移除序号不改变行高）。
    final namedRow = find.byKey(
      ValueKey<String>('album-track-${named.id}-1'),
    );
    expect(
      tester.getSize(defaultRow).height,
      tester.getSize(namedRow).height,
    );

    // 命名列表：序号样式与基线对齐保持原状。
    final numberFinder = find.descendant(
      of: namedRow,
      matching: find.text('2.'),
    );
    expect(numberFinder, findsOneWidget);
    final numberText = tester.widget<Text>(numberFinder);
    final context = tester.element(namedRow);
    final scheme = Theme.of(context).colorScheme;
    expect(numberText.style?.fontSize, 15);
    expect(numberText.style?.color, scheme.onSurfaceVariant);

    final rowWidget = tester.widget<Row>(
      find.ancestor(of: numberFinder, matching: find.byType(Row)).first,
    );
    expect(rowWidget.crossAxisAlignment, CrossAxisAlignment.baseline);
    expect(rowWidget.textBaseline, TextBaseline.alphabetic);
  });

  testWidgets('默认列表与命名列表都为空时保持原空状态', (tester) async {
    await pumpAlbum(tester, tracks: const [], playlists: const []);

    expect(find.text('暂无播放列表'), findsOneWidget);
    expect(find.text('长按原始文件多选，即可新建该作品的播放列表'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('album-default-track-0')),
      findsNothing,
    );
  });
}
