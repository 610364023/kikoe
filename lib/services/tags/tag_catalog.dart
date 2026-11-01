import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/storage/local_store.dart';
import '../../data/api/kikoeru_api.dart';
import '../../data/models/work.dart';

/// 联想项类型。
enum TagSuggestionType {
  tag('标签', r'$tag:'),
  circle('社团', r'$circle:'),
  va('声优', r'$va:');

  const TagSuggestionType(this.label, this.dslPrefix);

  final String label;

  /// ASMR One 高级搜索 DSL 前缀，例如 `$tag:耳かき$`。
  final String dslPrefix;

  static TagSuggestionType fromName(String? name) {
    for (final type in TagSuggestionType.values) {
      if (type.name == name) return type;
    }
    return TagSuggestionType.tag;
  }
}

/// 一条搜索联想。
@immutable
class TagSuggestion {
  const TagSuggestion({
    required this.name,
    required this.type,
    this.count = 0,
    this.displayName,
    this.aliases = const [],
  });

  /// 原始名称（搜索用）。
  final String name;

  /// 展示名称（优先中文/日文翻译）。
  final String? displayName;

  final TagSuggestionType type;
  final int count;

  /// 其他语言别名，用于匹配。
  final List<String> aliases;

  String get title =>
      (displayName != null && displayName!.isNotEmpty) ? displayName! : name;

  /// 点击后填入搜索框的 DSL。
  String get dslQuery => '${type.dslPrefix}$name\$';

  Map<String, dynamic> toJson() => {
        'n': name,
        if (displayName != null && displayName != name) 'd': displayName,
        't': type.name,
        'c': count,
        if (aliases.isNotEmpty) 'a': aliases,
      };

  factory TagSuggestion.fromJson(Map<String, dynamic> json) => TagSuggestion(
        name: (json['n'] ?? '').toString(),
        displayName: json['d']?.toString(),
        type: TagSuggestionType.fromName(json['t']?.toString()),
        count: int.tryParse('${json['c']}') ?? 0,
        aliases: (json['a'] as List?)
                ?.map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toList() ??
            const [],
      );
}

/// 标签 / 社团 / 声优联想目录。
///
/// 数据来源：`/api/tags/`、`/api/circles/`、`/api/vas/`（ASMR One 匿名可用），
/// 本地缓存 7 天；搜索页输入时做实时联想。
class TagCatalog extends ChangeNotifier {
  TagCatalog({required KikoeruApi api}) : _api = api;

  static const Duration _cacheTtl = Duration(days: 7);
  static const int _maxItems = 14000;

  final KikoeruApi _api;
  late final LocalJsonStore _store = LocalJsonStore('tag_catalog');

  final List<TagSuggestion> _items = [];
  bool _ready = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _disposed = false;

  /// 是否已经加载到可用数据。
  bool get ready => _ready;

  bool get loading => _loading;

  /// 社团/声优是否还在后台加载。
  bool get loadingMore => _loadingMore;

  int get itemCount => _items.length;

  /// 确保数据已加载（首次调用会读缓存或拉取；失败时静默降级为空）。
  Future<void> ensureLoaded() async {
    if (_ready || _loading || _disposed) return;
    _loading = true;
    _notify();
    try {
      final cached = await _readCache();
      if (cached != null && cached.isNotEmpty) {
        _items
          ..clear()
          ..addAll(cached);
        _ready = true;
        _notify();
        // 缓存可能缺少社团/声优，后台补齐（失败忽略）
        if (_items.every((e) => e.type == TagSuggestionType.tag)) {
          unawaited(_loadMore());
        }
        return;
      }
      await _loadTags();
      if (_disposed) return;
      _ready = _items.isNotEmpty;
      _notify();
      unawaited(_loadMore());
    } catch (_) {
      _ready = _items.isNotEmpty;
    } finally {
      _loading = false;
      _notify();
    }
  }

  Future<void> refresh() async {
    if (_loading) return;
    _ready = false;
    _items.clear();
    try {
      await _store.clear();
    } catch (_) {}
    await ensureLoaded();
  }

  // ---------------------------------------------------------------------------
  // 联想 / 热门
  // ---------------------------------------------------------------------------

  /// 根据输入实时联想；未加载时返回空列表。
  List<TagSuggestion> suggest(String query, {int limit = 8}) {
    final q = _normalize(query);
    if (q.isEmpty || _items.isEmpty) return const [];
    final scored = <_ScoredSuggestion>[];
    for (final item in _items) {
      final score = _matchScore(item, q);
      if (score < 0) continue;
      scored.add(_ScoredSuggestion(item, score));
    }
    if (scored.isEmpty) return const [];
    scored.sort((a, b) {
      final byScore = a.score.compareTo(b.score);
      if (byScore != 0) return byScore;
      final byCount = b.item.count.compareTo(a.item.count);
      if (byCount != 0) return byCount;
      return a.item.title.compareTo(b.item.title);
    });
    final result = <TagSuggestion>[];
    final seen = <String>{};
    for (final entry in scored) {
      final key = '${entry.item.type.name}:${entry.item.name}';
      if (!seen.add(key)) continue;
      result.add(entry.item);
      if (result.length >= limit) break;
    }
    return result;
  }

