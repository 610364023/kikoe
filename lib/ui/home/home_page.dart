import 'dart:async';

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
import '../common/states.dart';
import '../common/work_cover.dart';
import '../common/work_grid.dart';
import '../common/work_sort_picker.dart';
import '../navigation/app_routes.dart';
import '../search/advanced_search_sheet.dart';

/// 首页：顶栏常驻搜索框 + 最新作品信息流；搜索与信息流在同一页面内无缝切换。
///
/// - 已移除「热门 / 推荐」信息流，仅保留「最新」作品流（随机排序在筛选 /
///   分类列表页提供）；
/// - 已选标签以胶囊形式**内嵌在搜索框内部**，可点击 × 删除，输入为空时可用
///   退格键删除最后一个标签（best-effort）；
/// - 聚焦但未输入时只显示搜索历史；输入后显示标签/社团/声优联想，
///   并在联想结果下方继续展示「搜索历史」区域（无历史时不显示）；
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
  late WorkListController _controller;
  late final ScrollController _scrollController;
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

  /// 高级搜索的数值 / 年龄 / 语言过滤（asmr.one 搜索 DSL）。
  double? _minRate;
  int? _minSell;
  int? _minPrice;
  String? _minDuration;
  String? _ageFilter;
  String? _languageFilter;

  /// 首页信息流（不受搜索影响）的排序与字幕筛选。
  WorkOrder _feedOrder = WorkOrder.createDate;
  SortDirection _feedSort = SortDirection.desc;
  bool _feedSubtitleOnly = false;

  /// 首页「热门作品 / 推荐作品」区块（asmr.one 首页对应功能）。
  List<Work> _popularWorks = const [];
  List<Work> _recommendedWorks = const [];
  bool _sectionsLoading = false;
  int _sectionsToken = 0;
  bool _shuffling = false;

  /// 上次加载热门 / 推荐区块时的开关状态，用于设置变化时判断是否重拉。
  ({bool popular, bool recommend})? _sectionsConfig;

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
    _feedOrder = _settings.defaultOrder;
    _feedSort = _settings.defaultSort;
    _controller = _createFeedController();
    _scrollController = ScrollController()..addListener(_onScroll);
    _settings.addListener(_onSettingsChanged);
    _searchFocus.addListener(_onSearchFocusChanged);
    _searchScroll.addListener(_onSearchScroll);
    _services.homeSearchMode.addListener(_onSearchModeChanged);
    _services.pendingSearchTag.addListener(_onPendingSearchTag);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tagCatalog.ensureLoaded();
    });
    _controller.loadInitial();
    unawaited(_loadHomeSections());
  }

  /// 其它页面（如详情页）请求「用某个标签展示搜索结果页」。
  ///
  /// 走首页标准搜索结果页：把标签作为可删除的搜索 token 提交，并收起
  /// 全屏预选面板；不使用单独的标签作品列表页。
  void _onPendingSearchTag() {
    final tag = _services.pendingSearchTag.value;
    if (tag == null) return;
    // 先消费掉意图，避免搜索结果/其它页面重建时重复触发。
    _services.pendingSearchTag.value = null;
    if (!mounted) return;
    _setSuggestionsVisible(false);
    _searchFocus.unfocus();
    _searchText.clear();
    setState(() {
      _tokens
        ..clear()
        ..add(tag);
      _submitted = true;
    });
    _search.clearResults();
    unawaited(_submitSearch());
    if (_searchScroll.hasClients) _searchScroll.jumpTo(0);
  }

  /// 首页信息流：默认「最新收录」（create_date desc），与 asmr.one 作品页一致；
  /// 排序 / 仅字幕 / 隐藏 NSFW / 分页大小均可通过首页工具条或筛选面板调整。
  WorkListController _createFeedController() => WorkListController(
    api: _services.api,
    query: WorkQuery(
      order: _feedOrder,
      sort: _feedSort,
      subtitleOnly: _feedSubtitleOnly,
      hideNsfw: _hideNsfw,
      pageSize: _pageSize,
      seed: _feedOrder == WorkOrder.random
          ? DateTime.now().microsecondsSinceEpoch % 100
          : null,
    ),
  );

  /// 首页隐藏 NSFW / 页面大小 / 排序变化后重建信息流；
  /// 热门 / 推荐开关变化后重新拉取区块。
  void _onSettingsChanged() {
    if (!mounted) return;
    final order = _settings.defaultOrder;
    final sort = _settings.defaultSort;
    final feedChanged =
        _settings.hideNsfwInHome != _hideNsfw ||
        _settings.pageSize != _pageSize ||
        order != _feedOrder ||
        sort != _feedSort;
    if (feedChanged) {
      _hideNsfw = _settings.hideNsfwInHome;
      _pageSize = _settings.pageSize;
      _feedOrder = order;
      _feedSort = sort;
      final old = _controller;
      _controller = _createFeedController();
      old.dispose();
      setState(() {});
      _controller.loadInitial();
    }
    final config = (
      popular: _settings.showPopularAtHome,
      recommend: _settings.showRecommendAtHome,
    );
    if (_sectionsConfig != config) {
      unawaited(_loadHomeSections());
    }
  }

  /// 加载首页「热门作品 / 推荐作品」区块（与 asmr.one 一致：首页第一页、
  /// 无关键词时才显示，受设置开关控制）。
  Future<void> _loadHomeSections() async {
    final token = ++_sectionsToken;
    final showPopular = _settings.showPopularAtHome;
    final showRecommend = _settings.showRecommendAtHome;
    _sectionsConfig = (popular: showPopular, recommend: showRecommend);
    if (!showPopular && !showRecommend) {
      if (mounted) {
        setState(() {
          _popularWorks = const [];
          _recommendedWorks = const [];
          _sectionsLoading = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _sectionsLoading = true);
    final api = _services.api;
    final popular = showPopular
        ? await _sectionRequest(
            () => api.fetchPopularWorks(page: 1, pageSize: 10),
          )
        : const <Work>[];
    final recommend = showRecommend
        ? await _sectionRequest(
            () => api.fetchRecommendations(
              recommenderUuid: _settings.recommenderUuid,
              page: 1,
              pageSize: 10,
            ),
          )
        : const <Work>[];
    if (!mounted || token != _sectionsToken) return;
    // asmr.one：推荐与热门前 3 条完全相同时不显示推荐区块，避免重复。
    final dedupeRecommend =
        recommend.length >= 3 &&
        popular.length >= 3 &&
        List.generate(
          3,
          (index) => recommend[index].id == popular[index].id,
        ).every((same) => same);
    setState(() {
      _popularWorks = popular;
      _recommendedWorks = dedupeRecommend ? const [] : recommend;
      _sectionsLoading = false;
    });
  }

  Future<List<Work>> _sectionRequest(
    Future<WorkPage> Function() request,
  ) async {
    try {
      final page = await request();
      return page.works;
    } catch (error) {
      debugPrint('[home] 首页推荐区块加载失败: $error');
      return const [];
    }
  }

  Future<void> _refreshFeed() async {
    await Future.wait([_controller.refresh(), _loadHomeSections()]);
  }

  /// 随心听（asmr.one 侧栏）：随机取一条作品并打开详情。
  Future<void> _shuffleRandom() async {
    if (_shuffling) return;
    setState(() => _shuffling = true);
    try {
      var page = await _services.api.fetchWorks(
        order: WorkOrder.betterRandom,
        pageSize: 1,
      );
      if (page.works.isEmpty) {
        page = await _services.api.fetchWorks(
          order: WorkOrder.random,
          pageSize: 1,
          seed: DateTime.now().microsecondsSinceEpoch % 100,
        );
      }
      if (!mounted) return;
      if (page.works.isEmpty) {
        showSnack(context, '服务器没有返回随机作品');
        return;
      }
      AppRoutes.openWork(context, page.works.first);
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '随心听失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _shuffling = false);
    }
  }

  Future<void> _changeFeedSort() async {
    final picked = await showWorkSortPicker(
      context,
      current: workSortOptionFor(_feedOrder, _feedSort),
      title: '信息流排序',
    );
    if (picked == null || !mounted) return;
    if (picked.order == _feedOrder && picked.sort == _feedSort) return;
    // 写入设置后由 _onSettingsChanged 统一重建信息流。
    _settings.defaultOrder = picked.order;
    _settings.defaultSort = picked.sort;
  }

  void _toggleFeedSubtitle() {
    setState(() => _feedSubtitleOnly = !_feedSubtitleOnly);
    final old = _controller;
    _controller = _createFeedController();
    old.dispose();
    unawaited(_controller.loadInitial());
  }

  @override
  void dispose() {
    // 页面销毁时恢复 AppShell 底栏，避免全屏搜索模式残留。
    _services.homeSearchMode.removeListener(_onSearchModeChanged);
    _services.pendingSearchTag.removeListener(_onPendingSearchTag);
    _services.homeSearchMode.value = false;
    _settings.removeListener(_onSettingsChanged);
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchScroll.removeListener(_onSearchScroll);
    _searchText.dispose();
    _searchFocus.dispose();
    _searchScroll.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_searchActive) return;
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < 600) {
      _controller.loadMore();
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
    // betterRandom 返回单条且不支持分页，避免触底后反复发起无意义的请求。
    if (_order == WorkOrder.betterRandom) return;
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
      ..._extraDslTerms(),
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
        minRate: _minRate,
        minSell: _minSell,
        minPrice: _minPrice,
        minDuration: _minDuration,
        age: _ageFilter,
        language: _languageFilter,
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
      _minRate = result.minRate;
      _minSell = result.minSell;
      _minPrice = result.minPrice;
      _minDuration = result.minDuration;
      _ageFilter = result.age;
      _languageFilter = result.language;
    });
    await _submitSearch();
  }

  /// 数值 / 年龄 / 语言过滤对应的 DSL 片段（与高级搜索面板一致）。
  List<String> _extraDslTerms() => [
    if (_minRate != null) '\$rate:${_formatRate(_minRate!)}\$',
    if (_minSell != null) '\$sell:$_minSell\$',
    if (_minPrice != null) '\$price:$_minPrice\$',
    if (_minDuration != null) '\$duration:$_minDuration\$',
    if (_ageFilter != null) '\$age:$_ageFilter\$',
    if (_languageFilter != null) '\$lang:$_languageFilter\$',
  ];

  static String _formatRate(double value) {
    final text = value.toStringAsFixed(2);
    return text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  int get _activeFilterCount {
    var count = 0;
    if (_subtitleOnly) count++;
    if (_hideNsfwSearch) count++;
    if (_order != _settings.defaultOrder) count++;
    if (_sort != _settings.defaultSort) count++;
    if (_minRate != null) count++;
    if (_minSell != null) count++;
    if (_minPrice != null) count++;
    if (_minDuration != null) count++;
    if (_ageFilter != null) count++;
    if (_languageFilter != null) count++;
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
                  // IndexedStack 保持信息流常驻：搜索结果打开/关闭时
                  // 首页「最新」流的滚动位置仍然保留。
                  Positioned.fill(
                    child: ExcludeSemantics(
                      excluding: showPanel,
                      child: IgnorePointer(
                        ignoring: showPanel,
                        child: IndexedStack(
                          index: search.hasResults ? 1 : 0,
                          children: [
                            _HomeFeed(
                              controller: _controller,
                              scrollController: _scrollController,
                              sortOption: workSortOptionFor(
                                _feedOrder,
                                _feedSort,
                              ),
                              subtitleOnly: _feedSubtitleOnly,
                              popularWorks: _popularWorks,
                              recommendedWorks: _recommendedWorks,
                              sectionsLoading: _sectionsLoading,
                              shuffling: _shuffling,
                              onSortTap: _changeFeedSort,
                              onSubtitleToggle: _toggleFeedSubtitle,
                              onShuffle: _shuffleRandom,
                              onRefresh: _refreshFeed,
                              onTapWork: (work) {
                                // 打开作品页时显式收起面板。
                                _dismissSuggestions();
                                AppRoutes.openWork(context, work);
                              },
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

/// 首页「最新」信息流。
///
/// 使用 [AutomaticKeepAliveClientMixin] 保持存活：搜索打开/关闭时滚动位置与
/// 已加载的分页数据都会保留。
class _HomeFeed extends StatefulWidget {
  const _HomeFeed({
    required this.controller,
    required this.scrollController,
    required this.sortOption,
    required this.subtitleOnly,
    required this.popularWorks,
    required this.recommendedWorks,
    required this.sectionsLoading,
    required this.shuffling,
    required this.onSortTap,
    required this.onSubtitleToggle,
    required this.onShuffle,
    required this.onRefresh,
    required this.onTapWork,
  });

  final WorkListController controller;
  final ScrollController scrollController;
  final WorkSortOption sortOption;
  final bool subtitleOnly;
  final List<Work> popularWorks;
  final List<Work> recommendedWorks;
  final bool sectionsLoading;
  final bool shuffling;
  final VoidCallback onSortTap;
  final VoidCallback onSubtitleToggle;
  final VoidCallback onShuffle;
  final Future<void> Function() onRefresh;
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
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          return CustomScrollView(
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: _buildSlivers(context),
          );
        },
      ),
    );
  }

  List<Widget> _buildSlivers(BuildContext context) {
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: _FeedToolbar(
          sortLabel: widget.sortOption.label,
          subtitleOnly: widget.subtitleOnly,
          shuffling: widget.shuffling,
          onSortTap: widget.onSortTap,
          onSubtitleToggle: widget.onSubtitleToggle,
          onShuffle: widget.onShuffle,
        ),
      ),
    ];
    if (widget.popularWorks.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: _HomeWorkCarousel(
            title: '热门作品',
            works: widget.popularWorks,
            onTapWork: widget.onTapWork,
          ),
        ),
      );
    }
    if (widget.recommendedWorks.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: _HomeWorkCarousel(
            title: '推荐作品',
            works: widget.recommendedWorks,
            onTapWork: widget.onTapWork,
          ),
        ),
      );
    }
    slivers.addAll(_buildBodySlivers(context));
    return slivers;
  }

  List<Widget> _buildBodySlivers(BuildContext context) {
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
    ];
  }
}

