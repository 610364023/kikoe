import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/storage/local_store.dart';
import 'translation_models.dart';

/// 翻译结果本地缓存。
///
/// - key = `sha256(scene|language|model|text)`：同一文本在不同场景 / 语言 /
///   模型下互不覆盖（思考等级不影响译文语义，因此不参与 key，避免重复缓存）；
/// - 内存 LRU（[maxEntries] 条 + [maxBytes] 字节，超出后淘汰最久未使用）；
/// - 通过 `LocalJsonStore('translation_cache')` 持久化，写入由存储层 300ms 合并；
/// - [TranslationCache.memory] 为纯内存实例（测试 / 存储不可用时使用）。
class TranslationCache {
  TranslationCache._({
    LocalJsonStore? store,
    this.maxEntries = defaultMaxEntries,
    this.maxBytes = defaultMaxBytes,
  }) : _store = store;

  /// 缓存文件名（不含扩展名）。
  static const String storeName = 'translation_cache';

  /// 默认最多缓存条数（约 2 万条）。
  static const int defaultMaxEntries = 20000;

  /// 默认最大缓存体积（约 8 MB）。
  static const int defaultMaxBytes = 8 * 1024 * 1024;

  /// 单条译文最大字节数：超过则不缓存，避免一条超长译文挤占整个缓存。
  static const int maxSingleEntryBytes = 256 * 1024;

  final LocalJsonStore? _store;

  /// 最多保留条数。
  final int maxEntries;

  /// 最多保留字节数。
  final int maxBytes;

  /// 按插入 / 访问顺序排列的 LRU 表（队首最旧）。
  final LinkedHashMap<String, String> _entries =
      LinkedHashMap<String, String>();

  int _byteSize = 0;

  /// 纯内存实例。
  factory TranslationCache.memory({
    int maxEntries = defaultMaxEntries,
    int maxBytes = defaultMaxBytes,
  }) => TranslationCache._(maxEntries: maxEntries, maxBytes: maxBytes);

  /// 从磁盘加载已有缓存。
  static Future<TranslationCache> load({
    int maxEntries = defaultMaxEntries,
    int maxBytes = defaultMaxBytes,
  }) async {
    final store = LocalJsonStore(storeName);
    final cache = TranslationCache._(
      store: store,
      maxEntries: maxEntries,
      maxBytes: maxBytes,
    );
    try {
      final data = await store.read();
      final entries = data['entries'];
      if (entries is Map) {
        for (final entry in entries.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is! String || value is! String) continue;
          cache._putInMemory(key, value, evict: false);
        }
        cache._evict();
      }
    } catch (_) {
      // 缓存损坏时从空缓存开始，不影响主流程。
    }
    return cache;
  }

  /// 当前缓存条数。
  int get count => _entries.length;

  /// 当前缓存占用字节数（估算，含 key 与少量结构开销）。
  int get byteSize => _byteSize;

  bool get isEmpty => _entries.isEmpty;

  bool containsKey(String key) => _entries.containsKey(key);

  /// 统计信息（设置页展示）。
  Map<String, int> get stats => {
    'count': count,
    'bytes': _byteSize,
    'maxEntries': maxEntries,
    'maxBytes': maxBytes,
  };

  /// 读取缓存；命中时把该条移到队尾（最近使用）。
  String? get(String key) {
    final value = _entries.remove(key);
    if (value == null) return null;
    _entries[key] = value;
    return value;
  }

  /// 写入缓存（自动淘汰并触发异步落盘）。
  void put(String key, String value) {
    if (key.isEmpty || value.isEmpty) return;
    // 单条超大译文不缓存，避免挤占整个缓存空间。
    final valueBytes = _utf8Length(value) + _utf8Length(key) + 16;
    if (valueBytes > maxSingleEntryBytes) return;
    _putInMemory(key, value, evict: true);
    _save();
  }

  /// 清空缓存（内存 + 磁盘）。
  Future<void> clear() async {
    _entries.clear();
    _byteSize = 0;
    try {
      await _store?.clear();
    } catch (_) {}
  }

  /// 立即落盘。
  Future<void> flush() async {
    try {
      await _store?.flush();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // key 生成
  // ---------------------------------------------------------------------------

  /// 生成缓存 key：`sha256(scene|language|model|text)` 的十六进制字符串。
  static String buildKey({
    required TranslationScene scene,
    required String language,
    required String model,
    required String text,
  }) {
    final raw = '${scene.value}|$language|$model|$text';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  // ---------------------------------------------------------------------------
  // 内部实现
  // ---------------------------------------------------------------------------

  void _putInMemory(String key, String value, {required bool evict}) {
    final existing = _entries.remove(key);
    if (existing != null) {
      _byteSize -= _entrySize(key, existing);
    }
    _entries[key] = value;
    _byteSize += _entrySize(key, value);
    if (evict) _evict();
  }

  /// 淘汰最久未使用的条目直到满足条数与体积上限。
  void _evict() {
    while (_entries.length > maxEntries || _byteSize > maxBytes) {
      final oldestKey = _entries.keys.first;
      final removed = _entries.remove(oldestKey);
      if (removed == null) break;
      _byteSize -= _entrySize(oldestKey, removed);
    }
    if (_byteSize < 0) _byteSize = 0;
  }

  void _save() {
    _store?.write(<String, dynamic>{'version': 1, 'entries': _entries});
  }

  static int _entrySize(String key, String value) =>
      _utf8Length(key) + _utf8Length(value) + 16;

  static int _utf8Length(String value) {
    try {
      return utf8.encode(value).length;
    } catch (_) {
      return value.length;
    }
  }
}
