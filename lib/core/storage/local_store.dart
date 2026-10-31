import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 本地 JSON 文件存储：轻量、无原生数据库依赖，桌面/移动端通用。
class LocalJsonStore {
  LocalJsonStore(this.fileName);

  final String fileName;

  File? _file;
  Map<String, dynamic>? _cache;
  Timer? _writeTimer;
  Future<void>? _pendingWrite;
  final Completer<File> _fileCompleter = Completer<File>();

  Future<File> _resolveFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    final storeDir = Directory('${dir.path}${Platform.pathSeparator}stores');
    if (!await storeDir.exists()) {
      await storeDir.create(recursive: true);
    }
    final file = File('${storeDir.path}${Platform.pathSeparator}$fileName.json');
    _file = file;
    if (!_fileCompleter.isCompleted) _fileCompleter.complete(file);
    return file;
  }

  /// 读取全部数据（内存缓存，首次从磁盘加载）。
  Future<Map<String, dynamic>> read() async {
    if (_cache != null) return _cache!;
    try {
      final file = await _resolveFile();
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            _cache = decoded;
            return _cache!;
          }
        }
      }
    } catch (_) {
      // 文件损坏时降级为空数据
    }
    _cache = <String, dynamic>{};
    return _cache!;
  }

  /// 异步写入（带 300ms 合并，避免频繁落盘）。
  void write(Map<String, dynamic> data) {
    _cache = data;
    _writeTimer?.cancel();
    _writeTimer = Timer(const Duration(milliseconds: 300), () {
      _flush();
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
      final file = await _resolveFile();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(data), flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } catch (_) {
      // 忽略写入失败（例如只读环境）
    } finally {
      completer.complete();
    }
  }

  /// 清空。
  Future<void> clear() async {
    _cache = {};
    await flush();
  }

  Future<void> dispose() async {
    _writeTimer?.cancel();
    await _pendingWrite;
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

  static Future<void> init() async {
    if (_root != null) return;
    final support = await getApplicationSupportDirectory();
    final root = Directory('${support.path}${Platform.pathSeparator}kikoe');
    await root.create(recursive: true);
    _root = root;
    _lyrics = await _ensure('${root.path}${Platform.pathSeparator}lyrics');
    _audioCache = await _ensure('${root.path}${Platform.pathSeparator}audio_cache');
    _downloads = await _ensure('${root.path}${Platform.pathSeparator}downloads');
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
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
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
