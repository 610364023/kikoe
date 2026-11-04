import '../../../data/models/collection.dart';
import '../app_database.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

/// 搜索历史的 SQLite 访问层（最多保留 [limit] 条，由调用方裁剪）。
class SearchHistoryDao {
  SearchHistoryDao({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<List<SearchHistoryEntry>> loadAll({int limit = 20}) async {
    final db = await _db.database;
    final rows = await db.query(
      'search_history',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return <SearchHistoryEntry>[
      for (final row in rows)
        SearchHistoryEntry(
          keyword: (row['keyword'] as String?) ?? '',
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            (row['created_at'] as int?) ?? 0,
          ),
          resultCount: row['result_count'] as int?,
        ),
    ].where((entry) => entry.keyword.isNotEmpty).toList(growable: false);
  }

  /// 整体替换（历史条数上限很小，整表替换比逐条 diff 更可靠）。
  Future<void> replaceAll(List<SearchHistoryEntry> entries) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete('search_history');
      final batch = txn.batch();
      for (final entry in entries) {
        batch.insert(
          'search_history',
          <String, Object?>{
            'keyword': entry.keyword,
            'created_at': entry.createdAt.millisecondsSinceEpoch,
            'result_count': entry.resultCount,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }
}
