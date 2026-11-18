import '../subtitle/lyric_cache.dart';

/// 一条已生成的 ASR 字幕（以作品 + 主文件名 key 标识）。
///
/// 由 [AsrState] 扫描本地歌词目录与任务记录合并得到，供「字幕管理」页展示。
class AsrSubtitleEntry {
  const AsrSubtitleEntry({
    required this.workId,
    required this.lyricKey,
    required this.trackTitle,
    required this.workTitle,
    required this.sentenceCount,
    required this.origin,
    this.model,
    this.sourceLanguageCode = '',
    this.sourceLanguageLabel = '',
    this.importedFrom,
    this.hasRaw = false,
    this.edited = false,
    this.generatedAt,
    this.editedAt,
    this.updatedAt,
    this.lrcPath,
    this.srtPath,
    this.maxLineUnits,
    this.scopeTrackKeys = const <String>[],
  });

  final int workId;

  /// 主文件名归一化 key（同主文件名不同后缀共享）。
  final String lyricKey;

  /// 曲目展示名（保留原文大小写）。
  final String trackTitle;

  /// 作品标题。
  final String workTitle;

  final int sentenceCount;
  final AsrLyricOrigin origin;

  /// 生成模型 / 导入来源。
  final String? model;

  final String sourceLanguageCode;
  final String sourceLanguageLabel;
  final String? importedFrom;

  /// 是否保留了原始返回数据。
  final bool hasRaw;

  /// 是否被用户手动编辑过。
  final bool edited;

  final DateTime? generatedAt;
  final DateTime? editedAt;
  final DateTime? updatedAt;
  final String? lrcPath;
  final String? srtPath;

  /// 生成时使用的最大单行长度。
  final int? maxLineUnits;

  /// 生效音频范围（trackKey 列表）；空表示全部同主文件名音频。
  final List<String> scopeTrackKeys;

  bool get scopeLimited => scopeTrackKeys.isNotEmpty;

  /// 导出的默认主文件名（不含扩展名）。
  String get exportName => trackTitle.trim().isEmpty ? lyricKey : trackTitle;

  /// 来源描述：ASR 生成 / 导入（文件 01.lrc）。
  String get originLabel {
    if (origin == AsrLyricOrigin.imported) {
      final from = importedFrom?.trim() ?? '';
      return from.isEmpty ? '导入' : '导入 · $from';
    }
    return 'ASR 生成';
  }
}

/// 字幕生效范围内的一个音频文件（同主文件名的不同后缀 / 目录变种）。
class AsrScopeAudio {
  const AsrScopeAudio({
    required this.trackKey,
    required this.title,
    required this.extension,
    this.folderPath = '',
    this.durationSeconds = 0,
    this.included = true,
  });

  /// 服务端曲目 hash（播放器/下载使用的 trackKey）。
  final String trackKey;

  /// 文件名（含扩展名）。
  final String title;

  /// 小写扩展名（不含点）。
  final String extension;

  /// 所在目录（`/` 分隔，根目录为空）。
  final String folderPath;

  final double durationSeconds;

  /// 当前字幕是否对该音频生效。
  final bool included;

  AsrScopeAudio copyWith({bool? included}) => AsrScopeAudio(
    trackKey: trackKey,
    title: title,
    extension: extension,
    folderPath: folderPath,
    durationSeconds: durationSeconds,
    included: included ?? this.included,
  );

  /// 展示路径（目录/文件名）。
  String get displayPath =>
      folderPath.trim().isEmpty ? title : '$folderPath/$title';
}

/// 同作品内可导入的 ASR 字幕候选（变种复用）。
class AsrImportCandidate {
  const AsrImportCandidate({
    required this.lyricKey,
    required this.trackTitle,
    required this.sentenceCount,
    this.languageLabel = '',
    this.updatedAt,
  });

  final String lyricKey;
  final String trackTitle;
  final int sentenceCount;
  final String languageLabel;
  final DateTime? updatedAt;
}

/// 字幕导出格式。
enum AsrExportFormat {
  lrc('LRC', 'lrc', 'application/octet-stream'),
  srt('SRT', 'srt', 'application/octet-stream'),
  raw('原始数据', 'json', 'application/json');

  const AsrExportFormat(this.label, this.extension, this.mimeType);

  /// 中文展示名。
  final String label;

  /// 导出扩展名（不含点）。
  final String extension;

  /// MIME 类型。
  final String mimeType;
}

/// 一次导出的内容与建议文件名。
class AsrExportData {
  const AsrExportData({
    required this.fileName,
    required this.mimeType,
    required this.content,
  });

  final String fileName;
  final String mimeType;
  final String content;
}
