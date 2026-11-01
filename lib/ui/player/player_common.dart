import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../state/playback/playback_controller.dart';

/// 取曲目的封面 URL（优先接口返回的完整封面地址，否则按作品 id 拼）。
String? trackCoverUrl(
  BuildContext context,
  PlaybackTrack track, {
  CoverSize size = CoverSize.main,
}) {
  final services = context.read<AppServices>();
  final raw = track.coverUrl;
  if (raw != null && raw.isNotEmpty) {
    final resolved = services.api.resolveMediaUrl(raw);
    if (resolved.isNotEmpty) return resolved;
  }
  final work = workForTrack(track);
  final url = services.api.coverUrl(work, size: size);
  if (url.isEmpty) return null;
  final resolved = services.api.resolveMediaUrl(url);
  return resolved.isEmpty ? null : resolved;
}

/// 由播放队列条目还原 [Work]（优先使用播放控制器缓存的完整作品信息）。
Work workForTrack(PlaybackTrack track, [Work? cached]) =>
    cached ??
    Work(
      id: track.workId,
      title: track.workTitle,
      sourceId: track.workNo.isEmpty ? null : track.workNo,
    );

/// 由播放队列条目合成 [PlayableTrack]（供 ASR 生成等旧接口使用）。
PlayableTrack playableTrackFor(Work work, PlaybackTrack track) {
  final subtitleUrl = track.subtitleUrl;
  return PlayableTrack(
    work: work,
    audio: TrackNode(
      type: 'audio',
      hash: track.trackKey,
      title: track.trackTitle,
      workId: track.workId,
      workNo: track.workNo,
      workTitle: track.workTitle,
      mediaStreamUrl: track.url,
      streamLowQualityUrl: track.lowQualityUrl,
      durationSeconds: track.duration > Duration.zero
          ? track.duration.inMilliseconds / 1000
          : null,
    ),
    subtitle: (subtitleUrl == null || subtitleUrl.isEmpty)
        ? null
        : TrackNode(
            type: 'text',
            hash: '${track.trackKey}/subtitle',
            title: '${track.trackTitle}.vtt',
            workId: track.workId,
            workNo: track.workNo,
            workTitle: track.workTitle,
            mediaStreamUrl: subtitleUrl,
          ),
    groupPath: track.groupPath.isEmpty
        ? const <String>[]
        : track.groupPath.split(' / '),
    index: track.index,
  );
}

/// 统一的播放页封面：圆角 + 占位 + 模糊隐私处理。
class PlayerCoverImage extends StatelessWidget {
  const PlayerCoverImage({
    super.key,
    this.url,
    this.width,
    this.height,
    this.borderRadius = 20,
    this.iconSize = 40,
    this.fit = BoxFit.cover,
  });

  final String? url;
  final double? width;
  final double? height;
  final double borderRadius;
  final double iconSize;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final placeholder = Container(
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: iconSize,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );

    final imageUrl = url;
    final image = imageUrl == null || imageUrl.isEmpty
        ? placeholder
        : CachedNetworkImage(
            imageUrl: imageUrl,
            fit: fit,
            width: width,
            height: height,
            fadeInDuration: const Duration(milliseconds: 200),
            placeholder: (_, __) => placeholder,
            errorWidget: (_, __, ___) => placeholder,
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(width: width, height: height, child: image),
    );
  }
}

/// 播放页通用的「工具按钮」（图标 + 文案）。
class PlayerToolButton extends StatelessWidget {
  const PlayerToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseColor = color ?? Colors.white;
    final effective = active ? baseColor : baseColor.withValues(alpha: 0.62);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: effective),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: effective,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 播放页 / 队列共用的歌词来源文案。
String lyricSourceLabel(LyricSource source) => switch (source) {
  LyricSource.subtitle => '内嵌字幕',
  LyricSource.asr => 'ASR 歌词',
  LyricSource.local => '本地歌词',
  LyricSource.none => '无歌词',
};
