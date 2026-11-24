import 'dart:convert';
import 'dart:io';

import '../../core/storage/local_store.dart';
import '../../core/utils/lyric_key.dart';
import '../../core/utils/subtitle_parser.dart';

/// ASR 歌词条目来源。
enum AsrLyricOrigin {
  generated('ASR 生成'),
  imported('导入');

  const AsrLyricOrigin(this.label);

  /// 中文展示名。
  final String label;
}

/// ASR 译文条目（sidecar `.asr.meta.json` 的 `translations[]`）。
class AsrLyricTranslation {
  const AsrLyricTranslation({
    required this.code,
    required this.label,
    this.lrcFile,
    this.srtFile,
    this.createdAt,
  });

  /// 目标语言代码（zh / en / ja ...）。
  final String code;

  /// 目标语言展示名（中文 / English ...）。
  final String label;

  /// 译文 LRC（`.asr.<code>.lrc`）绝对路径或文件名。
  final String? lrcFile;

  /// 译文 SRT（`.asr.<code>.srt`）绝对路径或文件名。
  final String? srtFile;

  final DateTime? createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'code': code,
    'label': label,
    if (lrcFile != null) 'lrcFile': lrcFile,
    if (srtFile != null) 'srtFile': srtFile,
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
  };

  factory AsrLyricTranslation.fromJson(Map<String, dynamic> json) {
    return AsrLyricTranslation(
      code: json['code']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      lrcFile: json['lrcFile']?.toString(),
      srtFile: json['srtFile']?.toString(),
      createdAt: _parseDate(json['createdAt']),
    );
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }
}

/// ASR 歌词 sidecar 元数据（`.asr.meta.json`）。
///
/// 以「主文件名」为 key 存放：同主文件名、不同后缀（mp3/wav/flac…）的音频
/// 共用同一份元数据（源语言、原始数据、生效范围、译文列表等）。
class AsrLyricMeta {
  AsrLyricMeta({
    required this.sourceCode,
    required this.sourceLabel,
    this.model,
    this.generatedAt,
    this.workTitle,
    this.trackTitle,
    this.origin = AsrLyricOrigin.generated,
    this.importedFrom,
    this.hasRaw = false,
    this.maxLineUnits,
    this.editedAt,
    List<String> scopeTrackKeys = const <String>[],
    List<AsrLyricTranslation> translations = const <AsrLyricTranslation>[],
  }) : scopeTrackKeys = List<String>.from(scopeTrackKeys),
       translations = List<AsrLyricTranslation>.from(translations);

  /// 元数据格式版本：2 起增加主文件名/来源/原始数据/生效范围。
  static const int currentVersion = 2;

  /// 源语言代码（如 ja）。
  final String sourceCode;

  /// 源语言展示名（如 日语）。
  final String sourceLabel;

  /// 生成所用 ASR 模型 ID（导入时为导入来源描述）。
  final String? model;

  /// 歌词生成 / 导入时间。
  final DateTime? generatedAt;

  /// 所属作品标题（管理页展示；旧数据可能为空）。
  final String? workTitle;

  /// 曲目主文件名（展示用，保留原文大小写）。
  final String? trackTitle;

  /// 来源：ASR 生成 / 导入。
  final AsrLyricOrigin origin;

  /// 导入来源描述（例如「同作品字幕：第 1 轨」「文件 01.lrc」）。
  final String? importedFrom;

  /// 是否保留了 ASR 原始返回数据（`.asr.raw.json.gz`）。
  final bool hasRaw;

  /// 长句拆分使用的最大单行长度（加权字符单位）。
  final int? maxLineUnits;

  /// 最近一次手动编辑时间。
  final DateTime? editedAt;

  /// 生效音频范围（服务端 trackKey/hash 列表）。
  ///
  /// 空列表表示「所有同主文件名的音频」，非空时只对列表中的音频生效。
  final List<String> scopeTrackKeys;

  /// 已生成的译文列表（按创建顺序）。
  final List<AsrLyricTranslation> translations;

  bool get hasTranslations => translations.isNotEmpty;

  bool get edited => editedAt != null;

