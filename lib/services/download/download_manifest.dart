import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/storage/local_store.dart';
import '../../data/models/download.dart';

/// 下载清单存储：负责 `AppPaths.downloads/<workId>/manifest.json` 的读写
/// 与内存缓存。
///
/// manifest 是“离线可播放”的事实来源：
/// - 下载引擎每完成一首曲目就更新并写入；
/// - [MediaResolver] 通过 [localFile] 快速解析本地文件；
/// - `DownloadsState` 启动时通过 [scan] 恢复“已完成作品”列表。
///
/// 采用单例，避免下载模块与媒体解析模块各自持有一份过期缓存。
class DownloadManifestStore {
  DownloadManifestStore._();

  static final DownloadManifestStore instance = DownloadManifestStore._();

  static const String manifestFileName = 'manifest.json';

  final Map<int, DownloadedWork> _memory = <int, DownloadedWork>{};

  /// 按 workId 串行化“读-改-写”，避免多任务并发完成时互相覆盖清单。
  final Map<int, Future<void>> _queues = <int, Future<void>>{};

  /// 在作品级互斥锁内执行操作；同一作品的写入严格串行。
  Future<T> _serialized<T>(int workId, Future<T> Function() action) {
    final previous = _queues[workId] ?? Future<void>.value();
    final gate = Completer<void>();
    _queues[workId] = gate.future;
    return () async {
      try {
        await previous;
      } catch (_) {}
      try {
        return await action();
      } finally {
        gate.complete();
        if (identical(_queues[workId], gate.future)) {
          _queues.remove(workId);
        }
      }
    }();
  }

  /// 在 [AppPaths] 未初始化（例如单元测试环境）时返回 null。
  static Directory? tryDownloadsRoot() {
    try {
      return AppPaths.downloads;
    } catch (_) {
      return null;
    }
  }

  /// 作品下载目录（必要时创建）。
  Future<Directory> workDir(int workId) async {
    final root = tryDownloadsRoot();
    if (root == null) {
      throw StateError('本地目录尚未初始化');
    }
    final dir = Directory('${root.path}${Platform.pathSeparator}$workId');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// manifest 文件路径。
  Future<File> manifestFile(int workId) async {
    final dir = await workDir(workId);
    return File('${dir.path}${Platform.pathSeparator}$manifestFileName');
  }

  /// 取内存缓存（不做磁盘校验）。
  DownloadedWork? cached(int workId) => _memory[workId];

  /// 读取作品清单。
  ///
  /// 读取时会校验曲目文件是否存在，丢失的文件会被剔除并重算总大小。
  /// 注意：读取不会创建目录（避免解析未下载作品时留下空目录）。
  Future<DownloadedWork?> read(int workId, {bool refresh = false}) async {
    if (!refresh) {
      final hit = _memory[workId];
      if (hit != null) return hit;
    }
    File? file;
    var recovered = false;
    try {
      final root = tryDownloadsRoot();
      if (root == null) return null;
      final base =
          '${root.path}${Platform.pathSeparator}$workId'
          '${Platform.pathSeparator}$manifestFileName';
      file = File(base);
      if (!await file.exists()) {
        // 崩溃恢复：先看备份，再看未完成重命名的临时文件。
        final backup = File('$base.bak');
        final tmp = File('$base.tmp');
        if (await backup.exists()) {
          file = backup;
          recovered = true;
        } else if (await tmp.exists()) {
          file = tmp;
          recovered = true;
        } else {
          _memory.remove(workId);
          return null;
        }
      }
    } catch (_) {
      return null;
    }
    DownloadedWork? work;
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      work = DownloadedWork.fromJson(Map<String, dynamic>.from(decoded));
    } catch (error) {
      debugPrint('[manifest] 解析失败 work=$workId: $error');
      return null;
    }
    final validated = await _validate(work);
    _memory[workId] = validated;
    if (recovered) {
      // 把恢复出来的内容写回正式文件，避免每次启动都走恢复分支。
      await write(validated);
    }
    return validated;
  }

  /// 校验清单：剔除不存在的音频文件，修正字幕路径与总大小。
  Future<DownloadedWork> _validate(DownloadedWork work) async {
    final tracks = <DownloadedTrack>[];
    var total = 0;
    for (final track in work.tracks) {
      if (track.localPath.isEmpty) {
        tracks.add(track);
        total += track.sizeBytes;
        continue;
      }
      var exists = false;
      var size = track.sizeBytes;
      try {
        final file = File(track.localPath);
        exists = await file.exists();
        if (exists) {
          final actual = await file.length();
          if (size > 0 && actual != size) {
            // 文件被截断/替换：不纳入“已下载”，避免离线播放损坏文件。
            debugPrint(
              '[manifest] 跳过大小不一致的文件 ${track.localPath} '
              '($actual != $size)',
            );
            continue;
          }
          size = actual;
        }
      } catch (_) {
        exists = false;
      }
      if (!exists) continue;
      var subtitlePath = track.subtitlePath;
      if (subtitlePath != null && subtitlePath.isNotEmpty) {
        try {
          if (!await File(subtitlePath).exists()) subtitlePath = null;
        } catch (_) {
          subtitlePath = null;
        }
      }
      tracks.add(
        DownloadedTrack(
          key: track.key,
          title: track.title,
          localPath: track.localPath,
          sizeBytes: size,
          durationSeconds: track.durationSeconds,
          subtitlePath: subtitlePath,
          subtitleUrl: track.subtitleUrl,
          index: track.index,
          groupPath: track.groupPath,
        ),
      );
      total += size;
    }
    return DownloadedWork(
      work: work.work,
      tracks: tracks,
      downloadedAt: work.downloadedAt,
      totalBytes: total,
      pendingTrackKeys: work.pendingTrackKeys,
    );
  }

