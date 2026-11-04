import 'dart:convert';

import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import '../../../data/models/collection.dart';
import '../../../data/models/work.dart';
import '../app_database.dart';

/// 收藏 / 播放历史 / 本地歌单的 SQLite 访问层。
///
/// 所有方法均为异步；调用方（[CollectionState]）保持内存列表作为读缓存，
/// 写操作先更新内存、再落库，落库失败只记录日志，不阻塞 UI。
class CollectionDao {
  CollectionDao({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  // ---------------------------------------------------------------------------
  // 收藏
  // ---------------------------------------------------------------------------

  Future<List<FavoriteEntry>> loadFavorites() async {
    final db = await _db.database;
    final rows = await db.query('favorites', orderBy: 'added_at DESC');
    return <FavoriteEntry>[
      for (final row in rows)
        FavoriteEntry(
          work: _workFromJson(row['work_json']),
          addedAt: DateTime.fromMillisecondsSinceEpoch(
            (row['added_at'] as int?) ?? 0,
          ),
          cloudRating: row['cloud_rating'] as int?,
          cloudProgress: row['cloud_progress'] as String?,
          cloudUpdatedAt: row['cloud_updated_at'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  row['cloud_updated_at'] as int,
                ),
          cloudSynced: (row['cloud_synced'] as int? ?? 0) != 0,
        ),
    ];
  }

  Future<void> upsertFavorite(FavoriteEntry entry) async {
    final db = await _db.database;
    await db.insert(
      'favorites',
      _favoriteRow(entry),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteFavorite(int workId) async {
    final db = await _db.database;
    await db.delete('favorites', where: 'work_id = ?', whereArgs: [workId]);
  }

  /// 用给定集合整体替换收藏（云端同步后的收敛点）。
  Future<void> replaceFavorites(List<FavoriteEntry> entries) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete('favorites');
      final batch = txn.batch();
      for (final entry in entries) {
        batch.insert(
          'favorites',
          _favoriteRow(entry),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  // ---------------------------------------------------------------------------
  // 历史
  // ---------------------------------------------------------------------------

  Future<List<HistoryEntry>> loadHistory() async {
    final db = await _db.database;
    final rows = await db.query('history', orderBy: 'updated_at DESC');
    return <HistoryEntry>[
      for (final row in rows)
        HistoryEntry(
          work: _workFromJson(row['work_json']),
          trackKey: (row['track_key'] as String?) ?? '',
          trackTitle: (row['track_title'] as String?) ?? '',
          trackIndex: (row['track_index'] as int?) ?? 0,
          trackCount: (row['track_count'] as int?) ?? 0,
          positionMs: (row['position_ms'] as int?) ?? 0,
          durationMs: (row['duration_ms'] as int?) ?? 0,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            (row['updated_at'] as int?) ?? 0,
          ),
        ),
    ];
  }

  Future<void> upsertHistory(HistoryEntry entry) async {
    final db = await _db.database;
    await db.insert(
      'history',
      _historyRow(entry),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteHistory(int workId) async {
    final db = await _db.database;
    await db.delete('history', where: 'work_id = ?', whereArgs: [workId]);
  }

  Future<void> clearHistory() async {
    final db = await _db.database;
    await db.delete('history');
  }

  // ---------------------------------------------------------------------------
  // 本地歌单（收藏合集）
  // ---------------------------------------------------------------------------

  Future<List<LocalPlaylist>> loadPlaylists() async {
    final db = await _db.database;
    final playlists = await db.query('playlists', orderBy: 'updated_at DESC');
    if (playlists.isEmpty) return const [];
    final items = await db.query(
      'playlist_items',
      orderBy: 'playlist_id ASC, position ASC',
    );
    final byPlaylist = <String, List<WorkJson>>{};
    for (final item in items) {
      final id = (item['playlist_id'] as String?) ?? '';
      byPlaylist.putIfAbsent(id, () => <WorkJson>[]).add(
            WorkJson(
              position: (item['position'] as int?) ?? 0,
              json: (item['work_json'] as String?) ?? '{}',
            ),
          );
    }
    return <LocalPlaylist>[
      for (final row in playlists)
        LocalPlaylist(
          id: (row['id'] as String?) ?? '',
          name: (row['name'] as String?) ?? '',
          description: (row['description'] as String?) ?? '',
          works: <Work>[
            for (final item in (byPlaylist[(row['id'] as String?) ?? ''] ??
                const <WorkJson>[]))
              _workFromJson(item.json),
          ],
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            (row['created_at'] as int?) ?? 0,
          ),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            (row['updated_at'] as int?) ?? 0,
          ),
        ),
    ];
  }

  Future<void> savePlaylist(LocalPlaylist playlist) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.insert(
        'playlists',
        <String, Object?>{
          'id': playlist.id,
          'name': playlist.name,
          'description': playlist.description,
          'created_at': playlist.createdAt.millisecondsSinceEpoch,
          'updated_at': playlist.updatedAt.millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete(
        'playlist_items',
        where: 'playlist_id = ?',
        whereArgs: [playlist.id],
      );
      final batch = txn.batch();
      for (var index = 0; index < playlist.works.length; index++) {
        final work = playlist.works[index];
        batch.insert(
          'playlist_items',
          <String, Object?>{
            'playlist_id': playlist.id,
            'work_id': work.id,
            'position': index,
            'work_json': jsonEncode(work.toJson()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> deletePlaylist(String id) async {
    final db = await _db.database;
    await db.delete('playlists', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------------
  // 行映射
  // ---------------------------------------------------------------------------

  Map<String, Object?> _favoriteRow(FavoriteEntry entry) => <String, Object?>{
        'work_id': entry.work.id,
        'work_json': jsonEncode(entry.work.toJson()),
        'added_at': entry.addedAt.millisecondsSinceEpoch,
        'cloud_rating': entry.cloudRating,
        'cloud_progress': entry.cloudProgress,
        'cloud_updated_at': entry.cloudUpdatedAt?.millisecondsSinceEpoch,
        'cloud_synced': entry.cloudSynced ? 1 : 0,
      };

  Map<String, Object?> _historyRow(HistoryEntry entry) => <String, Object?>{
        'work_id': entry.work.id,
        'work_json': jsonEncode(entry.work.toJson()),
        'track_key': entry.trackKey,
        'track_title': entry.trackTitle,
        'track_index': entry.trackIndex,
        'track_count': entry.trackCount,
        'position_ms': entry.positionMs,
        'duration_ms': entry.durationMs,
        'updated_at': entry.updatedAt.millisecondsSinceEpoch,
      };

  Work _workFromJson(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return Work.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    return Work.fromJson(const <String, dynamic>{});
  }
}

class WorkJson {
  const WorkJson({required this.position, required this.json});

  final int position;
  final String json;
}
