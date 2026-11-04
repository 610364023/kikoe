import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import '../../../data/models/playback_marker.dart';
import '../app_database.dart';

/// 播放标记（点 / 时间段）的 SQLite 访问层。
class MarkerDao {
  MarkerDao({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<List<PlaybackMarker>> loadAll() async {
    final db = await _db.database;
    final rows = await db.query(
      'markers',
      orderBy: 'work_id ASC, track_key ASC, start_ms ASC',
    );
    return <PlaybackMarker>[
      for (final row in rows)
        PlaybackMarker(
          id: (row['id'] as String?) ?? '',
          workId: (row['work_id'] as int?) ?? 0,
          workTitle: (row['work_title'] as String?) ?? '',
          trackKey: (row['track_key'] as String?) ?? '',
          trackTitle: (row['track_title'] as String?) ?? '',
          kind: MarkerKind.fromName(row['kind'] as String?),
          name: (row['name'] as String?) ?? '',
          start: Duration(milliseconds: (row['start_ms'] as int?) ?? 0),
          end: row['end_ms'] == null
              ? null
              : Duration(milliseconds: row['end_ms'] as int),
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            (row['created_at'] as int?) ?? 0,
          ),
        ),
    ].where((marker) => marker.id.isNotEmpty).toList(growable: false);
  }

  Future<void> upsert(PlaybackMarker marker) async {
    final db = await _db.database;
    await db.insert(
      'markers',
      <String, Object?>{
        'id': marker.id,
        'work_id': marker.workId,
        'work_title': marker.workTitle,
        'track_key': marker.trackKey,
        'track_title': marker.trackTitle,
        'kind': marker.kind.name,
        'name': marker.name,
        'start_ms': marker.start.inMilliseconds,
        'end_ms': marker.end?.inMilliseconds,
        'created_at': marker.createdAt.millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> delete(String id) async {
    final db = await _db.database;
    await db.delete('markers', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteForWork(int workId) async {
    final db = await _db.database;
    await db.delete('markers', where: 'work_id = ?', whereArgs: [workId]);
  }

  Future<void> clear() async {
    final db = await _db.database;
    await db.delete('markers');
  }
}
