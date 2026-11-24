import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/db/app_database.dart';
import 'package:kikoe/data/api/api_exception.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';

import 'helpers/fake_api.dart';
import 'helpers/test_env.dart';

void main() {
  late FakeKikoeruApi api;
  late TagCatalog catalog;

  setUp(() async {
    await setUpTestEnvironment();
    api = FakeKikoeruApi();
    catalog = TagCatalog(api: api);
  });

  tearDown(() {
    catalog.dispose();
  });

  /// 等待标签 + 社团/声优后台加载全部完成。
  Future<void> loadCatalog(TagCatalog target) async {
    await target.ensureLoaded();
    await waitUntil(
      () => !target.loading && !target.loadingMore,
      reason: 'TagCatalog 加载完成',
    );
    expect(target.ready, isTrue);
  }

  /// 自定义数据源时先刷新（新实例可能读到前面用例写入的缓存）。
  Future<void> reloadWith(TagCatalog target) async {
    await target.ensureLoaded();
    await waitUntil(
      () => !target.loading && !target.loadingMore,
      reason: 'TagCatalog 首次加载',
    );
    await target.refresh();
    await waitUntil(
      () => !target.loading && !target.loadingMore,
      reason: 'TagCatalog refresh',
    );
    expect(target.ready, isTrue);
  }

  group('加载与缓存', () {
    test('首次加载 tags/circles/vas 并进入 ready 状态', () async {
      expect(catalog.ready, isFalse);
      expect(catalog.suggest('耳'), isEmpty);
      expect(catalog.topTags(), isEmpty);

      final future = catalog.ensureLoaded();
      expect(catalog.loading, isTrue, reason: '加载过程中 loading 为 true');
      await future;
      await waitUntil(
        () => !catalog.loading && !catalog.loadingMore,
        reason: '加载完成',
      );

      expect(catalog.ready, isTrue);
      expect(catalog.loading, isFalse);
      expect(catalog.loadingMore, isFalse);
      expect(api.fetchTagsRawCalls, 1);
      expect(api.fetchCirclesRawCalls, 1);
      expect(api.fetchVasRawCalls, 1);
      // 4 个标签 + 2 个社团 + 2 个声优。
      expect(catalog.itemCount, 8);
    });

    test('重复 ensureLoaded 不重复请求', () async {
      await loadCatalog(catalog);
      final tags = api.fetchTagsRawCalls;
      final circles = api.fetchCirclesRawCalls;
      final vas = api.fetchVasRawCalls;
      await catalog.ensureLoaded();
      expect(api.fetchTagsRawCalls, tags);
      expect(api.fetchCirclesRawCalls, circles);
      expect(api.fetchVasRawCalls, vas);
    });

    test('写入本地缓存后，新实例直接读缓存且不请求网络', () async {
      await loadCatalog(catalog);
      final cached = TagCatalog(api: FakeKikoeruApi());
      addTearDown(cached.dispose);
      await cached.ensureLoaded();
      await waitUntil(
        () => !cached.loading && !cached.loadingMore,
        reason: '缓存加载完成',
      );
      expect(cached.ready, isTrue);
      expect(cached.itemCount, catalog.itemCount);
      expect(cached.suggest('耳かき'), isNotEmpty);
      expect(cached.topTags().first.name, 'ASMR');
    });

    test('缓存超过 7 天会重新拉取', () async {
      // 先落一份“过期”缓存（SQLite documents 表）。
      await AppDatabase.instance.writeDocument('tag_catalog', {
        'v': 2,
        'savedAt': DateTime.now()
            .subtract(const Duration(days: 8))
            .toIso8601String(),
        'items': [
          {'n': '旧标签', 't': 'tag', 'c': 1},
        ],
      });

      await loadCatalog(catalog);
      expect(api.fetchTagsRawCalls, 1, reason: '过期缓存应重新拉取');
      expect(catalog.suggest('旧'), isEmpty);
      expect(catalog.suggest('耳かき'), isNotEmpty);
    });

    test('旧版本缓存（无 v 或 v<2）失效并重新拉取', () async {
      // 旧版缓存把日语原文写进 displayName（'d'），必须整体作废重拉。
      await AppDatabase.instance.writeDocument('tag_catalog', {
        'savedAt': DateTime.now().toIso8601String(),
        'items': [
          {'n': '耳かき', 'd': '耳かき', 't': 'tag', 'c': 820},
        ],
      });

      await loadCatalog(catalog);
      expect(api.fetchTagsRawCalls, 1, reason: '旧版本缓存应重新拉取');
      expect(catalog.suggest('耳かき').single.title, '掏耳');
    });

    test('写入的缓存带版本号，避免复用旧版日语展示名', () async {
      await loadCatalog(catalog);
      final doc = await AppDatabase.instance.readDocument('tag_catalog');
      expect(doc?['v'], 2);
      expect(doc?['items'], isA<List>());
    });

    test('refresh 清空并重新拉取', () async {
      await loadCatalog(catalog);
      final before = api.fetchTagsRawCalls;
      await catalog.refresh();
      await waitUntil(
        () => !catalog.loading && !catalog.loadingMore,
        reason: 'refresh 完成',
      );
      expect(api.fetchTagsRawCalls, before + 1);
      expect(catalog.ready, isTrue);
      expect(catalog.suggest('耳かき'), isNotEmpty);
    });

    test('接口失败时静默降级，不抛出', () async {
      api.failWith = ApiException('拉取失败', type: ApiErrorType.network);
      await catalog.ensureLoaded();
      await waitUntil(() => !catalog.loading, reason: '失败结束');
      expect(catalog.ready, isFalse);
      expect(catalog.loading, isFalse);
      expect(catalog.suggest('耳かき'), isEmpty);
    });

    test('dispose 后 ensureLoaded 安全返回', () async {
      catalog.dispose();
      await catalog.ensureLoaded();
      expect(catalog.suggest('耳かき'), isEmpty);
      // tearDown 再 dispose 一次不能抛错：换一个新实例。
      catalog = TagCatalog(api: api);
    });
  });

  group('suggest 联想', () {
    setUp(() async {
      await loadCatalog(catalog);
    });

    test('空查询 / 无匹配返回空', () {
      expect(catalog.suggest(''), isEmpty);
      expect(catalog.suggest('   '), isEmpty);
      expect(catalog.suggest('不存在的关键词zzz'), isEmpty);
    });

    test('精确命中 > 前缀命中 > 包含命中', () {
      final result = catalog.suggest('耳');
      expect(result.map((e) => e.name).toList(), ['耳かき', '耳元工作室']);
      // 精确命中：query 与名称完全相同。
      final exact = catalog.suggest('睡眠');
      expect(exact.first.name, '睡眠');
      expect(exact.first.type, TagSuggestionType.tag);
    });

    test('前缀命中不同计数时的排序与 limit', () async {
      api.tagsRaw = [
        {'name': 'abc低', 'count': 1},
        {'name': 'abc高', 'count': 100},
        {'name': 'xxabc', 'count': 999},
      ];
      final fresh = TagCatalog(api: api);
      addTearDown(fresh.dispose);
      await reloadWith(fresh);
      final result = fresh.suggest('abc');
      expect(result.map((e) => e.name).toList(), ['abc高', 'abc低', 'xxabc']);
      expect(fresh.suggest('abc', limit: 2).length, 2);
    });

    test('大小写与空白归一化', () {
      expect(catalog.suggest(' asmr '), isNotEmpty);
      expect(catalog.suggest('aSmR').first.name, 'ASMR');
    });

    test('匹配 displayName 与 aliases，展示时优先 displayName', () {
      // 耳かき 的 zh-cn 名称「掏耳」作为 displayName。Fake 数据与真实接口一致：
      // i18n 顺序为 en-us → ja-jp → zh-cn，展示名必须取用户语言（中文），
      // 不能取先出现的日语原文。
      final viaAlias = catalog.suggest('掏耳');
      expect(viaAlias, isNotEmpty);
      final item = viaAlias.first;
      expect(item.name, '耳かき');
      expect(item.title, '掏耳');
      expect(item.dslQuery, r'$tag:耳かき$');

      // 输入日语原名仍可命中，但展示仍是中文。
      final viaOriginal = catalog.suggest('耳かき');
      expect(viaOriginal.first.title, '掏耳');
      expect(viaOriginal.first.aliases, contains('Ear cleaning'));
    });

    test('真实接口 i18n 顺序下展示用户语言（中文）而非日语原文', () async {
      api.tagsRaw = [
        {
          'name': '耳かき',
          'count': 820,
          'i18n': {
            'en-us': {'name': 'Ear cleaning'},
            'ja-jp': {'name': '耳かき'},
            'zh-cn': {'name': '掏耳'},
          },
        },
        {
          'name': '中出し',
          'count': 1200,
          'i18n': {
            'en-us': {'name': 'Creampie'},
            'ja-jp': {'name': '中出し'},
            'zh-cn': {'name': '内射/中出'},
          },
        },
        {
          'name': '夜這い',
          'count': 5,
          'i18n': {
            'en-us': {'name': 'Night visit'},
            'ja-jp': {'name': '夜這い'},
          },
        },
      ];
      api.circlesRaw = const [];
      api.vasRaw = const [];
      final fresh = TagCatalog(api: api);
      addTearDown(fresh.dispose);
      await reloadWith(fresh);

      expect(fresh.suggest('耳かき').first.title, '掏耳');
      expect(fresh.suggest('中出').first.title, '内射/中出');
      expect(fresh.topTags().first.title, '内射/中出');
      // 没有中文名时回退英文，而不是日语原文。
      expect(fresh.suggest('夜這い').first.title, 'Night visit');
    });

    test('仅有日语名称时回退原始名称', () async {
      api.tagsRaw = [
        {
          'name': '癒し',
          'count': 100,
          'i18n': {
            'ja-jp': {'name': '癒し'},
          },
        },
      ];
      api.circlesRaw = const [];
      api.vasRaw = const [];
      final fresh = TagCatalog(api: api);
      addTearDown(fresh.dispose);
      await reloadWith(fresh);
      expect(fresh.suggest('癒').first.title, '癒し');
    });

    test('社团与声优类型及 DSL 前缀', () {
      final circle = catalog.suggest('耳元');
      expect(circle.single.type, TagSuggestionType.circle);
      expect(circle.single.dslQuery, r'$circle:耳元工作室$');

      final va = catalog.suggest('恋鈴');
      expect(va.single.type, TagSuggestionType.va);
      expect(va.single.dslQuery, r'$va:恋鈴桃歌$');
    });

    test('同一名称跨类型保留、同类型去重', () async {
      api.tagsRaw = [
        {'name': '重名', 'count': 5},
        {'name': '重名', 'count': 3},
      ];
      api.circlesRaw = [
        {'name': '重名', 'count': 1},
      ];
      api.vasRaw = const [];
      final fresh = TagCatalog(api: api);
      addTearDown(fresh.dispose);
      await reloadWith(fresh);
      final result = fresh.suggest('重名');
      expect(
        result.where((e) => e.type == TagSuggestionType.tag).length,
        1,
        reason: '同类型同名去重',
      );
      expect(
        result.where((e) => e.type == TagSuggestionType.circle).length,
        1,
        reason: '跨类型同名保留',
      );
    });

    test('默认最多 8 条', () async {
      api.tagsRaw = [
        for (var i = 0; i < 12; i++) {'name': '联想$i', 'count': i},
      ];
      api.circlesRaw = const [];
      api.vasRaw = const [];
      final fresh = TagCatalog(api: api);
      addTearDown(fresh.dispose);
      await reloadWith(fresh);
      expect(fresh.suggest('联想').length, 8);
      expect(fresh.suggest('联想', limit: 3).length, 3);
    });
  });

  group('topTags', () {
    setUp(() async {
      await loadCatalog(catalog);
    });

    test('按作品数降序且只包含标签', () {
      final top = catalog.topTags();
      expect(top.map((e) => e.name).toList(), ['ASMR', '睡眠', '耳かき', '淫語']);
      expect(top.every((e) => e.type == TagSuggestionType.tag), isTrue);
      expect(catalog.topTags(limit: 2).map((e) => e.name).toList(), [
        'ASMR',
        '睡眠',
      ]);
    });
  });

  group('TagSuggestion 模型', () {
    test('title / dslQuery / 类型前缀', () {
      const tag = TagSuggestion(
        name: '耳かき',
        type: TagSuggestionType.tag,
        count: 10,
        displayName: '掏耳',
      );
      expect(tag.title, '掏耳');
      expect(tag.dslQuery, r'$tag:耳かき$');
      const bare = TagSuggestion(name: '睡眠', type: TagSuggestionType.tag);
      expect(bare.title, '睡眠');

      expect(TagSuggestionType.tag.label, '标签');
      expect(TagSuggestionType.circle.label, '社团');
      expect(TagSuggestionType.va.label, '声优');
      expect(TagSuggestionType.fromName('circle'), TagSuggestionType.circle);
      expect(TagSuggestionType.fromName('unknown'), TagSuggestionType.tag);
      expect(TagSuggestionType.fromName(null), TagSuggestionType.tag);
    });

    test('toJson / fromJson 往返', () {
      const suggestion = TagSuggestion(
        name: '耳かき',
        displayName: '掏耳',
        type: TagSuggestionType.tag,
        count: 820,
        aliases: ['掏耳', 'Ear cleaning'],
      );
      final restored = TagSuggestion.fromJson(suggestion.toJson());
      expect(restored.name, suggestion.name);
      expect(restored.displayName, suggestion.displayName);
      expect(restored.type, suggestion.type);
      expect(restored.count, suggestion.count);
      expect(restored.aliases, suggestion.aliases);
      expect(restored.title, suggestion.title);
      expect(restored.dslQuery, suggestion.dslQuery);

      final minimal = TagSuggestion.fromJson(const {});
      expect(minimal.name, '');
      expect(minimal.type, TagSuggestionType.tag);
      expect(minimal.count, 0);
      expect(minimal.aliases, isEmpty);
    });

    test('Tag 扩展转换为联想项', () {
      const tag = Tag(
        id: 500,
        name: '耳かき',
        count: 820,
        i18n: {
          'zh-cn': {'name': '掏耳'},
          'ja-jp': {'name': '耳かき'},
        },
      );
      final suggestion = tag.toSuggestion();
      expect(suggestion.name, '耳かき');
      expect(suggestion.type, TagSuggestionType.tag);
      expect(suggestion.count, 820);
      expect(suggestion.displayName, '掏耳');
      expect(suggestion.aliases, contains('掏耳'));
    });
  });
}
