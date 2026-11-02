import 'dart:convert';
import 'dart:io';

import '../../core/storage/local_store.dart';
import '../../core/utils/subtitle_parser.dart';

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
class AsrLyricMeta {
  AsrLyricMeta({
    required this.sourceCode,
    required this.sourceLabel,
    this.model,
    this.generatedAt,
    List<AsrLyricTranslation> translations = const <AsrLyricTranslation>[],
  }) : translations = List<AsrLyricTranslation>.from(translations);

  static const int currentVersion = 1;

  /// 源语言代码（如 ja）。
  final String sourceCode;

  /// 源语言展示名（如 日语）。
  final String sourceLabel;

  /// 生成所用 ASR 模型 ID。
  final String? model;

  /// 原始歌词生成时间。
  final DateTime? generatedAt;

  /// 已生成的译文列表（按创建顺序）。
  final List<AsrLyricTranslation> translations;

  bool get hasTranslations => translations.isNotEmpty;

  AsrLyricTranslation? translationFor(String code) {
    final value = code.trim().toLowerCase();
    for (final item in translations) {
      if (item.code.toLowerCase() == value) return item;
    }
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': currentVersion,
    'source': <String, dynamic>{
      'code': sourceCode,
      'label': sourceLabel,
      if (model != null) 'model': model,
      if (generatedAt != null) 'generatedAt': generatedAt!.toIso8601String(),
    },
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
    return AsrLyricMeta(
      sourceCode: sourceMap['code']?.toString() ?? '',
      sourceLabel: sourceMap['label']?.toString() ?? '',
      model: sourceMap['model']?.toString(),
      generatedAt: AsrLyricTranslation._parseDate(sourceMap['generatedAt']),
      translations: translations,
    );
  }
}

/// 歌词 / 字幕本地缓存：按作品 + 曲目 key 存放 LRC（ASR 结果单独后缀）。
///
/// ASR 文件命名（语言标注）：
/// - 原文 LRC：`<workId>-<track>.asr.lrc`（含 `[la:<source>]`，播放器默认读取）
/// - 原文 SRT：`<workId>-<track>.asr.<source>.srt`
/// - 译文 LRC：`<workId>-<track>.asr.<target>.lrc`（含 `[la:<target>]`）
/// - 译文 SRT：`<workId>-<track>.asr.<target>.srt`
/// - sidecar：`<workId>-<track>.asr.meta.json`（源语言 + 译文列表）
/// - 兼容读取旧版 `<workId>-<track>.asr.srt`（视为原文）
class LyricCache {
  static const String _asrSuffix = '.asr.lrc';
  static const String _asrSrtSuffix = '.asr.srt';
  static const String _metaSuffix = '.asr.meta.json';

  /// 生成安全的文件名。
  static String fileNameFor(int workId, String trackKey, {bool asr = false}) {
    final sanitized = trackKey.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    return '$workId-$sanitized${asr ? _asrSuffix : '.lrc'}';
  }

  /// 文件名前缀（workId-sanitized）。
  static String baseNameFor(int workId, String trackKey) {
    final sanitized = trackKey.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    return '$workId-$sanitized';
  }

  /// 旧版 ASR 标准 SRT 文件名（兼容）。
  static String srtFileNameFor(int workId, String trackKey) {
    return '${baseNameFor(workId, trackKey)}$_asrSrtSuffix';
  }

  /// 带语言标注的 ASR SRT 文件名：`<base>.asr.<code>.srt`。
  static String asrSrtFileNameFor(
    int workId,
    String trackKey,
    String languageCode,
  ) {
    return '${baseNameFor(workId, trackKey)}.asr.'
        '${_normalizeCode(languageCode)}.srt';
  }

  /// 带语言标注的 ASR 变体文件名：`<base>.asr.<code>.<ext>`。
  static String asrVariantFileNameFor(
    int workId,
    String trackKey,
    String languageCode, {
    String extension = 'lrc',
  }) {
    final ext = extension.trim().replaceAll('.', '').toLowerCase();
    return '${baseNameFor(workId, trackKey)}.asr.'
        '${_normalizeCode(languageCode)}.$ext';
  }

  /// sidecar 元数据文件名：`<base>.asr.meta.json`。
  static String metaFileNameFor(int workId, String trackKey) {
    return '${baseNameFor(workId, trackKey)}$_metaSuffix';
  }

  static String _normalizeCode(String code) {
    final value = code.trim().toLowerCase();
    final safe = value.replaceAll(RegExp(r'[^a-z0-9-]'), '');
    return safe.isEmpty ? 'und' : safe;
  }

