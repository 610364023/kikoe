import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/utils/rj_utils.dart';
import '../../data/api/api_exception.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/review.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/tags/tag_catalog.dart';
import '../../services/work/work_file_plan.dart';
import '../../services/work/work_track_cache.dart';
import '../../state/app_settings.dart';
import '../../state/downloads_state.dart';
import '../../state/playback_source_state.dart';
import '../../state/playlist_state.dart';
import '../../state/user_reviews_state.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import '../navigation/app_routes.dart';
import '../library/playlist_picker_sheet.dart';
import 'detail_header.dart';
import 'script_document_sheet.dart';
import 'track_list.dart';
import 'work_actions.dart';
import 'work_image_rail.dart' show showWorkImageGallery;

/// 作品详情页（第二十轮）。
///
/// - 常驻返回/更多行浮在滚动内容上方，随滚动淡入背景（有过渡）；
/// - 封面与完整标题属于滚动内容，滚动时随之上移；
/// - 下方滚动内容：评分/销量、标签、播放全部/下载/收藏、文件列表；
/// - 秒开：先用传入 [Work] 渲染头部/按钮/标签，文件树优先读本地缓存；
/// - 文件列表：原始模式（默认）完整目录树；存在专门播放列表时可切专辑模式；
/// - 标签 pill 可点击：切回首页并以该标签作为搜索条件展示搜索结果页；
/// - 多选：长按原始模式音频/文档 → 新建 / 加入播放列表、下载、ASR 等。
class WorkDetailPage extends StatefulWidget {
  const WorkDetailPage({super.key, required this.work, this.editionDepth = 0});

  final Work work;

  /// 语言版本嵌套层数（0 表示直接进入的作品，只允许再打开一层）。
  final int editionDepth;

  /// 最多允许的语言版本嵌套层数。
  static const int maxEditionDepth = 1;

  @override
  State<WorkDetailPage> createState() => _WorkDetailPageState();
}

class _WorkDetailPageState extends State<WorkDetailPage> {
  final WorkTrackCache _cache = WorkTrackCache();

  /// 详情页内容滚动控制器（固定头部下方的评分/标签/操作行/文件列表共用）。
  final ScrollController _scrollController = ScrollController();

  /// 先用传入的 Work 渲染（列表页已加载过，避免白屏）。
  late Work _work;
  List<PlayableTrack> _tracks = const <PlayableTrack>[];
  List<TrackNode> _nodes = const <TrackNode>[];
  List<TrackNode> _images = const <TrackNode>[];

  /// 文件列表是否仍在加载（无缓存且网络未返回）。
  bool _loadingList = true;
  String? _listError;

  /// 用户手动选择的模式（null = 自动：有播放列表默认专辑，否则原始）。
  bool? _albumModeOverride;

  /// 文件名显示原文（false = 默认译文名）。
  bool _showOriginalNames = false;

  /// 多选中的文件 key（音频 / 台本文档）。
  final Set<String> _selected = <String>{};

