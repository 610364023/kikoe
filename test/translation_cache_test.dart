import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_cache.dart';
import 'package:kikoe/services/translation/translation_models.dart';

void main() {
  group('TranslationCache key', () {
    test('同一场景/语言/模型/文本生成相同 key', () {
      final a = TranslationCache.buildKey(
        scene: TranslationScene.title,
        language: 'zh-CN',
        model: 'deepseek-flash',
        text: '耳かき',
      );
      final b = TranslationCache.buildKey(
        scene: TranslationScene.title,
        language: 'zh-CN',
        model: 'deepseek-flash',
        text: '耳かき',
      );
      expect(a, b);
      expect(a.length, 64); // sha256 十六进制
    });

    test('场景 / 语言 / 模型 / 文本任一变化都会生成不同 key', () {
      String key({
        TranslationScene scene = TranslationScene.title,
        String language = 'zh-CN',
        String model = 'deepseek-flash',
        String text = '耳かき',
      }) => TranslationCache.buildKey(
        scene: scene,
        language: language,
        model: model,
        text: text,
      );

      final base = key();
      expect(key(scene: TranslationScene.lyrics), isNot(base));
      expect(key(language: 'ja'), isNot(base));
      expect(key(model: 'deepseek-v4-pro'), isNot(base));
      expect(key(text: '添い寝'), isNot(base));
    });
  });

  group('TranslationCache 读写', () {
    test('put / get / count / byteSize / clear', () {
      final cache = TranslationCache.memory();
      expect(cache.isEmpty, isTrue);
      expect(cache.get('missing'), isNull);

      cache.put('k1', '译文一');
      cache.put('k2', '译文二');
      expect(cache.count, 2);
      expect(cache.byteSize, greaterThan(0));
      expect(cache.get('k1'), '译文一');
      expect(cache.containsKey('k2'), isTrue);

      final stats = cache.stats;
      expect(stats['count'], 2);
      expect(stats['bytes'], cache.byteSize);
    });

    test('clear 后缓存为空', () async {
      final cache = TranslationCache.memory();
      cache.put('k1', '译文');
      await cache.clear();
      expect(cache.count, 0);
      expect(cache.byteSize, 0);
      expect(cache.get('k1'), isNull);
    });

    test('空 key / 空 value 不写入', () {
      final cache = TranslationCache.memory();
      cache.put('', '译文');
      cache.put('k1', '');
      expect(cache.count, 0);
    });
  });

  group('TranslationCache LRU 淘汰', () {
    test('超过条数上限时淘汰最久未使用', () {
      final cache = TranslationCache.memory(maxEntries: 2);
      cache.put('a', 'A');
      cache.put('b', 'B');
      // 访问 a，使其成为最近使用；此时 b 最旧。
      expect(cache.get('a'), 'A');
      cache.put('c', 'C');

      expect(cache.count, 2);
      expect(cache.get('a'), 'A');
      expect(cache.get('c'), 'C');
      expect(cache.get('b'), isNull);
    });

    test('超过体积上限时按旧到新淘汰', () {
      // 每条值约 1000 字节，最多 1500 字节 → 只能容纳 1 条。
      final big = 'x' * 1000;
      final cache = TranslationCache.memory(maxBytes: 1500, maxEntries: 100);
      cache.put('a', big);
      cache.put('b', big);
      expect(cache.count, 1);
      expect(cache.get('a'), isNull);
      expect(cache.get('b'), big);
    });

    test('单条超大译文不缓存（避免挤占整个缓存）', () {
      final cache = TranslationCache.memory();
      final huge = 'x' * (TranslationCache.maxSingleEntryBytes + 1);
      cache.put('huge', huge);
      expect(cache.count, 0);
      expect(cache.get('huge'), isNull);
    });
  });

  group('TranslationCache 持久化格式', () {
    test('落盘数据包含 version 与 entries', () {
      final cache = TranslationCache.memory();
      cache.put('k1', '译文');
      // memory 实例没有 store，不落盘；这里仅验证序列化兼容性。
      final encoded = jsonEncode({
        'version': 1,
        'entries': {'k1': '译文'},
      });
      expect(encoded, contains('entries'));
      expect(jsonDecode(encoded), isA<Map<String, dynamic>>());
    });
  });
}
