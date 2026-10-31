import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/utils/debouncer.dart';
import '../../core/utils/format_utils.dart';
import '../../core/utils/rj_utils.dart';
import '../../data/models/work.dart';
import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../../state/search_state.dart';
import '../../state/work_list_controller.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';

/// 搜索页：固定搜索栏 + 历史/标签/技巧 + 结果网格（排序筛选、无限滚动）。
///
/// 支持外部带参进入（作品详情页点击标签 / 声优时传入 [initialKeyword]）。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialKeyword, this.initialQuery});

  /// 进入后自动搜索的关键词。
  final String? initialKeyword;

  /// 进入时预设的筛选条件（可选，会与 [initialKeyword] 合并）。
  final WorkQuery? initialQuery;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  /// 搜索页可切换的排序字段（对应服务端支持的 order 值）。
  static const List<WorkOrder> _orderOptions = [
    WorkOrder.release,
    WorkOrder.createDate,
    WorkOrder.dlCount,
    WorkOrder.rate,
    WorkOrder.reviewCount,
  ];

  static const List<String> _dslExamples = [
    r'$tag:耳かき$',
    r'$va:恋鈴桃歌$',
    r'$lang:JPN$',
    r'$rate:4.5$',
    r'$sell:1000$',
  ];

  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final Debouncer _debouncer = Debouncer();

  WorkOrder _order = WorkOrder.release;
  SortDirection _sort = SortDirection.desc;
  bool _subtitleOnly = false;
  bool _hideNsfw = false;
  int _pageSize = ApiDefaults.pageSize;
  DateTime? _searchStartedAt;
  Duration? _lastSearchCost;
  bool _tagsRequested = false;

  @override
  void initState() {
    super.initState();
    final services = context.read<AppServices>();
    final settings = services.settings;
    // 用户未显式设置默认排序时，「最新」使用服务端收录时间（create_date）。
    _order = settings.raw.containsKey('defaultOrder')
        ? settings.defaultOrder
        : WorkOrder.createDate;
    _sort = settings.defaultSort;
    _pageSize = settings.pageSize;

    final search = context.read<SearchState>();
    final initialQuery = widget.initialQuery;
    if (initialQuery != null) {
      _order = initialQuery.order;
      _sort = initialQuery.sort;
      _subtitleOnly = initialQuery.subtitleOnly;
      _hideNsfw = initialQuery.hideNsfw;
      _pageSize = initialQuery.pageSize;
    }

    final initialKeyword = (widget.initialKeyword ?? '').trim();
    final autoKeyword = initialKeyword.isNotEmpty
        ? initialKeyword
        : (initialQuery?.keyword ?? '');
    if (autoKeyword.isNotEmpty) {
      _textController.text = autoKeyword;
      _textController.selection = TextSelection.collapsed(
        offset: autoKeyword.length,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit(autoKeyword);
      });
    } else if (search.hasResults) {
      _textController.text = search.keyword;
      _order = search.query.order;
      _sort = search.query.sort;
      _subtitleOnly = search.query.subtitleOnly;
      _hideNsfw = search.query.hideNsfw;
      _pageSize = search.query.pageSize;
    }

    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthState>();
    if (auth.isLoggedIn && !_tagsRequested) {
      _tagsRequested = true;
      _loadTags();
    }
  }

  @override
  void dispose() {
    _debouncer.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _loadTags() {
    final search = context.read<SearchState>();
    // 失败时 SearchState 会静默返回空列表，这里无需额外处理。
    search.loadTags();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final search = context.read<SearchState>();
    if (!search.hasResults ||
        !search.hasMore ||
        search.isLoading ||
        search.isLoadingMore) {
      return;
    }
    if (_scrollController.position.extentAfter < 600) {
      search.loadMore();
    }
  }

  // ---------------------------------------------------------------------------
  // 搜索动作
  // ---------------------------------------------------------------------------

  void _onChanged(String value) {
    setState(() {});
    final text = value.trim();
    if (text.isEmpty) {
      _debouncer.cancel();
      return;
    }
    _debouncer(() {
      if (mounted) _submit(text, fromInput: true);
    });
  }

  void _onSubmitted(String value) {
    final text = value.trim();
    if (text.isEmpty) return;
    _debouncer.cancel();
    _submit(text);
  }

  Future<void> _submit(String raw, {bool fromInput = false}) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    _debouncer.cancel();
    final search = context.read<SearchState>();
    final query = WorkQuery(
      keyword: text,
      order: _order,
      sort: _sort,
      subtitleOnly: _subtitleOnly,
      hideNsfw: _hideNsfw,
      pageSize: _pageSize,
    );
    if (fromInput && search.hasResults && search.query == query) return;
    // 防抖自动搜索保持键盘与焦点，手动提交时才收起键盘。
    if (!fromInput && _focusNode.hasFocus) _focusNode.unfocus();
    _beginSearch();
    await search.searchWorks(query);
    _finishSearch();
  }

  /// 点击历史 / 标签 / 语法示例时填入并立即搜索。
  void _searchKeyword(String keyword) {
    final text = keyword.trim();
    if (text.isEmpty) return;
    _debouncer.cancel();
    setState(() {
      _textController.text = text;
      _textController.selection = TextSelection.collapsed(offset: text.length);
    });
    _submit(text);
  }

  Future<void> _applyFilters() async {
    final search = context.read<SearchState>();
    if (!search.hasResults) return;
    final base = search.query;
    final query = base.copyWith(
      order: _order,
      sort: _sort,
      subtitleOnly: _subtitleOnly,
      hideNsfw: _hideNsfw,
      pageSize: _pageSize,
    );
    if (query == base) return;
    _beginSearch();
    await search.applyQuery(query);
    _finishSearch();
  }

  void _setOrder(WorkOrder order) {
    if (order == _order) return;
    setState(() => _order = order);
    _applyFilters();
  }

  void _toggleSort() {
    setState(() {
      _sort = _sort == SortDirection.desc
          ? SortDirection.asc
          : SortDirection.desc;
    });
    _applyFilters();
  }

  void _toggleSubtitles() {
    setState(() => _subtitleOnly = !_subtitleOnly);
    _applyFilters();
  }

  void _toggleNsfw() {
    setState(() => _hideNsfw = !_hideNsfw);
    _applyFilters();
  }

  Future<void> _refreshResults() async {
    final search = context.read<SearchState>();
    if (!search.hasResults) return;
    _beginSearch();
    await search.refresh();
    _finishSearch();
  }

  void _clearInput() {
    _debouncer.cancel();
    _textController.clear();
    setState(() => _lastSearchCost = null);
    final search = context.read<SearchState>();
    if (search.hasResults) search.clearResults();
  }

  void _beginSearch() {
    _searchStartedAt = DateTime.now();
    if (mounted) setState(() => _lastSearchCost = null);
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

  String? get _costText {
    final cost = _lastSearchCost;
    if (cost == null) return null;
    if (cost.inMilliseconds < 1000) return '${cost.inMilliseconds} ms';
    return '${(cost.inMilliseconds / 1000).toStringAsFixed(1)} s';
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchState>();
    final auth = context.watch<AuthState>();
    final layout = context.select<AppSettings, WorkLayout>(
      (settings) => settings.workLayout,
    );
    final showWorkCodeHint = RjUtils.isWorkCode(_textController.text);
    return Scaffold(
      appBar: _buildAppBar(context),
      body: Column(
        children: [
          if (showWorkCodeHint) const _WorkCodeHint(),
          if (search.hasResults) _buildResultHeader(context, search),
          Expanded(child: _buildBody(context, search, auth, layout)),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final theme = Theme.of(context);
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
            hintText: '搜索作品、声优、标签或 RJ 号',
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
            suffixIcon: _textController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清除',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: _clearInput,
                  ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 40,
              minHeight: 20,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _onSubmitted(_textController.text),
          child: const Text('搜索'),
        ),
        const SizedBox(width: AppSpacing.xs),
      ],
    );
  }

  Widget _buildResultHeader(BuildContext context, SearchState search) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = search.controller?.pagination.totalCount ?? 0;
    final cost = _costText;
    final summary = search.isLoading
        ? '搜索中…'
        : '找到 ${FormatUtils.count(total)} 个结果${cost == null ? '' : ' · $cost'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pagePadding,
              0,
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
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pagePadding,
              0,
              AppSpacing.pagePadding,
              AppSpacing.xs,
            ),
            child: Row(
              children: [
                PopupMenuButton<WorkOrder>(
                  tooltip: '排序字段',
                  onSelected: _setOrder,
                  itemBuilder: (context) => [
                    for (final order in _orderOptions)
                      CheckedPopupMenuItem<WorkOrder>(
                        value: order,
                        checked: order == _order,
                        child: Text(order.label),
                      ),
                  ],
                  child: _Pill(
                    icon: Icons.sort_rounded,
                    label: _order.label,
                    trailingArrow: true,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                _IconPill(
                  icon: _sort == SortDirection.desc
                      ? Icons.arrow_downward_rounded
                      : Icons.arrow_upward_rounded,
                  tooltip: '${_sort.label}（点击切换方向）',
                  onTap: _toggleSort,
                ),
                const SizedBox(width: AppSpacing.sm),
                FilterChip(
                  label: const Text('仅字幕'),
                  selected: _subtitleOnly,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => _toggleSubtitles(),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilterChip(
                  label: const Text('隐藏 R18'),
                  selected: _hideNsfw,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => _toggleNsfw(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    SearchState search,
    AuthState auth,
    WorkLayout layout,
  ) {
    if (!search.hasResults) {
      return _buildDiscover(context, search, auth);
    }
    final works = search.works;
    if (search.isLoading && works.isEmpty) {
      return _SearchGridSkeleton(layout: layout);
    }
    if (works.isEmpty && search.error != null) {
      return ErrorView(message: search.error!, onRetry: _refreshResults);
    }
    if (works.isEmpty) {
      final filtersActive = _subtitleOnly || _hideNsfw;
      return EmptyState(
        title: '没有找到相关作品',
        subtitle: filtersActive ? '试试重置筛选条件，或换一个关键词' : '试试其他关键词、声优名或 RJ 编号',
        icon: Icons.search_off_rounded,
        actionLabel: filtersActive ? '重置筛选' : '换个关键词',
        onAction: () {
          if (filtersActive) {
            setState(() {
              _subtitleOnly = false;
              _hideNsfw = false;
            });
            _applyFilters();
          } else {
            _focusNode.requestFocus();
          }
        },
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
      onLoadMore: () => search.loadMore(),
    );
  }

  Widget _buildDiscover(
    BuildContext context,
    SearchState search,
    AuthState auth,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final history = search.history;
    final tags = auth.isLoggedIn
        ? search.tags.take(18).toList(growable: false)
        : const <Tag>[];
    final locale = Localizations.localeOf(context).toLanguageTag();
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pagePadding,
        AppSpacing.md,
        AppSpacing.pagePadding,
        AppSpacing.xxl,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Text(
          '发现好声音',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '搜索作品、声优、标签，或直接输入 RJ 编号',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        if (history.isNotEmpty)
          _DiscoverSection(
            title: '搜索历史',
            action: TextButton(
              onPressed: _confirmClearHistory,
              child: const Text('清空'),
            ),
            child: Wrap(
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
                    onPressed: () => _searchKeyword(entry.keyword),
                    onDeleted: () => context.read<SearchState>().removeHistory(
                      entry.keyword,
                    ),
                    deleteIcon: const Icon(Icons.close_rounded, size: 16),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
              ],
            ),
          ),
        if (tags.isNotEmpty)
          _DiscoverSection(
            title: '热门标签',
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final tag in tags)
                  ActionChip(
                    label: Text(tag.localizedName(locale)),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onPressed: () => _searchKeyword(tag.localizedName(locale)),
                  ),
              ],
            ),
          ),
        _SearchTipsCard(onExampleTap: _searchKeyword),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 小组件
// ---------------------------------------------------------------------------

/// 「RJ 号搜索」提示 chip。
class _WorkCodeHint extends StatelessWidget {
  const _WorkCodeHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pagePadding,
        AppSpacing.xs,
        AppSpacing.pagePadding,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          Chip(
            avatar: Icon(Icons.tag_rounded, size: 16, color: scheme.primary),
            label: const Text('RJ 号搜索'),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            side: BorderSide.none,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '检测到作品编号，将按编号查找',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 轻量胶囊按钮外观（用于排序下拉触发器）。
class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    this.trailingArrow = false,
  });

  final IconData icon;
  final String label;
  final bool trailingArrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (trailingArrow)
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
        ],
      ),
    );
  }
}

