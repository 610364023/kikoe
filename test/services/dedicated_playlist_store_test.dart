import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/dedicated_playlist.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';

import '../helpers/test_env.dart';

PlaylistEntry _entry(
  String trackKey, {
  int workId = 1,
  String workTitle = '测试作品',
  String trackTitle = '测试曲目',
  Duration duration = const Duration(seconds: 60),
  String? localPath,
}) {
  return PlaylistEntry(
    workId: workId,
    workTitle: workTitle,
    workNo: 'RJ${workId.toString().padLeft(8, '0')}',
    trackKey: trackKey,
    trackTitle: trackTitle,
    url: '/api/media/stream/$workId/$trackKey',
    localPath: localPath,
    duration: duration,
  );
}

List<String> _keys(DedicatedPlaylist playlist) => [
  for (final entry in playlist.entries) entry.trackKey,
];

void main() {
  late DedicatedPlaylistStore store;

  setUp(() async {
    await setUpTestEnvironment();
    store = DedicatedPlaylistStore();
    await store.initialize();
  });

  tearDown(() {
    store.dispose();
  });

  group('初始化与创建', () {
    test('空存储初始化后 loaded=true 且无列表', () {
      expect(store.loaded, isTrue);
      expect(store.playlistCount, 0);
      expect(store.playlists, isEmpty);
      expect(store.crossWorkPlaylists, isEmpty);
    });

    test('createPlaylist：名称 trim、条目去重、插到最前', () async {
      final a = _entry('a');
      final b = _entry('b');
      final playlist = await store.createPlaylist(
        name: '  我的列表  ',
        entries: [a, b, a],
      );

      expect(playlist.name, '我的列表');
      expect(playlist.workId, isNull);
      expect(playlist.workTitle, '');
      expect(playlist.isWorkScoped, isFalse);
      expect(playlist.entries.length, 2);
      expect(_keys(playlist), ['a', 'b']);
      expect(playlist.totalDuration, const Duration(seconds: 120));
      expect(playlist.containsTrack('a'), isTrue);
      expect(playlist.containsTrack('z'), isFalse);
      expect(playlist.indexOfTrack('b'), 1);

      expect(store.playlistCount, 1);
      expect(store.playlistById(playlist.id)?.name, '我的列表');
      expect(store.playlists.first.id, playlist.id);
    });

    test('createPlaylist 忽略空 trackKey 条目', () async {
      await store.createPlaylist(
        name: '过滤空条目',
        entries: [_entry(''), _entry('a'), _entry('')],
      );

      expect(_keys(store.playlists.single), ['a']);
    });

    test('createPlaylist 空名称回退为「未命名播放列表」', () async {
      final playlist = await store.createPlaylist(name: '   ');

      expect(playlist.name, '未命名播放列表');
      expect(store.playlists.single.name, '未命名播放列表');
    });

    test('单作品 / 跨作品范围查询', () async {
      final work11 = await store.createPlaylist(
        name: '作品11列表',
        workId: 11,
        workTitle: '作品11',
      );
      final cross = await store.createPlaylist(name: '跨作品列表');
      final work22 = await store.createPlaylist(
        name: '作品22列表',
        workId: 22,
        workTitle: '作品22',
      );

      expect(work11.isWorkScoped, isTrue);
      expect(work11.workTitle, '作品11');
      expect(work22.isWorkScoped, isTrue);
      expect(cross.isWorkScoped, isFalse);

      expect(store.playlistsForWork(11).map((p) => p.id), [work11.id]);
      expect(store.playlistsForWork(22).map((p) => p.id), [work22.id]);
      expect(store.playlistsForWork(99), isEmpty);

      expect(store.crossWorkPlaylists.map((p) => p.id), [cross.id]);

      expect(store.hasPlaylistsForWork(11), isTrue);
      expect(store.hasPlaylistsForWork(22), isTrue);
      expect(store.hasPlaylistsForWork(99), isFalse);
    });
  });

  group('重命名与删除', () {
    test('renamePlaylist 更新名称并刷新 updatedAt', () async {
      final playlist = await store.createPlaylist(name: '旧名字');
      final before = store.playlistById(playlist.id)!;

      await store.renamePlaylist(playlist.id, '  新名字  ');

      final renamed = store.playlistById(playlist.id)!;
      expect(renamed.name, '新名字');
      expect(renamed.createdAt, before.createdAt);
      expect(renamed.updatedAt.isBefore(before.updatedAt), isFalse);
      expect(store.playlistCount, 1);
    });

    test('renamePlaylist 空名称/不存在 id 不生效', () async {
      final playlist = await store.createPlaylist(name: '保留名字');

      await store.renamePlaylist(playlist.id, '   ');
      expect(store.playlistById(playlist.id)?.name, '保留名字');

      await store.renamePlaylist('missing-id', '新名字');
      expect(store.playlistCount, 1);
      expect(store.playlistById(playlist.id)?.name, '保留名字');
    });

    test('deletePlaylist 删除列表并忽略不存在的 id', () async {
      final first = await store.createPlaylist(name: 'A');
      final second = await store.createPlaylist(name: 'B');

      await store.deletePlaylist(first.id);
      expect(store.playlistById(first.id), isNull);
      expect(store.playlistById(second.id), isNotNull);
      expect(store.playlistCount, 1);

      await store.deletePlaylist('missing-id');
      expect(store.playlistCount, 1);
    });
  });

  group('条目增删与排序', () {
    test('addEntries 去重并返回实际新增数量', () async {
      final playlist = await store.createPlaylist(
        name: '追加测试',
        entries: [_entry('a')],
      );

      final added = await store.addEntries(playlist.id, [
        _entry('a'),
        _entry('b'),
        _entry('c'),
        _entry('b'),
      ]);
      expect(added, 2);
      expect(_keys(store.playlistById(playlist.id)!), ['a', 'b', 'c']);

      expect(
        await store.addEntries(playlist.id, [_entry('a'), _entry('b')]),
        0,
      );
      expect(await store.addEntries(playlist.id, const []), 0);
      expect(await store.addEntries(playlist.id, [_entry('')]), 0);
      expect(await store.addEntries('missing-id', [_entry('d')]), 0);
    });

    test('removeEntry 删除指定条目，重复/不存在时无副作用', () async {
      final playlist = await store.createPlaylist(
        name: '移除测试',
        entries: [_entry('a'), _entry('b'), _entry('c')],
      );

      await store.removeEntry(playlist.id, 'b');
      expect(_keys(store.playlistById(playlist.id)!), ['a', 'c']);

      final snapshot = _keys(store.playlistById(playlist.id)!);
      await store.removeEntry(playlist.id, 'missing');
      await store.removeEntry('missing-id', 'a');
      expect(_keys(store.playlistById(playlist.id)!), snapshot);
      expect(store.playlistCount, 1);
    });

    test('reorderEntries 遵循 ReorderableListView 语义', () async {
      final playlist = await store.createPlaylist(
        name: '排序测试',
        entries: [_entry('a'), _entry('b'), _entry('c'), _entry('d')],
      );

      // newIndex 为「移除前」的位置：首项拖到末尾。
      await store.reorderEntries(playlist.id, 0, 4);
      expect(_keys(store.playlistById(playlist.id)!), ['b', 'c', 'd', 'a']);

      // 末项拖到最前。
      await store.reorderEntries(playlist.id, 3, 0);
      expect(_keys(store.playlistById(playlist.id)!), ['a', 'b', 'c', 'd']);

      // 第二项下移一位（newIndex=3 -> 实际落位 2）。
      await store.reorderEntries(playlist.id, 1, 3);
      expect(_keys(store.playlistById(playlist.id)!), ['a', 'c', 'b', 'd']);

      // 无效索引 / 原位 / 不存在的列表：保持不变。
      final snapshot = _keys(store.playlistById(playlist.id)!);
      await store.reorderEntries(playlist.id, -1, 2);
      await store.reorderEntries(playlist.id, 99, 0);
      await store.reorderEntries(playlist.id, 1, 1);
      await store.reorderEntries('missing-id', 0, 1);
      expect(_keys(store.playlistById(playlist.id)!), snapshot);
    });

    test('moveEntry 上移/下移一位，边界不生效', () async {
      final playlist = await store.createPlaylist(
        name: '移动测试',
        entries: [_entry('a'), _entry('b'), _entry('c')],
      );

      await store.moveEntry(playlist.id, 1, -1);
      expect(_keys(store.playlistById(playlist.id)!), ['b', 'a', 'c']);

      await store.moveEntry(playlist.id, 0, -1);
      expect(_keys(store.playlistById(playlist.id)!), ['b', 'a', 'c']);

      await store.moveEntry(playlist.id, 2, 1);
      expect(_keys(store.playlistById(playlist.id)!), ['b', 'a', 'c']);

      await store.moveEntry(playlist.id, 1, 1);
      expect(_keys(store.playlistById(playlist.id)!), ['b', 'c', 'a']);

      final snapshot = _keys(store.playlistById(playlist.id)!);
      await store.moveEntry('missing-id', 0, 1);
      await store.moveEntry(playlist.id, 0, -1);
      expect(_keys(store.playlistById(playlist.id)!), snapshot);
    });

    test('clearEntries 清空条目，重复清空/不存在 id 不报错', () async {
      final playlist = await store.createPlaylist(
        name: '清空测试',
        entries: [_entry('a'), _entry('b')],
      );

      await store.clearEntries(playlist.id);
      final cleared = store.playlistById(playlist.id)!;
      expect(cleared.entries, isEmpty);
      expect(cleared.isEmpty, isTrue);

      await store.clearEntries(playlist.id);
      await store.clearEntries('missing-id');
      expect(store.playlistById(playlist.id)!.entries, isEmpty);
      expect(store.playlistCount, 1);
    });
  });

  group('列表本身排序', () {
    test('reorderPlaylists 遵循 ReorderableListView 语义', () async {
      final a = await store.createPlaylist(name: 'A');
      final b = await store.createPlaylist(name: 'B');
      final c = await store.createPlaylist(name: 'C');

      // 新建时插到最前，因此初始顺序为 [C, B, A]。
      expect(store.playlists.map((p) => p.id), [c.id, b.id, a.id]);

      // 首项拖到末尾 → [B, A, C]。
      await store.reorderPlaylists(0, 3);
      expect(store.playlists.map((p) => p.id), [b.id, a.id, c.id]);

      // 末项拖到最前 → [C, B, A]。
      await store.reorderPlaylists(2, 0);
      expect(store.playlists.map((p) => p.id), [c.id, b.id, a.id]);

      // 第二项下移一位 → [C, A, B]。
      await store.reorderPlaylists(1, 3);
      expect(store.playlists.map((p) => p.id), [c.id, a.id, b.id]);

      final snapshot = store.playlists.map((p) => p.id).toList();
      await store.reorderPlaylists(-1, 0);
      await store.reorderPlaylists(99, 0);
      await store.reorderPlaylists(1, 1);
      expect(store.playlists.map((p) => p.id), snapshot);
    });
  });

  group('持久化', () {
    test('重新 initialize 后恢复列表、顺序与条目字段', () async {
      final rich = PlaylistEntry(
        workId: 7,
        workTitle: '作品7',
        workNo: 'RJ00000007',
        trackKey: '7/9',
        trackTitle: '音轨.flac',
        url: 'https://example.com/audio.flac',
        lowQualityUrl: 'https://example.com/audio-lq.mp3',
        subtitleUrl: 'https://example.com/subtitle.vtt',
        coverUrl: 'https://example.com/cover.jpg',
        localPath: '/downloads/7/音轨.flac',
        duration: const Duration(minutes: 1, seconds: 2),
        groupPath: 'a/b',
        quality: 'lossless',
        trackIndex: 3,
        trackCount: 9,
      );

      final workScoped = await store.createPlaylist(
        name: '单作品列表',
        workId: 42,
        workTitle: '作品42',
        entries: [_entry('a'), rich],
      );
      final cross = await store.createPlaylist(
        name: '跨作品列表',
        entries: [_entry('b', workId: 2)],
      );
      await store.renamePlaylist(cross.id, '跨作品列表（改名）');
      await store.addEntries(workScoped.id, [_entry('c')]);
      await store.reorderEntries(workScoped.id, 2, 0);

      final snapshot = store.playlists;

      final reloaded = DedicatedPlaylistStore();
      addTearDown(reloaded.dispose);
      expect(reloaded.loaded, isFalse);

      await reloaded.initialize();

      expect(reloaded.loaded, isTrue);
      expect(reloaded.playlistCount, snapshot.length);
      expect(reloaded.playlists.map((p) => p.id), snapshot.map((p) => p.id));

      for (var i = 0; i < snapshot.length; i++) {
        final expected = snapshot[i];
        final actual = reloaded.playlists[i];
        expect(actual.name, expected.name);
        expect(actual.workId, expected.workId);
        expect(actual.workTitle, expected.workTitle);
        expect(actual.createdAt, expected.createdAt);
        expect(actual.updatedAt, expected.updatedAt);
        expect(_keys(actual), _keys(expected));
        expect(
          actual.entries.map((e) => e.url),
          expected.entries.map((e) => e.url),
        );
        expect(
          actual.entries.map((e) => e.localPath),
          expected.entries.map((e) => e.localPath),
        );
        expect(
          actual.entries.map((e) => e.duration),
          expected.entries.map((e) => e.duration),
        );
        expect(
          actual.entries.map((e) => e.lowQualityUrl),
          expected.entries.map((e) => e.lowQualityUrl),
        );
        expect(
          actual.entries.map((e) => e.subtitleUrl),
          expected.entries.map((e) => e.subtitleUrl),
        );
        expect(
          actual.entries.map((e) => e.coverUrl),
          expected.entries.map((e) => e.coverUrl),
        );
        expect(
          actual.entries.map((e) => e.quality),
          expected.entries.map((e) => e.quality),
        );
        expect(
          actual.entries.map((e) => e.groupPath),
          expected.entries.map((e) => e.groupPath),
        );
        expect(
          actual.entries.map((e) => e.trackIndex),
          expected.entries.map((e) => e.trackIndex),
        );
        expect(
          actual.entries.map((e) => e.trackCount),
          expected.entries.map((e) => e.trackCount),
        );
      }

      // 已加载的 store 再次 initialize 应为幂等操作。
      await reloaded.initialize();
      expect(reloaded.playlistCount, snapshot.length);
    });

    test('重载后追加/删除条目会继续写回磁盘', () async {
      final playlist = await store.createPlaylist(
        name: '写回测试',
        entries: [_entry('a')],
      );

      final reloaded = DedicatedPlaylistStore();
      addTearDown(reloaded.dispose);
      await reloaded.initialize();

      await reloaded.addEntries(playlist.id, [_entry('b')]);
      await reloaded.removeEntry(playlist.id, 'a');

      final again = DedicatedPlaylistStore();
      addTearDown(again.dispose);
      await again.initialize();

      expect(_keys(again.playlistById(playlist.id)!), ['b']);
    });
  });
}
