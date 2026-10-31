import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/auth.dart';
import '../../data/models/collection.dart';
import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../../state/search_state.dart';
import '../../state/work_list_controller.dart';
import '../common/cover_image.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';
import '../search/search_page.dart';
import 'category_list_page.dart';

/// 首页：品牌顶栏 + 继续收听 + 最新 / 热门 / 高分 / 有字幕 四条横向作品流。
///
/// 数据由 [HomeFeedState] 统一提供，下拉一次即可刷新全部轨道。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final AppServices _services;
  late final AppSettings _settings;
  late HomeFeedState _feed;
  late bool _hideNsfw;
  late int _pageSize;

  @override
  void initState() {
    super.initState();
    _services = context.read<AppServices>();
    _settings = _services.settings;
    _hideNsfw = _settings.hideNsfwInHome;
    _pageSize = _settings.pageSize;
    _feed = _buildFeed();
    _feed.initialize();
    _settings.addListener(_onSettingsChanged);
  }

  HomeFeedState _buildFeed() => HomeFeedState(
        api: _services.api,
        hideNsfw: _hideNsfw,
        pageSize: _pageSize,
      );

  /// 首页隐藏 NSFW / 列表页大小是构造参数，设置变化后重建整个 feed。
  void _onSettingsChanged() {
    if (!mounted) return;
    if (_settings.hideNsfwInHome == _hideNsfw &&
        _settings.pageSize == _pageSize) {
      return;
    }
    _hideNsfw = _settings.hideNsfwInHome;
    _pageSize = _settings.pageSize;
    final previous = _feed;
    setState(() => _feed = _buildFeed());
    previous.dispose();
    _feed.initialize();
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettingsChanged);
    _feed.dispose();
    super.dispose();
  }

  Future<void> _refresh() => _feed.refreshAll();

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SearchPage()),
    );
  }

  void _openCategory(String title, WorkListController controller) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryListPage(
          title: title,
          initialQuery: controller.query,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final history = context.watch<CollectionState>().history;
    final continueEntries = history.take(10).toList(growable: false);
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refresh,
        edgeOffset: 8,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _HomeAppBar(onSearch: _openSearch),
            _ContinueListeningSection(entries: continueEntries),
            _FeedRailSection(
              title: '最新发布',
              subtitle: '近期上架的作品',
              controller: _feed.latest,
              onSeeAll: () => _openCategory('最新发布', _feed.latest),
            ),
            _FeedRailSection(
              title: '热门作品',
              subtitle: '按销量排序',
              controller: _feed.popular,
              onSeeAll: () => _openCategory('热门作品', _feed.popular),
            ),
            _FeedRailSection(
              title: '高评分',
              subtitle: '口碑佳作',
              controller: _feed.topRated,
              onSeeAll: () => _openCategory('高评分', _feed.topRated),
            ),
            _FeedRailSection(
              title: '有中文字幕',
              subtitle: '附带中文字幕的作品',
              controller: _feed.subtitled,
              onSeeAll: () => _openCategory('有中文字幕', _feed.subtitled),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 顶栏
// ---------------------------------------------------------------------------

class _HomeAppBar extends StatelessWidget {
  const _HomeAppBar({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 76,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      titleSpacing: AppSpacing.pagePadding,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Kikoe',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Kikoeru / ASMR One',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
      actions: [
        const _AccountStatusChip(),
        IconButton(
          tooltip: '搜索',
          onPressed: onSearch,
          icon: const Icon(Icons.search_rounded),
        ),
        const SizedBox(width: AppSpacing.xs),
      ],
      flexibleSpace: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                scheme.surface,
                Color.alphaBlend(
                  scheme.primaryContainer.withValues(alpha: 0.28),
                  scheme.surface,
                ),
                scheme.surface,
              ],
              stops: const [0, 0.55, 1],
            ),
          ),
        ),
      ),
    );
  }
}

