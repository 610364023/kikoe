import 'dart:io';

import '../../app_services.dart';
import '../../core/storage/local_store.dart';

/// 本地存储占用统计。
class StorageStats {
  const StorageStats({
    required this.downloadsBytes,
    required this.audioCacheBytes,
    required this.lyricsBytes,
  });

  static const StorageStats empty = StorageStats(
    downloadsBytes: 0,
    audioCacheBytes: 0,
    lyricsBytes: 0,
  );

  /// 已下载音频/字幕/清单占用。
  final int downloadsBytes;

  /// 流媒体缓存占用（audioCache 目录）。
  final int audioCacheBytes;

  /// 歌词 / 字幕缓存占用。
  final int lyricsBytes;

  int get totalBytes => downloadsBytes + audioCacheBytes + lyricsBytes;
}

/// 缓存清理与统计：音频缓存、歌词缓存、下载目录的安全清理。
///
/// 清理时通过 [protectedPaths] 保护“正在播放 / 正在下载”的文件：
/// 传入文件或目录路径，其本身及子孙都不会被删除。
class CacheManager {
  CacheManager(this.services);

  final AppServices services;

  // ---------------------------------------------------------------------------
  // 统计
  // ---------------------------------------------------------------------------

  Future<int> downloadsSize() async {
    try {
      return await AppPaths.directorySize(AppPaths.downloads);
    } catch (_) {
      return 0;
    }
  }

  Future<int> audioCacheSize() async {
    try {
      return await AppPaths.directorySize(AppPaths.audioCache);
    } catch (_) {
      return 0;
    }
  }

  Future<int> lyricsSize() async {
    try {
      return await services.lyricCache.sizeBytes();
    } catch (_) {
      return 0;
    }
  }

  Future<StorageStats> stats() async {
    return StorageStats(
      downloadsBytes: await downloadsSize(),
      audioCacheBytes: await audioCacheSize(),
      lyricsBytes: await lyricsSize(),
    );
  }

  // ---------------------------------------------------------------------------
  // 清理
  // ---------------------------------------------------------------------------

  /// 清空音频流缓存（audioCache 目录）。
  Future<void> clearAudioCache({Set<String> protectedPaths = const {}}) async {
    final dir = _audioCacheDir();
    if (dir == null) return;
    await _deleteContents(dir, protectedPaths);
  }

  /// 清空歌词 / 字幕缓存（含 ASR 生成的 LRC）。
  Future<void> clearLyrics() async {
    try {
      await services.lyricCache.clear();
    } catch (_) {}
  }

  /// 把音频缓存裁剪到 [limitMb] 以内（按最后访问/修改时间最旧的优先删除）。
  Future<void> trimAudioCache({
    int? limitMb,
    Set<String> protectedPaths = const {},
  }) async {
    final dir = _audioCacheDir();
    if (dir == null) return;
    final limit = limitMb ?? services.settings.audioCacheLimitMb;
    if (limit <= 0) return;
    final limitBytes = limit * 1024 * 1024;
    final files = <File>[];
    var total = 0;
    try {
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        try {
          final size = await entity.length();
          total += size;
          files.add(entity);
        } catch (_) {}
      }
    } catch (_) {
      return;
    }
    if (total <= limitBytes) return;
    files.sort((a, b) {
      final am = _modified(a);
      final bm = _modified(b);
      return am.compareTo(bm);
    });
    for (final file in files) {
      if (total <= limitBytes) break;
      if (isProtectedPath(file.path, protectedPaths)) continue;
      try {
        final size = await file.length();
        await file.delete();
        total -= size;
      } catch (_) {}
    }
  }

  /// 清空下载目录内容（调用方负责判定哪些作品可以删除）。
  Future<void> clearDownloadsDirectory({
    Set<String> protectedPaths = const {},
  }) async {
    final dir = _downloadsDir();
    if (dir == null) return;
    await _deleteContents(dir, protectedPaths);
  }

  // ---------------------------------------------------------------------------
  // 工具
  // ---------------------------------------------------------------------------

  Directory? _audioCacheDir() {
    try {
      return AppPaths.audioCache;
    } catch (_) {
      return null;
    }
  }

  Directory? _downloadsDir() {
    try {
      return AppPaths.downloads;
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteContents(
    Directory dir,
    Set<String> protectedPaths,
  ) async {
    if (!await dir.exists()) return;
    try {
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (isProtectedPath(entity.path, protectedPaths)) continue;
        try {
          await entity.delete();
        } catch (_) {}
      }
    } catch (_) {}
    // 清理空目录
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        if (isProtectedPath(entity.path, protectedPaths)) continue;
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  static int _modified(File file) {
    try {
      return file.lastModifiedSync().millisecondsSinceEpoch;
    } catch (_) {
      return 0;
    }
  }

  /// 判断 [path] 是否命中受保护路径（相等或处于其子目录中）。
  static bool isProtectedPath(String path, Set<String> protectedPaths) {
    if (protectedPaths.isEmpty) return false;
    final target = _normalize(path);
    for (final entry in protectedPaths) {
      if (entry.isEmpty) continue;
      final protectedPath = _normalize(entry);
      if (protectedPath.isEmpty) continue;
      if (target == protectedPath) return true;
      if (target.startsWith('$protectedPath${Platform.pathSeparator}')) {
        return true;
      }
      // 传入的是父目录，则其子孙也受保护
      if (protectedPath.startsWith('$target${Platform.pathSeparator}')) {
        return true;
      }
    }
    return false;
  }

  static String _normalize(String path) {
    var value = path.replaceAll('\\', Platform.pathSeparator);
    value = value.replaceAll('/', Platform.pathSeparator);
    while (value.length > 1 && value.endsWith(Platform.pathSeparator)) {
      value = value.substring(0, value.length - 1);
    }
    return Platform.isWindows ? value.toLowerCase() : value;
  }
}