  /// 热门标签（按作品数）。
  List<TagSuggestion> topTags({int limit = 10}) {
    final tags = _items
        .where((e) => e.type == TagSuggestionType.tag)
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return tags.take(limit).toList();
  }

  /// 按类型浏览/过滤联想项（供「高级搜索」选择标签、声优、社团）。
  List<TagSuggestion> byType(
    TagSuggestionType type, {
    String query = '',
    int limit = 80,
  }) {
    if (_items.isEmpty) return const [];
    final q = _normalize(query);
    final matches = <TagSuggestion>[];
    for (final item in _items) {
      if (item.type != type) continue;
      if (q.isNotEmpty && _matchScore(item, q) < 0) continue;
      matches.add(item);
    }
    matches.sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      return a.title.compareTo(b.title);
    });
    return matches.take(limit).toList();
  }

  // ---------------------------------------------------------------------------
  // 加载
  // ---------------------------------------------------------------------------

  Future<List<TagSuggestion>?> _readCache() async {
    try {
      final data = await _store.read();
      final savedAt = DateTime.tryParse('${data['savedAt']}');
      if (savedAt == null) return null;
      if (DateTime.now().difference(savedAt) > _cacheTtl) return null;
      final list = data['items'];
      if (list is! List) return null;
      return list
          .whereType<Map>()
          .map((e) => TagSuggestion.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.name.isNotEmpty)
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadTags() async {
    final tags = await _api.fetchTagsRaw();
    for (final json in tags) {
      final item = _tagFromJson(json);
      if (item != null) _items.add(item);
    }
    _trim();
    await _persist();
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _disposed) return;
    _loadingMore = true;
    _notify();
    try {
      final circles = await _api.fetchCirclesRaw();
      if (_disposed) return;
      for (final json in circles) {
        final item = _circleFromJson(json);
        if (item != null) _items.add(item);
      }
      _trim();
      _notify();
      await _persist();
    } catch (_) {
    } finally {
      try {
        final vas = await _api.fetchVasRaw();
        if (!_disposed) {
          for (final json in vas) {
            final item = _vaFromJson(json);
            if (item != null) _items.add(item);
          }
          _trim();
          _notify();
          await _persist();
        }
      } catch (_) {}
      _loadingMore = false;
      _notify();
    }
  }

  TagSuggestion? _tagFromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    final aliases = <String>[];
    String? displayName;
    final i18n = json['i18n'];
    if (i18n is Map) {
      for (final entry in i18n.entries) {
        final value = entry.value;
        if (value is Map) {
          final localized = (value['name'] ?? '').toString().trim();
          if (localized.isEmpty || localized == name) continue;
          if (aliases.length < 6 && !aliases.contains(localized)) {
            aliases.add(localized);
          }
          final key = entry.key.toString();
          if (key == 'zh-cn' && displayName == null) displayName = localized;
          if (key == 'ja-jp' && displayName == null) displayName = localized;
        }
      }
    }
    return TagSuggestion(
      name: name,
      displayName: displayName,
      type: TagSuggestionType.tag,
      count: _int(json['count']),
      aliases: aliases,
    );
  }

  TagSuggestion? _circleFromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    return TagSuggestion(
      name: name,
      type: TagSuggestionType.circle,
      count: _int(json['count']),
    );
  }

  TagSuggestion? _vaFromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    return TagSuggestion(
      name: name,
      type: TagSuggestionType.va,
      count: _int(json['count']),
    );
  }

  Future<void> _persist() async {
    if (_disposed) return;
    try {
      _store.write({
        'savedAt': DateTime.now().toIso8601String(),
        'items': _items.map((e) => e.toJson()).toList(),
      });
      await _store.flush();
    } catch (_) {}
  }

  void _trim() {
    if (_items.length <= _maxItems) return;
    final sorted = List<TagSuggestion>.from(_items)
      ..sort((a, b) => b.count.compareTo(a.count));
    _items
      ..clear()
      ..addAll(sorted.take(_maxItems));
  }

  int _matchScore(TagSuggestion item, String query) {
    var best = -1;
    final names = <String>[
      item.name,
      if (item.displayName != null) item.displayName!,
      ...item.aliases,
    ];
    for (final name in names) {
      final normalized = _normalize(name);
      if (normalized.isEmpty) continue;
      if (normalized == query) {
        best = 0;
        break;
      }
      if (normalized.startsWith(query)) {
        if (best < 1 || best < 0) best = 1;
      } else if (normalized.contains(query)) {
        if (best < 0 || best > 2) best = 2;
      }
    }
    return best;
  }

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

  static int _int(dynamic value) {
    if (value is int) return value;
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _store.dispose();
    super.dispose();
  }
}

class _ScoredSuggestion {
  const _ScoredSuggestion(this.item, this.score);

  final TagSuggestion item;
  final int score;
}

/// 兼容：把标签列表转换为联想项的便捷扩展。
extension TagToSuggestion on Tag {
  TagSuggestion toSuggestion() => TagSuggestion(
        name: name,
        displayName: localizedName('zh'),
        type: TagSuggestionType.tag,
        count: count ?? 0,
        aliases: i18n.values
            .whereType<Map>()
            .map((e) => (e['name'] ?? '').toString())
            .where((e) => e.isNotEmpty && e != name)
            .toList(),
      );
}

