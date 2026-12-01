import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/playback_track.dart';
import '../../state/playback/playback_controller.dart';
import 'player_common.dart';

/// 播放页背景：当前封面高斯模糊 + 暗色渐变。
///
/// 外层使用 [RepaintBoundary] 隔离 `sigma=42` 重模糊图层，避免进度条、
/// 歌词或手势动画期间每帧重新模糊背景。
class PlayerBackground extends StatelessWidget {
  const PlayerBackground({super.key, required this.track});

  final PlaybackTrack track;

  @override
  Widget build(BuildContext context) {
    final cover = trackCoverUrl(context, track);
    const placeholder = ColoredBox(color: Color(0xFF15151A));
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cover != null && cover.isNotEmpty)
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 42, sigmaY: 42),
              child: CachedNetworkImage(
                imageUrl: cover,
                httpHeaders: context.read<AppServices>().api.authHeadersFor(
                  cover,
                ),
                fit: BoxFit.cover,
                placeholder: (_, __) => placeholder,
                errorWidget: (_, __, ___) => placeholder,
              ),
            )
          else
            placeholder,
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.42),
                  Colors.black.withValues(alpha: 0.74),
                  Colors.black.withValues(alpha: 0.94),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 封面区（真实比例完整显示，无角标 / 无 CV 叠层）。
class PlayerCoverArea extends StatelessWidget {
  const PlayerCoverArea({super.key, required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final track = controller.current;
    final url = track == null ? null : trackCoverUrl(context, track);

    // 按封面真实宽高比在可用区域内最大化（Center + AspectRatio 不会产生白边）。
    return Semantics(
      image: true,
      label: '播放封面',
      child: PlayerAspectCover(
        key: const Key('player-cover'),
        url: url,
        builder: (context, ratio) => Center(
          child: AspectRatio(
            key: const Key('player-cover-box'),
            aspectRatio: ratio,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: AppRadius.radiusSm,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: AppRadius.radiusSm,
                child: _CoverImage(url: url),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 封面图片（使用外层 AspectRatio 的尺寸，BoxFit.cover 精确铺满）。
class _CoverImage extends StatelessWidget {
  const _CoverImage({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: Colors.white.withValues(alpha: 0.06),
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: 40,
        color: Colors.white.withValues(alpha: 0.2),
      ),
    );
    final imageUrl = url;
    if (imageUrl == null || imageUrl.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: imageUrl,
      httpHeaders: context.read<AppServices>().api.authHeadersFor(imageUrl),
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, __) => placeholder,
      errorWidget: (_, __, ___) => placeholder,
    );
  }
}
