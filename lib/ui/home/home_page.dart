import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../services/tags/tag_catalog.dart';
import '../../state/app_settings.dart';
import '../../state/search_state.dart';
import '../../state/work_list_controller.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';
import '../search/advanced_search_sheet.dart';

/// 首页三个信息流：最新 / 热门 / 高分。
enum _HomeTab {
  latest('最新', WorkOrder.release),
  popular('热门', WorkOrder.dlCount),
  recommend('推荐', WorkOrder.release);

  const _HomeTab(this.label, this.order);

  final String label;
  final WorkOrder order;
}

/// 首页：顶栏常驻搜索框 + 三个排序信息流；搜索与信息流在**同一页面**内无缝切换。
///
/// - 点击/聚焦搜索框：同一页面显示筛选按钮与预选词（历史 / 热门标签 / 联想）；
/// - 提交后当前列表切换为搜索结果，搜索框内出现「取消搜索」按钮；
/// - 取消搜索回到原来的首页信息流（保留滚动位置）；
/// - 选中标签以 chip 形式展示（不显示原始 DSL 代码），高级搜索面板可组合
///   标签 / 声优 / 社团 / 排序 / 筛选条件。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final AppServices _services;
  late final AppSettings _settings;
  late final SearchState _search;
  late final TagCatalog _tagCatalog;
  late List<WorkListController> _controllers;
  late List<ScrollController> _scrollControllers;
  final List<bool> _loaded = [false, false, false];
  int _tab = 0;
  late bool _hideNsfw;
  late int _pageSize;

  final TextEditingController _searchText = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _searchScroll = ScrollController();
  final List<TagSuggestion> _tokens = [];
  WorkOrder _order = WorkOrder.release;
  SortDirection _sort = SortDirection.desc;
  bool _subtitleOnly = false;
  bool _hideNsfwSearch = false;
  bool _showSuggestions = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _services = context.read<AppServices>();
    _settings = _services.settings;
    _search = context.read<SearchState>();
    _tagCatalog = context.read<TagCatalog>();
    _hideNsfw = _settings.hideNsfwInHome;
    _pageSize = _settings.pageSize;
    _order = _settings.defaultOrder;
    _sort = _settings.defaultSort;
    _buildControllers();
    _settings.addListener(_onSettingsChanged);
    _searchFocus.addListener(_onSearchFocusChanged);
    _searchScroll.addListener(_onSearchScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tagCatalog.ensureLoaded();
    });
    _activateTab(0);
  }

  void _buildControllers() {
    final tabs = _HomeTab.values;
    _controllers = [
      for (final tab in tabs)
        WorkListController(
          api: _services.api,
          fetcher: tab == _HomeTab.recommend
              ? (query, page) => _services.api.fetchRecommendations(
                    recommenderUuid: _services.settings.recommenderUuid,
                    page: page,
                    pageSize: query.pageSize,
                  )
              : null,
          query: WorkQuery(
            order: tab.order,
            sort: SortDirection.desc,
            hideNsfw: _hideNsfw,
            pageSize: _pageSize,
          ),
        ),
    ];
    final scrolls = <ScrollController>[];
    for (var i = 0; i < tabs.length; i++) {
      final index = i;
      final scrollController = ScrollController()
        ..addListener(() => _onScroll(index));
      scrolls.add(scrollController);
    }
    _scrollControllers = scrolls;
  }

  void _disposeControllers() {
    for (final controller in _scrollControllers) {
      controller.dispose();
    }
    for (final controller in _controllers) {
      controller.dispose();
    }
  }

  /// 首页隐藏 NSFW / 页面大小是构造参数，设置变化后重建全部 Tab。
  void _onSettingsChanged() {
    if (!mounted) return;
    if (_settings.hideNsfwInHome == _hideNsfw &&
        _settings.pageSize == _pageSize) {
      return;
    }
    _hideNsfw = _settings.hideNsfwInHome;
    _pageSize = _settings.pageSize;
    _disposeControllers();
    _buildControllers();
    for (var i = 0; i < _loaded.length; i++) {
      _loaded[i] = false;
    }
    setState(() {});
    _activateTab(_tab);
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettingsChanged);
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchScroll.removeListener(_onSearchScroll);
    _searchText.dispose();
    _searchFocus.dispose();
    _searchScroll.dispose();
    _disposeControllers();
    super.dispose();
  }

  void _activateTab(int index) {
    if (_loaded[index]) return;
    _loaded[index] = true;
    _controllers[index].loadInitial();
  }

  void _selectTab(int index) {
    if (index == _tab) return;
    setState(() => _tab = index);
    _activateTab(index);
  }

  void _onScroll(int index) {
    if (index != _tab || _searchActive) return;
    final controller = _scrollControllers[index];
    if (!controller.hasClients) return;
    if (controller.position.extentAfter < 600) {
      _controllers[index].loadMore();
    }
  }

  // ---------------------------------------------------------------------------
  // 搜索状态
  // ---------------------------------------------------------------------------

  bool get _hasQuery =>
      _tokens.isNotEmpty || _searchText.text.trim().isNotEmpty;

  bool get _searchActive => _search.hasResults || _submitted || _hasQuery;

  void _onSearchFocusChanged() {
    if (!mounted) return;
    setState(() {
      _showSuggestions = _searchFocus.hasFocus;
    });
  }

  void _onSearchScroll() {
    if (!_searchScroll.hasClients) return;
    if (_searchScroll.position.extentAfter < 600) {
      _search.loadMore();
    }
  }

  /// 点击搜索历史：把其中的 DSL 标签转成 chip，其余文本放回输入框后提交。
  void _applyHistory(String keyword) {
    final pattern = RegExp(r'\$(tag|va|circle):([^$]+)\$');
    final parsed = <TagSuggestion>[];
    for (final match in pattern.allMatches(keyword)) {
      final type = TagSuggestionType.fromName(match.group(1));
      final name = match.group(2)!.trim();
      if (name.isEmpty) continue;
      parsed.add(TagSuggestion(name: name, type: type));
    }
    final rest = keyword
        .replaceAll(pattern, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    setState(() {
      _tokens
        ..clear()
        ..addAll(parsed);
      _searchText.text = rest;
      _showSuggestions = false;
    });
    _searchFocus.unfocus();
    _submitSearch();
  }
  void _addToken(TagSuggestion suggestion) {
    setState(() {
      if (!_tokens.any((e) => e.dslQuery == suggestion.dslQuery)) {
        _tokens.add(suggestion);
      }
      _searchText.clear();
      _showSuggestions = true;
    });
  }

  void _removeToken(TagSuggestion suggestion) {
    setState(() {
      _tokens.remove(suggestion);
      if (_tokens.isEmpty && _searchText.text.trim().isEmpty) {
        _search.clearResults();
        _submitted = false;
      }
    });
  }

  Future<void> _submitSearch() async {
    final text = _searchText.text.trim();
    final parts = <String>[
      for (final token in _tokens) token.dslQuery,
      if (text.isNotEmpty) text,
    ];
    if (parts.isEmpty) {
      setState(() => _showSuggestions = false);
      return;
    }
    final keyword = parts.join(' ');
    _searchFocus.unfocus();
    setState(() {
      _showSuggestions = false;
      _submitted = true;
    });
    await _search.searchWorks(
      WorkQuery(
        keyword: keyword,
        order: _order,
        sort: _sort,
        subtitleOnly: _subtitleOnly,
        hideNsfw: _hideNsfwSearch,
        pageSize: _pageSize,
      ),
    );
    if (mounted) setState(() {});
  }

  void _cancelSearch() {
    _searchText.clear();
    _searchFocus.unfocus();
    _search.clearResults();
    setState(() {
      _tokens.clear();
      _submitted = false;
      _showSuggestions = false;
    });
  }

  Future<void> _openFilterSheet() async {
    final result = await showModalBottomSheet<_SearchFilters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FilterSheet(
        filters: _SearchFilters(
          order: _order,
          sort: _sort,
          subtitleOnly: _subtitleOnly,
          hideNsfw: _hideNsfwSearch,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _order = result.order;
      _sort = result.sort;
      _subtitleOnly = result.subtitleOnly;
      _hideNsfwSearch = result.hideNsfw;
    });
    if (_submitted) await _submitSearch();
  }

  Future<void> _openAdvancedSearch() async {
    final result = await showAdvancedSearchSheet(
      context,
      initial: AdvancedSearchResult(
        tokens: List.of(_tokens),
        order: _order,
        sort: _sort,
        subtitleOnly: _subtitleOnly,
        hideNsfw: _hideNsfwSearch,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _tokens
        ..clear()
        ..addAll(result.tokens);
      _order = result.order;
      _sort = result.sort;
      _subtitleOnly = result.subtitleOnly;
      _hideNsfwSearch = result.hideNsfw;
    });
    await _submitSearch();
  }

  int get _activeFilterCount {
    var count = 0;
    if (_subtitleOnly) count++;
    if (_hideNsfwSearch) count++;
    if (_order != _settings.defaultOrder) count++;
    if (_sort != _settings.defaultSort) count++;
    return count;
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchState>();
    return Scaffold(
      appBar: _buildAppBar(context, search),
      body: Stack(
        children: [
          if (search.hasResults)
            _buildSearchResults(context, search)
          else
            IndexedStack(
              index: _tab,
              children: [
                for (var i = 0; i < _controllers.length; i++)
                  _HomeFeed(
                    controller: _controllers[i],
                    scrollController: _scrollControllers[i],
                    onTapWork: (work) => AppRoutes.openWork(context, work),
                  ),
              ],
            ),
          if (_showSuggestions && _searchFocus.hasFocus)
            Positioned(
              top: 4,
              left: AppSpacing.md,
              right: AppSpacing.md,
              child: _SuggestionPanel(
                query: _searchText.text.trim(),
                history: search.history,
                onPickToken: _addToken,
                onPickHistory: _applyHistory,
              ),
            ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, SearchState search) {
    final theme = Theme.of(context);
    final activeCount = _activeFilterCount;
    return AppBar(
      toolbarHeight: 64,
      titleSpacing: 12,
      title: TextField(
        key: const ValueKey('home-search-field'),
        controller: _searchText,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() => _showSuggestions = _searchFocus.hasFocus),
        onSubmitted: (_) => _submitSearch(),
        style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
        decoration: InputDecoration(
          hintText: '搜索 RJ号 / 关键词 / 标签 / 声优',
          isDense: true,
          filled: true,
          fillColor: theme.colorScheme.surfaceContainerHigh,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide.none,
          ),
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 42,
            minHeight: 20,
          ),
          suffixIcon: _searchActive
              ? IconButton(
                  key: const ValueKey('home-search-cancel'),
                  tooltip: '取消搜索',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: _cancelSearch,
                )
              : IconButton(
                  key: const ValueKey('home-search-submit'),
                  tooltip: '搜索',
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: _submitSearch,
                ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 20,
          ),
        ),
      ),
      actions: _searchActive || _searchFocus.hasFocus
          ? [
              IconButton(
                key: const ValueKey('home-search-filter'),
                tooltip: '筛选',
                onPressed: _openFilterSheet,
                icon: Badge(
                  isLabelVisible: activeCount > 0,
                  label: Text('$activeCount'),
                  child: const Icon(Icons.tune_rounded),
                ),
              ),
              IconButton(
                key: const ValueKey('home-search-advanced'),
                tooltip: '高级搜索',
                onPressed: _openAdvancedSearch,
                icon: const Icon(Icons.manage_search_rounded),
              ),
              const SizedBox(width: 4),
            ]
          : null,
      bottom: !_searchActive && _tokens.isEmpty
          ? PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pagePadding,
                  0,
                  AppSpacing.pagePadding,
                  AppSpacing.sm,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    segments: [
                      for (final tab in _HomeTab.values)
                        ButtonSegment<int>(
                          value: tab.index,
                          label: Text(tab.label),
                        ),
                    ],
                    selected: {_tab},
                    showSelectedIcon: false,
                    expandedInsets: EdgeInsets.zero,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onSelectionChanged: (selection) =>
                        _selectTab(selection.first),
                  ),
                ),
              ),
            )
          : PreferredSize(
              preferredSize: Size.fromHeight(_tokens.isEmpty ? 0 : 46),
              child: _tokens.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.pagePadding,
                        0,
                        AppSpacing.pagePadding,
                        AppSpacing.xs,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final token in _tokens)
                              InputChip(
                                key: ValueKey('home-token-${token.name}'),
                                label: Text(token.title),
                                deleteIcon:
                                    const Icon(Icons.close_rounded, size: 16),
                                onDeleted: () => _removeToken(token),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
    );
  }

  Widget _buildSearchResults(BuildContext context, SearchState search) {
    final theme = Theme.of(context);
    final works = search.works;
    final controller = search.controller;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_showSuggestions) {
          setState(() => _showSuggestions = false);
          _searchFocus.unfocus();
        }
      },
      child: RefreshIndicator(
        onRefresh: search.refresh,
        child: CustomScrollView(
          controller: _searchScroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pagePadding,
                  AppSpacing.sm,
                  AppSpacing.pagePadding,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        keywordLabel(search.query.keyword ?? ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (controller != null && controller.pagination.totalCount > 0)
                      Text(
                        '共 ${controller.pagination.totalCount} 个结果',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (works.isEmpty && (search.isLoading || controller == null))
              const SliverToBoxAdapter(child: _FeedSkeleton())
            else if (works.isEmpty && search.error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: ErrorView(
                  message: search.error!,
                  onRetry: search.refresh,
                ),
              )
            else if (works.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  title: '没有找到相关作品',
                  subtitle: '换个关键词、减少筛选条件，或试试标签/声优/社团筛选',
                  icon: Icons.search_off_rounded,
                  actionLabel: '重新筛选',
                  onAction: _openFilterSheet,
                ),
              )
            else ...[
              WorkSliverGrid(
                works: works,
                onTapWork: (work) => AppRoutes.openWork(context, work),
                loadingMore: search.isLoadingMore,
                hasMore: search.hasMore,
                onLoadMore: search.loadMore,
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: search.hasMore ? AppSpacing.xl : AppSpacing.lg,
                  child: search.hasMore
                      ? null
                      : Center(
                          child: Text(
                            '已经到底啦',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 搜索结果头部的关键词展示（DSL → 可读形式）。
String keywordLabel(String keyword) {
  var text = keyword;
  for (final type in TagSuggestionType.values) {
    final pattern = RegExp(
      RegExp.escape(type.dslPrefix) + r'([^$]+)' + r'\$',
    );
    text = text.replaceAllMapped(pattern, (m) => '「${m[1]}」');
  }
  text = text.trim();
  return text.isEmpty ? '搜索结果' : text;
}
/// 单个首页信息流。
class _HomeFeed extends StatelessWidget {
  const _HomeFeed({
    required this.controller,
    required this.scrollController,
    required this.onTapWork,
  });

  final WorkListController controller;
  final ScrollController scrollController;
  final ValueChanged<Work> onTapWork;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return RefreshIndicator(
          onRefresh: controller.refresh,
          child: CustomScrollView(
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: _buildSlivers(context),
          ),
        );
      },
    );
  }

  List<Widget> _buildSlivers(BuildContext context) {
    final works = controller.works;
    if (works.isEmpty && (controller.isLoading || !controller.initialized)) {
      return const [SliverToBoxAdapter(child: _FeedSkeleton())];
    }
    if (works.isEmpty && controller.error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            message: controller.error!,
            onRetry: () => controller.loadInitial(force: true),
          ),
        ),
      ];
    }
    if (works.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            title: '暂无作品',
            subtitle: '下拉刷新试试',
            icon: Icons.inbox_outlined,
            actionLabel: '刷新',
            onAction: controller.loadInitial,
          ),
        ),
      ];
    }
    return [
      WorkSliverGrid(
        works: works,
        onTapWork: onTapWork,
        loadingMore: controller.isLoadingMore,
        hasMore: controller.hasMore,
        onLoadMore: controller.loadMore,
      ),
      if (!controller.hasMore)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.md,
              bottom: AppSpacing.xl,
            ),
            child: Center(
              child: Text(
                '已经到底啦',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        )
      else
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
    ];
  }
}