/// 首页信息流工具条：排序（预设）+ 仅字幕 + 随心听。
class _FeedToolbar extends StatelessWidget {
  const _FeedToolbar({
    required this.sortLabel,
    required this.subtitleOnly,
    required this.shuffling,
    required this.onSortTap,
    required this.onSubtitleToggle,
    required this.onShuffle,
  });

  final String sortLabel;
  final bool subtitleOnly;
  final bool shuffling;
  final VoidCallback onSortTap;
  final VoidCallback onSubtitleToggle;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          InkWell(
            key: const ValueKey<String>('feed-sort-button'),
            borderRadius: BorderRadius.circular(AppRadius.pill),
            onTap: onSortTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.sort_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    sortLabel,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          FilterChip(
            key: const ValueKey<String>('feed-subtitle-chip'),
            label: const Text('仅字幕'),
            selected: subtitleOnly,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onSubtitleToggle(),
          ),
          const Spacer(),
          IconButton(
            key: const ValueKey<String>('feed-shuffle'),
            tooltip: '随心听',
            onPressed: shuffling ? null : onShuffle,
            icon: shuffling
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.shuffle_rounded),
          ),
        ],
      ),
    );
  }
}

/// 首页横向作品区块（热门 / 推荐），与 asmr.one 首页 swiper 对应。
class _HomeWorkCarousel extends StatelessWidget {
  const _HomeWorkCarousel({
    required this.title,
    required this.works,
    required this.onTapWork,
  });

