import 'dart:io';

import '../../core/utils/format_utils.dart';

/// 磁盘剩余空间探测（跨平台尽力而为）。
///
/// 下载开始前用它做一次预检，空间不足时给出明确的中文错误而不是静默失败。
/// 无法探测的平台（例如 iOS 沙箱不允许启动外部进程）返回 null，调用方跳过检查，
/// 仍会在写入时通过 ENOSPC 错误兜底。
class DiskSpaceProbe {
  DiskSpaceProbe._();

  /// 测试注入：自定义剩余空间查询；返回 null 表示跳过检查。
  static Future<int?> Function(String path)? override;

  static const Duration _cacheTtl = Duration(seconds: 10);
  static final Map<String, int> _cacheBytes = <String, int>{};
  static final Map<String, DateTime> _cacheAt = <String, DateTime>{};

  /// 查询 [path] 所在磁盘的可用字节数；无法确定时返回 null。
  static Future<int?> freeBytes(String path) async {
    final custom = override;
    if (custom != null) {
      try {
        return await custom(path);
      } catch (_) {
        return null;
      }
    }
    final key = _cacheKey(path);
    final cachedAt = _cacheAt[key];
    if (cachedAt != null && DateTime.now().difference(cachedAt) < _cacheTtl) {
      return _cacheBytes[key];
    }
    int? value;
    try {
      value = await _probe(key);
    } catch (_) {
      value = null;
    }
    if (value != null) {
      _cacheBytes[key] = value;
      _cacheAt[key] = DateTime.now();
    }
    return value;
  }

  /// 空间不足时返回可展示的错误文案；空间充足或无法确定时返回 null。
  static String? insufficientMessage({
    required int requiredBytes,
    int? freeBytes,
  }) {
    if (freeBytes == null || requiredBytes <= 0) return null;
    if (freeBytes >= requiredBytes) return null;
    return '磁盘空间不足：本次下载还需要 ${FormatUtils.bytes(requiredBytes)}，'
        '当前可用 ${FormatUtils.bytes(freeBytes)}。请清理空间后重试。';
  }

  /// 清空探测缓存（测试或切换下载目录后调用）。
  static void clearCache() {
    _cacheBytes.clear();
    _cacheAt.clear();
  }

  static String _cacheKey(String path) {
    if (Platform.isWindows) {
      final match = RegExp(r'^([A-Za-z]):').firstMatch(path);
      if (match != null) return '${match.group(1)!.toUpperCase()}:\\';
    }
    return path;
  }

  static Future<int?> _probe(String path) async {
    if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS) {
      return _probePosix(path);
    }
    if (Platform.isWindows) {
      return _probeWindows(path);
    }
    // iOS / 其他平台：沙箱内无法可靠执行 df，跳过预检。
    return null;
  }

  /// POSIX `df -kP`：最后一列之前第 4 列是可用 1K 块数。
  static Future<int?> _probePosix(String path) async {
    final result = await Process.run('df', <String>[
      '-kP',
      path,
    ]).timeout(const Duration(seconds: 3));
    if (result.exitCode != 0) return null;
    final lines = result.stdout.toString().trim().split('\n');
    if (lines.length < 2) return null;
    final parts = lines.last.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) return null;
    final availableKb = int.tryParse(parts[3]);
    if (availableKb == null || availableKb < 0) return null;
    return availableKb * 1024;
  }

  /// Windows：用 PowerShell 读取对应盘符的 Free 字节数。
  static Future<int?> _probeWindows(String path) async {
    final match = RegExp(r'^([A-Za-z]):').firstMatch(path);
    if (match == null) return null;
    final drive = match.group(1)!.toUpperCase();
    final result = await Process.run('powershell', <String>[
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "(Get-PSDrive -Name '$drive').Free",
    ]).timeout(const Duration(seconds: 4));
    if (result.exitCode != 0) return null;
    final value = int.tryParse(result.stdout.toString().trim());
    if (value == null || value <= 0) return null;
    return value;
  }
}

/// 是否是磁盘空间不足导致的文件系统错误。
bool isNoSpaceError(Object error) {
  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    // 28 = ENOSPC (Linux/Android/macOS)；112 = ERROR_DISK_FULL (Windows)
    if (code == 28 || code == 112) return true;
    final message = '${error.message} ${error.osError?.message ?? ''}'
        .toLowerCase();
    if (message.contains('no space') ||
        message.contains('disk full') ||
        message.contains('磁盘空间')) {
      return true;
    }
  }
  final text = error.toString().toLowerCase();
  return text.contains('no space left') || text.contains('disk full');
}