  AsrLyricTranslation? translationFor(String code) {
    final value = code.trim().toLowerCase();
    for (final item in translations) {
      if (item.code.toLowerCase() == value) return item;
    }
    return null;
  }

  AsrLyricMeta copyWith({
    String? sourceCode,
    String? sourceLabel,
    String? model,
    DateTime? generatedAt,
    String? workTitle,
    String? trackTitle,
    AsrLyricOrigin? origin,
    String? importedFrom,
    bool? hasRaw,
    int? maxLineUnits,
    DateTime? editedAt,
    List<String>? scopeTrackKeys,
    List<AsrLyricTranslation>? translations,
  }) {
    return AsrLyricMeta(
      sourceCode: sourceCode ?? this.sourceCode,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      model: model ?? this.model,
      generatedAt: generatedAt ?? this.generatedAt,
      workTitle: workTitle ?? this.workTitle,
      trackTitle: trackTitle ?? this.trackTitle,
      origin: origin ?? this.origin,
      importedFrom: importedFrom ?? this.importedFrom,
      hasRaw: hasRaw ?? this.hasRaw,
      maxLineUnits: maxLineUnits ?? this.maxLineUnits,
      editedAt: editedAt ?? this.editedAt,
      scopeTrackKeys: scopeTrackKeys ?? this.scopeTrackKeys,
      translations: translations ?? this.translations,
    );
  }

  /// 当前音频（trackKey）是否在生效范围内。
  bool allowsTrack(String trackKey) {
    if (scopeTrackKeys.isEmpty) return true;
    return scopeTrackKeys.contains(trackKey);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': currentVersion,
    'source': <String, dynamic>{
      'code': sourceCode,
      'label': sourceLabel,
      if (model != null) 'model': model,
      if (generatedAt != null) 'generatedAt': generatedAt!.toIso8601String(),
    },
    if (workTitle != null) 'workTitle': workTitle,
    if (trackTitle != null) 'trackTitle': trackTitle,
    'origin': origin.name,
    if (importedFrom != null) 'importedFrom': importedFrom,
    'hasRaw': hasRaw,
    if (maxLineUnits != null) 'maxLineUnits': maxLineUnits,
    if (editedAt != null) 'editedAt': editedAt!.toIso8601String(),
    if (scopeTrackKeys.isNotEmpty) 'scopeTrackKeys': scopeTrackKeys,
    'translations': translations.map((item) => item.toJson()).toList(),
  };

  factory AsrLyricMeta.fromJson(Map<String, dynamic> json) {
    final source = json['source'];
    final sourceMap = source is Map
        ? Map<String, dynamic>.from(source)
        : <String, dynamic>{};
    final rawTranslations = json['translations'];
    final translations = <AsrLyricTranslation>[];
    if (rawTranslations is List) {
      for (final item in rawTranslations) {
        if (item is! Map) continue;
        try {
          translations.add(
            AsrLyricTranslation.fromJson(Map<String, dynamic>.from(item)),
          );
        } catch (_) {}
      }
    }
    final rawScope = json['scopeTrackKeys'];
    final scope = <String>[];
    if (rawScope is List) {
      for (final item in rawScope) {
        final value = item?.toString() ?? '';
        if (value.isNotEmpty) scope.add(value);
      }
    }
    final originName = json['origin']?.toString() ?? '';
    final origin = AsrLyricOrigin.values.firstWhere(
      (value) => value.name == originName,
      orElse: () => AsrLyricOrigin.generated,
    );
    return AsrLyricMeta(
      sourceCode: sourceMap['code']?.toString() ?? '',
      sourceLabel: sourceMap['label']?.toString() ?? '',
      model: sourceMap['model']?.toString(),
      generatedAt: AsrLyricTranslation._parseDate(sourceMap['generatedAt']),
      workTitle: _nullIfEmpty(json['workTitle']?.toString()),
      trackTitle: _nullIfEmpty(json['trackTitle']?.toString()),
      origin: origin,
      importedFrom: _nullIfEmpty(json['importedFrom']?.toString()),
      hasRaw: json['hasRaw'] == true,
      maxLineUnits: int.tryParse('${json['maxLineUnits'] ?? ''}'),
      editedAt: AsrLyricTranslation._parseDate(json['editedAt']),
      scopeTrackKeys: scope,
      translations: translations,
    );
  }

