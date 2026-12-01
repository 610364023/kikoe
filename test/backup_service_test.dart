// 备份服务测试：导出字段、合并导入、去重、敏感设置不导入、非法 JSON 报错。
import 'dart:convert';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/collection.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/backup/backup_service.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/search_state.dart';

import 'helpers/test_env.dart';

Work _work(int id, String title) =>
    Work(id: id, title: title, sourceId: 'RJ${id.toString().padLeft(8, '0')}');

PlaybackMarker _marker(String id, int workId) => PlaybackMarker(
  id: id,
  workId: workId,
  workTitle: '作品$workId',
  trackKey: '$workId/1',
  trackTitle: '曲目',
  kind: MarkerKind.point,
  name: '标记',
  start: const Duration(seconds: 12),
  createdAt: DateTime(2026, 11, 4),
);

void main() {
  late AppSettings settings;
  late CollectionState collection;
  late MarkerStore markers;

  setUp(() async {
    await setUpTestEnvironment();
    settings = await AppSettings.load();
    collection = CollectionState();
    markers = MarkerStore();
    await collection.ensureLoaded();
    await markers.initialize();
  });

  tearDown(() {
    collection.dispose();
    markers.dispose();
    settings.dispose();
  });

  BackupService service() => BackupService(
    collection: collection,
    markers: markers,
    settings: settings,
  );

  test('导出包含收藏/歌单/历史/标记/设置，且不含 serverUrl', () async {
    await collection.toggleFavorite(_work(1, '作品1'));
    await collection.createPlaylist('收藏夹');
    await collection.recordHistory(
      HistoryEntry(
        work: _work(1, '作品1'),
        trackKey: '1/1',
        trackTitle: '曲目',
        positionMs: 1000,
        durationMs: 5000,
        updatedAt: DateTime(2026, 11, 4),
      ),
    );
    await markers.add(_marker('m1', 1));
    settings.themeMode = ThemeMode.dark;
    settings.welcomeCompleted = true;

    final decoded = jsonDecode(await service().exportJson()) as Map;
    expect(decoded['schema'], BackupService.schemaVersion);
    expect((decoded['favorites'] as List).length, 1);
    expect((decoded['playlists'] as List).length, 1);
    expect((decoded['history'] as List).length, 1);
    expect((decoded['markers'] as List).length, 1);
    final exportedSettings = decoded['settings'] as Map;
    expect(exportedSettings['themeMode'], 'dark');
    expect(exportedSettings.containsKey('serverUrl'), isFalse);
    expect(exportedSettings.containsKey('welcomeCompleted'), isFalse);
  });

  test('导入为合并语义：新增缺失项、重复导入不重复', () async {
    final favorite = FavoriteEntry(
      work: _work(2, '作品2'),
      addedAt: DateTime(2026, 11, 4),
    );
    final playlist = LocalPlaylist(
      id: 'pl_backup',
      name: '备份收藏夹',
      works: [_work(2, '作品2')],
      createdAt: DateTime(2026, 11, 4),
      updatedAt: DateTime(2026, 11, 4),
    );
    final history = HistoryEntry(
      work: _work(2, '作品2'),
      trackKey: '2/1',
      trackTitle: '曲目',
      positionMs: 500,
      durationMs: 1000,
      updatedAt: DateTime(2026, 11, 4),
    );
    final raw = jsonEncode(<String, dynamic>{
      'schema': BackupService.schemaVersion,
      'favorites': [favorite.toJson()],
      'playlists': [playlist.toJson()],
      'history': [history.toJson()],
      'markers': [_marker('m2', 2).toJson()],
    });

    final first = await service().importJson(raw);
    expect(first.favorites, 1);
    expect(first.playlists, 1);
    expect(first.history, 1);
    expect(first.markers, 1);
    expect(collection.favoriteCount, 1);
    expect(collection.playlists.single.works.length, 1);
    expect(collection.history.single.work.id, 2);
    expect(markers.forWork(2).length, 1);

    final second = await service().importJson(raw);
    expect(second.total, 0, reason: '重复导入应全部去重');
    expect(collection.favoriteCount, 1);
    expect(markers.forWork(2).length, 1);
  });

  test('设置导入跳过 serverUrl、welcomeCompleted 与凭据字段', () async {
    final before = settings.serverUrl;
    settings.themeMode = ThemeMode.light;
    settings.welcomeCompleted = false;
    final raw = jsonEncode(<String, dynamic>{
      'schema': 2,
      'settings': <String, dynamic>{
        'themeMode': 'dark',
        'serverUrl': 'http://evil.example',
        'welcomeCompleted': true,
        'someApiKey': 'secret',
      },
    });
    final result = await service().importJson(raw);
    expect(result.settingsApplied, isTrue);
    expect(settings.themeMode, ThemeMode.dark);
    expect(settings.serverUrl, before);
    expect(settings.welcomeCompleted, isFalse);
  });

  test('非法 JSON / 过新 schema 给出可读错误', () async {
    await expectLater(
      service().importJson('not json'),
      throwsA(isA<BackupException>()),
    );
    await expectLater(
      service().importJson(
        jsonEncode(<String, dynamic>{'schema': 99, 'favorites': []}),
      ),
      throwsA(
        isA<BackupException>().having(
          (error) => error.message,
          'message',
          contains('版本过新'),
        ),
      ),
    );
  });
}