  bool _openingEdition = false;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _work = widget.work;
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _cache.dispose();
    super.dispose();
  }

  String _messageFor(Object error) {
    if (error is ApiException) return error.friendlyMessage;
    return '加载失败：$error';
  }

  // ---------------------------------------------------------------------------
  // 数据加载：缓存秒开 + 后台刷新
  // ---------------------------------------------------------------------------

  Future<void> _load({bool forceRefresh = false}) async {
    final token = ++_loadToken;
    final workId = widget.work.id;

    if (!forceRefresh && _nodes.isEmpty) {
      // 缓存读取不阻塞网络刷新：读到后立即展示，网络返回后覆盖为最新数据。
      unawaited(_applyCacheWhenReady(workId));
    }

    try {
      final api = context.read<AppServices>().api;
      final results = await Future.wait<dynamic>([
        api.fetchWork(workId),
        api.fetchTracks(workId),
      ]);
      if (!mounted || token != _loadToken) return;
      final work = results[0] as Work;
      final nodes = (results[1] as List).cast<TrackNode>();
      _applyData(work, nodes);
      unawaited(_cache.write(workId, nodes));
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      final message = _messageFor(error);
      if (_nodes.isNotEmpty) {
        setState(() => _loadingList = false);
        showSnack(context, '$message（已显示缓存内容）', error: true);
      } else {
        setState(() {
          _listError = message;
          _loadingList = false;
        });
      }
    }
  }

  /// 读取缓存；若网络数据已先到（`_nodes` 非空）则忽略缓存。
  Future<void> _applyCacheWhenReady(int workId) async {
    final cached = await _cache.read(workId);
    if (!mounted || cached == null || _nodes.isNotEmpty) return;
    _applyNodes(cached.nodes);
  }

  void _applyNodes(List<TrackNode> nodes) {
    final tracks = TrackTreeParser.parse(_work, nodes);
    setState(() {
      _nodes = nodes;
      _tracks = tracks;
      _images = _collectImages(nodes);
      _loadingList = false;
      _listError = null;
    });
  }

  void _applyData(Work work, List<TrackNode> nodes) {
    final tracks = TrackTreeParser.parse(work, nodes);
    // 记住详情返回的个人评价 / 进度，供评价面板回填（无需先加载收藏列表）。
    context.read<UserReviewsState>().rememberSnapshot(
      work.id,
      UserReviewSnapshot.fromWork(work),
    );
    setState(() {
      _work = work;
      _nodes = nodes;
      _tracks = tracks;
      _images = _collectImages(nodes);
      _loadingList = false;
      _listError = null;
    });
  }

  /// 评价 / 进度保存后：只重新拉取作品详情（不重载文件树），刷新头部个人字段。
  Future<void> _refreshUserReview() async {
    try {
      final work = await context.read<AppServices>().api.fetchWork(
        widget.work.id,
      );
      if (!mounted) return;
      context.read<UserReviewsState>().rememberSnapshot(
        work.id,
        UserReviewSnapshot.fromWork(work),
      );
      setState(() => _work = work);
    } catch (error) {
      debugPrint('[detail] 刷新个人评价失败: $error');
    }
  }

  List<TrackNode> _collectImages(List<TrackNode> nodes) {
    final images = <TrackNode>[];
    void visit(List<TrackNode> children) {
      for (final node in children) {
        if (node.isImage) images.add(node);
        if (node.children.isNotEmpty) visit(node.children);
      }
    }

    visit(nodes);
    return images;
  }

  // ---------------------------------------------------------------------------
  // 多选
  // ---------------------------------------------------------------------------

  Set<String> _selectableKeys() {
    final keys = <String>{};
    void visit(List<TrackNode> nodes) {
      for (final node in nodes) {
        if (node.isFolder) {
          visit(node.children);
        } else if (WorkFilePlan.isSelectableNode(node)) {
          keys.add(node.key);
        }
      }
    }

    visit(_nodes);
    return keys;
  }

  void _toggleSelection(String key) {
    setState(() {
      if (!_selected.add(key)) _selected.remove(key);
    });
  }

  void _toggleSelectAll(Set<String> keys) {
    setState(() {
      if (_selected.length == keys.length && _selected.containsAll(keys)) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(keys);
      }
    });
  }

  void _clearSelection() => setState(_selected.clear);

  // ---------------------------------------------------------------------------
  // 播放 / 打开
  // ---------------------------------------------------------------------------

  /// 点击音频行：播放该音频所在目录的全部直接音频，并从被点击的那首开始。
  ///
  /// 根目录与任意子目录、偏好目录逻辑统一：队列 = 该行所属目录的直接音频
  /// （顺序与文件列表一致），目录内只有它自己时自然为单曲；字幕合并关系
  /// 沿用 [WorkFilePlan.tracksByKey] 中已配对的曲目。
  void _playTrack(WorkFilePlan plan, PlayableTrack track) {
    // 单曲/目录内播放不是播放列表来源，清空来源列表名。
    context.read<PlaybackSourceState>().setPlaylistName(null);
    final folderTracks = _directAudioTracksOfFolder(plan, track.key);
    final queue = folderTracks.isEmpty ? <PlayableTrack>[track] : folderTracks;
    final index = queue.indexWhere((item) => item.key == track.key);
    playTrackAt(context, _work, _reindexedQueue(queue), index < 0 ? 0 : index);
  }

  /// 找到 [trackKey] 所在目录，按文件树顺序返回该目录的全部直接音频曲目。
  ///
  /// 找不到节点时返回空列表（调用方回退为单曲播放）。
  List<PlayableTrack> _directAudioTracksOfFolder(
    WorkFilePlan plan,
    String trackKey,
  ) {
    List<PlayableTrack>? search(List<TrackNode> siblings) {
      for (final node in siblings) {
        if (node.isFolder) {
          final found = search(node.children);
          if (found != null) return found;
          continue;
        }
        if (node.key != trackKey) continue;
        return <PlayableTrack>[
          for (final sibling in siblings)
            if (sibling.isAudio && plan.tracksByKey[sibling.key] != null)
              plan.tracksByKey[sibling.key]!,
        ];
      }
      return null;
    }

    return search(plan.nodes) ?? const <PlayableTrack>[];
  }

  /// 重排队列内 index（播放历史/下载按队列内位置记录）。
  List<PlayableTrack> _reindexedQueue(List<PlayableTrack> tracks) =>
      <PlayableTrack>[
        for (var i = 0; i < tracks.length; i++)
          PlayableTrack(
            work: tracks[i].work,
            audio: tracks[i].audio,
            subtitle: tracks[i].subtitle,
            groupPath: tracks[i].groupPath,
            index: i,
          ),
      ];

  void _openDocument(TrackNode node) {
    showScriptDocumentSheet(context, node: node);
  }

  void _openImage(TrackNode node) {
    final index = _images.indexOf(node);
    showWorkImageGallery(
      context,
      images: _images,
      initialIndex: index < 0 ? 0 : index,
    );
  }

  /// 点击作品标签 pill：回到首页，用该标签作为搜索条件展示**搜索结果页**。
  ///
  /// 不单独定义「标签作品列表页」：把标签作为可删除的搜索 token 交给首页
  /// 标准搜索流程（[AppServices.requestTagSearch]），搜索卡片中会显示该
  /// 标签胶囊，用户还能继续叠加筛选/关键词。
  void _openTagSearch(Tag tag) {
    _openMetaSearch(
      TagSuggestion(
        name: tag.name,
        type: TagSuggestionType.tag,
        displayName: tag.localizedName('zh'),
        count: tag.count ?? 0,
      ),
    );
  }

  /// 点击社团 pill：按 `$circle:` 回到首页搜索。
  void _openCircleSearch() {
    final name = (_work.circleName ?? '').trim();
    if (name.isEmpty) return;
    final display = _work.displayCircle.trim();
    _openMetaSearch(
      TagSuggestion(
        name: name,
        type: TagSuggestionType.circle,
        displayName: display.isEmpty ? name : display,
      ),
    );
  }

  /// 点击声优 pill：按 `$va:` 回到首页搜索。
  void _openVaSearch(Va va) {
    final name = va.name.trim();
    if (name.isEmpty) return;
    _openMetaSearch(
      TagSuggestion(name: name, type: TagSuggestionType.va, displayName: name),
    );
  }

  void _openMetaSearch(TagSuggestion suggestion) {
    final services = context.read<AppServices>();
    // 先从内部 Navigator 回到 shell 根页（首页 / 资料库 / 档案 Tab 容器）。
    final navigator = AppRoutes.shellNavigatorKey.currentState;
    if (navigator != null && navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
    services.requestTagSearch(suggestion);
  }

  // ---------------------------------------------------------------------------
  // 语言版本跳转
  // ---------------------------------------------------------------------------

  Future<void> _openEdition(String workno, String label) async {
    if (_openingEdition) return;
    _openingEdition = true;
    final currentId = _work.id;
    try {
      final api = context.read<AppServices>().api;
      Work? target;
      // 用作品编号精确搜索，兼容自建服务器（内部 id 与 RJ 编号不一一对应）。
      try {
        final page = await api.searchWorks(keyword: workno, pageSize: 10);
        final upper = workno.toUpperCase();
        for (final item in page.works) {
          if (item.workNo.toUpperCase() == upper) {
            target = item;
            break;
          }
        }
        target ??= page.works.isNotEmpty ? page.works.first : null;
      } catch (_) {
        // 搜索失败时回退到直接按编号推导 id。
      }
      if (!mounted) return;
      if (target != null && target.id == currentId) {
        showSnack(context, '已经是当前版本');
        return;
      }
      target ??= _fallbackEditionWork(workno, label);
      if (target == null) {
        showSnack(context, '无法识别作品编号：$workno');
        return;
      }
      final targetWork = target;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WorkDetailPage(
            work: targetWork,
            editionDepth: widget.editionDepth + 1,
          ),
        ),
      );
    } finally {
      _openingEdition = false;
    }
  }

  Work? _fallbackEditionWork(String workno, String label) {
    final id = RjUtils.codeToId(workno);
    if (id == null) return null;
    return Work(id: id, title: label.isNotEmpty ? label : RjUtils.idToCode(id));
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final work = _work;
    final preferLowQuality = context.select<AppSettings, bool>(
      (settings) => settings.preferLowQuality,
    );
    final playlistState = context.watch<PlaylistState>();
    final hasPlaylists = playlistState.workHasPlaylists(work.id);
    final workPlaylists = playlistState.playlistsForWork(work.id);
    final albumMode = _albumModeOverride ?? hasPlaylists;
    final plan = WorkFilePlan.build(
      nodes: _nodes,
      tracks: _tracks,
      preferLossless: !preferLowQuality,
    );
    final playAllTracks = plan.mainTracks.isNotEmpty
        ? plan.mainTracks
        : _tracks;
    final showEditions = widget.editionDepth < WorkDetailPage.maxEditionDepth;
    final selectableKeys = _selectableKeys();
    final selectedTracks = <PlayableTrack>[
      for (final key in _selected)
        if (plan.tracksByKey[key] != null) plan.tracksByKey[key]!,
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            // 滚动内容：封面与完整标题也是内容的一部分（随之滚动），
            // 顶部预留 [WorkDetailTopBar.height] 给浮在内容上方的常驻返回行。
            Positioned.fill(
              child: RefreshIndicator(
                onRefresh: () => _load(forceRefresh: true),
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: WorkDetailTopBar.barHeight,
                        ),
                        child: WorkDetailHeader(work: work),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: WorkDetailMetaSection(
                        work: work,
                        showLanguageEditions: showEditions,
                        onEditionTap: _openEdition,
                        onTagTap: _openTagSearch,
                        onCircleTap: _openCircleSearch,
                        onVaTap: _openVaSearch,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: WorkDetailActions(
                          work: work,
                          tracks: playAllTracks,
                          onReviewChanged: _refreshUserReview,
                        ),
                      ),
                    ),
                    if (_loadingList)
                      const TrackListSkeleton()
                    else if (_listError != null && _nodes.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: ErrorView(
                            message: _listError!,
                            onRetry: () => _load(forceRefresh: true),
                          ),
                        ),
                      )
                    else
                      TrackListSection(
                        work: work,
                        plan: plan,
                        playlists: workPlaylists,
                        albumMode: albumMode,
                        hasPlaylists: hasPlaylists,
                        showOriginalNames: _showOriginalNames,
                        onModeChanged: (album) {
                          setState(() {
                            _albumModeOverride = album;
                            _selected.clear();
                          });
                        },
                        onNamesChanged: (original) =>
                            setState(() => _showOriginalNames = original),
                        selectionMode: !albumMode && _selected.isNotEmpty,
                        selectedKeys: _selected,
                        onToggleSelection: _toggleSelection,
                        onPlayTrack: (track) => _playTrack(plan, track),
                        onOpenDocument: _openDocument,
                        onOpenImage: _openImage,
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 32)),
                  ],
                ),
              ),
            ),
            // 常驻返回/更多行：浮在滚动内容上方，滚动时背景淡入（有过渡），
            // 下方不再画分割线。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _DetailTopBarOverlay(
                scrollController: _scrollController,
                work: work,
                onReload: () => _load(forceRefresh: true),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: !albumMode && _selected.isNotEmpty
          ? _SelectionActionBar(
              work: work,
              selectedCount: _selected.length,
              selectedTracks: selectedTracks,
              allSelected:
                  selectableKeys.isNotEmpty &&
                  _selected.length == selectableKeys.length &&
                  _selected.containsAll(selectableKeys),
              onToggleSelectAll: () => _toggleSelectAll(selectableKeys),
              onClear: _clearSelection,
              onPlaylistCreated: () =>
                  setState(() => _albumModeOverride = false),
            )
          : null,
    );
  }
}

