import 'dart:io';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../data/models/playback_track.dart';
import '../cache/cache_manager.dart';
import '../cache/media_cache.dart';
import '../download/download_manifest.dart';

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

  bool get isNetwork => !isLocal && url.isNotEmpty;

  bool get isEmpty => !isLocal && url.isEmpty;

  @override
  String toString() =>
      'ResolvedMedia(url: $url, localPath: $localPath, fromCache: $fromCache)';
}

/// 媒体来源解析器：优先本地下载 → 音频流缓存 → 网络。
///
/// 播放器只依赖 [resolve]；下载/缓存模块负责维护本地清单与缓存文件。
/// 本地下载的解析优先级最高，因此断网时仍可播放已下载曲目。
class MediaResolver {
  MediaResolver(this.services);

  final AppServices services;

  MediaCache? _mediaCache;
  MediaCache get _cache => _mediaCache ??= MediaCache(services);

  DownloadManifestStore get _manifests => DownloadManifestStore.instance;

  /// 解析曲目的实际播放来源。
  ///
  /// [allowLocal] 为 false 时忽略本地下载；[allowStreamCache] 为 false 时
  /// 忽略 audioCache 中的流缓存。没有可用来源时返回 `ResolvedMedia(url: '')`，
  /// 由播放器提示“无可用播放源”。
  Future<ResolvedMedia> resolve(
    PlaybackTrack track, {
    AudioQuality? quality,
    bool allowLocal = true,
    bool allowStreamCache = true,
  }) async {
    final networkUrl = networkUrlFor(track, quality: quality);

    // 1) 队列里显式携带的本地路径（离线队列持久化 / 详情页手动指定）。
    if (allowLocal) {
      final explicit = track.localPath;
      if (explicit != null && explicit.isNotEmpty) {
        try {
          if (await File(explicit).exists()) {
            return ResolvedMedia(url: '', localPath: explicit, fromCache: true);
          }
        } catch (_) {}
      }

      // 2) 下载清单（AppPaths.downloads/<workId>/manifest.json）。
      final downloaded = await _localFromDownloads(track);
      if (downloaded != null) {
        return ResolvedMedia(url: '', localPath: downloaded, fromCache: true);
      }
    }

    // 3) 音频流缓存（audioCache 目录，播放模块或 prefetch 写入）。
    if (allowStreamCache &&
        services.settings.enableStreamCache &&
        networkUrl.isNotEmpty) {
      final cached = await _cache.lookup(networkUrl);
      if (cached != null) {
        return ResolvedMedia(
          url: networkUrl,
          localPath: cached.path,
          headers: services.api.authHeadersFor(networkUrl),
          fromCache: true,
        );
      }
    }

    // 4) 网络流。
    return ResolvedMedia(
      url: networkUrl,
      headers: networkUrl.isEmpty
          ? const {}
          : services.api.authHeadersFor(networkUrl),
    );
  }

  /// 仅解析本地文件（不触发网络），用于 UI 标记“已下载/可离线”。
  Future<String?> localPathFor(PlaybackTrack track) async {
    final explicit = track.localPath;
    if (explicit != null && explicit.isNotEmpty) {
      try {
        if (await File(explicit).exists()) return explicit;
      } catch (_) {}
    }
    return _localFromDownloads(track);
  }

  /// 把网络曲目预先缓存到 audioCache（“边听边缓存”）。
  ///
  /// 失败静默；调用方无需 await。播放模块可自行决定是否调用
  /// （不调用也能正常播放）。
  Future<void> prefetch(PlaybackTrack track, {AudioQuality? quality}) async {
    if (!services.settings.enableStreamCache) return;
    final url = networkUrlFor(track, quality: quality);
    if (url.isEmpty) return;
    try {
      if (await _cache.lookup(url) != null) return;
      await _cache.storeFromUrl(url);
      await CacheManager(services).trimAudioCache();
    } catch (_) {
      // 缓存失败不影响播放
    }
  }

  /// 清空音频流缓存（`AppPaths.audioCache` 目录）。
  ///
  /// [protectedPaths] 内的文件不会被删除（例如正在播放的本地文件）。
  Future<void> clearStreamCache({Set<String> protectedPaths = const {}}) async {
    await CacheManager(
      services,
    ).clearAudioCache(protectedPaths: protectedPaths);
  }

  /// 根据音质偏好得到最终网络地址（已补全为绝对地址）。
  String networkUrlFor(PlaybackTrack track, {AudioQuality? quality}) {
    final effectiveQuality =
        quality ??
        (services.settings.preferLowQuality
            ? AudioQuality.compressed
            : AudioQuality.lossless);
    String? raw;
    if (effectiveQuality == AudioQuality.compressed) {
      raw = _nonEmpty(track.lowQualityUrl) ?? _nonEmpty(track.url);
    } else {
      raw = _nonEmpty(track.url) ?? _nonEmpty(track.lowQualityUrl);
    }
    if (raw == null || raw.isEmpty) {
      // 兜底：使用 hash（workId/fileId）拼媒体端点。
      final key = track.trackKey;
      if (key.contains('/')) {
        return services.api.resolveMediaUrl(
          '${services.api.origin}/api/media/stream/$key',
        );
      }
      return '';
    }
    return services.api.resolveMediaUrl(raw);
  }

  Future<String?> _localFromDownloads(PlaybackTrack track) async {
    try {
      final file = await _manifests.localFile(track.workId, track.trackKey);
      if (file == null) return null;
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static String? _nonEmpty(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
