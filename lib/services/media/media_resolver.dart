import 'dart:io';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../data/models/playback_track.dart';

/// 解析后的媒体来源。
class ResolvedMedia {
  const ResolvedMedia({
    required this.url,
    this.localPath,
    this.headers = const {},
    this.fromCache = false,
  });

  /// 网络地址（本地文件时为空字符串）。
  final String url;

  /// 本地文件路径（离线播放时存在）。
  final String? localPath;

  final Map<String, String> headers;

  /// 是否来自缓存/下载。
  final bool fromCache;

  bool get isLocal => localPath != null && localPath!.isNotEmpty;
}

/// 媒体来源解析器：优先本地下载 → 音频缓存 → 网络。
///
/// 由下载/缓存模块实现完整逻辑；播放器只依赖该接口。
class MediaResolver {
  MediaResolver(this.services);

  final AppServices services;

  /// 解析曲目的实际播放来源。
  Future<ResolvedMedia> resolve(
    PlaybackTrack track, {
    AudioQuality? quality,
    bool allowLocal = true,
    bool allowStreamCache = true,
  }) async {
    final preferLocal = allowLocal ? track.localPath : null;
    if (preferLocal != null && preferLocal.isNotEmpty) {
      try {
        if (await File(preferLocal).exists()) {
          return ResolvedMedia(url: '', localPath: preferLocal, fromCache: true);
        }
      } catch (_) {}
    }
    final effectiveQuality = quality ??
        (services.settings.preferLowQuality
            ? AudioQuality.compressed
            : AudioQuality.lossless);
    final raw = effectiveQuality == AudioQuality.compressed
        ? (track.lowQualityUrl ?? track.url)
        : track.url;
    final url = services.api.resolveMediaUrl(raw);
    return ResolvedMedia(
      url: url,
      headers: services.api.authHeaders,
    );
  }
}
