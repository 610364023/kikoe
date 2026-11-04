import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../data/models/work.dart';

/// 紧凑尺寸的封面缩略图（歌单拼贴等场景），尊重隐私模糊设置。
class WorkCoverThumb extends StatelessWidget {
  const WorkCoverThumb({
    super.key,
    required this.work,
    this.width,
    this.height,
    this.borderRadius = 0,
  });

  final Work work;
  final double? width;
  final double? height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    final theme = Theme.of(context);
    final blur = work.nsfw && services.settings.blurNsfwCovers;
    final placeholderColor = theme.colorScheme.surfaceContainerHighest;

    final coverUrl = services.api.coverUrl(work);
    Widget image = CachedNetworkImage(
      imageUrl: coverUrl,
      httpHeaders: services.api.authHeadersFor(coverUrl),
      fit: BoxFit.cover,
      width: width,
      height: height,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (_, __) => ColoredBox(color: placeholderColor),
      errorWidget: (_, __, ___) => ColoredBox(
        color: placeholderColor,
        child: Icon(
          Icons.headphones_rounded,
          size: 14,
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
        ),
      ),
    );

    if (blur) {
      image = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: image,
      );
    }

    Widget content = image;
    if (width == null && height == null) {
      content = SizedBox.expand(child: image);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: content,
    );
  }
}