  final String title;
  final List<Work> works;
  final ValueChanged<Work> onTapWork;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: works.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final work = works[index];
                return _CarouselCard(
                  key: ValueKey<String>('home-carousel-${work.id}'),
                  work: work,
                  onTap: () => onTapWork(work),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CarouselCard extends StatelessWidget {
  const _CarouselCard({super.key, required this.work, required this.onTap});

  final Work work;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 140,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: WorkCover(
                work: work,
                width: 140,
                size: CoverSize.thumbnail,
                borderRadius: 0,
                showRjBadge: false,
                showDateBadge: false,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              work.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              work.displayCircle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 全屏搜索预选框（铺满信息流区域，不再是悬浮小卡片）：
/// - 查询为空：只显示一份搜索历史（无区域标题、无热门标签；左滑删除单条）；
/// - 查询非空：显示标签/社团/声优联想（中文标题 + 作品数），有搜索历史时
///   在联想结果下方追加「搜索历史」区域（无历史时不显示）；
/// - 没有任何可展示内容时显示全屏空态，而不是收起整块区域。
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
    final suggestions = trimmed.isEmpty
        ? const <TagSuggestion>[]
        : catalog.suggest(trimmed, limit: 8);

    // 历史行：点击回填关键词并搜索，左滑删除单条（key / 测试语义保持不变）。
    Widget historyRow(SearchHistoryEntry entry) => Dismissible(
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
    );

    // 行间细分割线（从图标右侧开始），行本身用紧凑自定义样式；
    // 区块标题等非行元素前后不插行分割线。
    final children = <Widget>[];
    var lastWasRow = false;
    void addRow(Widget row) {
      if (lastWasRow) {
        children.add(
          _PanelRowDivider(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        );
      }
      children.add(row);
      lastWasRow = true;
    }

    void addSection(Widget widget) {
      children.add(widget);
      lastWasRow = false;
    }

    if (trimmed.isEmpty) {
      // 输入为空：仍只显示一份搜索历史（不加区域标题，避免重复展示）。
      for (final entry in history) {
        addRow(historyRow(entry));
      }
    } else {
      // 联想结果在上。
      for (final suggestion in suggestions) {
        addRow(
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
        );
      }

      // 联想为空但仍有历史：给一行轻量提示，再展示历史。
      if (suggestions.isEmpty && history.isNotEmpty) {
        addSection(const _NoSuggestionHint());
      }

      // 预选页有内容（联想 / 历史任一）时始终展示「搜索历史」区域；
      // 无历史时不显示该区域。
      if (history.isNotEmpty) {
        if (children.isNotEmpty) {
          children
            ..add(const SizedBox(height: 6))
            ..add(
              Divider(
                height: 1,
                thickness: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.35),
              ),
            );
        }
        addSection(
          Padding(
            key: const ValueKey<String>('home-history-header'),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
            child: Row(
              children: [
                Icon(
                  Icons.history_rounded,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  '搜索历史',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );
        for (final entry in history) {
          addRow(historyRow(entry));
        }
      }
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
            child: children.isEmpty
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

/// 联想无结果但存在搜索历史时的轻量提示行。
class _NoSuggestionHint extends StatelessWidget {
  const _NoSuggestionHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Row(
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '没有匹配的标签 / 社团 / 声优，可直接回车搜索',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 全屏预选面板的行间细分割线。
class _PanelRowDivider extends StatelessWidget {
  const _PanelRowDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 0.6,
      thickness: 0.6,
      indent: 56,
      endIndent: 20,
      color: color,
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

  Future<void> _pickSort() async {
    final picked = await showWorkSortPicker(
      context,
      current: workSortOptionFor(_order, _sort),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _order = picked.order;
      _sort = picked.sort;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sortOption = workSortOptionFor(_order, _sort);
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
                  _order = WorkOrder.createDate;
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
              // 排序字段与方向合并为一个预设（与 asmr.one 作品页一致）。
              ListTile(
                key: const ValueKey<String>('filter-sort'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.sort_rounded),
                title: const Text('排序方式'),
                subtitle: Text(sortOption.label),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _pickSort,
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

/// 信息流首屏骨架：masonry 双列卡片占位（封面 4:3），与真实卡片同款
/// 淡描边 / 圆角 / 间距（无阴影）。
class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      // 与 WorkSliverGrid 的默认 padding 一致：上下左右等宽。
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _skeletonColumn(3)),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: _skeletonColumn(3)),
        ],
      ),
    );
  }

  Widget _skeletonColumn(int count) {
    return Column(
      children: [
        for (var i = 0; i < count; i++)
          const Padding(
            // 与 masonry 的 mainAxisSpacing 一致。
            padding: EdgeInsets.only(bottom: AppSpacing.md),
            child: _CardSkeleton(),
          ),
      ],
    );
  }
}

/// 卡片流骨架卡片：4:3 封面占位 + 若干文字条。
class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.surfaceContainerHighest.withValues(alpha: 0.55);
    Widget bar(double height, {double widthFactor = 1}) {
      return FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppSurfaces.cardElevated(scheme),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(color: color),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(9, widthFactor: 0.45),
                const SizedBox(height: 5),
                bar(12),
                const SizedBox(height: 5),
                bar(12, widthFactor: 0.8),
                const SizedBox(height: 5),
                bar(9, widthFactor: 0.55),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
