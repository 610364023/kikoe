import '../../core/utils/subtitle_parser.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/kikoeru_api.dart';
import 'lyric_cache.dart';

/// 字幕仓库：网络获取 → 解析 → 缓存，供播放器 / ASR / 详情页共用。
class SubtitleRepository {
  SubtitleRepository({required KikoeruApi api, required LyricCache cache})
    : _api = api,
      _cache = cache;

  final KikoeruApi _api;
  final LyricCache _cache;

  LyricCache get cache => _cache;

  /// 加载字幕。
  ///
  /// [subtitleUrl] 为文本节点的媒体地址（ASMR One：`/api/media/stream/{workId}/{trackId}`）。
  Future<SubtitleDocument?> load({
    required int workId,
    required String trackKey,
    String? subtitleUrl,
    bool allowNetwork = true,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = await _cache.read(workId, trackKey);
      if (cached != null) return cached;
    }
    if (!allowNetwork || subtitleUrl == null || subtitleUrl.isEmpty) {
      return null;
    }
    try {
      final raw = await _api.fetchText(subtitleUrl);
      return await parseAndCache(workId, trackKey, raw);
    } on ApiException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 解析并写入缓存。
  Future<SubtitleDocument?> parseAndCache(
    int workId,
    String trackKey,
    String raw, {
    bool asr = false,
    String? sourceLabel,
  }) async {
    final document = SubtitleDocument.parse(
      raw,
      sourceLabel: sourceLabel ?? (asr ? 'ASR 生成' : null),
    );
    if (document.cues.isEmpty) return null;
    await _cache.write(workId, trackKey, document, asr: asr);
    return document;
  }

  Future<void> delete(int workId, String trackKey) =>
      _cache.delete(workId, trackKey);

  Future<void> deleteWork(int workId) => _cache.deleteWork(workId);
}
