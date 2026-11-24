import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../db/app_database.dart';

/// 轻量 JSON 文档存储：以 SQLite `documents` 表保存不透明快照。
///
/// 该类是旧文件存储（`<support>/stores/<name>.json`）的替代实现：
/// - 对外 API 保持不变，业务层无需感知底层是数据库；
/// - 写入合并 300 ms，[flush] 可显式落库，[dispose] 会先 flush 再释放；
/// - 文档按 [fileName]（scope）隔离，禁止两个 store 使用同一 scope。
///
/// 结构化数据（收藏 / 历史 / 歌单 / 标记 / 搜索历史）不要用本类，
/// 请使用 `lib/core/db/` 下对应的 DAO。
class LocalJsonStore {
  LocalJsonStore(this.fileName);

  final String fileName;

  Map<String, dynamic>? _cache;
  Timer? _writeTimer;
  Future<void>? _pendingWrite;
  bool _disposed = false;

  String get scope => fileName;

  /// 读取全部数据（内存缓存，首次从数据库加载）。
  Future<Map<String, dynamic>> read() async {
    if (_cache != null) return _cache!;
    try {
      final stored = await AppDatabase.instance.readDocument(fileName);
      _cache = stored ?? <String, dynamic>{};
    } catch (error) {
      debugPrint('[store:$fileName] 读取失败，按空数据处理: $error');
      _cache = <String, dynamic>{};
    }
    return _cache!;
  }

  /// 异步写入（带 300ms 合并，避免频繁落库）。
  void write(Map<String, dynamic> data) {
    if (_disposed) return;
    _cache = data;
    _writeTimer?.cancel();
    _writeTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_flush());
    });
  }

  /// 立即写入。
  Future<void> flush() async {
    _writeTimer?.cancel();
    await _flush();
  }

  Future<void> _flush() async {
    final data = _cache;
    if (data == null) return;
    final previous = _pendingWrite;
    final completer = Completer<void>();
    _pendingWrite = completer.future;
    try {
      if (previous != null) {
        try {
          await previous;
        } catch (_) {}
      }
      await AppDatabase.instance.writeDocument(fileName, data);
    } catch (error) {
      debugPrint('[store:$fileName] 写入失败: $error');
    } finally {
      completer.complete();
      if (identical(_pendingWrite, completer.future)) {
        _pendingWrite = null;
      }
    }
  }

  /// 清空并删除持久化文档。
  Future<void> clear() async {
    _cache = <String, dynamic>{};
    _writeTimer?.cancel();
    try {
      await AppDatabase.instance.deleteDocument(fileName);
    } catch (error) {
      debugPrint('[store:$fileName] 清空失败: $error');
    }
  }

  /// 释放资源：先落库，再取消定时器。
  Future<void> dispose() async {
    _writeTimer?.cancel();
    await flush();
    _disposed = true;
  }
}

/// 应用私有目录集合。
class AppPaths {
  AppPaths._();

  static Directory? _root;
  static Directory? _lyrics;
  static Directory? _audioCache;
  static Directory? _downloads;
  static Directory? _tmp;

  static bool get isInitialized => _root != null;

  static Future<void> init() async {
    if (_root != null) return;
    final support = await getApplicationSupportDirectory();
    final root = Directory('${support.path}${Platform.pathSeparator}kikoe');
    await root.create(recursive: true);
    _root = root;
    _lyrics = await _ensure('${root.path}${Platform.pathSeparator}lyrics');
    _audioCache = await _ensure(
      '${root.path}${Platform.pathSeparator}audio_cache',
    );
    _downloads = await _ensure(
      '${root.path}${Platform.pathSeparator}downloads',
    );
    _tmp = await _ensure('${root.path}${Platform.pathSeparator}tmp');
  }

  static Future<Directory> _ensure(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Directory get root => _root!;
  static Directory get lyrics => _lyrics!;
  static Directory get audioCache => _audioCache!;
  static Directory get downloads => _downloads!;
  static Directory get tmp => _tmp!;

  static Future<Directory> workDownloadDir(int workId) async {
    return _ensure('${downloads.path}${Platform.pathSeparator}$workId');
  }

  /// 递归统计目录大小（字节）。
  static Future<int> directorySize(Directory dir) async {
    if (!await dir.exists()) return 0;
    var total = 0;
    try {
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  static Future<void> clearDirectory(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      try {
        await entity.delete(recursive: true);
      } catch (_) {}
    }
  }
}
