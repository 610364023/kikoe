import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/server_playlist.dart';
import '../../data/models/work.dart';
import '../../app_services.dart';
import '../../state/server_playlists_state.dart';
import '../common/states.dart';
import '../common/work_grid.dart';
import '../navigation/app_routes.dart';

/// 账号「播放列表」详情：列表内作品统一使用 masonry 卡片流。
class ServerPlaylistDetailPage extends StatefulWidget {
  const ServerPlaylistDetailPage({super.key, required this.playlist});

  final ServerPlaylist playlist;

  @override
  State<ServerPlaylistDetailPage> createState() =>
      _ServerPlaylistDetailPageState();
}

class _ServerPlaylistDetailPageState extends State<ServerPlaylistDetailPage> {
  final ScrollController _scrollController = ScrollController();
  List<Work> _works = const [];
  Pagination _pagination = Pagination.empty;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _requestToken = 0;

  String get _playlistId => widget.playlist.id;

  bool get _hasMore =>
      _pagination.totalCount > 0 && _works.length < _pagination.totalCount;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.extentAfter > 360) return;
    if (!_hasMore || _loadingMore || _loading) return;
    unawaited(_loadMore());
  }

  Future<void> _load({required bool reset}) async {
    final token = ++_requestToken;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await context.read<AppServices>().api.fetchPlaylistWorks(
        _playlistId,
        page: 1,
      );
      if (!mounted || token != _requestToken) return;
      setState(() {
        _works = page.works;
        _pagination = page.pagination;
        _loading = false;
        _error = null;
      });
    } on Exception catch (error) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _loadMore() async {
    final token = _requestToken;
    setState(() => _loadingMore = true);
    try {
      final page = await context.read<AppServices>().api.fetchPlaylistWorks(
        _playlistId,
        page: _pagination.currentPage + 1,
      );
      if (!mounted || token != _requestToken) return;
      final ids = _works.map((work) => work.id).toSet();
      setState(() {
        _works = [..._works, ...page.works.where((work) => ids.add(work.id))];
        _pagination = page.pagination;
        _loadingMore = false;
      });
    } on Exception {
      if (!mounted || token != _requestToken) return;
      setState(() => _loadingMore = false);
      showSnack(context, '加载更多失败', error: true);
    }
  }

  Future<void> _removeWork(Work work) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('移出播放列表'),
        content: Text('确定把《${work.title}》从「${widget.playlist.name}」移除吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await context.read<ServerPlaylistsState>().setWorkInPlaylist(
      _playlistId,
      work.id,
      member: false,
    );
    if (!mounted) return;
    if (error != null) {
      showSnack(context, error, error: true);
      return;
    }
    setState(() {
      _works = _works.where((item) => item.id != work.id).toList();
      _pagination = Pagination(
        currentPage: _pagination.currentPage,
        pageSize: _pagination.pageSize,
        totalCount: (_pagination.totalCount - 1).clamp(0, 1 << 30),
      );
    });
    showSnack(context, '已移出播放列表');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${widget.playlist.worksCount} 个作品 · ${widget.playlist.privacyLabel}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _works.isEmpty) {
      return const LoadingView(message: '正在加载播放列表…');
    }
    final error = _error;
    if (error != null && _works.isEmpty) {
      return ErrorView(
        message: '加载播放列表失败',
        onRetry: () => unawaited(_load(reset: true)),
      );
    }
    if (_works.isEmpty) {
      return const EmptyState(
        title: '播放列表还是空的',
        subtitle: '在作品详情页长按收藏按钮，即可把作品加入这里',
        icon: Icons.queue_music_rounded,
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          WorkSliverGrid(
            works: _works,
            onTapWork: (work) => AppRoutes.openWork(context, work),
            onLongPressWork: _removeWork,
            loadingMore: _loadingMore,
            hasMore: _hasMore,
            onLoadMore: () => unawaited(_loadMore()),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          ),
          if (_hasMore && !_loadingMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Center(
                  child: TextButton(
                    onPressed: () => unawaited(_loadMore()),
                    child: const Text('加载更多'),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
