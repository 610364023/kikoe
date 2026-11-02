import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../data/models/work.dart';

/// 作品封面：统一占位、模糊隐私模式、缓存与错误处理。
///
/// 作品封面原始比例为 4:3（ASMR One 提供的 main/sam 尺寸），
/// 展示时请配合 `AspectRatio(aspectRatio: 4 / 3)` 使用以保持比例。
class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.work,
    this.width,
    this.height,
    this.borderRadius = 12,
    this.fit = BoxFit.cover,
    this.showNsfwBadge = false,
    this.forceNoBlur = false,
    this.size = CoverSize.thumbnail,
  });

  final Work work;
  final double? width;
  final double? height;
  final double borderRadius;
  final BoxFit fit;
  final bool showNsfwBadge;
  final bool forceNoBlur;
  final CoverSize size;

  /// 作品封面比例（宽 : 高）。
  static const double aspectRatio = 4 / 3;

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    final blur = !forceNoBlur && work.nsfw && services.settings.blurNsfwCovers;
    final url = services.api.coverUrl(work, size: size);
    final theme = Theme.of(context);
    final placeholderColor = theme.colorScheme.surfaceContainerHighest;

    Widget image = CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      width: width,
      height: height,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, __) => _Placeholder(color: placeholderColor),
      errorWidget: (_, __, ___) => _Placeholder(
        color: placeholderColor,
        icon: Icons.image_not_supported_outlined,
      ),
    );

    if (blur) {
      image = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: image,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          image,
          if (blur)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.12),
                child: const Center(
                  child: Icon(
                    Icons.visibility_off_outlined,
                    color: Colors.white70,
                    size: 28,
                  ),
                ),
              ),
            ),
          if (showNsfwBadge && work.nsfw)
            Positioned(
              left: 6,
              top: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'R18',
                  softWrap: true,
                  maxLines: null,
                  overflow: TextOverflow.visible,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          if (work.hasSubtitle)
            Positioned(
              right: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '字幕',
                  softWrap: true,
                  maxLines: null,
                  overflow: TextOverflow.visible,
                  style: TextStyle(
                    color: theme.colorScheme.onPrimary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.color, this.icon});

  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      alignment: Alignment.center,
      child: icon == null
          ? Icon(
              Icons.headphones_rounded,
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
              size: 28,
            )
          : Icon(
              icon,
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
              size: 24,
            ),
    );
  }
}