/// 聚焦搜索框时展示的预选词：搜索历史 / 热门标签 / 实时联想。
class _SuggestionPanel extends StatelessWidget {
  const _SuggestionPanel({
    required this.query,
    required this.history,
    required this.onPickToken,
    required this.onPickHistory,
  });

  final String query;
  final List<SearchHistoryEntry> history;
  final ValueChanged<TagSuggestion> onPickToken;
  final ValueChanged<String> onPickHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final catalog = context.watch<TagCatalog>();
    final suggestions =
        query.isEmpty ? const <TagSuggestion>[] : catalog.suggest(query);
    final hotTags = catalog.topTags(limit: 10);
    final showHistory = query.isEmpty && history.isNotEmpty;
    final showHot = query.isEmpty && hotTags.isNotEmpty;

    if (query.isNotEmpty && suggestions.isEmpty && !catalog.loading) {
      return const SizedBox.shrink();
    }

    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surfaceContainerLow,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (query.isNotEmpty) ...[
              _sectionTitle(context, '联想'),
              for (final suggestion in suggestions)
                ListTile(
                  key: ValueKey('home-suggest-${suggestion.name}'),
                  dense: true,
                  leading: Icon(_iconFor(suggestion.type), size: 20),
                  title: Text(suggestion.title),
                  subtitle: suggestion.displayName != null &&
                          suggestion.name != suggestion.title
                      ? Text(suggestion.name)
                      : null,
                  trailing: suggestion.count > 0
                      ? Text('${suggestion.count}')
                      : null,
                  onTap: () => onPickToken(suggestion),
                ),
            ] else ...[
              if (showHistory) ...[
                _sectionTitle(context, '搜索历史'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final entry in history.take(8))
                        ActionChip(
                          label: Text(
                            keywordLabel(entry.keyword),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () => onPickHistory(entry.keyword),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
              ],
              if (showHot) ...[
                _sectionTitle(context, '热门标签'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in hotTags)
                        ActionChip(
                          avatar: Icon(
                            _iconFor(tag.type),
                            size: 15,
                          ),
                          label: Text(tag.title),
                          onPressed: () => onPickToken(tag),
                        ),
                    ],
                  ),
                ),
              ],
              if (!showHistory && !showHot)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    catalog.loading ? '正在加载标签…' : '输入关键词，或使用右侧筛选/高级搜索',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  static IconData _iconFor(TagSuggestionType type) => switch (type) {
        TagSuggestionType.tag => Icons.sell_rounded,
        TagSuggestionType.circle => Icons.groups_rounded,
        TagSuggestionType.va => Icons.mic_rounded,
      };
}

