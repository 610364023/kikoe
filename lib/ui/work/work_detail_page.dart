import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/utils/rj_utils.dart';
import '../../data/api/api_exception.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/work/work_file_plan.dart';
import '../../services/work/work_track_cache.dart';
import '../../state/app_settings.dart';
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import 'detail_header.dart';
import 'track_list.dart';
import 'work_image_rail.dart';

/// 作品详情页（第五轮）。
///
/// - 秒开：先用传入 [Work] 渲染头部/按钮/标签，文件树优先读本地缓存；
/// - 文件列表支持「专辑 / 原始」双模式、长按多选、行尾下载状态；
/// - 专辑模式默认播放/下载主列表，播放全部仍保留在头部操作区。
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
  late final ScrollController _scrollController;
  final ValueNotifier<double> _collapse = ValueNotifier<double>(0);
  final WorkTrackCache _cache = WorkTrackCache();

  /// 先用传入的 Work 渲染（列表页已加载过，避免白屏）。
  late Work _work;
  List<PlayableTrack> _tracks = const <PlayableTrack>[];
  List<TrackNode> _nodes = const <TrackNode>[];
  List<TrackNode> _images = const <TrackNode>[];

  /// 文件列表是否仍在加载（无缓存且网络未返回）。
  bool _loadingList = true;
  String? _listError;

  /// 专辑/原始模式切换时的译文名状态（false = 默认译文名）。
  bool _showOriginalNames = false;

  /// 多选中的文件 key（音频 / 台本文档）。
  final Set<String> _selected = <String>{};

  bool _openingEdition = false;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _work = widget.work;
    _scrollController = ScrollController()..addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _collapse.dispose();
    _cache.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _collapse.value = (_scrollController.offset / 180)
        .clamp(0.0, 1.0)
        .toDouble();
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
    setState(() {
      _work = work;
      _nodes = nodes;
      _tracks = tracks;
      _images = _collectImages(nodes);
      _loadingList = false;
      _listError = null;
    });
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
    final mode = context.select<AppSettings, DetailFileMode>(
      (settings) => settings.detailFileMode,
    );
    final plan = WorkFilePlan.build(
      nodes: _nodes,
      tracks: _tracks,
      preferLossless: !preferLowQuality,
    );
    final playTracks = plan.mainTracks.isNotEmpty ? plan.mainTracks : _tracks;
    final showEditions = widget.editionDepth < WorkDetailPage.maxEditionDepth;
    final selectableKeys = plan.selectableKeys(
      albumMode: mode == DetailFileMode.album,
    );
    final selectedTracks = <PlayableTrack>[
      for (final key in _selected)
        if (plan.tracksByKey[key] != null) plan.tracksByKey[key]!,
    ];

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _load(forceRefresh: true),
        edgeOffset: kToolbarHeight,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            WorkDetailAppBar(
              work: work,
              tracks: playTracks,
              collapse: _collapse,
              onReload: () => _load(forceRefresh: true),
            ),
            SliverToBoxAdapter(child: WorkDetailHeader(work: work)),
            SliverToBoxAdapter(
              child: WorkDetailInfoSection(
                work: work,
                tracks: playTracks,
                showLanguageEditions: showEditions,
                onEditionTap: _openEdition,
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
                allTracks: _tracks,
                images: _images,
                mode: mode,
                showOriginalNames: _showOriginalNames,
                onModeChanged: (value) {
                  context.read<AppSettings>().detailFileMode = value;
                  _clearSelection();
                },
                onToggleNames: () =>
                    setState(() => _showOriginalNames = !_showOriginalNames),
                selectionMode: _selected.isNotEmpty,
                selectedKeys: _selected,
                onToggleSelection: _toggleSelection,
              ),
            SliverToBoxAdapter(
              child: WorkImageRail(
                key: ValueKey<String>('${work.id}-${_images.length}'),
                work: work,
                images: _images,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : _SelectionActionBar(
              work: work,
              selectedCount: _selected.length,
              selectedTracks: selectedTracks,
              allSelected:
                  selectableKeys.isNotEmpty &&
                  _selected.length == selectableKeys.length &&
                  _selected.containsAll(selectableKeys),
              onToggleSelectAll: () => _toggleSelectAll(selectableKeys),
              onClear: _clearSelection,
            ),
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
  });

  final Work work;
  final int selectedCount;
  final List<PlayableTrack> selectedTracks;
  final bool allSelected;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onClear;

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
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              Text('已选 $selectedCount 项', style: theme.textTheme.labelLarge),
              const Spacer(),
              TextButton(
                onPressed: onToggleSelectAll,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(allSelected ? '取消全选' : '全选'),
              ),
              IconButton(
                tooltip: '加入播放列表（队列）',
                onPressed: canOperate ? () => _enqueue(context) : null,
                icon: const Icon(Icons.playlist_add_rounded),
              ),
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
              IconButton(
                tooltip: '退出多选',
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _enqueue(BuildContext context) async {
    final playback = context.read<PlaybackController>();
    final tracks = [
      for (final track in selectedTracks)
        buildPlaybackTrack(
          work: work,
          playableTrack: track,
          trackCount: selectedTracks.length,
          coverUrl: work.coverUrl,
        ),
    ];
    await playback.addAllToQueue(tracks);
    if (!context.mounted) return;
    showSnack(context, '已加入播放队列 · ${tracks.length} 首');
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
