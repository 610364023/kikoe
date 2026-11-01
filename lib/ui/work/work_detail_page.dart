import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/utils/rj_utils.dart';
import '../../data/api/api_exception.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../common/states.dart';
import 'detail_header.dart';
import 'track_list.dart';
import 'work_image_rail.dart';

/// 作品详情页。
///
/// - 进入时并行加载作品详情与可播放曲目树；
/// - 折叠 SliverAppBar + 模糊封面头部 + 信息区 + 分组曲目列表；
/// - 播放 / 下载 / 收藏 / 队列 / 多语言版本跳转。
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

  Work? _work;
  List<PlayableTrack>? _tracks;

  /// 台本/文本文档节点（.txt/.md 等），用于「查看/翻译文档」入口。
  List<TrackNode> _scripts = const <TrackNode>[];

  /// 作品图片节点（复用同一份文件树，避免图片轨道重复请求）。
  List<TrackNode> _images = const <TrackNode>[];
  bool _loading = true;
  String? _error;
  bool _openingEdition = false;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _collapse.dispose();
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

  Future<void> _load({bool showLoading = true}) async {
    final token = ++_loadToken;
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final services = context.read<AppServices>();
      final api = services.api;
      // 跟随用户音质设置：偏好压缩音质时保留 mp3/m4a 等小体积版本。
      final preferLossless = !services.settings.preferLowQuality;
      final results = await Future.wait<dynamic>([
        api.fetchWork(widget.work.id),
        api.fetchTracks(widget.work.id),
      ]);
      if (!mounted || token != _loadToken) return;
      final work = results[0] as Work;
      final nodes = (results[1] as List).cast<TrackNode>();
      // 用同一份文件树生成可播放曲目（去重多版本）、台本文档与图片节点。
      final tracks = TrackTreeParser.dedupeVersions(
        TrackTreeParser.parse(work, nodes),
        preferLossless: preferLossless,
      );
      final scripts = <TrackNode>[];
      final images = <TrackNode>[];
      void visit(List<TrackNode> children) {
        for (final node in children) {
          if (node.isScriptFile) scripts.add(node);
          if (node.isImage) images.add(node);
          if (node.children.isNotEmpty) visit(node.children);
        }
      }

      visit(nodes);
      setState(() {
        _work = work;
        _tracks = tracks;
        _scripts = scripts;
        _images = images;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      final message = _messageFor(error);
      if (_work != null && !showLoading) {
        showSnack(context, message, error: true);
        return;
      }
      setState(() {
        _loading = false;
        _error = message;
      });
    }
  }

  Future<void> _openEdition(String workno, String label) async {
    if (_openingEdition) return;
    _openingEdition = true;
    final currentId = _work?.id ?? widget.work.id;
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

  @override
  Widget build(BuildContext context) {
    if (_loading && _work == null) {
      return Scaffold(body: _SkeletonPulse(child: const _WorkDetailSkeleton()));
    }
    if (_error != null && _work == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.work.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: ErrorView(message: _error!, onRetry: () => _load()),
      );
    }
    final work = _work!;
    final tracks = _tracks ?? const <PlayableTrack>[];
    final showEditions = widget.editionDepth < WorkDetailPage.maxEditionDepth;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _load(showLoading: false),
        edgeOffset: kToolbarHeight,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            WorkDetailAppBar(
              work: work,
              tracks: tracks,
              collapse: _collapse,
              onReload: () => _load(showLoading: false),
            ),
            SliverToBoxAdapter(
              child: WorkDetailHeader(
                work: work,
                showLanguageEditions: showEditions,
                onEditionTap: _openEdition,
              ),
            ),
            SliverToBoxAdapter(
              child: WorkDetailInfoSection(work: work, tracks: tracks),
            ),
            TrackListSection(work: work, tracks: tracks, scripts: _scripts),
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
    );
  }
}

// ---------------------------------------------------------------------------
// 加载骨架
// ---------------------------------------------------------------------------

class _SkeletonPulse extends StatefulWidget {
  const _SkeletonPulse({required this.child});

  final Widget child;

  @override
  State<_SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<_SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _opacity = Tween<double>(
      begin: 0.45,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({required this.height, this.width, this.radius = 8});

  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class _WorkDetailSkeleton extends StatelessWidget {
  const _WorkDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        SliverAppBar(
          pinned: true,
          backgroundColor: theme.colorScheme.surface,
          surfaceTintColor: Colors.transparent,
        ),
        const SliverToBoxAdapter(
          child: _SkeletonBox(height: 168, width: double.infinity, radius: 0),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SkeletonBox(width: 180, height: 14),
                const SizedBox(height: 12),
                const _SkeletonBox(width: double.infinity, height: 18),
                const SizedBox(height: 8),
                const _SkeletonBox(width: 220, height: 18),
                const SizedBox(height: 18),
                Row(
                  children: const [
                    Expanded(child: _SkeletonBox(height: 48, radius: 14)),
                    SizedBox(width: 10),
                    Expanded(child: _SkeletonBox(height: 48, radius: 14)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: const [
                    Expanded(child: _SkeletonBox(height: 44, radius: 14)),
                    SizedBox(width: 10),
                    Expanded(child: _SkeletonBox(height: 44, radius: 14)),
                  ],
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 10),
            child: const _SkeletonBox(width: 80, height: 16),
          ),
        ),
        SliverList.builder(
          itemCount: 6,
          itemBuilder: (context, index) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: const [
                  _SkeletonBox(width: 24, height: 14, radius: 4),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SkeletonBox(width: double.infinity, height: 14),
                        SizedBox(height: 6),
                        _SkeletonBox(width: 120, height: 10),
                      ],
                    ),
                  ),
                  SizedBox(width: 24),
                  _SkeletonBox(width: 24, height: 24, radius: 12),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
