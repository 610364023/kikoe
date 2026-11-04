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

