import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 敏感信息存证（登录 token / 密码 / 服务器地址）。
///
/// 使用 flutter_secure_storage；桌面端或测试环境不可用时自动降级为内存存储。
class SecureStore {
  SecureStore._();

  static final SecureStore instance = SecureStore._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  final Map<String, String> _memoryFallback = {};
  bool _useFallback = false;

  Future<String?> read(String key) async {
    if (_useFallback) return _memoryFallback[key];
    try {
      return await _storage.read(key: key);
    } catch (_) {
      _useFallback = true;
      return _memoryFallback[key];
    }
  }

  Future<void> write(String key, String value) async {
    if (_useFallback) {
      _memoryFallback[key] = value;
      return;
    }
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      _useFallback = true;
      _memoryFallback[key] = value;
    }
  }

  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    if (_useFallback) return;
    try {
      await _storage.delete(key: key);
    } catch (_) {
      _useFallback = true;
    }
  }

  Future<void> deleteAll() async {
    _memoryFallback.clear();
    if (_useFallback) return;
    try {
      await _storage.deleteAll();
    } catch (_) {
      _useFallback = true;
    }
  }
}

/// 持久化到文件的 JSON 读写小工具（用于收藏、字幕缓存等）。
class JsonFileStore {
  JsonFileStore(this.file);

  final File file;
  Map<String, dynamic>? _cache;
  Timer? _writeTimer;

  Future<Map<String, dynamic>> read() async {
    if (_cache != null) return _cache!;
    try {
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
    } catch (e) {
      if (kDebugMode) debugPrint('JsonFileStore.read failed: $e');
    }
    _cache = <String, dynamic>{};
    return _cache!;
  }

  void write(Map<String, dynamic> data) {
    _cache = data;
    _writeTimer?.cancel();
    _writeTimer = Timer(const Duration(milliseconds: 250), flush);
  }

  Future<void> flush() async {
    _writeTimer?.cancel();
    final data = _cache;
    if (data == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (e) {
      if (kDebugMode) debugPrint('JsonFileStore.flush failed: $e');
    }
  }

  Future<void> dispose() async {
    _writeTimer?.cancel();
    await flush();
  }
}