  static String? _nullIfEmpty(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// 歌词 / 字幕本地缓存。
///
/// 存储布局（`AppPaths.lyrics/<workId>/`）：
/// - 普通字幕缓存：`<workId>-<trackKey>.lrc`（服务端内嵌字幕，key 为曲目 hash）；
/// - ASR 歌词（按**主文件名**归一化 key 存放，同主文件名不同后缀共享）：
///   - 原文 LRC：`<workId>-<key>.asr.lrc`（含 `[la:<source>]`，播放器默认读取）
///   - 原文 SRT：`<workId>-<key>.asr.<source>.srt`
///   - 译文 LRC：`<workId>-<key>.asr.<target>.lrc`（含 `[la:<target>]`）
///   - 译文 SRT：`<workId>-<key>.asr.<target>.srt`
///   - sidecar 元数据：`<workId>-<key>.asr.meta.json`
///   - 原始返回数据：`<workId>-<key>.asr.raw.json.gz`
/// - 兼容读取旧版 `<workId>-<trackHash>.asr.*`（由 [AsrState] 迁移）。
class LyricCache {
  static const String _asrSuffix = '.asr.lrc';
  static const String _asrSrtSuffix = '.asr.srt';
  static const String _metaSuffix = '.asr.meta.json';
  static const String _rawSuffix = '.asr.raw.json.gz';

  // ---------------------------------------------------------------------------
  // 文件名
  // ---------------------------------------------------------------------------

  /// 普通字幕缓存文件名（key 为曲目 hash）。
  static String fileNameFor(int workId, String trackKey, {bool asr = false}) {
    if (asr) return asrLrcFileNameFor(workId, trackKey);
    final sanitized = trackKey.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    return '$workId-$sanitized.lrc';
  }

  /// 文件名前缀（普通字幕缓存，workId-曲目 hash）。
  static String baseNameFor(int workId, String trackKey) {
    final sanitized = trackKey.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    return '$workId-$sanitized';
  }

  /// ASR 字幕的磁盘前缀：`<workId>-<主文件名 key>`。
  static String asrBaseNameFor(int workId, String lyricKey) {
    final token = LyricKey.storageToken(LyricKey.normalize(lyricKey));
    return '$workId-$token';
  }

  /// ASR 原文 LRC 文件名。
  static String asrLrcFileNameFor(int workId, String lyricKey) =>
      '${asrBaseNameFor(workId, lyricKey)}$_asrSuffix';

  /// 旧版 ASR 标准 SRT 文件名（兼容读取，新代码请用 [asrSrtFileNameFor]）。
  static String srtFileNameFor(int workId, String trackKey) =>
      '${baseNameFor(workId, trackKey)}$_asrSrtSuffix';

  /// 带语言标注的 ASR SRT 文件名：`<base>.asr.<code>.srt`。
  static String asrSrtFileNameFor(
    int workId,
    String lyricKey,
    String languageCode,
  ) {
    return '${asrBaseNameFor(workId, lyricKey)}.asr.'
        '${_normalizeCode(languageCode)}.srt';
  }

  /// 带语言标注的 ASR 变体文件名：`<base>.asr.<code>.<ext>`。
  static String asrVariantFileNameFor(
    int workId,
    String lyricKey,
    String languageCode, {
    String extension = 'lrc',
  }) {
    final ext = extension.trim().replaceAll('.', '').toLowerCase();
    return '${asrBaseNameFor(workId, lyricKey)}.asr.'
        '${_normalizeCode(languageCode)}.$ext';
  }

  /// sidecar 元数据文件名：`<base>.asr.meta.json`。
  static String metaFileNameFor(int workId, String lyricKey) =>
      '${asrBaseNameFor(workId, lyricKey)}$_metaSuffix';

  /// 原始返回数据文件名：`<base>.asr.raw.json.gz`。
  static String rawFileNameFor(int workId, String lyricKey) =>
      '${asrBaseNameFor(workId, lyricKey)}$_rawSuffix';

  /// 旧版 ASR 前缀（曲目 hash 清洗后），仅用于迁移。
  static String legacyAsrBaseNameFor(int workId, String trackKey) {
    final sanitized = trackKey.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    return '$workId-$sanitized';
  }

  static String _normalizeCode(String code) {
    final value = code.trim().toLowerCase();
    final safe = value.replaceAll(RegExp(r'[^a-z0-9-]'), '');
    return safe.isEmpty ? 'und' : safe;
  }

  // ---------------------------------------------------------------------------
  // 文件对象
  // ---------------------------------------------------------------------------

  Future<File> fileFor(int workId, String trackKey, {bool asr = false}) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${fileNameFor(workId, trackKey, asr: asr)}',
    );
  }

