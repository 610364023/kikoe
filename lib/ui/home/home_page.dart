import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../data/models/work.dart';
import '../../state/app_settings.dart';
import '../../state/work_list_controller.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';
import '../search/search_page.dart';

/// 首页三个信息流：最新 / 热门 / 高分。
enum _HomeTab {
  latest('最新', WorkOrder.release),
  popular('热门', WorkOrder.dlCount),
  topRated('高分', WorkOrder.rate);

  const _HomeTab(this.label, this.order);

  final String label;
  final WorkOrder order;
}

/// 首页：完整卡片信息流（卡片流 / 列表两种布局），顶部三个排序分段切换。
///
/// 三个 Tab 各自持有独立的 [WorkListController] 与 [ScrollController]，
/// 切换时保留滚动位置与已分页数据。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final AppServices _services;
  late final AppSettings _settings;
  late List<WorkListController> _controllers;
  late List<ScrollController> _scrollControllers;
  final List<bool> _loaded = [false, false, false];
  int _tab = 0;
  late bool _hideNsfw;
  late int _pageSize;

  @override
  void initState() {
    super.initState();
    _services = context.read<AppServices>();
    _settings = _services.settings;
    _hideNsfw = _settings.hideNsfwInHome;
    _pageSize = _settings.pageSize;
    _buildControllers();
    _settings.addListener(_onSettingsChanged);
    _activateTab(0);
  }

  void _buildControllers() {
    final tabs = _HomeTab.values;
    _controllers = [
      for (final tab in tabs)
        WorkListController(
          api: _services.api,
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
    if (index != _tab) return;
    final controller = _scrollControllers[index];
    if (!controller.hasClients) return;
    if (controller.position.extentAfter < 600) {
      _controllers[index].loadMore();
    }
  }

  void _openSearch() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.select<AppSettings, WorkLayout>(
      (settings) => settings.workLayout,
    );
    return Scaffold(
      appBar: _buildAppBar(context),
      body: IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < _controllers.length; i++)
            _HomeFeed(
              controller: _controllers[i],
              scrollController: _scrollControllers[i],
              layout: layout,
              onTapWork: (work) => AppRoutes.openWork(context, work),
            ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final theme = Theme.of(context);
    return AppBar(
      toolbarHeight: 60,
      titleSpacing: AppSpacing.pagePadding,
      title: Text(
        'Kikoe',
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      actions: [
        const WorkLayoutToggle(dense: true),
        IconButton(
          tooltip: '搜索',
          onPressed: _openSearch,
          icon: const Icon(Icons.search_rounded),
        ),
        const SizedBox(width: AppSpacing.xs),
      ],
      bottom: PreferredSize(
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
                  ButtonSegment<int>(value: tab.index, label: Text(tab.label)),
              ],
              selected: {_tab},
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onSelectionChanged: (selection) => _selectTab(selection.first),
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个首页信息流。
class _HomeFeed extends StatelessWidget {
  const _HomeFeed({
    required this.controller,
    required this.scrollController,
    required this.layout,
    required this.onTapWork,
  });

  final WorkListController controller;
  final ScrollController scrollController;
  final WorkLayout layout;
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
      return [SliverToBoxAdapter(child: _FeedSkeleton(layout: layout))];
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
        layout: layout,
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

/// 信息流首屏骨架：卡片流为双列卡片占位（封面 4:3），列表为单列行占位。
class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton({required this.layout});

  final WorkLayout layout;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(
      context,
    ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);
    if (layout == WorkLayout.list) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePadding,
          AppSpacing.sm,
          AppSpacing.pagePadding,
          AppSpacing.lg,
        ),
        child: Column(
          children: [
            for (var i = 0; i < 6; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: _ListSkeletonRow(color: base),
              ),
          ],
        ),
      );
    }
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
        _skeletonBar(color, 12),
        const SizedBox(height: 6),
        _skeletonBar(color, 12, widthFactor: 0.7),
        const SizedBox(height: 8),
        _skeletonBar(color, 10, widthFactor: 0.5),
        const SizedBox(height: 6),
        _skeletonBar(color, 10, widthFactor: 0.8),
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
                _skeletonBar(color, 12),
                const SizedBox(height: 8),
                _skeletonBar(color, 12, widthFactor: 0.65),
                const SizedBox(height: 10),
                _skeletonBar(color, 10, widthFactor: 0.4),
                const SizedBox(height: 8),
                _skeletonBar(color, 10, widthFactor: 0.75),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 骨架文字条。
class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar(this.color, this.height, {this.widthFactor = 1});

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

Widget _skeletonBar(Color color, double height, {double widthFactor = 1}) {
  return _SkeletonBar(color, height, widthFactor: widthFactor);
}
