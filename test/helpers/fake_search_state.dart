import 'package:kikoe/core/utils/rj_utils.dart';
import 'package:kikoe/data/models/collection.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/state/search_state.dart';
import 'package:kikoe/state/work_list_controller.dart';

/// 同步、无文件 IO 的搜索状态假实现。
///
/// 真实 [SearchState] 在提交搜索时会先等待搜索历史落盘（真实文件 IO），
/// 这在 widget 测试的 FakeAsync 时间线里不可靠。这里用内存实现替换，
/// 让页面交互与渲染可以确定性断言；持久化逻辑本身由 test/state_test.dart 覆盖。
class FakeSearchState extends SearchState {
  FakeSearchState({
    required super.api,
    List<Work>? allWorks,
    super.historyLimit = 20,
    List<String>? initialHistory,
  }) : _allWorks = allWorks ?? const [] {
    for (final keyword in initialHistory ?? const <String>[]) {
      _recordHistoryEntry(keyword);
    }
  }

  final List<Work> _allWorks;
  final List<Work> _results = [];
  final List<SearchHistoryEntry> _history = [];
  WorkQuery _query = const WorkQuery();
  String _keyword = '';
  bool _hasResults = false;
  final List<Tag> _tags = const [];

  /// 最近一次搜索/应用筛选使用的查询，便于断言页面交互。
  WorkQuery? lastQuery;

  /// searchWorks 被调用次数。
  int searchCalls = 0;

  @override
  List<Work> get works => List.unmodifiable(_results);

  @override
  WorkQuery get query => _query;

  @override
  String get keyword => _keyword;

  @override
  bool get hasResults => _hasResults;

  @override
  bool get isLoading => false;

  @override
  bool get isLoadingMore => false;

  @override
  bool get isEmpty => _hasResults && _results.isEmpty;

  @override
  String? get error => null;

  @override
  bool get hasMore => false;

  @override
  WorkListController? get controller => null;

  @override
  bool get isWorkCode => RjUtils.isWorkCode(_keyword);

  @override
  List<SearchHistoryEntry> get history => List.unmodifiable(_history);

  @override
  bool get historyLoading => false;

  @override
  List<Tag> get tags => _tags;

  bool _matches(Work work, String keyword) {
    final lower = keyword.toLowerCase();
    if (lower.isEmpty) return true;
    return work.title.toLowerCase().contains(lower) ||
        work.workNo.toLowerCase() == lower;
  }

  @override
  Future<void> searchWorks(WorkQuery query) async {
    searchCalls++;
    lastQuery = query;
    _query = query;
    _keyword = (query.keyword ?? '').trim();
    _hasResults = true;
    _results
      ..clear()
      ..addAll(_allWorks.where((w) => _matches(w, _keyword)));
    _recordHistoryEntry(_keyword);
    notifyListeners();
  }

  @override
  Future<void> submit(String keyword) =>
      searchWorks(WorkQuery(keyword: keyword.trim()));

  @override
  Future<void> applyQuery(WorkQuery query) => searchWorks(query);

  @override
  void clearResults() {
    _hasResults = false;
    _keyword = '';
    _query = _query.copyWith(clearKeyword: true);
    notifyListeners();
  }

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> refresh() async => notifyListeners();

  void _recordHistoryEntry(String keyword) {
    if (keyword.isEmpty) return;
    _history.removeWhere((e) => e.keyword == keyword);
    _history.insert(
      0,
      SearchHistoryEntry(keyword: keyword, createdAt: DateTime(2026, 1, 1)),
    );
  }

  @override
  Future<void> removeHistory(String keyword) async {
    _history.removeWhere((e) => e.keyword == keyword);
    notifyListeners();
  }

  @override
  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
  }

  @override
  Future<List<Tag>> loadTags({bool force = false}) async => _tags;
}