  /// 写入清单（临时文件 + 备份替换，崩溃后可恢复）。
  Future<void> write(DownloadedWork work) async {
    _memory[work.work.id] = work;
    try {
      final file = await manifestFile(work.work.id);
      final tmp = File('${file.path}.tmp');
      final backup = File('${file.path}.bak');
      await tmp.writeAsString(jsonEncode(work.toJson()), flush: true);
      try {
        if (await backup.exists()) await backup.delete();
        if (await file.exists()) await file.rename(backup.path);
      } catch (error) {
        debugPrint('[manifest] 备份旧清单失败: $error');
      }
      try {
        await tmp.rename(file.path);
        try {
          if (await backup.exists()) await backup.delete();
        } catch (_) {}
      } catch (error) {
        // 替换失败时回滚备份，避免清单整体丢失。
        try {
          if (await backup.exists()) await backup.rename(file.path);
        } catch (_) {}
        rethrow;
      }
    } catch (error) {
      // 磁盘不可写时静默降级（内存缓存仍可用）。
      debugPrint('[manifest] 写入失败 work=${work.work.id}: $error');
    }
  }

  /// 串行化的“读-改-写”：并发完成同一作品的多个曲目时不会互相覆盖。
  Future<DownloadedWork> update(
    int workId,
    Future<DownloadedWork> Function(DownloadedWork? current) mutate,
  ) {
    return _serialized(workId, () async {
      final current = await read(workId, refresh: true);
      final next = await mutate(current);
      await write(next);
      return next;
    });
  }

  /// 串行化的“读-改-写”，mutate 返回 null 表示删除该作品清单。
  Future<DownloadedWork?> updateOrDelete(
    int workId,
    Future<DownloadedWork?> Function(DownloadedWork? current) mutate,
  ) {
    return _serialized(workId, () async {
      final current = await read(workId, refresh: true);
      final next = await mutate(current);
      if (next == null) {
        await _deleteWorkFiles(workId);
        return null;
      }
      await write(next);
      return next;
    });
  }

  /// 删除作品下载目录与缓存（不处理队列，调用方负责串行化）。
  Future<void> _deleteWorkFiles(int workId) async {
    _memory.remove(workId);
    final root = tryDownloadsRoot();
    if (root == null) return;
    try {
      final dir = Directory('${root.path}${Platform.pathSeparator}$workId');
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (error) {
      debugPrint('[manifest] 删除目录失败 work=$workId: $error');
    }
  }

  /// 删除作品下载目录与缓存。
  Future<void> deleteWork(int workId) async {
    await _serialized(workId, () => _deleteWorkFiles(workId));
    _queues.remove(workId);
  }

  /// 扫描全部作品清单（启动恢复用），按下载时间倒序。
  Future<List<DownloadedWork>> scan() async {
    final result = <DownloadedWork>[];
    final root = tryDownloadsRoot();
    if (root == null) return result;
    try {
      await for (final entity in root.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final id = int.tryParse(entity.path.split(Platform.pathSeparator).last);
        if (id == null || id <= 0) continue;
        final work = await read(id, refresh: true);
        if (work != null) result.add(work);
      }
    } catch (_) {}
    final ids = result.map((e) => e.work.id).toSet();
    _memory.removeWhere((id, _) => !ids.contains(id));
    result.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return result;
  }

  /// 查找曲目对应的本地音频文件（校验文件存在）。
  Future<File?> localFile(int workId, String trackKey) async {
    final track = await findTrack(workId, trackKey);
    if (track == null || track.localPath.isEmpty) return null;
    return File(track.localPath);
  }

  /// 查找清单中的曲目条目。
  Future<DownloadedTrack?> findTrack(int workId, String trackKey) async {
    final work = await read(workId);
    if (work == null) return null;
    for (final track in work.tracks) {
      if (track.key != trackKey) continue;
      if (track.localPath.isEmpty) return track;
      try {
        if (await File(track.localPath).exists()) return track;
      } catch (_) {}
    }
    return null;
  }

  /// 清空内存缓存。
  void invalidate([int? workId]) {
    if (workId == null) {
      _memory.clear();
    } else {
      _memory.remove(workId);
    }
  }
}
