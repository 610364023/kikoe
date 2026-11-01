import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../services/tags/tag_catalog.dart';
import '../../state/app_settings.dart';
import '../../state/search_state.dart';
import '../../state/work_list_controller.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';

/// 搜索页：提交式搜索（回车 / 搜索按钮），实时标签联想，筛选面板与作品信息流。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialKeyword, this.initialQuery});

  /// 进入后自动搜索一次的关键词。
  final String? initialKeyword;

  /// 进入时预设的筛选条件（可选）。
  final WorkQuery? initialQuery;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  late final AppSettings _settings;
  late final WorkOrder _defaultOrder;
  late final SortDirection _defaultSort;
  WorkOrder _order = WorkOrder.release;
  SortDirection _sort = SortDirection.desc;
  bool _subtitleOnly = false;
  bool _hideNsfw = false;
  int _pageSize = ApiDefaults.pageSize;
  DateTime? _searchStartedAt;
  Duration? _lastSearchCost;
  bool _showSuggestions = false;

  @override
  void initState() {
    super.initState();
    final services = context.read<AppServices>();
    _settings = services.settings;
    _defaultOrder = _settings.defaultOrder;
    _defaultSort = _settings.defaultSort;
    _order = _defaultOrder;
    _sort = _defaultSort;
    _pageSize = _settings.pageSize;

    final initialQuery = widget.initialQuery;
    if (initialQuery != null) {
      _order = initialQuery.order;
      _sort = initialQuery.sort;
      _subtitleOnly = initialQuery.subtitleOnly;
      _hideNsfw = initialQuery.hideNsfw;
      _pageSize = initialQuery.pageSize;
    }

    // 标签 / 社团 / 声优联想目录：首次进入后（首帧之后）后台加载，
    // 避免在 build 阶段触发 Provider 通知。
    final catalog = context.read<TagCatalog>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) catalog.ensureLoaded();
    });

    final initialKeyword = (widget.initialKeyword ?? '').trim();
    final autoKeyword = initialKeyword.isNotEmpty
        ? initialKeyword
        : (initialQuery?.keyword?.trim() ?? '');
    if (autoKeyword.isNotEmpty) {
      _textController.text = autoKeyword;
      _textController.selection = TextSelection.collapsed(
        offset: autoKeyword.length,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit(autoKeyword);
      });
    } else {
      final search = context.read<SearchState>();
      if (search.hasResults) {
        _textController.text = search.keyword;
        _order = search.query.order;
        _sort = search.query.sort;
        _subtitleOnly = search.query.subtitleOnly;
        _hideNsfw = search.query.hideNsfw;
        _pageSize = search.query.pageSize;
      }
    }

    _scrollController.addListener(_onScroll);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _textController.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus && _showSuggestions) {
      setState(() => _showSuggestions = false);
    }
  }

  void _onScroll() {
    final search = context.read<SearchState>();
    if (!search.hasResults ||
        !search.hasMore ||
        search.isLoading ||
        search.isLoadingMore) {
      return;
    }
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < 600) {
      search.loadMore();
    }
  }

  // ---------------------------------------------------------------------------
  // 搜索 / 联想
  // ---------------------------------------------------------------------------

  void _onChanged(String value) {
    final text = value.trim();
    setState(() {
      _showSuggestions = text.isNotEmpty;
    });
  }

  void _onSubmitted(String value) {
    _submit(value);
  }

  Future<void> _submit(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    _focusNode.unfocus();
    setState(() {
      _showSuggestions = false;
      _lastSearchCost = null;
      _searchStartedAt = DateTime.now();
    });
    final search = context.read<SearchState>();
    await search.searchWorks(
      WorkQuery(
        keyword: text,
        order: _order,
        sort: _sort,
        subtitleOnly: _subtitleOnly,
        hideNsfw: _hideNsfw,
        pageSize: _pageSize,
      ),
    );
    _finishSearch();
  }

  void _pickSuggestion(TagSuggestion suggestion) {
    final keyword = suggestion.dslQuery;
    _textController.text = keyword;
    _textController.selection = TextSelection.collapsed(offset: keyword.length);
    setState(() => _showSuggestions = false);
    _submit(keyword);
  }

  void _pickHotTag(TagSuggestion suggestion) => _pickSuggestion(suggestion);

  Future<void> _refreshResults() async {
    final search = context.read<SearchState>();
    if (!search.hasResults) return;
    setState(() {
      _lastSearchCost = null;
      _searchStartedAt = DateTime.now();
    });
    await search.refresh();
    _finishSearch();
  }

  void _clearInput() {
    _textController.clear();
    _focusNode.unfocus();
    setState(() {
      _showSuggestions = false;
      _lastSearchCost = null;
    });
    final search = context.read<SearchState>();
    if (search.hasResults) search.clearResults();
  }

  void _finishSearch() {
    if (!mounted) return;
    final started = _searchStartedAt;
    setState(() {
      _lastSearchCost = started == null
          ? null
          : DateTime.now().difference(started);
    });
  }

  // ---------------------------------------------------------------------------
  // 筛选面板
  // ---------------------------------------------------------------------------

  int get _activeFilterCount {
    var count = 0;
    if (_subtitleOnly) count++;
    if (_hideNsfw) count++;
    if (_order != _defaultOrder) count++;
    if (_sort != _defaultSort) count++;
    return count;
  }

  Future<void> _openFilterSheet() async {
    final result = await showModalBottomSheet<_FilterResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _FilterSheet(
        order: _order,
        sort: _sort,
        subtitleOnly: _subtitleOnly,
        hideNsfw: _hideNsfw,
        defaultOrder: _defaultOrder,
        defaultSort: _defaultSort,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _order = result.order;
      _sort = result.sort;
      _subtitleOnly = result.subtitleOnly;
      _hideNsfw = result.hideNsfw;
    });
    final search = context.read<SearchState>();
    if (!search.hasResults) return;
    setState(() {
      _lastSearchCost = null;
      _searchStartedAt = DateTime.now();
    });
    await search.applyQuery(
      search.query.copyWith(
        order: _order,
        sort: _sort,
        subtitleOnly: _subtitleOnly,
        hideNsfw: _hideNsfw,
        pageSize: _pageSize,
      ),
    );
    _finishSearch();
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchState>();
    final catalog = context.watch<TagCatalog>();
    final layout = context.select<AppSettings, WorkLayout>(
      (settings) => settings.workLayout,
    );
    final query = _textController.text.trim();
    final suggestions = _showSuggestions && query.isNotEmpty
        ? catalog.suggest(query, limit: 8)
        : const <TagSuggestion>[];
    final showSuggestions =
        _showSuggestions && query.isNotEmpty && suggestions.isNotEmpty;

    return Scaffold(
      appBar: _buildAppBar(context),
      body: Column(
        children: [
          if (search.hasResults) _buildResultHeader(context, search),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_showSuggestions) {
                        setState(() => _showSuggestions = false);
                        _focusNode.unfocus();
                      }
                    },
                    child: _buildContent(context, search, catalog, layout),
                  ),
                ),
                if (showSuggestions)
                  Positioned(
                    top: AppSpacing.xs,
                    left: AppSpacing.md,
                    right: AppSpacing.md,
                    child: _SuggestionPanel(
                      suggestions: suggestions,
                      onSelected: _pickSuggestion,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final theme = Theme.of(context);
    final activeCount = _activeFilterCount;
    return AppBar(
      toolbarHeight: 68,
      titleSpacing: 12,
      title: SizedBox(
        height: 46,
        child: TextField(
          controller: _textController,
          focusNode: _focusNode,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _onSubmitted,
          style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
          decoration: InputDecoration(
            hintText: 'RJ号 / 关键词 / 标签 / 声优',
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 42,
              minHeight: 20,
            ),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_textController.text.isNotEmpty)
                  IconButton(
                    tooltip: '清除',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 36,
                      height: 36,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: _clearInput,
                  ),
                IconButton(
                  tooltip: '搜索',
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 36,
                    height: 36,
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _onSubmitted(_textController.text),
                ),
              ],
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 36,
              minHeight: 20,
            ),
          ),
        ),
      ),
      actions: [
        IconButton(
          tooltip: '筛选',
          onPressed: _openFilterSheet,
          icon: Badge(
            isLabelVisible: activeCount > 0,
            label: Text('$activeCount'),
            child: const Icon(Icons.tune_rounded),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
      ],
    );
  }

  Widget _buildResultHeader(BuildContext context, SearchState search) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = search.controller?.pagination.totalCount ?? 0;
    final cost = _lastSearchCost;
    final costText = cost == null
        ? null
        : cost.inMilliseconds < 1000
        ? '${cost.inMilliseconds} ms'
        : '${(cost.inMilliseconds / 1000).toStringAsFixed(1)} s';
    final summary = search.isLoading
        ? '搜索中…'
        : '${FormatUtils.count(total)} 个结果${costText == null ? '' : ' · $costText'}';
    return Padding(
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
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          const WorkLayoutToggle(dense: true),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    SearchState search,
    TagCatalog catalog,
    WorkLayout layout,
  ) {
    if (!search.hasResults) {
      return _buildBrowse(context, search, catalog);
    }
    final works = search.works;
    if (search.isLoading && works.isEmpty) {
      return _SearchSkeleton(layout: layout);
    }
    if (works.isEmpty && search.error != null) {
      return ErrorView(message: search.error!, onRetry: _refreshResults);
    }
    if (works.isEmpty) {
      final filtersActive = _subtitleOnly || _hideNsfw;
      return EmptyState(
        title: '没有找到相关作品',
        subtitle: filtersActive ? '试试重置筛选条件，或换一个关键词' : '换个关键词或编号试试',
        icon: Icons.search_off_rounded,
        actionLabel: filtersActive ? '重置筛选' : null,
        onAction: filtersActive ? _resetFilters : null,
      );
    }
    return WorkGrid(
      works: works,
      onTapWork: (work) => AppRoutes.openWork(context, work),
      controller: _scrollController,
      layout: layout,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pagePadding,
        AppSpacing.xs,
        AppSpacing.pagePadding,
        AppSpacing.lg,
      ),
      onRefresh: _refreshResults,
      loadingMore: search.isLoadingMore,
      hasMore: search.hasMore,
      onLoadMore: search.loadMore,
    );
  }

  Future<void> _resetFilters() async {
    setState(() {
      _subtitleOnly = false;
      _hideNsfw = false;
      _order = _defaultOrder;
      _sort = _defaultSort;
    });
    final search = context.read<SearchState>();
    if (!search.hasResults) return;
    await search.applyQuery(
      search.query.copyWith(
        order: _defaultOrder,
        sort: _defaultSort,
        subtitleOnly: false,
        hideNsfw: false,
      ),
    );
  }

  Widget _buildBrowse(
    BuildContext context,
    SearchState search,
    TagCatalog catalog,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final history = search.history;
    final hotTags = catalog.ready
        ? catalog.topTags(limit: 10)
        : const <TagSuggestion>[];
    if (history.isEmpty && hotTags.isEmpty) {
      return Center(
        child: Text(
          '输入关键词、RJ 号或标签开始搜索',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pagePadding,
        AppSpacing.lg,
        AppSpacing.pagePadding,
        AppSpacing.xxl,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (history.isNotEmpty) ...[
          _SectionHeader(
            title: '搜索历史',
            action: TextButton(
              onPressed: _confirmClearHistory,
              child: const Text('清空'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final entry in history)
                InputChip(
                  avatar: const Icon(Icons.history_rounded, size: 16),
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      entry.keyword,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  onPressed: () => _searchHistoryKeyword(entry.keyword),
                  onDeleted: () => search.removeHistory(entry.keyword),
                  deleteIcon: const Icon(Icons.close_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        if (hotTags.isNotEmpty) ...[
          _SectionHeader(title: '热门标签'),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final tag in hotTags)
                ActionChip(
                  label: Text(tag.title),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onPressed: () => _pickHotTag(tag),
                ),
            ],
          ),
        ],
      ],
    );
  }

  void _searchHistoryKeyword(String keyword) {
    _textController.text = keyword;
    _textController.selection = TextSelection.collapsed(offset: keyword.length);
    _submit(keyword);
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空搜索历史'),
        content: const Text('确定要删除全部搜索历史吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<SearchState>().clearHistory();
    }
  }
}

// ---------------------------------------------------------------------------
// 联想浮层
// ---------------------------------------------------------------------------

class _SuggestionPanel extends StatelessWidget {
  const _SuggestionPanel({required this.suggestions, required this.onSelected});

  final List<TagSuggestion> suggestions;
  final ValueChanged<TagSuggestion> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
      clipBehavior: Clip.antiAlias,
      color: scheme.surfaceContainerLow,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 400),
        child: ListView.separated(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          itemCount: suggestions.length,
          separatorBuilder: (_, __) => Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          itemBuilder: (context, index) {
            final suggestion = suggestions[index];
            return ListTile(
              dense: true,
              leading: Icon(
                _SuggestionPanel.iconFor(suggestion.type),
                size: 20,
              ),
              title: Text(
                suggestion.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(_SuggestionPanel.labelFor(suggestion.type)),
              trailing: suggestion.count > 0
                  ? Text(
                      FormatUtils.count(suggestion.count),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : null,
              onTap: () => onSelected(suggestion),
            );
          },
        ),
      ),
    );
  }

  static IconData iconFor(TagSuggestionType type) => switch (type) {
    TagSuggestionType.tag => Icons.sell_outlined,
    TagSuggestionType.circle => Icons.groups_outlined,
    TagSuggestionType.va => Icons.mic_none_outlined,
  };

  static String labelFor(TagSuggestionType type) => switch (type) {
    TagSuggestionType.tag => '标签',
    TagSuggestionType.circle => '社团',
    TagSuggestionType.va => '声优',
  };
}

