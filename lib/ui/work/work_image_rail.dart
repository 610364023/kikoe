import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../common/states.dart';
import '../translation/image_translation_panel.dart';

/// 打开作品图片全屏图集（供图片轨道与文件列表的图片行共用）。
///
/// 图集是**根 Navigator 上的全屏覆盖层**（`useRootNavigator: true`）：
/// 返回键先关闭图集本身，不会弹出压在下面的作品详情页；关闭后回到详情页。
Future<void> showWorkImageGallery(
  BuildContext context, {
  required List<TrackNode> images,
  int initialIndex = 0,
}) {
  if (images.isEmpty) return Future<void>.value();
  final services = context.read<AppServices>();
  final urls = [
    for (final node in images)
      services.api.resolveMediaUrl(
        node.mediaStreamUrl ?? node.mediaDownloadUrl,
      ),
  ];
  final safeIndex = initialIndex.clamp(0, urls.length - 1);
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black,
    builder: (_) => _ImageGalleryDialog(urls: urls, initialIndex: safeIndex),
  );
}

/// 作品图片轨道：横向缩略图 + 全屏查看。
///
/// 优先使用详情页传入的 [images]（与曲目树共用同一份文件树，避免重复请求）；
/// 未提供时才懒加载 [KikoeruApi.fetchTracks]。
class WorkImageRail extends StatefulWidget {
  const WorkImageRail({super.key, required this.work, this.images});

  final Work work;

  /// 已解析好的图片节点；为 null 时自行请求作品文件树。
  final List<TrackNode>? images;

  @override
  State<WorkImageRail> createState() => _WorkImageRailState();
}

class _WorkImageRailState extends State<WorkImageRail> {
  List<TrackNode>? _images;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final provided = widget.images;
    if (provided != null) {
      _images = provided;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant WorkImageRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    final provided = widget.images;
    if (provided != null && !identical(provided, oldWidget.images)) {
      setState(() {
        _images = provided;
        _loading = false;
      });
    }
  }

  Future<void> _load() async {
    try {
      final api = context.read<AppServices>().api;
      final nodes = await api.fetchTracks(widget.work.id);
      final images = <TrackNode>[];
      void visit(List<TrackNode> children) {
        for (final node in children) {
          if (node.isImage) images.add(node);
          if (node.children.isNotEmpty) visit(node.children);
        }
      }

      visit(nodes);
      if (!mounted) return;
      setState(() {
        _images = images;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _images = const [];
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    final images = _images ?? const <TrackNode>[];
    if (images.isEmpty) return const SizedBox.shrink();
    final services = context.read<AppServices>();
    final blur = widget.work.nsfw && services.settings.blurNsfwCovers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: '作品图片', subtitle: '共 ${images.length} 张 · 点击全屏查看'),
        SizedBox(
          height: 124,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: images.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final node = images[index];
              final url = services.api.resolveMediaUrl(
                node.mediaStreamUrl ?? node.mediaDownloadUrl,
              );
              Widget thumb = CachedNetworkImage(
                imageUrl: url,
                httpHeaders: services.api.authHeadersFor(url),
                fit: BoxFit.cover,
                width: 160,
                height: 124,
                placeholder: (_, __) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                errorWidget: (_, __, ___) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              );
              if (blur) {
                thumb = ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: thumb,
                );
              }
              return GestureDetector(
                onTap: () => _openGallery(context, images, index),
                child: ClipRRect(
                  borderRadius: AppRadius.radiusMd,
                  child: thumb,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openGallery(
    BuildContext context,
    List<TrackNode> images,
    int initialIndex,
  ) {
    return showWorkImageGallery(
      context,
      images: images,
      initialIndex: initialIndex,
    );
  }
}

class _ImageGalleryDialog extends StatefulWidget {
  const _ImageGalleryDialog({required this.urls, required this.initialIndex});

  final List<String> urls;
  final int initialIndex;

  @override
  State<_ImageGalleryDialog> createState() => _ImageGalleryDialogState();
}

class _ImageGalleryDialogState extends State<_ImageGalleryDialog> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.urls.length - 1);
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 当前是否展开「图片翻译」面板（与图片预览并列，非弹窗）。
  bool _translationVisible = false;

  /// 用哔哩哔哩 Index-Translate 视觉接口翻译当前图片中的文字。
  ///
  /// 翻译结果以内嵌面板形式与图片同时展示：竖屏在图片下方、横屏在图片右侧，
  /// 图片仍可缩放 / 翻页，译文可独立滚动。
  void _setTranslationVisible(bool visible) {
    if (_translationVisible == visible) return;
    setState(() => _translationVisible = visible);
    // 面板展开 / 收起会改变 PageView 视口高度，部分机型上分页偏移会被
    // 修正到相邻页；帧末跳回当前页，保证图片与页码一致。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final page = _controller.page;
      if (page == null || page.round() != _index) {
        _controller.jumpToPage(_index);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final currentUrl = widget.urls[_index];

    final imageArea = Stack(
      children: [
        PageView.builder(
          controller: _controller,
          itemCount: widget.urls.length,
          onPageChanged: (value) => setState(() => _index = value),
          itemBuilder: (context, index) {
            return InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Center(
                child: CachedNetworkImage(
                  imageUrl: widget.urls[index],
                  httpHeaders: context.read<AppServices>().api.authHeadersFor(
                    widget.urls[index],
                  ),
                  fit: BoxFit.contain,
                  placeholder: (_, __) => const Center(
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                  ),
                  errorWidget: (_, __, ___) => const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white54,
                          size: 40,
                        ),
                        SizedBox(height: 8),
                        Text('图片加载失败', style: TextStyle(color: Colors.white54)),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        Positioned(
          top: 8,
          right: 8,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const Key('image-gallery-translate'),
                tooltip: _translationVisible ? '收起翻译' : '翻译图片',
                onPressed: () => _setTranslationVisible(!_translationVisible),
                style: IconButton.styleFrom(
                  backgroundColor: _translationVisible
                      ? Theme.of(context).colorScheme.primary
                      : Colors.black.withValues(alpha: 0.45),
                  foregroundColor: _translationVisible
                      ? Theme.of(context).colorScheme.onPrimary
                      : Colors.white,
                ),
                icon: const Icon(Icons.translate_rounded),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).maybePop(),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.45),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        if (widget.urls.length > 1)
          Positioned(
            left: 0,
            right: 0,
            bottom: 20,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  borderRadius: AppRadius.radiusPill,
                ),
                child: Text(
                  '${_index + 1} / ${widget.urls.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ),
          ),
      ],
    );

    final panel = ImageTranslationPanel(
      // 切换图片时重建面板：自动翻译当前页。
      key: ValueKey<String>('image-translation-$_index'),
      loadImage: () => services.api.fetchBytes(currentUrl),
      onClose: () => _setTranslationVisible(false),
    );

    final Widget content;
    if (!_translationVisible) {
      content = imageArea;
    } else if (landscape) {
      // 横屏：图片在左、译文在右，可同时浏览。
      content = Row(
        children: [
          Expanded(child: imageArea),
          SizedBox(width: math.min(420.0, size.width * 0.46), child: panel),
        ],
      );
    } else {
      // 竖屏：图片在上、译文在下，可同时浏览。
      content = Column(
        children: [
          Expanded(child: imageArea),
          SizedBox(height: math.min(520.0, size.height * 0.46), child: panel),
        ],
      );
    }

    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: SafeArea(child: content),
    );
  }
}