/// 顶栏右侧的连接 / 账号状态小胶囊，点击进入服务器与账号设置。
class _AccountStatusChip extends StatelessWidget {
  const _AccountStatusChip();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auth = context.watch<AuthState>();
    final (label, dotColor) = switch (auth.status) {
      AuthStatus.initializing => ('连接中', scheme.onSurfaceVariant),
      AuthStatus.authenticated => (
          auth.user.name.isEmpty ? '已登录' : auth.user.name,
          scheme.primary,
        ),
      AuthStatus.guest => ('游客', scheme.tertiary),
      AuthStatus.unauthenticated => ('匿名浏览', scheme.outline),
    };
    return Tooltip(
      message: '服务器与账号设置',
      child: Padding(
        padding: const EdgeInsets.only(right: AppSpacing.xs),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => AppRoutes.openServerSetup(context),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 118),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 继续收听
// ---------------------------------------------------------------------------

class _ContinueListeningSection extends StatelessWidget {
  const _ContinueListeningSection({required this.entries});

  final List<HistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: '继续收听',
            subtitle: entries.isEmpty
                ? '收听过的作品会出现在这里'
                : '最近收听 ${entries.length} 部作品',
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pagePadding,
              AppSpacing.md,
              AppSpacing.pagePadding,
              AppSpacing.sm,
            ),
          ),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.pagePadding,
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        '还没有收听记录，去下面的「最新发布」看看吧',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            SizedBox(
              height: 100,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.pagePadding,
                ),
                itemCount: entries.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: AppSpacing.md),
                itemBuilder: (context, index) =>
                    _ContinueCard(entry: entries[index]),
              ),
            ),
        ],
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final work = entry.work;
    final ratio = entry.progressRatio;
    return SizedBox(
      width: 258,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => AppRoutes.openWork(context, work),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm + 2),
            child: Row(
              children: [
                SizedBox(
                  width: 68,
                  height: 68,
                  child: CoverImage(work: work, borderRadius: 12),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        work.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 3,
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              ratio > 0
                                  ? '已听 ${FormatUtils.percentText(ratio)}'
                                  : '还没开始听',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          SizedBox(
                            height: 28,
                            child: FilledButton.tonal(
                              onPressed: () => AppRoutes.openWork(context, work),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 28),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                                textStyle: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              child: const Text('继续'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 横向作品轨道
// ---------------------------------------------------------------------------

class _FeedRailSection extends StatelessWidget {
  const _FeedRailSection({
    required this.title,
    required this.subtitle,
    required this.controller,
    required this.onSeeAll,
  });

  final String title;
  final String subtitle;
  final WorkListController controller;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final works = controller.works;
        final Widget rail;
        if (works.isEmpty && controller.error != null && !controller.isLoading) {
          rail = SizedBox(
            height: 120,
            child: ErrorView(
              message: controller.error!,
              compact: true,
              onRetry: () => controller.loadInitial(force: true),
            ),
          );
        } else if (works.isEmpty && controller.isLoading) {
          rail = const _RailSkeleton();
        } else {
          rail = WorkRail(
            works: works,
            height: 202,
            itemWidth: 128,
            loading: controller.isLoading,
            onTapWork: (work) => AppRoutes.openWork(context, work),
            emptyHint: const EmptyState(
              title: '暂无作品',
              subtitle: '下拉刷新试试',
              icon: Icons.auto_awesome_outlined,
              compact: true,
            ),
          );
        }
        return SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: title,
                subtitle: subtitle,
                actionLabel: '查看全部',
                onAction: onSeeAll,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pagePadding,
                  AppSpacing.sm,
                  AppSpacing.pagePadding,
                  AppSpacing.md,
                ),
              ),
              rail,
            ],
          ),
        );
      },
    );
  }
}

/// 首屏骨架：横向卡片占位。
class _RailSkeleton extends StatelessWidget {
  const _RailSkeleton();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.colorScheme.surfaceContainerHighest.withValues(
      alpha: 0.55,
    );
    return SizedBox(
      height: 202,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.pagePadding,
        ),
        itemCount: 4,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (context, index) => SizedBox(
          width: 128,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: base,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                height: 12,
                width: 104,
                decoration: BoxDecoration(
                  color: base,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                height: 10,
                width: 64,
                decoration: BoxDecoration(
                  color: base,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