/// 方形图标胶囊（用于排序方向切换，节省筛选行宽度）。
class _IconPill extends StatelessWidget {
  const _IconPill({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

/// 未搜索时的分组标题。
class _DiscoverSection extends StatelessWidget {
  const _DiscoverSection({
    required this.title,
    required this.child,
    this.action,
  });

  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                if (action != null) action!,
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          child,
        ],
      ),
    );
  }
}

/// 搜索技巧卡片（关键词 / RJ 号 / 日文标签 / 高级语法示例）。
class _SearchTipsCard extends StatelessWidget {
  const _SearchTipsCard({required this.onExampleTap});

  final ValueChanged<String> onExampleTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.lightbulb_outline_rounded,
                size: 18,
                color: scheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Text('搜索技巧', style: theme.textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const _TipLine(
            icon: Icons.text_fields_rounded,
            text: '关键词：中文 / 日文 / 声优名，如「耳かき」「睡眠」',
          ),
          const _TipLine(
            icon: Icons.tag_rounded,
            text: 'RJ 编号：输入 RJ01707990 直接定位作品',
          ),
          const _TipLine(
            icon: Icons.translate_rounded,
            text: '日文标签：搜索站内标签原名，如「耳かき」「癒し」',
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '高级语法（点击试搜）',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final example in _SearchPageState._dslExamples)
                ActionChip(
                  label: Text(example),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onPressed: () => onExampleTap(example),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TipLine extends StatelessWidget {
  const _TipLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 搜索结果首屏骨架（随卡片流 / 列表布局变化）。
class _SearchGridSkeleton extends StatelessWidget {
  const _SearchGridSkeleton({required this.layout});

  final WorkLayout layout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base = scheme.surfaceContainerHighest.withValues(alpha: 0.55);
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
        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) => Container(
          height: WorkSliverGrid.listTileHeight(context) - 16,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 104,
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: base,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SkeletonBar(color: base, height: 12),
                    const SizedBox(height: 8),
                    _SkeletonBar(color: base, height: 12, widthFactor: 0.7),
                    const SizedBox(height: 10),
                    _SkeletonBar(color: base, height: 10, widthFactor: 0.45),
                    const SizedBox(height: 8),
                    _SkeletonBar(color: base, height: 10, widthFactor: 0.6),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final columns = WorkSliverGrid.columnsFor(width);
    final spacing = width >= 700 ? 16.0 : 12.0;
    const horizontal = AppSpacing.pagePadding;
    final itemWidth =
        (width - horizontal * 2 - (columns - 1) * spacing) / columns;
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        horizontal,
        AppSpacing.xs,
        horizontal,
        AppSpacing.lg,
      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 16,
        crossAxisSpacing: spacing,
        mainAxisExtent:
            itemWidth * (3 / 4) + WorkSliverGrid.cardTextHeight(context),
      ),
      itemCount: columns * 3,
      itemBuilder: (context, index) => Card(
        clipBehavior: Clip.antiAlias,
        color: theme.colorScheme.surfaceContainerLow,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 4 / 3,
              child: DecoratedBox(decoration: BoxDecoration(color: base)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBar(color: base, height: 12),
                  const SizedBox(height: 6),
                  _SkeletonBar(color: base, height: 12, widthFactor: 0.7),
                  const SizedBox(height: 8),
                  _SkeletonBar(color: base, height: 10, widthFactor: 0.45),
                  const SizedBox(height: 6),
                  _SkeletonBar(color: base, height: 10, widthFactor: 0.75),
                  const SizedBox(height: 6),
                  _SkeletonBar(color: base, height: 10, widthFactor: 0.85),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    required this.color,
    required this.height,
    this.widthFactor = 1,
  });

  final Color color;
  final double height;
  final double widthFactor;

  @override
  Widget build(BuildContext context) {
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
}