  /// ASR 原文 LRC 文件。
  Future<File> fileForAsr(int workId, String lyricKey) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${asrLrcFileNameFor(workId, lyricKey)}',
    );
  }

  /// 旧版 `.asr.srt` 文件（兼容读取）。
  Future<File> fileForLegacySrt(int workId, String trackKey) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}${srtFileNameFor(workId, trackKey)}',
    );
  }

  /// 带语言标注的 ASR SRT：`.asr.<code>.srt`。
  Future<File> fileForAsrSrt(
    int workId,
    String lyricKey,
    String languageCode,
  ) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${asrSrtFileNameFor(workId, lyricKey, languageCode)}',
    );
  }

  /// 带语言标注的 ASR 变体（lrc/srt 等）：`.asr.<code>.<ext>`。
  Future<File> fileForAsrVariant(
    int workId,
    String lyricKey,
    String languageCode, {
    String extension = 'lrc',
  }) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${asrVariantFileNameFor(workId, lyricKey, languageCode, extension: extension)}',
    );
  }

  /// sidecar 元数据文件。
  Future<File> fileForAsrMeta(int workId, String lyricKey) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${metaFileNameFor(workId, lyricKey)}',
    );
  }

  /// 原始返回数据文件。
  Future<File> fileForAsrRaw(int workId, String lyricKey) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${rawFileNameFor(workId, lyricKey)}',
    );
  }

  Future<Directory> _workDir(int workId) async {
    final dir = Directory(
      '${AppPaths.lyrics.path}${Platform.pathSeparator}$workId',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  // ---------------------------------------------------------------------------
  // 普通字幕缓存
  // ---------------------------------------------------------------------------

  /// 读取普通字幕缓存；不存在时回退读取同 key 的 ASR 原文 LRC。
  Future<SubtitleDocument?> read(int workId, String trackKey) async {
    final doc = await _readFile(workId, trackKey, asr: false);
    if (doc != null && doc.cues.isNotEmpty) return doc;
    return readAsr(workId, trackKey);
  }

  Future<SubtitleDocument?> _readFile(
    int workId,
    String trackKey, {
    required bool asr,
  }) async {
    try {
      final file = await fileFor(workId, trackKey, asr: asr);
      return _parseFile(file, sourceLabel: asr ? 'ASR 生成' : '本地缓存');
    } catch (_) {
      return null;
    }
  }

  /// 写入普通字幕缓存（统一转换为 LRC 文本，保持时间轴）。
  ///
  /// [asr] 为 true 时写入 [fileForAsr] 指向的 ASR 原文 LRC。
  Future<void> write(
    int workId,
    String trackKey,
    SubtitleDocument document, {
    bool asr = false,
    String? language,
  }) async {
    if (asr) {
      await writeAsr(
        workId,
        trackKey,
        document,
        language: language,
      );
      return;
    }
    try {
      final file = await fileFor(workId, trackKey);
      final content = document.isSynced
          ? document.toLrc(title: document.title, language: language)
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

  // ---------------------------------------------------------------------------
  // ASR 歌词缓存（主文件名 key）
  // ---------------------------------------------------------------------------

  /// 写入 ASR 原文 LRC（含 `[la:<source>]` 语言标注）。
  Future<File?> writeAsr(
    int workId,
    String lyricKey,
    SubtitleDocument document, {
    String? language,
  }) async {
    try {
      final file = await fileForAsr(workId, lyricKey);
      final content = document.isSynced
          ? document.toLrc(
              title: document.title,
              language: language == null ? null : _normalizeCode(language),
            )
          : document.cues.map((c) => c.text).join('\n');
      await file.writeAsString(content, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// 写入带语言标注的 SRT（`.asr.<code>.srt`）。
  Future<File?> writeAsrSrt(
    int workId,
    String lyricKey,
    SubtitleDocument document,
    String languageCode,
  ) async {
    try {
      final file = await fileForAsrSrt(workId, lyricKey, languageCode);
      final content = document.isSynced
          ? document.toSrt()
          : document.cues.map((cue) => cue.text).join('\n');
      await file.writeAsString(content, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// 写入带语言标注的译文 LRC（`.asr.<code>.lrc`，含 `[la:]`）。
  Future<File?> writeAsrVariant(
    int workId,
    String lyricKey,
    SubtitleDocument document,
    String languageCode,
  ) async {
    try {
      final file = await fileForAsrVariant(
        workId,
        lyricKey,
        languageCode,
        extension: 'lrc',
      );
      final content = document.isSynced
          ? document.toLrc(
              title: document.title,
              language: _normalizeCode(languageCode),
            )
          : document.cues.map((cue) => cue.text).join('\n');
      await file.writeAsString(content, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// 旧 API：写入 `.asr.srt`（兼容；新代码请用 [writeAsrSrt]）。
  Future<File?> writeSrt(
    int workId,
    String trackKey,
    SubtitleDocument document,
  ) async {
    try {
      final file = await fileForLegacySrt(workId, trackKey);
      final content = document.isSynced
          ? document.toSrt()
          : document.cues.map((cue) => cue.text).join('\n');
      await file.writeAsString(content, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// 读取 ASR 原文 LRC（旧数据可用 [legacyKey] 回退到旧命名）。
  ///
  /// [trackKey] 非空时检查生效音频范围：被排除的音频返回 null。
  Future<SubtitleDocument?> readAsr(
    int workId,
    String lyricKey, {
    String? legacyKey,
    String? trackKey,
  }) async {
    if (trackKey != null && trackKey.trim().isNotEmpty) {
      final meta = await readAsrMeta(workId, lyricKey, legacyKey: legacyKey);
      if (meta != null && !meta.allowsTrack(trackKey.trim())) return null;
    }
    try {
      final file = await fileForAsr(workId, lyricKey);
      final doc = await _parseFile(file, sourceLabel: 'ASR 生成');
      if (doc != null) return doc;
    } catch (_) {}
    final legacy = await _legacyFile(
      workId,
      legacyKey,
      (dir, base) => File('${dir.path}${Platform.pathSeparator}$base.asr.lrc'),
    );
    if (legacy == null) return null;
    return _parseFile(legacy, sourceLabel: 'ASR 生成');
  }

  /// 读取原文 SRT：优先按 meta 源语言命名，其次旧版 `.asr.srt`。
  Future<SubtitleDocument?> readAsrSrt(
    int workId,
    String lyricKey, {
    String? legacyKey,
  }) async {
    try {
      final meta = await readAsrMeta(
        workId,
        lyricKey,
        legacyKey: legacyKey,
      );
      if (meta != null && meta.sourceCode.isNotEmpty) {
        final candidate = await fileForAsrSrt(
          workId,
          lyricKey,
          meta.sourceCode,
        );
        final doc = await _parseFile(candidate, sourceLabel: 'ASR 生成');
        if (doc != null) return doc;
      }
    } catch (_) {}
    final legacy = await _legacyFile(
      workId,
      legacyKey,
      (dir, base) => File('${dir.path}${Platform.pathSeparator}$base.asr.srt'),
    );
    if (legacy == null) return null;
    return _parseFile(legacy, sourceLabel: 'ASR 生成');
  }

  /// 读取指定语言的译文 LRC；不存在返回 null。
  Future<SubtitleDocument?> readAsrTranslationByCode(
    int workId,
    String lyricKey,
    String languageCode, {
    String? legacyKey,
  }) async {
    final file = await fileForAsrVariant(
      workId,
      lyricKey,
      languageCode,
      extension: 'lrc',
    );
    final doc = await _parseFile(file, sourceLabel: 'ASR 译文');
    if (doc != null) return doc;
    if (legacyKey == null) return null;
    final legacy = await _legacyFile(
      workId,
      legacyKey,
      (dir, base) => File(
        '${dir.path}${Platform.pathSeparator}$base.asr.'
        '${_normalizeCode(languageCode)}.lrc',
      ),
    );
    if (legacy == null) return null;
    return _parseFile(legacy, sourceLabel: 'ASR 译文');
  }

  /// 读取最新一份译文 LRC（meta.translations 最后一项）；不存在返回 null。
  ///
  /// [trackKey] 非空时检查原文的生效音频范围。
  Future<SubtitleDocument?> readAsrTranslated(
    int workId,
    String lyricKey, {
    String? legacyKey,
    String? trackKey,
  }) async {
    final meta = await readAsrMeta(workId, lyricKey, legacyKey: legacyKey);
    if (meta == null || meta.translations.isEmpty) return null;
    if (trackKey != null &&
        trackKey.trim().isNotEmpty &&
        !meta.allowsTrack(trackKey.trim())) {
      return null;
    }
    final latest = meta.translations.last;
    final file = await fileForAsrVariant(
      workId,
      lyricKey,
      latest.code,
      extension: 'lrc',
    );
    final doc = await _parseFile(file, sourceLabel: 'ASR 译文');
    if (doc != null) return doc;
    return null;
  }

  /// 是否已有任意译文歌词文件（读取 meta 判断）。
  Future<bool> hasAsrTranslation(
    int workId,
    String lyricKey, {
    String? legacyKey,
  }) async {
    final meta = await readAsrMeta(workId, lyricKey, legacyKey: legacyKey);
    return meta != null && meta.translations.isNotEmpty;
  }

  /// 写入 sidecar 元数据。
  Future<void> writeAsrMeta(
    int workId,
    String lyricKey,
    AsrLyricMeta meta,
  ) async {
    try {
      final file = await fileForAsrMeta(workId, lyricKey);
      await file.writeAsString(jsonEncode(meta.toJson()), flush: true);
    } catch (_) {}
  }

  /// 读取 sidecar 元数据；不存在/损坏返回 null。
  Future<AsrLyricMeta?> readAsrMeta(
    int workId,
    String lyricKey, {
    String? legacyKey,
  }) async {
    try {
      final file = await fileForAsrMeta(workId, lyricKey);
      final meta = await _parseMetaFile(file);
      if (meta != null) return meta;
    } catch (_) {}
    final legacy = await _legacyFile(
      workId,
      legacyKey,
      (dir, base) =>
          File('${dir.path}${Platform.pathSeparator}$base.asr.meta.json'),
    );
    if (legacy == null) return null;
    return _parseMetaFile(legacy);
  }

  /// 写入 ASR 原始返回数据（gzip JSON，保留给用户编辑/重新拆分）。
  Future<void> writeAsrRaw(
    int workId,
    String lyricKey,
    Map<String, dynamic> json,
  ) async {
    try {
      final file = await fileForAsrRaw(workId, lyricKey);
      final bytes = gzip.encode(utf8.encode(jsonEncode(json)));
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {}
  }

  /// 读取 ASR 原始返回数据；不存在/损坏返回 null。
  Future<Map<String, dynamic>?> readAsrRaw(
    int workId,
    String lyricKey, {
    String? legacyKey,
  }) async {
    try {
      final file = await fileForAsrRaw(workId, lyricKey);
      final data = await _parseRawFile(file);
      if (data != null) return data;
    } catch (_) {}
    final legacy = await _legacyFile(
      workId,
      legacyKey,
      (dir, base) =>
          File('${dir.path}${Platform.pathSeparator}$base.asr.raw.json.gz'),
    );
    if (legacy == null) return null;
    return _parseRawFile(legacy);
  }

  /// 是否存在原始返回数据。
  Future<bool> hasAsrRaw(int workId, String lyricKey) async {
    try {
      final file = await fileForAsrRaw(workId, lyricKey);
      return await file.exists();
    } catch (_) {
      return false;
    }
  }

  /// 是否已存在 ASR 歌词（LRC / SRT / meta 任一）。
  Future<bool> hasAsr(int workId, String lyricKey, {String? legacyKey}) async {
    try {
      if (await (await fileForAsr(workId, lyricKey)).exists()) return true;
      if (await (await fileForAsrMeta(workId, lyricKey)).exists()) return true;
      final meta = await readAsrMeta(workId, lyricKey);
      if (meta != null && meta.sourceCode.isNotEmpty) {
        final srt = await fileForAsrSrt(workId, lyricKey, meta.sourceCode);
        if (await srt.exists()) return true;
      }
    } catch (_) {}
    if (legacyKey == null) return false;
    final legacyLrc = await _legacyFile(
      workId,
      legacyKey,
      (dir, base) => File('${dir.path}${Platform.pathSeparator}$base.asr.lrc'),
    );
    if (legacyLrc != null) return true;
    final legacySrt = await _legacyFile(
      workId,
      legacyKey,
      (dir, base) => File('${dir.path}${Platform.pathSeparator}$base.asr.srt'),
    );
    return legacySrt != null;
  }

  /// 列出某个作品目录下已有 ASR 歌词的主文件名 key（不含旧命名兼容项）。
  Future<List<String>> listAsrKeys(int workId) async {
    final result = <String>{};
    try {
      final dir = await _workDir(workId);
      if (!await dir.exists()) return const [];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments
            .where((segment) => segment.isNotEmpty)
            .last;
        final marker = name.indexOf('.asr.');
        if (marker <= 0) continue;
        var prefix = name.substring(0, marker);
        final workPrefix = '$workId-';
        if (prefix.startsWith(workPrefix)) {
          prefix = prefix.substring(workPrefix.length);
        }
        if (prefix.isEmpty) continue;
        // 旧命名 `<workId>-<workId>-<hash>` 迁移前会出现重复前缀。
        if (prefix.startsWith(workPrefix)) {
          prefix = prefix.substring(workPrefix.length);
        }
        if (prefix.isEmpty) continue;
        result.add(prefix);
      }
    } catch (_) {}
    final list = result.toList()..sort();
    return list;
  }

  /// 列出所有已有歌词的工作 id。
  Future<List<int>> listWorkIds() async {
    final result = <int>[];
    try {
      if (!await AppPaths.lyrics.exists()) return const [];
      await for (final entity in AppPaths.lyrics.list(followLinks: false)) {
        if (entity is! Directory) continue;
        // Directory 的 URI 带尾斜杠，pathSegments 最后一个为空串。
        final segments = entity.uri.pathSegments
            .where((segment) => segment.isNotEmpty)
            .toList(growable: false);
        if (segments.isEmpty) continue;
        final id = int.tryParse(segments.last);
        if (id != null) result.add(id);
      }
    } catch (_) {}
    result.sort();
    return result;
  }

  /// 是否已有任意 ASR 歌词（LRC 或 meta）。
  Future<bool> exists(int workId, String trackKey, {bool? asr}) async {
    if (asr == null) {
      final normal = await fileFor(workId, trackKey);
      if (await normal.exists()) return true;
      return hasAsr(workId, trackKey);
    }
    if (asr) return hasAsr(workId, trackKey);
    final file = await fileFor(workId, trackKey);
    return file.exists();
  }

  /// 删除某曲目的普通 LRC 与同主文件名的全部 ASR 变体（原文/译文/原始数据）。
  Future<void> delete(
    int workId,
    String trackKey, {
    String? legacyKey,
  }) async {
    try {
      final dir = await _workDir(workId);
      final prefixes = <String>{
        '${asrBaseNameFor(workId, trackKey)}.',
        if (legacyKey != null) '${legacyAsrBaseNameFor(workId, legacyKey)}.',
      };
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.contains('.asr.')) continue;
        if (!prefixes.any(name.startsWith)) continue;
        try {
          await entity.delete();
        } catch (_) {}
      }
      final normal = await fileFor(workId, trackKey);
      if (await normal.exists()) await normal.delete();
    } catch (_) {}
  }

  /// 只删除 ASR 歌词文件（保留普通字幕缓存）。
  Future<void> deleteAsr(int workId, String lyricKey, {String? legacyKey}) async {
    try {
      final dir = await _workDir(workId);
      final prefixes = <String>{
        '${asrBaseNameFor(workId, lyricKey)}.',
        if (legacyKey != null) '${legacyAsrBaseNameFor(workId, legacyKey)}.',
      };
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.contains('.asr.')) continue;
        if (!prefixes.any(name.startsWith)) continue;
        try {
          await entity.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// 把旧命名（曲目 hash key）的 ASR 文件迁移到主文件名 key。
  ///
  /// 返回是否发生了迁移。已存在同名新文件时删除旧文件。
  Future<bool> migrateLegacyAsr(
    int workId,
    String legacyTrackKey,
    String lyricKey,
  ) {
    return _migrateAsrBase(
      workId,
      legacyAsrBaseNameFor(workId, legacyTrackKey),
      asrBaseNameFor(workId, lyricKey),
    );
  }

  /// 按磁盘 token（[listAsrKeys] 返回的实际前缀）迁移 ASR 文件。
  ///
  /// 与 [migrateLegacyAsr] 不同，旧 token 会原样用于前缀匹配，不再按
  /// 曲目 hash 规则清洗，因此中文 / 空格 token 也能精确迁移。
  Future<bool> migrateAsrToken(int workId, String oldToken, String newToken) {
    if (oldToken == newToken) return Future<bool>.value(false);
    return _migrateAsrBase(
      workId,
      '$workId-$oldToken',
      '$workId-$newToken',
    );
  }

  Future<bool> _migrateAsrBase(
    int workId,
    String oldBase,
    String newBase,
  ) async {
    if (oldBase == newBase) return false;
    var moved = false;
    try {
      final dir = await _workDir(workId);
      if (!await dir.exists()) return false;
      final prefix = '$oldBase.';
      final targetPrefix = '$newBase.';
      final entries = <File>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (name.startsWith(prefix) && name.contains('.asr.')) {
          // 新前缀可能是旧前缀的延伸（foo → foo.bar），已迁移的文件不能
          // 再被当成旧文件，否则会叠成 foo.bar.bar。
          if (name.startsWith(targetPrefix)) continue;
          entries.add(entity);
        }
      }
      for (final file in entries) {
        final name = file.uri.pathSegments.last;
        final suffix = name.substring(oldBase.length);
        final target = File(
          '${dir.path}${Platform.pathSeparator}$newBase$suffix',
        );
        final exists = await target.exists();
        if (exists) {
          try {
            await file.delete();
          } catch (_) {}
          moved = true;
          continue;
        }
        try {
          await file.rename(target.path);
          moved = true;
        } catch (_) {
          continue;
        }
        if (suffix.contains('meta.json')) {
          try {
            final raw = await target.readAsString();
            if (raw.contains(oldBase)) {
              await target.writeAsString(
                raw.replaceAll(oldBase, newBase),
                flush: true,
              );
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
    return moved;
  }

  Future<void> deleteWork(int workId) async {
    try {
      final dir = Directory(
        '${AppPaths.lyrics.path}${Platform.pathSeparator}$workId',
      );
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  Future<int> sizeBytes() => AppPaths.directorySize(AppPaths.lyrics);

  Future<void> clear() async {
    await AppPaths.clearDirectory(AppPaths.lyrics);
  }

  // ---------------------------------------------------------------------------
  // 内部工具
  // ---------------------------------------------------------------------------

  Future<File?> _legacyFile(
    int workId,
    String? legacyKey,
    File Function(Directory dir, String baseName) build,
  ) async {
    if (legacyKey == null || legacyKey.trim().isEmpty) return null;
    try {
      final dir = await _workDir(workId);
      final file = build(dir, legacyAsrBaseNameFor(workId, legacyKey));
      return await file.exists() ? file : null;
    } catch (_) {
      return null;
    }
  }

  Future<SubtitleDocument?> _parseFile(
    File file, {
    required String sourceLabel,
  }) async {
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final doc = SubtitleDocument.parse(raw, sourceLabel: sourceLabel);
      if (doc.cues.isEmpty) return null;
      return doc;
    } catch (_) {
      return null;
    }
  }

  Future<AsrLyricMeta?> _parseMetaFile(File file) async {
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return AsrLyricMeta.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _parseRawFile(File file) async {
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final decoded = jsonDecode(utf8.decode(gzip.decode(bytes)));
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }
}