// ---------------------------------------------------------------------------
// 顶部常驻操作行（带滚动过渡）
// ---------------------------------------------------------------------------

/// 浮在详情页滚动内容上方的返回/更多行。
///
/// 只有这一行常驻；封面与标题随内容滚动。滚动时背景从透明平滑淡入
/// surface 色（采用 `easeOutCubic` 加速进入不透明，避免首屏刚滚动时图标与
/// 封面/标题重叠透字），下方不额外画分割线。
class _DetailTopBarOverlay extends StatelessWidget {
  const _DetailTopBarOverlay({
    required this.scrollController,
    required this.work,
    this.onReload,
  });

  /// 背景完全淡入所需的滚动距离（逻辑像素）。
  static const double _fadeDistance = 24;

  final ScrollController scrollController;
  final Work work;
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: scrollController,
      child: WorkDetailTopBar(work: work, onReload: onReload),
      builder: (context, child) {
        final offset = scrollController.hasClients
            ? scrollController.offset
            : 0.0;
        final linear = (offset / _fadeDistance).clamp(0.0, 1.0);
        final t = Curves.easeOutCubic.transform(linear);
        return Material(
          key: const ValueKey<String>('detail-top-bar-overlay'),
          color: scheme.surface.withValues(alpha: t),
          child: child,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 多选操作栏
// ---------------------------------------------------------------------------

class _SelectionActionBar extends StatelessWidget {
  const _SelectionActionBar({
    required this.work,
    required this.selectedCount,
    required this.selectedTracks,
    required this.allSelected,
    required this.onToggleSelectAll,
    required this.onClear,
    required this.onPlaylistCreated,
  });

  final Work work;
  final int selectedCount;
  final List<PlayableTrack> selectedTracks;
  final bool allSelected;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onClear;
  final VoidCallback onPlaylistCreated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canOperate = selectedTracks.isNotEmpty;
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    '已选 $selectedCount 项',
                    style: theme.textTheme.labelLarge,
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: onToggleSelectAll,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(allSelected ? '取消全选' : '全选'),
                  ),
                  IconButton(
                    tooltip: '退出多选',
                    visualDensity: VisualDensity.compact,
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Row(
                children: [
                  TextButton.icon(
                    key: const ValueKey<String>('detail-create-playlist'),
                    onPressed: canOperate
                        ? () => _createPlaylist(context)
                        : null,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('新建播放列表'),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    key: const ValueKey<String>('detail-add-to-playlist'),
                    onPressed: canOperate
                        ? () => _addToPlaylist(context)
                        : null,
                    icon: const Icon(Icons.playlist_add_rounded, size: 18),
                    label: const Text('加入已有'),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '下载所选',
                    onPressed: canOperate ? () => _download(context) : null,
                    icon: const Icon(Icons.download_rounded),
                  ),
                  if (selectedTracks.length == 1)
                    IconButton(
                      tooltip: '生成 ASR 歌词',
                      onPressed: () => showAsrSheet(
                        context,
                        work: work,
                        track: selectedTracks.first,
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<PlaylistEntry> _entries() => [
    for (final track in selectedTracks)
      PlaylistEntry.fromPlaybackTrack(
        buildPlaybackTrack(
          work: work,
          playableTrack: track,
          trackCount: selectedTracks.length,
          coverUrl: work.coverUrl,
        ),
      ),
  ];

  Future<void> _createPlaylist(BuildContext context) async {
    final pageContext = context;
    final entries = _entries();
    if (entries.isEmpty) return;
    final name = await showPlaylistNameDialog(
      pageContext,
      title: '新建播放列表',
      hint: '给播放列表起个名字',
    );
    if (name == null || !pageContext.mounted) return;
    final playlist = await pageContext.read<PlaylistState>().createPlaylist(
      name: name,
      workId: work.id,
      workTitle: work.title,
      entries: entries,
    );
    if (!pageContext.mounted) return;
    onPlaylistCreated();
    onClear();
    showSnack(pageContext, '已创建「${playlist.name}」，可切换到专辑模式查看');
  }

  Future<void> _addToPlaylist(BuildContext context) async {
    final pageContext = context;
    final entries = _entries();
    if (entries.isEmpty) return;
    final state = pageContext.read<PlaylistState>();
    final playlists = state.playlists;
    final selected = await showModalBottomSheet<DedicatedPlaylist>(
      context: pageContext,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '加入播放列表',
                  style: Theme.of(sheetContext).textTheme.titleSmall,
                ),
              ),
              const Divider(height: 1),
              for (final playlist in playlists)
                ListTile(
                  leading: const Icon(Icons.queue_music_rounded),
                  title: Text(playlist.name, softWrap: true),
                  subtitle: Text(
                    playlist.isWorkScoped
                        ? (playlist.workTitle.isEmpty
                              ? '本作品'
                              : playlist.workTitle)
                        : '跨作品',
                  ),
                  onTap: () => Navigator.of(sheetContext).pop(playlist),
                ),
              if (playlists.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Text('还没有播放列表'),
                ),
              SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
            ],
          ),
        ),
      ),
    );
    if (selected == null) return;
    final added = await state.addEntries(selected.id, entries);
    if (!pageContext.mounted) return;
    onPlaylistCreated();
    onClear();
    showSnack(pageContext, '已加入「${selected.name}」· 新增 $added 个文件');
  }

  Future<void> _download(BuildContext context) async {
    final downloads = context.read<DownloadsState>();
    final settings = context.read<AppServices>().settings;
    final tracks = selectedTracks;
    for (final track in tracks) {
      await downloads.downloadTrack(
        work,
        track,
        includeSubtitle: settings.downloadSubtitles,
      );
    }
    if (!context.mounted) return;
    showSnack(context, '已加入下载队列 · ${tracks.length} 首');
  }
}
