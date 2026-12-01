import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart' as sqlite3_open;

/// 应用数据库（SQLite）。
///
/// 设计原则见 `docs/DB_SCHEMA.md`：
/// - **结构化用户数据**（收藏 / 历史 / 歌单 / 标记 / 搜索历史）使用关系表；
/// - **不透明快照**（下载队列、ASR 任务、播放状态、缓存目录 JSON）使用
///   [documents] 文档表，避免把内部实现结构固化进 schema；
/// - 所有写入必须经过本类，禁止在业务层直接持有 `Database` 做长事务。
///
/// 路径为 `<应用支持目录>/kikoe/kikoe.db`。测试环境每次 `setUpTestEnvironment`
/// 都会更换 path_provider 的临时目录，因此会自然获得独立数据库。
class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  /// 当前 schema 版本。任何表结构变更都必须 +1 并在 [_upgrade] 中补齐迁移。
  static const int schemaVersion = 1;

  static const String fileName = 'kikoe.db';

  sqflite.Database? _db;
  String? _path;
  Future<sqflite.Database>? _opening;

  static bool _factoryConfigured = false;

  /// 显式打开数据库（启动流程调用，失败可尽早暴露）。
  Future<void> open() async {
    await database;
  }

  Future<sqflite.Database> get database async {
    final path = await _resolvePath();
    final existing = _db;
    if (existing != null && existing.isOpen && _path == path) {
      return existing;
    }
    final opening = _opening;
    if (opening != null && _path == path) return opening;
    final future = _openAt(path);
    _opening = future;
    try {
      return await future;
    } finally {
      if (identical(_opening, future)) _opening = null;
    }
  }

  String get currentPath => _path ?? '';

  Future<String> _resolvePath() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'kikoe'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return p.join(dir.path, fileName);
  }

  Future<sqflite.Database> _openAt(String path) async {
    _configureFactory();
    final previous = _db;
    if (previous != null && previous.isOpen) {
      try {
        await previous.close();
      } catch (error) {
        debugPrint('[db] 关闭旧数据库失败: $error');
      }
    }
    final db = await sqflite.openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        await _applyPragma(db, 'PRAGMA foreign_keys = ON');
        await _applyPragma(db, 'PRAGMA journal_mode = WAL');
        await _applyPragma(db, 'PRAGMA synchronous = NORMAL');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        await _upgrade(db, oldVersion, newVersion);
      },
    );
    _db = db;
    _path = path;
    debugPrint('[db] opened $path (v$schemaVersion)');
    return db;
  }

  /// 执行 PRAGMA；兼容 Android 新版 SQLite。
  ///
  /// Android 15+ 的 SQLite 会把 `PRAGMA journal_mode = WAL` 判定为「返回行的
  /// 查询」，此时 `execute()`（底层 `execSQL`）会抛
  /// `Queries can be performed using SQLiteDatabase query or rawQuery methods only`，
  /// 整个数据库因此打不开（收藏同步等所有落库操作全部失败）。
  /// 这里对每个 PRAGMA 先 `execute`，失败再用 `rawQuery` 兜底；
  /// 仍失败只记录日志，不影响数据库可用性（PRAGMA 仅影响性能/约束）。
  static Future<void> _applyPragma(sqflite.Database db, String sql) async {
    try {
      await db.execute(sql);
    } catch (error) {
      try {
        await db.rawQuery(sql);
      } catch (fallbackError) {
        debugPrint('[db] PRAGMA 设置失败（已忽略）: $sql -> $fallbackError');
      }
    }
  }

  /// 桌面端与测试环境使用 FFI；Android/iOS 使用 sqflite 平台实现。
  static void _configureFactory() {
    if (_factoryConfigured || kIsWeb) return;
    _factoryConfigured = true;
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;

    if (Platform.isWindows) {
      // Flutter 桌面构建由 sqlite3_flutter_libs 提供 sqlite3.dll；
      // 单元测试（Dart VM）没有该 DLL，回退到系统自带的 winsqlite3.dll。
      sqlite3_open.open.overrideFor(sqlite3_open.OperatingSystem.windows, () {
        try {
          return DynamicLibrary.open('sqlite3.dll');
        } on Object {
          return DynamicLibrary.open('winsqlite3.dll');
        }
      });
    }
    sqfliteFfiInit();
    // widget 测试运行在 fake async 时钟里，后台 isolate 的响应无法被 pump 到，
    // 会表现为「测试挂起」。测试环境改用同 isolate 实现（IO 同步、API 仍异步）。
    final runningInTest = Platform.environment['FLUTTER_TEST'] == 'true';
    databaseFactory = runningInTest
        ? databaseFactoryFfiNoIsolate
        : databaseFactoryFfi;
  }

  // ---------------------------------------------------------------------------
  // 文档表（不透明 JSON 快照）
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> readDocument(String scope) async {
    final db = await database;
    final rows = await db.query(
      'documents',
      columns: ['json'],
      where: 'scope = ?',
      whereArgs: [scope],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['json'];
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (error) {
      debugPrint('[db] 文档 $scope 解析失败，已忽略: $error');
    }
    return null;
  }

  Future<void> writeDocument(String scope, Map<String, dynamic> data) async {
    final db = await database;
    await db.insert('documents', <String, Object?>{
      'scope': scope,
      'json': jsonEncode(data),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteDocument(String scope) async {
    final db = await database;
    await db.delete('documents', where: 'scope = ?', whereArgs: [scope]);
  }

  /// 是否已存在历史用户数据（用于区分旧版升级与全新安装）。
  Future<bool> hasUserData() async {
    try {
      final db = await database;
      const tables = <String>[
        'favorites',
        'history',
        'playlists',
        'dedicated_playlists',
        'markers',
        'search_history',
        'documents',
      ];
      for (final table in tables) {
        final rows = await db.rawQuery('SELECT 1 FROM $table LIMIT 1');
        if (rows.isNotEmpty) return true;
      }
    } catch (error) {
      debugPrint('[db] 检查历史用户数据失败: $error');
    }
    return false;
  }

  /// 在事务中执行一组操作；异常时自动回滚。
  Future<T> transaction<T>(
    Future<T> Function(sqflite.Transaction txn) action,
  ) async {
    final db = await database;
    return db.transaction<T>(action);
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    _path = null;
    if (db != null && db.isOpen) await db.close();
  }

  // ---------------------------------------------------------------------------
  // Schema
  // ---------------------------------------------------------------------------

  static Future<void> _createSchema(sqflite.Database db) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE documents (
        scope TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE favorites (
        work_id INTEGER PRIMARY KEY,
        work_json TEXT NOT NULL,
        added_at INTEGER NOT NULL,
        cloud_rating INTEGER,
        cloud_progress TEXT,
        cloud_updated_at INTEGER,
        cloud_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    batch.execute('''
      CREATE TABLE history (
        work_id INTEGER PRIMARY KEY,
        work_json TEXT NOT NULL,
        track_key TEXT NOT NULL,
        track_title TEXT NOT NULL,
        track_index INTEGER NOT NULL DEFAULT 0,
        track_count INTEGER NOT NULL DEFAULT 0,
        position_ms INTEGER NOT NULL DEFAULT 0,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE playlist_items (
        playlist_id TEXT NOT NULL,
        work_id INTEGER NOT NULL,
        position INTEGER NOT NULL,
        work_json TEXT NOT NULL,
        PRIMARY KEY (playlist_id, work_id),
        FOREIGN KEY (playlist_id) REFERENCES playlists (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('''
      CREATE TABLE dedicated_playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        work_id INTEGER,
        work_title TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE dedicated_playlist_items (
        playlist_id TEXT NOT NULL,
        entry_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        entry_json TEXT NOT NULL,
        PRIMARY KEY (playlist_id, entry_id),
        FOREIGN KEY (playlist_id) REFERENCES dedicated_playlists (id)
          ON DELETE CASCADE
      )
    ''');
    batch.execute('''
      CREATE TABLE markers (
        id TEXT PRIMARY KEY,
        work_id INTEGER NOT NULL,
        work_title TEXT NOT NULL DEFAULT '',
        track_key TEXT NOT NULL,
        track_title TEXT NOT NULL DEFAULT '',
        kind TEXT NOT NULL,
        name TEXT NOT NULL,
        start_ms INTEGER NOT NULL,
        end_ms INTEGER,
        created_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE search_history (
        keyword TEXT PRIMARY KEY,
        created_at INTEGER NOT NULL,
        result_count INTEGER
      )
    ''');
    batch.execute(
      'CREATE INDEX idx_history_updated ON history (updated_at DESC)',
    );
    batch.execute(
      'CREATE INDEX idx_markers_track ON markers (work_id, track_key, start_ms)',
    );
    batch.execute(
      'CREATE INDEX idx_search_history_created ON search_history (created_at DESC)',
    );
    batch.execute(
      'CREATE INDEX idx_playlist_items_playlist ON playlist_items (playlist_id)',
    );
    batch.execute(
      'CREATE INDEX idx_dp_items_playlist ON dedicated_playlist_items (playlist_id)',
    );
    await batch.commit(noResult: true);
  }

  /// 升级钩子：当前仅 v1。新增版本时保留旧分支并逐版本迁移。
  static Future<void> _upgrade(
    sqflite.Database db,
    int oldVersion,
    int newVersion,
  ) async {
    debugPrint('[db] upgrade $oldVersion -> $newVersion');
  }
}