// ---------------------------------------------------------------------------
// 浏览态小组件
// ---------------------------------------------------------------------------

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
          if (action != null) action!,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 筛选面板
// ---------------------------------------------------------------------------

class _FilterResult {
  const _FilterResult({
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
  const _FilterSheet({
    required this.order,
    required this.sort,
    required this.subtitleOnly,
    required this.hideNsfw,
    required this.defaultOrder,
    required this.defaultSort,
  });

  final WorkOrder order;
  final SortDirection sort;
  final bool subtitleOnly;
  final bool hideNsfw;
  final WorkOrder defaultOrder;
  final SortDirection defaultSort;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  static const List<WorkOrder> _orderOptions = [
    WorkOrder.release,
    WorkOrder.createDate,
    WorkOrder.dlCount,
    WorkOrder.rate,
    WorkOrder.reviewCount,
  ];

  late WorkOrder _order = widget.order;
  late SortDirection _sort = widget.sort;
  late bool _subtitleOnly = widget.subtitleOnly;
  late bool _hideNsfw = widget.hideNsfw;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePadding,
          AppSpacing.sm,
          AppSpacing.pagePadding,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('筛选', style: theme.textTheme.titleLarge)),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _order = widget.defaultOrder;
                      _sort = widget.defaultSort;
                      _subtitleOnly = false;
                      _hideNsfw = false;
                    });
                  },
                  child: const Text('重置'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text('排序字段', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final order in _orderOptions)
                  ChoiceChip(
                    label: Text(order.label),
                    selected: _order == order,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) => setState(() => _order = order),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('排序方向', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<SortDirection>(
              segments: const [
                ButtonSegment(value: SortDirection.desc, label: Text('降序')),
                ButtonSegment(value: SortDirection.asc, label: Text('升序')),
              ],
              selected: {_sort},
              showSelectedIcon: false,
              onSelectionChanged: (selection) =>
                  setState(() => _sort = selection.first),
            ),
            const SizedBox(height: AppSpacing.sm),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('仅字幕'),
              value: _subtitleOnly,
              onChanged: (value) => setState(() => _subtitleOnly = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('隐藏 R18'),
              value: _hideNsfw,
              onChanged: (value) => setState(() => _hideNsfw = value),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(
                  _FilterResult(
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
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 结果骨架
// ---------------------------------------------------------------------------

class _SearchSkeleton extends StatelessWidget {
  const _SearchSkeleton({required this.layout});

  final WorkLayout layout;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(
      context,
    ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);
    if (layout == WorkLayout.list) {
      return ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePadding,
          AppSpacing.xs,
          AppSpacing.pagePadding,
          AppSpacing.lg,
        ),
        itemCount: 6,
        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, index) => _ListSkeletonRow(color: base),
      );
    }
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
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

/// 卡片骨架：4:3 封面占位 + 文字条。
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
        _bar(color, 12),
        const SizedBox(height: 6),
        _bar(color, 12, widthFactor: 0.7),
        const SizedBox(height: 8),
        _bar(color, 10, widthFactor: 0.5),
        const SizedBox(height: 6),
        _bar(color, 10, widthFactor: 0.8),
      ],
    );
  }
}

/// 列表布局骨架行。
class _ListSkeletonRow extends StatelessWidget {
  const _ListSkeletonRow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _bar(color, 12),
                const SizedBox(height: 8),
                _bar(color, 12, widthFactor: 0.65),
                const SizedBox(height: 10),
                _bar(color, 10, widthFactor: 0.4),
                const SizedBox(height: 8),
                _bar(color, 10, widthFactor: 0.75),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _bar(Color color, double height, {double widthFactor = 1}) {
  return FractionallySizedBox(
    alignment: Alignment.centerLeft,
    widthFactor: widthFactor,
    child: Container(
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
    ),
  );
}