/// 搜索筛选条件。
class _SearchFilters {
  const _SearchFilters({
    required this.order,
    required this.sort,
    required this.subtitleOnly,
    required this.hideNsfw,
  });

  final WorkOrder order;
  final SortDirection sort;
  final bool subtitleOnly;
  final bool hideNsfw;
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filters});

  final _SearchFilters filters;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late WorkOrder _order = widget.filters.order;
  late SortDirection _sort = widget.filters.sort;
  late bool _subtitleOnly = widget.filters.subtitleOnly;
  late bool _hideNsfw = widget.filters.hideNsfw;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
          child: Row(
            children: [
              const Icon(Icons.tune_rounded),
              const SizedBox(width: 8),
              Text('筛选', style: theme.textTheme.titleMedium),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() {
                  _order = WorkOrder.release;
                  _sort = SortDirection.desc;
                  _subtitleOnly = false;
                  _hideNsfw = false;
                }),
                child: const Text('重置'),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<WorkOrder>(
                value: _order,
                decoration: const InputDecoration(
                  labelText: '排序方式',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final order in WorkOrder.values)
                    DropdownMenuItem(
                      value: order,
                      child: Text(order.label),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _order = value);
                },
              ),
              const SizedBox(height: 12),
              SegmentedButton<SortDirection>(
                segments: const [
                  ButtonSegment(
                    value: SortDirection.desc,
                    label: Text('降序'),
                  ),
                  ButtonSegment(
                    value: SortDirection.asc,
                    label: Text('升序'),
                  ),
                ],
                selected: {_sort},
                showSelectedIcon: false,
                onSelectionChanged: (selection) =>
                    setState(() => _sort = selection.first),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('仅中文字幕'),
                value: _subtitleOnly,
                onChanged: (value) => setState(() => _subtitleOnly = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('隐藏 NSFW（R18）内容'),
                value: _hideNsfw,
                onChanged: (value) => setState(() => _hideNsfw = value),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(
                        _SearchFilters(
                          order: _order,
                          sort: _sort,
                          subtitleOnly: _subtitleOnly,
                          hideNsfw: _hideNsfw,
                        ),
                      ),
                      child: const Text('应用'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 信息流首屏骨架：masonry 双列卡片占位（封面 4:3）。
class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(
      context,
    ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.lg,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _skeletonColumn(base, 3)),
          const SizedBox(width: 10),
          Expanded(child: _skeletonColumn(base, 3)),
        ],
      ),
    );
  }

  Widget _skeletonColumn(Color base, int count) {
    return Column(
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: _CardSkeleton(color: base),
          ),
      ],
    );
  }
}

/// 卡片流骨架卡片：4:3 封面占位 + 若干文字条。
class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 12,
          width: double.infinity,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 12,
          width: 90,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ],
    );
  }
}





