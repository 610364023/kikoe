import 'dart:io';

import '../../core/storage/local_store.dart';
import '../../core/utils/subtitle_parser.dart';

/// 歌词 / 字幕本地缓存：按作品 + 曲目 key 存放 LRC（ASR 结果单独后缀）。
class LyricCache {
  static const String _asrSuffix = '.asr.lrc';

  /// 生成安全的文件名。
  static String fileNameFor(int workId, String trackKey, {bool asr = false}) {
    final sanitized = trackKey.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    return '$workId-$sanitized${asr ? _asrSuffix : '.lrc'}';
  }

  Future<File> fileFor(
    int workId,
    String trackKey, {
    bool asr = false,
  }) async {
    final dir = await _workDir(workId);
    return File('${dir.path}${Platform.pathSeparator}${fileNameFor(workId, trackKey, asr: asr)}');
  }

  Future<Directory> _workDir(int workId) async {
    final dir = Directory('${AppPaths.lyrics.path}${Platform.pathSeparator}$workId');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 读取缓存：优先普通字幕，其次 ASR 生成。
  Future<SubtitleDocument?> read(int workId, String trackKey) async {
    for (final asr in [false, true]) {
      final doc = await _readFile(workId, trackKey, asr: asr);
      if (doc != null && doc.cues.isNotEmpty) return doc;
    }
    return null;
  }

  Future<SubtitleDocument?> readAsr(int workId, String trackKey) =>
      _readFile(workId, trackKey, asr: true);

  Future<SubtitleDocument?> _readFile(
    int workId,
    String trackKey, {
    required bool asr,
  }) async {
    try {
      final file = await fileFor(workId, trackKey, asr: asr);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final doc = SubtitleDocument.parse(
        raw,
        sourceLabel: asr ? 'ASR 生成' : '本地缓存',
      );
      if (doc.cues.isEmpty) return null;
      return doc;
    } catch (_) {
      return null;
    }
  }

  /// 写入缓存（统一转换为 LRC 文本，保持时间轴）。
  Future<void> write(
    int workId,
    String trackKey,
    SubtitleDocument document, {
    bool asr = false,
  }) async {
    try {
      final file = await fileFor(workId, trackKey, asr: asr);
      final content = document.isSynced
          ? document.toLrc(title: document.title)
          : document.cues.map((c) => c.text).join('\n');
      await file.writeAsString(content, flush: true);
    } catch (_) {}
  }

  Future<void> writeRaw(
    int workId,
    String trackKey,
    String content, {
    bool asr = false,
  }) async {
    try {
      final file = await fileFor(workId, trackKey, asr: asr);
      await file.writeAsString(content, flush: true);
    } catch (_) {}
  }

  Future<bool> exists(int workId, String trackKey, {bool? asr}) async {
    if (asr == null) {
      final normal = await fileFor(workId, trackKey);
      if (await normal.exists()) return true;
      final generated = await fileFor(workId, trackKey, asr: true);
      return generated.exists();
    }
    final file = await fileFor(workId, trackKey, asr: asr);
    return file.exists();
  }

  Future<void> delete(int workId, String trackKey) async {
    try {
      final normal = await fileFor(workId, trackKey);
      final generated = await fileFor(workId, trackKey, asr: true);
      if (await normal.exists()) await normal.delete();
      if (await generated.exists()) await generated.delete();
    } catch (_) {}
  }

  Future<void> deleteWork(int workId) async {
    try {
      final dir = Directory('${AppPaths.lyrics.path}${Platform.pathSeparator}$workId');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  Future<int> sizeBytes() => AppPaths.directorySize(AppPaths.lyrics);

  Future<void> clear() async {
    await AppPaths.clearDirectory(AppPaths.lyrics);
  }
}

