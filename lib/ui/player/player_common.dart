import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../state/playback/playback_controller.dart';
import '../common/work_cover.dart';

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
            httpHeaders: context
                .read<AppServices>()
                .api
                .authHeadersFor(imageUrl),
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

/// 解析封面真实宽高比后再交给 [builder] 布局。
///
/// 先查 [WorkCover.cachedAspect] 的内存缓存；未命中则通过 [ImageStream]
/// 读取图片真实尺寸。加载失败时使用 [fallbackAspectRatio]（默认 4:3）。
/// 用于播放页大封面与迷你播放器/顶栏缩略图「按真实比例完整显示」。
class PlayerAspectCover extends StatefulWidget {
  const PlayerAspectCover({
    super.key,
    this.url,
    required this.builder,
    this.fallbackAspectRatio = 4 / 3,
  });

  final String? url;
  final Widget Function(BuildContext context, double aspectRatio) builder;
  final double fallbackAspectRatio;

  @override
  State<PlayerAspectCover> createState() => _PlayerAspectCoverState();
}

class _PlayerAspectCoverState extends State<PlayerAspectCover> {
  String? _url;
  double? _ratio;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(covariant PlayerAspectCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _update();
  }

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

  void _update() {
    final url = widget.url;
    if (url == _url) return;
    _detach();
    _url = url;
    _ratio = null;
    if (url == null || url.isEmpty) return;
    final cached = WorkCover.cachedAspect(url);
    if (cached > 0) {
      _ratio = cached.clamp(0.25, 4.0).toDouble();
      return;
    }
    _resolve(url);
  }

  void _resolve(String url) {
    try {
      final provider = CachedNetworkImageProvider(
        url,
        headers: context.read<AppServices>().api.authHeadersFor(url),
      );
      final stream = provider.resolve(const ImageConfiguration());
      final listener = ImageStreamListener((info, _) {
        if (!mounted || _url != url) return;
        final width = info.image.width;
        final height = info.image.height;
        if (width <= 0 || height <= 0) return;
        final ratio = (width / height).clamp(0.25, 4.0).toDouble();
        setState(() => _ratio = ratio);
        _detach();
      }, onError: (_, __) => _detach());
      _stream = stream;
      _listener = listener;
      stream.addListener(listener);
    } catch (_) {
      _detach();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ratio = (_ratio ?? widget.fallbackAspectRatio)
        .clamp(0.25, 4.0)
        .toDouble();
    return widget.builder(context, ratio);
  }
}

/// 按真实比例显示的封面缩略图（迷你播放器 / 歌词模式顶栏）。
///
/// 在 [size] 的正方形盒内按封面宽高比完整显示（contain），不裁切、不留
/// 固定方形白边。
class PlayerCoverThumb extends StatelessWidget {
  const PlayerCoverThumb({
    super.key,
    this.url,
    this.size = 44,
    this.borderRadius = 10,
  });

  final String? url;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final placeholder = Container(
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: size * 0.42,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
    final imageUrl = url;
    return SizedBox(
      width: size,
      height: size,
      child: PlayerAspectCover(
        url: imageUrl,
        builder: (context, ratio) => Center(
          child: AspectRatio(
            aspectRatio: ratio,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: imageUrl == null || imageUrl.isEmpty
                  ? placeholder
                  : CachedNetworkImage(
                      imageUrl: imageUrl,
                      httpHeaders: context
                          .read<AppServices>()
                          .api
                          .authHeadersFor(imageUrl),
                      fit: BoxFit.cover,
                      fadeInDuration: const Duration(milliseconds: 160),
                      placeholder: (_, __) => placeholder,
                      errorWidget: (_, __, ___) => placeholder,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 播放页 / 队列共用的歌词来源文案。
String lyricSourceLabel(LyricSource source) => switch (source) {
  LyricSource.subtitle => '内嵌字幕',
  LyricSource.asr => 'ASR 歌词',
  LyricSource.asrTranslated => 'ASR 译文',
  LyricSource.local => '本地歌词',
  LyricSource.none => '无歌词',
};

/// 左侧贴边、高度铺满的封面条（迷你播放器用）。
///
/// 按封面真实宽高比决定宽度（限制在 [minWidth]~[maxWidth]），图片使用
/// [BoxFit.cover] 裁切填满，不留白边。
class PlayerCoverStrip extends StatelessWidget {
  const PlayerCoverStrip({
    super.key,
    required this.height,
    this.url,
    this.minWidth = 44,
    this.maxWidth = 112,
    this.borderRadius = 0,
  });

  final String? url;
  final double height;
  final double minWidth;
  final double maxWidth;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imageUrl = url;
    final cachedRatio = imageUrl == null || imageUrl.isEmpty
        ? 0.0
        : WorkCover.cachedAspect(imageUrl);
    final ratio = cachedRatio > 0 ? cachedRatio.clamp(0.25, 4.0) : (4 / 3);
    final width = (height * ratio).clamp(minWidth, maxWidth).toDouble();
    final placeholder = Container(
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: height * 0.42,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: imageUrl == null || imageUrl.isEmpty
            ? placeholder
            : CachedNetworkImage(
                imageUrl: imageUrl,
                httpHeaders: context
                    .read<AppServices>()
                    .api
                    .authHeadersFor(imageUrl),
                fit: BoxFit.cover,
                fadeInDuration: const Duration(milliseconds: 160),
                placeholder: (_, __) => placeholder,
                errorWidget: (_, __, ___) => placeholder,
              ),
      ),
    );
  }
}
