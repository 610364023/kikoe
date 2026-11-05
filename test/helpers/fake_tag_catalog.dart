import 'package:kikoe/services/tags/tag_catalog.dart';

/// 同步、无文件 IO 的 TagCatalog 假实现，供搜索页 widget 测试使用。
///
/// 真实 [TagCatalog] 首次加载会读本地缓存（真实文件 IO），在 testWidgets 的
/// FakeAsync 时间线里不可靠；这里用内存数据替换。TagCatalog 的加载/缓存/排序
/// 逻辑本身由 test/tag_catalog_test.dart 覆盖。
class FakeTagCatalog extends TagCatalog {
  FakeTagCatalog({
    required super.api,
    List<TagSuggestion>? suggestions,
    this.ready = true,
  }) : _suggestions = suggestions ?? defaultSuggestions;

  List<TagSuggestion> _suggestions;
  @override
  bool ready;

  bool _loading = false;
  final bool _loadingMore = false;
  int ensureLoadedCalls = 0;
  int refreshCalls = 0;

  /// 默认联想数据：标签 / 社团 / 声优各一条以上。
  static const List<TagSuggestion> defaultSuggestions = [
    TagSuggestion(
      name: '耳かき',
      type: TagSuggestionType.tag,
      count: 820,
      displayName: '掏耳',
      aliases: ['掏耳'],
    ),
    TagSuggestion(
      name: 'ASMR',
      type: TagSuggestionType.tag,
      count: 10783,
    ),
    TagSuggestion(
      name: '耳元工作室',
      type: TagSuggestionType.circle,
      count: 12,
    ),
    TagSuggestion(
      name: '恋鈴桃歌',
      type: TagSuggestionType.va,
      count: 90,
    ),
  ];

  @override
  bool get loading => _loading;

  @override
  bool get loadingMore => _loadingMore;

  @override
  int get itemCount => _suggestions.length;

  /// 测试辅助：切换目录内容 / ready 状态。
  void seed({List<TagSuggestion>? suggestions, bool? ready}) {
    if (suggestions != null) _suggestions = List.of(suggestions);
    if (ready != null) this.ready = ready;
    notifyListeners();
  }

  @override
  Future<void> ensureLoaded() async {
    ensureLoadedCalls++;
    _loading = true;
    notifyListeners();
    _loading = false;
    notifyListeners();
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
    notifyListeners();
  }

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

  static int _score(TagSuggestion item, String query) {
    final names = <String>[
      item.name,
      if (item.displayName != null) item.displayName!,
      ...item.aliases,
    ];
    var best = 3;
    for (final raw in names) {
      final name = _normalize(raw);
      if (name == query) {
        return 0;
      }
      if (name.startsWith(query)) {
        best = best > 1 ? 1 : best;
      } else if (name.contains(query)) {
        best = best > 2 ? 2 : best;
      }
    }
    return best;
  }

  @override
  List<TagSuggestion> suggest(String query, {int limit = 8}) {
    final q = _normalize(query);
    if (q.isEmpty) return const [];
    final scored = <(TagSuggestion, int)>[
      for (final item in _suggestions)
        if (_score(item, q) < 3) (item, _score(item, q)),
    ]..sort((a, b) {
        final byScore = a.$2.compareTo(b.$2);
        if (byScore != 0) return byScore;
        final byCount = b.$1.count.compareTo(a.$1.count);
        if (byCount != 0) return byCount;
        return a.$1.title.compareTo(b.$1.title);
      });
    return scored.take(limit).map((e) => e.$1).toList(growable: false);
  }

  @override
  List<TagSuggestion> topTags({int limit = 10}) {
    final tags = _suggestions
        .where((e) => e.type == TagSuggestionType.tag)
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return tags.take(limit).toList(growable: false);
  }

  @override
  TagSuggestion? lookup(TagSuggestionType type, String name) {
    for (final item in _suggestions) {
      if (item.type == type && item.name == name) return item;
    }
    return null;
  }
}
