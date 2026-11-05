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
    _services.homeSearchMode.addListener(_onSearchModeChanged);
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
    // 页面销毁时恢复 AppShell 底栏，避免全屏搜索模式残留。
    _services.homeSearchMode.removeListener(_onSearchModeChanged);
    _services.homeSearchMode.value = false;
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

  /// 更新预选框显隐，并同步 AppShell 的全屏搜索模式（隐藏底栏/迷你播放器）。
  void _setSuggestionsVisible(bool visible) {
    if (!mounted) return;
    if (_showSuggestions != visible) {
      setState(() => _showSuggestions = visible);
    }
    final mode = _services.homeSearchMode;
    if (mode.value != visible) mode.value = visible;
  }

  /// AppShell 拦截系统返回时会直接关闭全屏搜索模式（见 AppShell），
  /// 这里同步收起预选框与焦点。
  void _onSearchModeChanged() {
    final visible = _services.homeSearchMode.value;
    if (visible == _showSuggestions || !mounted) return;
    setState(() => _showSuggestions = visible);
    if (!visible) _searchFocus.unfocus();
  }

  /// 获得焦点时展开预选词面板；失焦**不**自动收起（由显式关闭点控制），
  /// 避免点击预选词时因失焦导致整块面板消失。
  void _onSearchFocusChanged() {
    if (!mounted) return;
    if (_searchFocus.hasFocus && !_showSuggestions) {
      _setSuggestionsVisible(true);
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
    _setSuggestionsVisible(false);
    _searchFocus.unfocus();
  }

  /// 点击搜索历史：把其中的 DSL 标签转成 chip，其余文本放回输入框后提交。
  void _applyHistory(String keyword) {
    final pattern = RegExp(r'\$(tag|va|circle):([^$]+)\$');
    final catalog = context.read<TagCatalog>();
    final parsed = <TagSuggestion>[];
    for (final match in pattern.allMatches(keyword)) {
      final type = TagSuggestionType.fromName(match.group(1));
      final name = match.group(2)!.trim();
      if (name.isEmpty) continue;
      // 历史里存的是搜索用原始名（可能是日语）；展示时换成用户语言的名称。
      final known = catalog.lookup(type, name);
      parsed.add(
        TagSuggestion(
          name: name,
          type: type,
          displayName: known?.displayName,
          aliases: known?.aliases ?? const [],
        ),
      );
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
    });
    _setSuggestionsVisible(false);
    _searchFocus.unfocus();
    _submitSearch();
  }

  void _addToken(TagSuggestion suggestion) {
    setState(() {
      if (!_tokens.any((e) => e.dslQuery == suggestion.dslQuery)) {
        _tokens.add(suggestion);
      }
      _searchText.clear();
    });
    // 选中预选词后收起面板（保留输入框焦点，继续输入会重新展开）。
    _setSuggestionsVisible(false);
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
      _setSuggestionsVisible(false);
      return;
    }
    final keyword = parts.join(' ');
    _searchFocus.unfocus();
    _setSuggestionsVisible(false);
    setState(() => _submitted = true);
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
    });
    _setSuggestionsVisible(false);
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
    // 预选框显隐只由 _showSuggestions 控制：失焦不自动收起（显式关闭点负责）。
    final showPanel = _showSuggestions;
    return PopScope(
      // 全屏预选框展开时，系统返回先收起预选框而不是退出 App。
      canPop: !showPanel,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _dismissSuggestions();
      },
      child: Scaffold(
        body: Column(
          children: [
            _buildHeader(context, showPanel),
            Expanded(
              child: Stack(
                children: [
                  // IndexedStack 保持 PageView 常驻：搜索结果打开/关闭时各信息流的
                  // 滚动位置仍然保留。
                  Positioned.fill(
                    child: ExcludeSemantics(
                      excluding: showPanel,
                      child: IgnorePointer(
                        ignoring: showPanel,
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
                    ),
                  ),
                  // 预选框全屏铺满信息流区域（圆角/浮层/最大高度都已取消）。
                  if (showPanel)
                    Positioned.fill(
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
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool panelShown) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: SafeArea(
        bottom: false,
        // 全屏预选框展开时卡片下方留 8，和预选框顶部分割线形成层次。
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, panelShown ? 8 : 6),
          child: _buildSearchBar(context),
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

  /// 搜索卡片。
  ///
  /// 空闲时是一行高对比搜索框；进入搜索态后左侧放大镜变为「清除并返回
  /// 主页」的 X，右侧出现筛选 / 高级搜索 / 提交。已选标签不再挤在输入行里
  /// 把胶囊撑成多行，而是收在卡片底部的独立标签行中横向滚动。
  Widget _buildSearchBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSearching = _showSuggestions || _searchActive;
    final hasQuery = _hasQuery;
    return AnimatedContainer(
      key: const ValueKey('home-search-bar'),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: AppSurfaces.cardElevated(scheme),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: _showSuggestions
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.6),
          width: _showSuggestions ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 50,
            child: Row(
              children: [
                const SizedBox(width: 2),
                if (isSearching)
                  _SearchIconButton(
                    key: const ValueKey('home-search-clear'),
                    tooltip: '清除并返回主页',
                    icon: Icons.close_rounded,
                    onPressed: _clearSearchAndReturnHome,
                  )
                else
                  _SearchIconButton(
                    key: const ValueKey('home-search-leading'),
                    tooltip: '搜索',
                    icon: Icons.search_rounded,
                    color: scheme.primary,
                    onPressed: _focusSearch,
                  ),
                Expanded(
                  child: Focus(
                    onKeyEvent: _onSearchKey,
                    child: TextField(
                      key: const ValueKey('home-search-field'),
                      controller: _searchText,
                      focusNode: _searchFocus,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) {
                        setState(() {});
                        _setSuggestionsVisible(true);
                      },
                      onSubmitted: (_) => _submitSearch(),
                      onTap: () => _setSuggestionsVisible(true),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurface,
                      ),
                      decoration: InputDecoration(
                        hintText: isSearching
                            ? (_tokens.isEmpty ? '输入关键词或 RJ 号' : '继续输入…')
                            : '搜索 RJ号 / 关键词 / 标签 / 声优',
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 10,
                        ),
                        hintStyle: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          color: scheme.onSurfaceVariant.withValues(
                            alpha: 0.72,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // 筛选放主动作区；未进入搜索态时也保留，便于先设条件再搜。
                _SearchIconButton(
                  key: const ValueKey('home-search-filter'),
                  tooltip: '筛选',
                  icon: Icons.tune_rounded,
                  badge: _activeFilterCount,
                  onPressed: _openFilterSheet,
                ),
                if (isSearching) ...[
                  _SearchIconButton(
                    key: const ValueKey('home-search-advanced'),
                    tooltip: '高级搜索',
                    icon: Icons.manage_search_rounded,
                    onPressed: _openAdvancedSearch,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, right: 8),
                    child: IconButton.filled(
                      key: const ValueKey('home-search-submit'),
                      tooltip: '搜索',
                      onPressed: hasQuery ? _submitSearch : null,
                      style: IconButton.styleFrom(
                        fixedSize: const Size(38, 38),
                        padding: EdgeInsets.zero,
                        // 品牌淡粉填充（与主按钮 / 选中胶囊一致）。
                        backgroundColor: AppTheme.brandFill(scheme),
                        foregroundColor: AppTheme.onBrandFill(scheme),
                        disabledBackgroundColor: scheme.surfaceContainerHighest,
                        disabledForegroundColor: scheme.onSurfaceVariant
                            .withValues(alpha: 0.55),
                      ),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 19),
                    ),
                  ),
                ] else
                  const SizedBox(width: 8),
              ],
            ),
          ),
          if (_tokens.isNotEmpty) ...[
            Divider(
              height: 1,
              thickness: 1,
              indent: 12,
              endIndent: 12,
              color: scheme.outlineVariant.withValues(alpha: 0.4),
            ),
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(
                    Icons.sell_rounded,
                    size: 15,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 12),
                      child: Row(
                        children: [
                          for (var i = 0; i < _tokens.length; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            Center(
                              child: _SearchTokenChip(
                                key: ValueKey<String>(
                                  'home-token-${_tokens[i].name}',
                                ),
                                token: _tokens[i],
                                onDeleted: () => _removeToken(_tokens[i]),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 点击空闲态放大镜：聚焦并把预选面板重新展开。
  void _focusSearch() {
    _searchFocus.requestFocus();
    _setSuggestionsVisible(true);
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
                      _localizedKeyword(
                        context.watch<TagCatalog>(),
                        search.query.keyword ?? '',
                      ),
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
///
/// [localizedTitle] 可选：把 DSL 里的原始标签/社团/声优名换成用户语言的
/// 展示名（历史记录与结果头部都复用，避免出现日语原文）。
String keywordLabel(
  String keyword, {
  String? Function(TagSuggestionType type, String name)? localizedTitle,
}) {
  var text = keyword;
  for (final type in TagSuggestionType.values) {
    final pattern = RegExp(RegExp.escape(type.dslPrefix) + r'([^$]+)' + r'\$');
    text = text.replaceAllMapped(pattern, (m) {
      final name = m[1]!;
      final localized = localizedTitle?.call(type, name);
      return '「${localized ?? name}」';
    });
  }
  text = text.trim();
  return text.isEmpty ? '搜索结果' : text;
}

/// 用已加载的联想目录把查询关键词本地化（历史行 / 结果头部）。
String _localizedKeyword(TagCatalog catalog, String keyword) => keywordLabel(
  keyword,
  localizedTitle: (type, name) => catalog.lookup(type, name)?.title,
);

/// 搜索卡片右侧的紧凑图标按钮，可选右上角数量角标。
class _SearchIconButton extends StatelessWidget {
  const _SearchIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.badge = 0,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final int badge;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final button = IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      icon: Icon(icon, size: 20, color: color ?? scheme.onSurfaceVariant),
    );
    if (badge <= 0) return button;
    return Badge(
      label: Text('$badge'),
      offset: const Offset(-2, 4),
      child: button,
    );
  }
}

/// 卡片底部标签行中的已选标签（点击整颗胶囊删除）。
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
    return Tooltip(
      message: '删除标签',
      child: Material(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onDeleted,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    token.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: scheme.onPrimaryContainer.withValues(alpha: 0.75),
                ),
              ],
            ),
          ),
        ),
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

/// 全屏搜索预选框（铺满信息流区域，不再是悬浮小卡片）：
/// - 查询为空：只显示搜索历史（无标题、无热门标签；左滑删除单条）；
/// - 查询非空：显示标签/社团/声优联想（中文标题 + 作品数）；
/// - 没有可展示内容时显示全屏空态，而不是收起整块区域。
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
              title: _localizedKeyword(catalog, entry.keyword),
              onTap: () => onPickHistory(entry.keyword),
            ),
          ),
      ];
    } else {
      final suggestions = catalog.suggest(trimmed, limit: 8);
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
            endIndent: 20,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
        );
      }
      children.add(rows[i]);
    }

    return Material(
      key: const ValueKey('home-search-panel'),
      color: scheme.surface,
      child: Column(
        children: [
          Divider(
            height: 1,
            thickness: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
          Expanded(
            child: rows.isEmpty
                ? _SearchPanelEmpty(query: trimmed)
                : ListView(
                    padding: const EdgeInsets.only(top: 6, bottom: 28),
                    children: children,
                  ),
          ),
        ],
      ),
    );
  }
}

/// 全屏预选框的空态：没有历史 / 没有联想时给出下一步提示。
class _SearchPanelEmpty extends StatelessWidget {
  const _SearchPanelEmpty({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasQuery = query.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 64),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasQuery ? Icons.search_off_rounded : Icons.manage_search_rounded,
              size: 46,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 14),
            Text(
              hasQuery ? '没有匹配的标签 / 社团 / 声优' : '输入关键词开始搜索',
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasQuery ? '可直接按回车搜索当前关键词' : '支持 RJ号 · 关键词 · 标签 · 声优',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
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
      child: SizedBox(
        height: 50,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Icon(icon, size: 19, color: scheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            ],
          ),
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
      padding: const EdgeInsets.all(AppSpacing.md),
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