  Future<File> fileFor(int workId, String trackKey, {bool asr = false}) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${fileNameFor(workId, trackKey, asr: asr)}',
    );
  }

  /// 旧版 `.asr.srt` 文件（兼容）。
  Future<File> fileForSrt(int workId, String trackKey) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}${srtFileNameFor(workId, trackKey)}',
    );
  }

  /// 带语言标注的 ASR SRT：`.asr.<code>.srt`。
  Future<File> fileForAsrSrt(
    int workId,
    String trackKey,
    String languageCode,
  ) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${asrSrtFileNameFor(workId, trackKey, languageCode)}',
    );
  }

  /// 带语言标注的 ASR 变体（lrc/srt 等）：`.asr.<code>.<ext>`。
  Future<File> fileForAsrVariant(
    int workId,
    String trackKey,
    String languageCode, {
    String extension = 'lrc',
  }) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '${asrVariantFileNameFor(workId, trackKey, languageCode, extension: extension)}',
    );
  }

  /// sidecar 元数据文件。
  Future<File> fileForAsrMeta(int workId, String trackKey) async {
    final dir = await _workDir(workId);
    return File(
      '${dir.path}${Platform.pathSeparator}${metaFileNameFor(workId, trackKey)}',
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
  ///
  /// [language] 非空时写入 `[la:<code>]` 语言标注。
  Future<void> write(
    int workId,
    String trackKey,
    SubtitleDocument document, {
    bool asr = false,
    String? language,
  }) async {
    try {
      final file = await fileFor(workId, trackKey, asr: asr);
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

  /// 写入带语言标注的 SRT（`.asr.<code>.srt`）。
  Future<File?> writeAsrSrt(
    int workId,
    String trackKey,
    SubtitleDocument document,
    String languageCode,
  ) async {
    try {
      final file = await fileForAsrSrt(workId, trackKey, languageCode);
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
    String trackKey,
    SubtitleDocument document,
    String languageCode,
  ) async {
    try {
      final file = await fileForAsrVariant(
        workId,
        trackKey,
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
      final file = await fileForSrt(workId, trackKey);
      final content = document.isSynced
          ? document.toSrt()
          : document.cues.map((cue) => cue.text).join('\n');
      await file.writeAsString(content, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// 读取原文 SRT：优先按 meta 源语言命名，其次旧版 `.asr.srt`。
  Future<SubtitleDocument?> readSrt(int workId, String trackKey) async {
    try {
      File? file;
      final meta = await readAsrMeta(workId, trackKey);
      if (meta != null && meta.sourceCode.isNotEmpty) {
        final candidate = await fileForAsrSrt(
          workId,
          trackKey,
          meta.sourceCode,
        );
        if (await candidate.exists()) file = candidate;
      }
      file ??= await fileForSrt(workId, trackKey);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final doc = SubtitleDocument.parse(raw, sourceLabel: 'ASR 生成');
      if (doc.cues.isEmpty) return null;
      return doc;
    } catch (_) {
      return null;
    }
  }

  /// 读取指定语言的译文 LRC；不存在返回 null。
  Future<SubtitleDocument?> readAsrTranslationByCode(
    int workId,
    String trackKey,
    String languageCode,
  ) async {
    return _readTranslatedFile(
      await fileForAsrVariant(workId, trackKey, languageCode, extension: 'lrc'),
      'ASR 译文',
    );
  }

  /// 读取最新一份译文 LRC（meta.translations 最后一项）；不存在返回 null。
  Future<SubtitleDocument?> readAsrTranslated(
    int workId,
    String trackKey,
  ) async {
    final meta = await readAsrMeta(workId, trackKey);
    if (meta == null || meta.translations.isEmpty) return null;
    final latest = meta.translations.last;
    final file = await fileForAsrVariant(
      workId,
      trackKey,
      latest.code,
      extension: 'lrc',
    );
    return _readTranslatedFile(file, 'ASR 译文');
  }

  Future<SubtitleDocument?> _readTranslatedFile(
    File file,
    String sourceLabel,
  ) async {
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

  /// 是否已有任意译文歌词文件（读取 meta 判断）。
  Future<bool> hasAsrTranslation(int workId, String trackKey) async {
    final meta = await readAsrMeta(workId, trackKey);
    return meta != null && meta.translations.isNotEmpty;
  }

  /// 写入 sidecar 元数据。
  Future<void> writeAsrMeta(
    int workId,
    String trackKey,
    AsrLyricMeta meta,
  ) async {
    try {
      final file = await fileForAsrMeta(workId, trackKey);
      await file.writeAsString(jsonEncode(meta.toJson()), flush: true);
    } catch (_) {}
  }

  /// 读取 sidecar 元数据；不存在/损坏返回 null。
  Future<AsrLyricMeta?> readAsrMeta(int workId, String trackKey) async {
    try {
      final file = await fileForAsrMeta(workId, trackKey);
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

  /// 删除某曲目的普通 LRC、全部 ASR 变体（原文/译文/旧 SRT）与 meta。
  Future<void> delete(int workId, String trackKey) async {
    try {
      final dir = await _workDir(workId);
      final prefix = '${baseNameFor(workId, trackKey)}.';
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith(prefix)) continue;
        if (name.contains('.asr.')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
      final normal = await fileFor(workId, trackKey);
      if (await normal.exists()) await normal.delete();
    } catch (_) {}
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
}
