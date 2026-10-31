/// ASR 音频分段计划（纯函数，便于单元测试）。
///
/// 语音识别接口通常有单次上传大小/时长限制，且长音频转写耗时长。
/// 这里把整段音频按“字节比例 ≈ 时间比例”切分为若干段，并发上传转写，
/// 再把每段的时间轴平移回全局时间轴。
///
/// 已知限制：直接按字节截断 mp3/flac 等编码流，段首可能落在帧中间，
/// 依赖服务端解码器容错（whisper / faster-whisper-server 一般可容忍）；
/// 段首的极短噪声可能导致该段开头少识别几个字。
library;

/// 单个转写分段的字节区间与全局时间轴偏移。
class AsrChunk {
  const AsrChunk({
    required this.index,
    required this.byteStart,
    required this.byteEnd,
    required this.timeOffset,
    required this.timeSpan,
  });

  /// 段序号（从 0 开始）。
  final int index;

  /// 源文件起始字节（含）。
  final int byteStart;

  /// 源文件结束字节（不含）。
  final int byteEnd;

  /// 该段在整段音频中的起始时间。
  final Duration timeOffset;

  /// 该段覆盖的时长。
  final Duration timeSpan;

  int get byteLength {
    final length = byteEnd - byteStart;
    return length > 0 ? length : 0;
  }

  double get offsetSeconds => timeOffset.inMilliseconds / 1000.0;

  double get spanSeconds => timeSpan.inMilliseconds / 1000.0;

  @override
  String toString() =>
      'AsrChunk(#$index bytes [$byteStart, $byteEnd) @${offsetSeconds.toStringAsFixed(1)}s)';
}

/// 规划分段。
///
/// - [totalBytes]：音频文件总字节数；
/// - [totalDuration]：音频总时长（未知时传 [Duration.zero]，将按段序号估算）；
/// - [chunkSeconds]：目标分段时长（秒），默认 600 秒；
/// - [maxChunkBytes]：单段字节上限（防止超过服务端上传限制），默认 24MB；
/// - [maxChunks]：最大段数，防止极端参数产生过多任务。
///
/// 返回列表保证：按顺序覆盖全部字节、时间偏移单调递增。
List<AsrChunk> planAsrChunks({
  required int totalBytes,
  required Duration totalDuration,
  int chunkSeconds = 600,
  int maxChunkBytes = 24 * 1024 * 1024,
  int maxChunks = 240,
}) {
  if (totalBytes <= 0) return const <AsrChunk>[];

  var targetSeconds = chunkSeconds;
  if (targetSeconds <= 0) targetSeconds = 600;
  if (targetSeconds < 10) targetSeconds = 10;
  if (targetSeconds > 3600) targetSeconds = 3600;
  final chunkMs = targetSeconds * 1000;

  final durationMs = totalDuration.inMilliseconds > 0
      ? totalDuration.inMilliseconds
      : 0;

  var count = durationMs > 0 ? (durationMs + chunkMs - 1) ~/ chunkMs : 1;
  if (maxChunkBytes > 0) {
    final byBytes = (totalBytes + maxChunkBytes - 1) ~/ maxChunkBytes;
    if (byBytes > count) count = byBytes;
  }
  if (count < 1) count = 1;
  if (maxChunks > 0 && count > maxChunks) count = maxChunks;

  final chunks = <AsrChunk>[];
  for (var i = 0; i < count; i++) {
    final byteStart = (totalBytes * i) ~/ count;
    final byteEnd = (totalBytes * (i + 1)) ~/ count;
    if (byteEnd <= byteStart) continue;
    Duration offset;
    Duration span;
    if (durationMs > 0) {
      final startMs = (durationMs * byteStart / totalBytes).round();
      final endMs = (durationMs * byteEnd / totalBytes).round();
      offset = Duration(milliseconds: startMs);
      span = Duration(milliseconds: endMs - startMs);
    } else {
      // 总时长未知：按段序号估算，避免时间轴全部挤在 0 点。
      offset = Duration(milliseconds: chunkMs * chunks.length);
      span = Duration(milliseconds: chunkMs);
    }
    chunks.add(
      AsrChunk(
        index: chunks.length,
        byteStart: byteStart,
        byteEnd: byteEnd,
        timeOffset: offset,
        timeSpan: span,
      ),
    );
  }
  return chunks;
}

/// 把分段内的相对秒数换算成全局时间偏移。
Duration chunkRelativeToGlobal(AsrChunk chunk, double relativeSeconds) {
  if (relativeSeconds <= 0) return chunk.timeOffset;
  return chunk.timeOffset +
      Duration(milliseconds: (relativeSeconds * 1000).round());
}
