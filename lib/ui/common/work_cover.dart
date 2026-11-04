import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/work.dart';

/// 作品封面（自适应任意比例，完整显示、不裁切、小圆角）。
///
/// 通过 [ImageStream] 读取图片真实宽高比后按比例布局；加载失败/无网络时
/// 回退到 4:3。可选叠加 RJ 编号、发售日期与字幕徽章（参考常见 Kikoeru 客户端）。
///
/// 卡片、列表行、详情页大图都应使用该组件，避免封面被裁切。
class WorkCover extends StatefulWidget {
  const WorkCover({
    super.key,
    required this.work,
    this.size = CoverSize.main,
    this.borderRadius = 6,
    this.showRjBadge = true,
    this.showDateBadge = true,
    this.showSubtitleBadge = true,
    this.width,
    this.blurWhenNsFW = true,
    this.fallbackAspectRatio = 4 / 3,
  });

  final Work work;
  final CoverSize size;
  final double borderRadius;

  /// 左上角 RJ 编号徽章。
  final bool showRjBadge;

  /// 右下角发售日期徽章。
  final bool showDateBadge;

  /// 左下角「字幕」徽章。
  final bool showSubtitleBadge;

  /// 指定宽度（高度按图片比例自动计算）。
  final double? width;

  /// 是否遵循设置中的「模糊 NSFW 封面」。
  final bool blurWhenNsFW;

  final double fallbackAspectRatio;

  /// 已知图片比例缓存（URL -> 宽高比）。
  static final Map<String, double> _aspectCache = <String, double>{};

  static double cachedAspect(String url) => _aspectCache[url] ?? 0;

  /// 测试注入：预先写入某个封面 URL 的宽高比（跳过网络加载）。
  @visibleForTesting
  static void debugSetAspectRatio(String url, double ratio) {
    if (ratio > 0) _aspectCache[url] = ratio;
  }

  @visibleForTesting
  static void debugClearAspectCache() => _aspectCache.clear();

  @override
  State<WorkCover> createState() => _WorkCoverState();
}

class _WorkCoverState extends State<WorkCover> {
  String? _url;
  double? _ratio;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _detach() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  void _resolveAspect(String url, Map<String, String> headers) {
    _detach();
    final provider = CachedNetworkImageProvider(
      url,
      headers: headers,
      maxWidth: 512,
    );
    final stream = provider.resolve(const ImageConfiguration());
    final listener = ImageStreamListener((info, _) {
      if (!mounted) return;
      final width = info.image.width;
      final height = info.image.height;
      if (width <= 0 || height <= 0) return;
      final ratio = (width / height).clamp(0.35, 4.0).toDouble();
      WorkCover._aspectCache[url] = ratio;
      if (WorkCover._aspectCache.length > 800) {
        WorkCover._aspectCache.remove(WorkCover._aspectCache.keys.first);
      }
      if (!mounted || _url != url) return;
      setState(() => _ratio = ratio);
      _detach();
    }, onError: (_, __) => _detach());
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    final url = services.api.coverUrl(widget.work, size: widget.size);
    if (url != _url) {
      _detach();
      _url = url;
      _ratio = WorkCover._aspectCache[url];
      if (_ratio == null) _resolveAspect(url, services.api.authHeadersFor(url));
    }
    final theme = Theme.of(context);
    final blur =
        widget.blurWhenNsFW &&
        widget.work.nsfw &&
        services.settings.blurNsfwCovers;
    final ratio = _ratio ?? widget.fallbackAspectRatio;
    final radius = BorderRadius.circular(widget.borderRadius);

    Widget cover = ClipRRect(
      borderRadius: radius,
      child: AspectRatio(
        aspectRatio: ratio,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 按实际显示宽度解码，避免网格卡片把 main 原图整张读进内存。
            final dpr = MediaQuery.devicePixelRatioOf(context);
            final targetWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 360.0;
            final memWidth = (targetWidth * dpr).round().clamp(160, 1440);
            Widget image = CachedNetworkImage(
              imageUrl: url,
              httpHeaders: services.api.authHeadersFor(url),
              memCacheWidth: memWidth,
              fit: BoxFit.cover,
              fadeInDuration: const Duration(milliseconds: 160),
              placeholder: (_, __) => _CoverPlaceholder(
                color: theme.colorScheme.surfaceContainerHighest,
              ),
              errorWidget: (_, __, ___) => _CoverPlaceholder(
                color: theme.colorScheme.surfaceContainerHighest,
                icon: Icons.image_not_supported_outlined,
              ),
            );
            if (blur) {
              image = ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: image,
              );
            }
            // 徽章文字必须完整显示、绝不省略；这里把可用宽度限制在封面内，
            // 文字过长时换行而不是溢出/截断。
            final double available = constraints.maxWidth.isFinite
                ? constraints.maxWidth - 12
                : double.infinity;
            final double maxBadgeWidth = available < 0 ? 0 : available;
            Widget badge(Widget child) => ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxBadgeWidth),
              child: child,
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                image,
                if (blur)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: 0.12),
                    child: const Center(
                      child: Icon(
                        Icons.visibility_off_outlined,
                        color: Colors.white70,
                        size: 26,
                      ),
                    ),
                  ),
                if (widget.showRjBadge)
                  Positioned(
                    left: 6,
                    top: 6,
                    child: badge(_CoverBadge(text: widget.work.workNo)),
                  ),
                if (widget.showDateBadge &&
                    widget.work.release != null &&
                    widget.work.release!.isNotEmpty)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: badge(
                      _CoverBadge(
                        text: FormatUtils.date(widget.work.release),
                        color: Colors.black.withValues(alpha: 0.62),
                      ),
                    ),
                  ),
                if (widget.showSubtitleBadge && widget.work.hasSubtitle)
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: badge(
                      _CoverBadge(
                        text: '字幕',
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.92,
                        ),
                        textColor: theme.colorScheme.onPrimary,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );

    if (widget.width != null) {
      cover = SizedBox(width: widget.width, child: cover);
    }
    return Semantics(
      image: true,
      label: '${widget.work.title} 封面',
      child: cover,
    );
  }
}

class _CoverBadge extends StatelessWidget {
  const _CoverBadge({
    required this.text,
    this.color,
    this.textColor = Colors.white,
  });

  final String text;
  final Color? color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color ?? Colors.black.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        softWrap: true,
        maxLines: null,
        overflow: TextOverflow.visible,
        style: TextStyle(
          color: textColor,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.color, this.icon});

  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: color,
      child: Center(
        child: Icon(
          icon ?? Icons.headphones_rounded,
          color: Theme.of(
            context,
          ).colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
          size: 26,
        ),
      ),
    );
  }
}
