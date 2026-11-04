/// 下载相关的纯工具函数：文件名清洗、扩展名推断、断点续传响应头解析、
/// 速度/剩余时间估算等。
///
/// 集中在此处（不依赖 IO / Flutter）便于单元测试。
library;

/// 清洗文件名：去掉路径分隔符与 Windows 非法字符、控制字符，
/// 限制长度并去掉首尾的点与空格。
String sanitizeFileName(
  String input, {
  int maxLength = 96,
  String fallback = 'track',
}) {
  var value = input
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  value = value.replaceAll(RegExp(r'^[.\s]+'), '');
  value = value.replaceAll(RegExp(r'[.\s]+$'), '');
  if (value.isEmpty) return fallback;
  if (value.length > maxLength) {
    value = value.substring(0, maxLength);
  }
  return value;
}

/// 从文件名或 URL 中提取安全的扩展名（含前导点，例如 `.mp3`）。
///
/// 无法识别时返回 [fallback]。
String fileExtension(String? nameOrUrl, {String fallback = ''}) {
  if (nameOrUrl == null || nameOrUrl.isEmpty) return fallback;
  var value = nameOrUrl.split('?').first.split('#').first;
  final slash = value.lastIndexOf('/');
  if (slash >= 0) value = value.substring(slash + 1);
  final dot = value.lastIndexOf('.');
  if (dot <= 0 || dot == value.length - 1) return fallback;
  final ext = value.substring(dot + 1).toLowerCase();
  if (ext.length > 8 || !RegExp(r'^[a-z0-9]+$').hasMatch(ext)) {
    return fallback;
  }
  return '.$ext';
}

/// 音频文件在作品下载目录中的文件名：`<safe(trackKey)><ext>`。
String audioFileNameForTrack({
  required String trackKey,
  required String rawTitle,
  String? url,
  String fallbackExtension = '.mp3',
}) {
  final ext = fileExtension(
    rawTitle,
    fallback: fileExtension(url, fallback: fallbackExtension),
  );
  return '${sanitizeFileName(trackKey)}${ext.isEmpty ? fallbackExtension : ext}';
}

/// 字幕文件在作品下载目录中的文件名（与音频同目录）。
String subtitleFileNameForTrack({
  required String trackKey,
  String? subtitleTitle,
  String? subtitleUrl,
  String fallbackExtension = '.vtt',
}) {
  final ext = fileExtension(
    subtitleTitle,
    fallback: fileExtension(subtitleUrl, fallback: fallbackExtension),
  );
  return '${sanitizeFileName(trackKey)}${ext.isEmpty ? fallbackExtension : ext}';
}

/// `Content-Range: bytes 100-1999/2000` 的解析结果。
class ContentRange {
  const ContentRange({this.start, this.end, this.total});

  final int? start;
  final int? end;
  final int? total;

  /// 是否包含总大小信息。
  bool get hasTotal => total != null && total! > 0;

  /// 区间长度（字节）。
  int? get length {
    if (start == null || end == null) return null;
    final value = end! - start! + 1;
    return value > 0 ? value : null;
  }

  @override
  String toString() => 'ContentRange($start-$end/$total)';
}

/// 解析 `Content-Range` 响应头；无法解析时返回 null。
ContentRange? parseContentRange(String? header) {
  if (header == null || header.trim().isEmpty) return null;
  final match = RegExp(
    r'bytes\s+(?:(?<start>\d+)-(?<end>\d+)|\*)\s*/\s*(?<total>\d+|\*)',
    caseSensitive: false,
  ).firstMatch(header.trim());
  if (match == null) return null;
  final start = int.tryParse(match.namedGroup('start') ?? '');
  final end = int.tryParse(match.namedGroup('end') ?? '');
  final totalRaw = match.namedGroup('total') ?? '';
  final total = int.tryParse(totalRaw);
  if (start == null && end == null && total == null) return null;
  return ContentRange(start: start, end: end, total: total);
}

/// 断点续传一致性校验：服务端 206 响应的起点必须等于本地已写入的字节数。
///
/// - [receivedBytes] 为 0 表示本来就是全量下载，无需校验；
/// - 缺少 `Content-Range` 或起点不一致时返回 false，调用方必须丢弃 `.part` 重下，
///   否则直接 append 会得到损坏文件。
bool isResumeRangeValid(int receivedBytes, ContentRange? range) {
  if (receivedBytes <= 0) return true;
  return range?.start != null && range!.start == receivedBytes;
}

/// 下载进度（0.0 ~ 1.0）。
double downloadProgress(int receivedBytes, int totalBytes) {
  if (totalBytes <= 0) return 0;
  if (receivedBytes <= 0) return 0;
  return (receivedBytes / totalBytes).clamp(0.0, 1.0);
}

/// 根据当前速度估算剩余时间；无法估算时返回 [Duration.zero]。
Duration estimateRemaining({
  required int receivedBytes,
  required int totalBytes,
  required double bytesPerSecond,
}) {
  if (totalBytes <= 0 || bytesPerSecond <= 0) return Duration.zero;
  final remain = totalBytes - receivedBytes;
  if (remain <= 0) return Duration.zero;
  final seconds = remain / bytesPerSecond;
  if (!seconds.isFinite || seconds <= 0) return Duration.zero;
  if (seconds > 86400 * 7) return const Duration(days: 7);
  return Duration(milliseconds: (seconds * 1000).round());
}

/// 平滑速度：把新的瞬时速度与旧值按比例混合（0.4 新 / 0.6 旧）。
double smoothSpeed(double previous, double instant) {
  if (instant <= 0) return previous <= 0 ? 0 : previous * 0.6;
  if (previous <= 0) return instant;
  return previous * 0.6 + instant * 0.4;
}
