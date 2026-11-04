// SQLite 数据层守卫：schema 创建、文档往返、关闭后重开仍可读。
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/db/app_database.dart';
import 'package:kikoe/core/db/daos/marker_dao.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.rootPath);

  final String rootPath;

  String _ensure(String name) {
    final dir = Directory('$rootPath${Platform.pathSeparator}$name');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getApplicationSupportPath() async => _ensure('support');

  @override
  Future<String?> getTemporaryPath() async => _ensure('tmp');

  @override
  Future<String?> getApplicationCachePath() async => _ensure('cache');
}

void main() {
  late Directory root;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('kikoe_db_test_');
    PathProviderPlatform.instance = _TestPathProvider(root.path);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('schema v1 创建全部表', () async {
    final db = await AppDatabase.instance.database;
    final version = await db.rawQuery('PRAGMA user_version');
    expect(version.first.values.first, AppDatabase.schemaVersion);
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final names = tables.map((row) => row['name']).toSet();
    for (final table in [
      'documents',
      'favorites',
      'history',
      'playlists',
      'playlist_items',
      'dedicated_playlists',
      'dedicated_playlist_items',
      'markers',
      'search_history',
    ]) {
      expect(names, contains(table), reason: '缺少表 $table');
    }
  });

  test('文档写入 / 读取 / 删除', () async {
    await AppDatabase.instance.writeDocument('unit_test_doc', {'a': 1});
    expect(await AppDatabase.instance.readDocument('unit_test_doc'), {'a': 1});
    await AppDatabase.instance.deleteDocument('unit_test_doc');
    expect(await AppDatabase.instance.readDocument('unit_test_doc'), isNull);
  });

  test('关闭后重开数据库数据仍在', () async {
    await AppDatabase.instance.writeDocument('unit_persist', {'value': 'ok'});
    await AppDatabase.instance.close();
    await AppDatabase.instance.open();
    final restored = await AppDatabase.instance.readDocument('unit_persist');
    expect(restored?['value'], 'ok');
  });

  test('MarkerDao 幂等写入与按作品删除', () async {
    final dao = MarkerDao();
    final marker = PlaybackMarker(
      id: 'm1',
      workId: 7,
      workTitle: '作品',
      trackKey: '7/1',
      trackTitle: '曲目',
      kind: MarkerKind.point,
      name: '标记',
      start: const Duration(seconds: 12),
      createdAt: DateTime(2026, 11, 4),
    );
    await dao.upsert(marker);
    await dao.upsert(marker);
    expect((await dao.loadAll()).where((m) => m.id == 'm1').length, 1);
    await dao.deleteForWork(7);
    expect((await dao.loadAll()).where((m) => m.workId == 7), isEmpty);
  });
}
