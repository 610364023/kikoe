import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../services/tags/tag_catalog.dart';
import '../../state/app_settings.dart';
import '../../state/search_state.dart';
import '../../state/work_list_controller.dart';
import '../common/pill_widgets.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';
import '../search/advanced_search_sheet.dart';

/// 首页三个信息流：最新 / 热门 / 推荐。
enum _HomeTab {
  latest('最新', WorkOrder.release),
  popular('热门', WorkOrder.dlCount),
  recommend('推荐', WorkOrder.release);

  const _HomeTab(this.label, this.order);

  final String label;
  final WorkOrder order;
}

/// 首页：顶栏常驻搜索框 + 三个排序信息流；搜索与信息流在同一页面内无缝切换。
///
/// - 已选标签以胶囊形式**内嵌在搜索框内部**，可点击 × 删除，输入为空时可用
///   退格键删除最后一个标签（best-effort）；
/// - 聚焦但未输入时只显示搜索历史；输入后显示标签/社团/声优联想；
/// - 提交后当前列表切换为搜索结果，搜索框内出现「取消搜索」按钮；
/// - 取消搜索回到原来的首页信息流（保留滚动位置）。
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
  late final PageController _pageController;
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
    _pageController = PageController();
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
    _pageController.dispose();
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
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// PageView 滑动切换后同步选中态（同时保证该页已加载）。
  void _onPageChanged(int index) {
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

  /// 获得焦点时展开预选词面板；失焦**不**自动收起（由显式关闭点控制），
  /// 避免点击预选词时因失焦导致整块面板消失。
  void _onSearchFocusChanged() {
    if (!mounted) return;
    if (_searchFocus.hasFocus && !_showSuggestions) {
      setState(() => _showSuggestions = true);
    }
  }

  void _onSearchScroll() {
    if (!_searchScroll.hasClients) return;
    if (_searchScroll.position.extentAfter < 600) {
      _search.loadMore();
    }
  }

  /// 输入为空时按退格键删除最后一个标签（best-effort）。
  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _searchText.text.isEmpty &&
        _tokens.isNotEmpty) {
      _removeToken(_tokens.last);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _dismissSuggestions() {
    if (!_showSuggestions) return;
    setState(() => _showSuggestions = false);
    _searchFocus.unfocus();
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
      // 选中预选词后收起面板（保留输入框焦点，继续输入会重新展开）。
      _showSuggestions = false;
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

  Future<void> _deleteHistory(String keyword) async {
    await _search.removeHistory(keyword);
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

  /// 左侧 X：清除搜索状态并回到首页信息流（保持 PageView 当前位置）。
  void _clearSearchAndReturnHome() {
    _searchText.clear();
    _search.clearResults();
    _searchFocus.unfocus();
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
    // 面板显隐只由 _showSuggestions 控制：失焦不自动收起（显式关闭点负责）。
    final showPanel = _showSuggestions;
    // 实际有内容可展示时才把搜索框底部改为直角，避免空面板时出现“平底胶囊”。
    final query = _searchText.text.trim();
    final panelHasContent = query.isEmpty
        ? search.history.isNotEmpty
        : _tagCatalog.suggest(query, limit: 8).isNotEmpty;
    final panelShown = showPanel && panelHasContent;
    return Scaffold(
      body: Column(
        children: [
          _buildHeader(context, panelShown),
          Expanded(
            child: Stack(
              children: [
                // IndexedStack 保持 PageView 常驻：搜索结果打开/关闭时各信息流的
                // 滚动位置仍然保留。
                Positioned.fill(
                  child: IndexedStack(
                    index: search.hasResults ? 1 : 0,
                    children: [
                      PageView(
                        controller: _pageController,
                        onPageChanged: _onPageChanged,
                        children: [
                          for (var i = 0; i < _controllers.length; i++)
                            _HomeFeed(
                              controller: _controllers[i],
                              scrollController: _scrollControllers[i],
                              onTapWork: (work) {
                                // 打开作品页时显式收起面板。
                                _dismissSuggestions();
                                AppRoutes.openWork(context, work);
                              },
                            ),
                        ],
                      ),
                      search.hasResults
                          ? _buildSearchResults(context, search)
                          : const SizedBox.shrink(),
                    ],
                  ),
                ),
                if (showPanel)
                  Positioned(
                    top: 0,
                    left: 12,
                    right: 12,
                    child: _SuggestionPanel(
                      query: _searchText.text.trim(),
                      history: search.history,
                      onPickToken: _addToken,
                      onPickHistory: _applyHistory,
                      onDeleteHistory: _deleteHistory,
                    ),
                  ),
                // 顶部分段移到页面底部悬浮；搜索激活/面板展开时隐藏，避免遮挡。
                if (!_searchActive && !showPanel)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12,
                    child: Center(child: _buildTabPill(context)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool panelShown) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: SafeArea(
        bottom: false,
        // 面板展开时去掉底部内边距，让面板紧贴搜索框。
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, panelShown ? 0 : 4),
          child: _buildSearchBar(context, panelShown),
        ),
      ),
    );
  }

  /// 悬浮在信息流底部的胶囊分段（最新 / 热门 / 推荐）。
  Widget _buildTabPill(BuildContext context) {
    return PillSegmented<String>(
      keyPrefix: 'home-tab',
      dense: true,
      segments: const [
        PillSegment<String>(value: 'latest', label: '最新'),
        PillSegment<String>(value: 'popular', label: '热门'),
        PillSegment<String>(value: 'recommend', label: '推荐'),
      ],
      selected: _HomeTab.values[_tab].name,
      onChanged: (value) {
        final index = _HomeTab.values.indexWhere((tab) => tab.name == value);
        if (index >= 0) _selectTab(index);
      },
    );
  }

  /// 胶囊搜索框：内部左侧为已选标签胶囊，右侧为筛选 / 高级搜索 / 提交。
  /// 左侧图标在搜索态变为「清除并返回主页」的 X，否则为可聚焦的搜索图标。
  Widget _buildSearchBar(BuildContext context, bool panelShown) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSearching = _showSuggestions || _searchActive;
    return Container(
      key: const ValueKey('home-search-bar'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        // 面板展开时底部改为直角，与同色面板无缝连接；否则保持完整胶囊。
        borderRadius: panelShown
            ? const BorderRadius.vertical(top: Radius.circular(999))
            : AppRadius.radiusPill,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (isSearching)
            IconButton(
              key: const ValueKey('home-search-clear'),
              tooltip: '清除并返回主页',
              visualDensity: VisualDensity.compact,
              onPressed: _clearSearchAndReturnHome,
              icon: const Icon(Icons.close_rounded, size: 20),
            )
          else
            IconButton(
              key: const ValueKey('home-search-leading'),
              tooltip: '搜索',
              visualDensity: VisualDensity.compact,
              onPressed: () => _searchFocus.requestFocus(),
              icon: Icon(
                Icons.search_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final token in _tokens)
                  _SearchTokenChip(
                    key: ValueKey<String>('home-token-${token.name}'),
                    token: token,
                    onDeleted: () => _removeToken(token),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 120),
                  child: Focus(
                    onKeyEvent: _onSearchKey,
                    child: TextField(
                      key: const ValueKey('home-search-field'),
                      controller: _searchText,
                      focusNode: _searchFocus,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() => _showSuggestions = true),
                      onSubmitted: (_) => _submitSearch(),
                      onTap: () => setState(() => _showSuggestions = true),
                      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: _tokens.isEmpty
                            ? '搜索 RJ号 / 关键词 / 标签 / 声优'
                            : '继续输入…',
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 筛选 / 高级搜索移入搜索框内部（提交按钮之前）。
          if (isSearching) ...[
            IconButton(
              key: const ValueKey('home-search-filter'),
              tooltip: '筛选',
              visualDensity: VisualDensity.compact,
              onPressed: _openFilterSheet,
              icon: Badge(
                isLabelVisible: _activeFilterCount > 0,
                label: Text('$_activeFilterCount'),
                child: const Icon(Icons.tune_rounded, size: 20),
              ),
            ),
            IconButton(
              key: const ValueKey('home-search-advanced'),
              tooltip: '高级搜索',
              visualDensity: VisualDensity.compact,
              onPressed: _openAdvancedSearch,
              icon: const Icon(Icons.manage_search_rounded, size: 20),
            ),
          ],
          if (isSearching)
            IconButton(
              key: const ValueKey('home-search-submit'),
              tooltip: '搜索',
              visualDensity: VisualDensity.compact,
              onPressed: _submitSearch,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchResults(BuildContext context, SearchState search) {
    final theme = Theme.of(context);
    final works = search.works;
    final controller = search.controller;
    return RefreshIndicator(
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      keywordLabel(search.query.keyword ?? ''),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (controller != null &&
                      controller.pagination.totalCount > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '共 ${controller.pagination.totalCount} 个结果',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (works.isEmpty && (search.isLoading || controller == null))
            const SliverToBoxAdapter(child: _FeedSkeleton())
          else if (works.isEmpty && search.error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorView(message: search.error!, onRetry: search.refresh),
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
              onTapWork: (work) {
                _dismissSuggestions();
                AppRoutes.openWork(context, work);
              },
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
    );
  }
}

/// 搜索结果头部的关键词展示（DSL → 可读形式）。
String keywordLabel(String keyword) {
  var text = keyword;
  for (final type in TagSuggestionType.values) {
    final pattern = RegExp(RegExp.escape(type.dslPrefix) + r'([^$]+)' + r'\$');
    text = text.replaceAllMapped(pattern, (m) => '「${m[1]}」');
  }
  text = text.trim();
  return text.isEmpty ? '搜索结果' : text;
}

/// 搜索框内部的已选标签胶囊（点击 × 删除）。
class _SearchTokenChip extends StatelessWidget {
  const _SearchTokenChip({
    super.key,
    required this.token,
    required this.onDeleted,
  });

  final TagSuggestion token;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.fromLTRB(12, 3, 3, 3),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              token.title,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onPrimaryContainer,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(width: 2),
          Tooltip(
            message: '删除标签',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onDeleted,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个首页信息流（PageView 的其中一页）。
///
/// 使用 [AutomaticKeepAliveClientMixin] 保持存活：左右滑动切换 / 搜索后返回
/// 时都能保留滚动位置与已加载的分页数据。
class _HomeFeed extends StatefulWidget {
  const _HomeFeed({
    required this.controller,
    required this.scrollController,
    required this.onTapWork,
  });

  final WorkListController controller;
  final ScrollController scrollController;
  final ValueChanged<Work> onTapWork;

  @override
  State<_HomeFeed> createState() => _HomeFeedState();
}

class _HomeFeedState extends State<_HomeFeed>
    with AutomaticKeepAliveClientMixin<_HomeFeed> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        return RefreshIndicator(
          onRefresh: widget.controller.refresh,
          child: CustomScrollView(
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: _buildSlivers(context),
          ),
        );
      },
    );
  }

  List<Widget> _buildSlivers(BuildContext context) {
    final controller = widget.controller;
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
        onTapWork: widget.onTapWork,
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
      // 悬浮胶囊分段会盖住底部区域，预留足够滚动空间。
      const SliverToBoxAdapter(child: SizedBox(height: 56)),
    ];
  }
}

/// 搜索预选词面板（展开时与上方胶囊搜索框无缝连接）：
/// - 查询为空：只显示搜索历史（无标题、无热门标签；左滑删除单条）；
/// - 查询非空：显示标签/社团/声优联想（中文标题 + 作品数）。
class _SuggestionPanel extends StatelessWidget {
  const _SuggestionPanel({
    required this.query,
    required this.history,
    required this.onPickToken,
    required this.onPickHistory,
    required this.onDeleteHistory,
  });

  final String query;
  final List<SearchHistoryEntry> history;
  final ValueChanged<TagSuggestion> onPickToken;
  final ValueChanged<String> onPickHistory;
  final ValueChanged<String> onDeleteHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final catalog = context.watch<TagCatalog>();
    final trimmed = query.trim();

    final List<Widget> rows;
    if (trimmed.isEmpty) {
      if (history.isEmpty) return const SizedBox.shrink();
      rows = [
        for (final entry in history)
          Dismissible(
            key: ValueKey<String>('home-history-dismiss-${entry.keyword}'),
            direction: DismissDirection.endToStart,
            background: Container(
              color: scheme.errorContainer,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              child: Icon(
                Icons.delete_outline_rounded,
                size: 20,
                color: scheme.onErrorContainer,
              ),
            ),
            onDismissed: (_) => onDeleteHistory(entry.keyword),
            child: _SuggestionRow(
              key: ValueKey<String>('home-history-${entry.keyword}'),
              icon: Icons.history_rounded,
              title: keywordLabel(entry.keyword),
              onTap: () => onPickHistory(entry.keyword),
            ),
          ),
      ];
    } else {
      final suggestions = catalog.suggest(trimmed, limit: 8);
      if (suggestions.isEmpty) return const SizedBox.shrink();
      rows = [
        for (final suggestion in suggestions)
          _SuggestionRow(
            key: ValueKey<String>('home-suggest-${suggestion.name}'),
            icon: _suggestionIcon(suggestion.type),
            title: suggestion.title,
            trailing: suggestion.count > 0
                ? Text(
                    '${suggestion.count}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : null,
            onTap: () => onPickToken(suggestion),
          ),
      ];
    }

    // 行间细分割线（从图标右侧开始），行本身用紧凑自定义样式。
    final children = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        children.add(
          Divider(
            height: 0.6,
            thickness: 0.6,
            indent: 56,
            endIndent: 16,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        );
      }
      children.add(rows[i]);
    }

    return Material(
      elevation: 6,
      color: scheme.surfaceContainerHigh,
      // 顶部两角不圆、底部两角圆：面板与上方胶囊搜索框无缝连接。
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 2),
          children: children,
        ),
      ),
    );
  }
}

/// 面板中的紧凑单行：类型图标 + 可读标题 + 可选 trailing（作品数）。
class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
        child: Row(
          children: [
            Icon(icon, size: 19, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: theme.textTheme.bodyMedium)),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

IconData _suggestionIcon(TagSuggestionType type) => switch (type) {
  TagSuggestionType.tag => Icons.sell_rounded,
  TagSuggestionType.circle => Icons.groups_rounded,
  TagSuggestionType.va => Icons.mic_rounded,
};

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
                decoration: InputDecoration(
                  labelText: '排序方式',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.radiusPill,
                  ),
                ),
                items: [
                  for (final order in WorkOrder.values)
                    DropdownMenuItem(value: order, child: Text(order.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _order = value);
                },
              ),
              const SizedBox(height: 12),
              Center(
                child: PillSegmented<SortDirection>(
                  dense: true,
                  segments: const [
                    PillSegment<SortDirection>(
                      value: SortDirection.desc,
                      label: '降序',
                    ),
                    PillSegment<SortDirection>(
                      value: SortDirection.asc,
                      label: '升序',
                    ),
                  ],
                  selected: _sort,
                  onChanged: (value) => setState(() => _sort = value),
                ),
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
