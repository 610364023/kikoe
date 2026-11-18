import '../../core/utils/subtitle_parser.dart';

/// ASR 任务状态（百炼非实时文件转写流程）。
enum AsrJobStatus {
  queued,
  preparing,
  uploading,
  submitting,
  recognizing,
  downloading,
  finalizing,
  done,
  failed,
  canceled;

  /// 中文展示名。
  String get label => switch (this) {
    AsrJobStatus.queued => '排队中',
    AsrJobStatus.preparing => '准备音频',
    AsrJobStatus.uploading => '上传音频',
    AsrJobStatus.submitting => '提交任务',
    AsrJobStatus.recognizing => '识别中',
    AsrJobStatus.downloading => '下载结果',
    AsrJobStatus.finalizing => '生成字幕',
    AsrJobStatus.done => '已完成',
    AsrJobStatus.failed => '失败',
    AsrJobStatus.canceled => '已取消',
  };
}

/// ASR 字幕的 LLM 翻译状态（歌词字幕场景）。
enum AsrTranslationStatus {
  none('未翻译'),
  running('翻译中'),
  done('已翻译'),
  failed('翻译失败');

  const AsrTranslationStatus(this.label);

  /// 中文展示名。
  final String label;
}

/// 歌词来源：ASR 生成 / 外部导入。
enum AsrJobOrigin {
  generated('生成'),
  imported('导入');

  const AsrJobOrigin(this.label);

  /// 中文展示名。
  final String label;
}

/// 单个曲目的 ASR 任务。
///
/// [trackKey] 为**主文件名归一化 key**（见 `LyricKey.normalize`）：
/// 同主文件名、不同后缀的音频共用同一个任务与同一份歌词元数据。
///
/// 可持久化：`toJson()` 不包含 [document] / [translatedLines]（由
/// LyricCache 负责），其余字段足够应用重启后恢复轮询与界面展示。
class AsrJob {
  AsrJob({
    required this.workId,
    required this.workTitle,
    required this.trackKey,
    required this.trackTitle,
    required this.model,
    required this.audioDurationMs,
    required this.createdAt,
    this.workJson,
    this.status = AsrJobStatus.queued,
    this.progress = 0,
    this.message = '',
    this.error,
    this.taskId,
    this.sentenceCount = 0,
    this.saved = false,
    this.rawSaved = false,
    this.origin = AsrJobOrigin.generated,
    this.importedFrom,
    this.elapsed,
    DateTime? updatedAt,
    this.document,
    this.lrcPath,
    this.srtPath,
    this.sourceLanguageCode = '',
    this.sourceLanguageLabel = '',
    this.translationStatus = AsrTranslationStatus.none,
    this.translatedLanguageCode,
    this.translatedLanguageLabel,
    this.translatedLrcPath,
    this.translatedSrtPath,
    this.translatedCount = 0,
    this.translationError,
  }) : updatedAt = updatedAt ?? createdAt;

  final int workId;
  final String workTitle;

  /// 歌词归属 key（主文件名归一化；同主文件名不同后缀共享）。
  ///
  /// 旧版本持久化为曲目 hash，恢复时由 [AsrState] 迁移成新 key，故此处可变。
  String trackKey;
  final String trackTitle;

  /// 使用的模型 ID（百炼文件转写模型或 OpenAI 兼容模型名）。
  final String model;

  /// 音频时长（毫秒），用于进度/ETA 估算。
  final int audioDurationMs;

  final DateTime createdAt;

  /// `Work.toJson()`，任务页「打开作品」使用；可能为 null。
  final Map<String, dynamic>? workJson;

  AsrJobStatus status;
  double progress;
  String message;
  String? error;

  /// 百炼异步任务 ID（提交成功后写入；重启后据此恢复轮询）。
  String? taskId;

  /// 句级字幕数量。
  int sentenceCount;

  /// 是否已写入 LRC/SRT。
  bool saved;

  /// 是否保留了 ASR 原始返回数据（`.asr.raw.json.gz`）。
  bool rawSaved;

  /// 歌词来源（生成 / 导入）。
  AsrJobOrigin origin;

  /// 导入来源描述（导入时）。
  String? importedFrom;

  /// 已用时（由运行期维护，不持久化 accuracy 要求不高）。
  Duration? elapsed;

  DateTime updatedAt;

  /// 识别结果（内存态，不持久化；重启后从 LyricCache 重新读取）。
  SubtitleDocument? document;

  /// 生成的 `.asr.lrc` 绝对路径。
  String? lrcPath;

  /// 生成的 `.asr.srt` 绝对路径。
  String? srtPath;

  /// 原始歌词语言代码（ja / zh / en / ko ...）。
  String sourceLanguageCode;

  /// 原始歌词语言展示名（日语 / 中文 ...）。
  String sourceLanguageLabel;

  /// 手动翻译状态（未发起翻译时为 none）。
  AsrTranslationStatus translationStatus;

  /// 译文语言代码（翻译成功后）。
  String? translatedLanguageCode;

  /// 译文语言展示名。
  String? translatedLanguageLabel;

  /// 译文 LRC 绝对路径（`.asr.<target>.lrc`）。
  String? translatedLrcPath;

  /// 译文 SRT 绝对路径（`.asr.<target>.srt`）。
  String? translatedSrtPath;

  /// 成功翻译（与原文不同）的句数。
  int translatedCount;

  /// 翻译失败的错误信息。
  String? translationError;

  /// 是否进行中（排队也算进行中）。
  bool get isRunning =>
      status != AsrJobStatus.done &&
      status != AsrJobStatus.failed &&
      status != AsrJobStatus.canceled;

  bool get isDone => status == AsrJobStatus.done;

  bool get hasDocument =>
      document != null && (document?.cues.isNotEmpty ?? false);

  /// 0..100 的整数百分比。
  int get percent => (progress.clamp(0.0, 1.0) * 100).round();

  /// 当前阶段（不含用时/ETA）。
  String get _stageText => switch (status) {
    AsrJobStatus.queued => message.trim().isEmpty ? '排队中，等待其他任务完成…' : message,
    AsrJobStatus.preparing => '正在准备音频…',
    AsrJobStatus.uploading => '正在上传音频到百炼临时存储…',
    AsrJobStatus.submitting => '正在提交识别任务…',
    AsrJobStatus.recognizing => message.trim().isEmpty ? '识别中…' : message,
    AsrJobStatus.downloading => '正在下载识别结果…',
    AsrJobStatus.finalizing => '正在生成 LRC / SRT 字幕…',
    AsrJobStatus.done =>
      saved
          ? '共 $sentenceCount 句 · 已保存 LRC/SRT${rawSaved ? ' · 保留原始数据' : ''}'
          : '转写完成（未保存字幕文件）',
    AsrJobStatus.failed => error?.trim().isNotEmpty == true ? error! : '生成失败',
    AsrJobStatus.canceled => '已取消',
  };

  /// 状态展示名。
  String get statusLabel => status.label;

  /// 阶段文案（进行中时附「已用时 / 预计剩余」）。
  String get stageMessage {
    final base = _stageText;
    if (!isRunning) return base;
    final elapsedValue = elapsed;
    if (elapsedValue == null || elapsedValue <= Duration.zero) return base;
    final parts = <String>[base];
    if (!base.contains('已用时')) {
      parts.add('已用时 ${formatDuration(elapsedValue)}');
    }
    final remaining = estimatedRemaining;
    if (remaining != null && remaining > Duration.zero) {
      parts.add('预计剩余 ${formatDuration(remaining)}');
    }
    return parts.join(' · ');
  }

  /// 基于 elapsed / progress 线性估算的剩余时间；无法估算时返回 null。
  Duration? get estimatedRemaining {
    if (!isRunning) return null;
    final elapsedValue = elapsed;
    final value = progress;
    if (elapsedValue == null ||
        elapsedValue <= Duration.zero ||
        value <= 0.02 ||
        value >= 0.999) {
      return null;
    }
    final totalMs = elapsedValue.inMilliseconds / value;
    final remainingMs = totalMs - elapsedValue.inMilliseconds;
    if (remainingMs <= 0) return Duration.zero;
    return Duration(milliseconds: remainingMs.round());
  }

  /// 深拷贝（document 只复制引用）。
  AsrJob copy() => AsrJob(
    workId: workId,
    workTitle: workTitle,
    trackKey: trackKey,
    trackTitle: trackTitle,
    model: model,
    audioDurationMs: audioDurationMs,
    createdAt: createdAt,
    workJson: workJson == null ? null : Map<String, dynamic>.from(workJson!),
    status: status,
    progress: progress,
    message: message,
    error: error,
    taskId: taskId,
    sentenceCount: sentenceCount,
    saved: saved,
    rawSaved: rawSaved,
    origin: origin,
    importedFrom: importedFrom,
    elapsed: elapsed,
    updatedAt: updatedAt,
    document: document,
    lrcPath: lrcPath,
    srtPath: srtPath,
    sourceLanguageCode: sourceLanguageCode,
    sourceLanguageLabel: sourceLanguageLabel,
    translationStatus: translationStatus,
    translatedLanguageCode: translatedLanguageCode,
    translatedLanguageLabel: translatedLanguageLabel,
    translatedLrcPath: translatedLrcPath,
    translatedSrtPath: translatedSrtPath,
    translatedCount: translatedCount,
    translationError: translationError,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'workId': workId,
    'workTitle': workTitle,
    'trackKey': trackKey,
    'trackTitle': trackTitle,
    'model': model,
    'audioDurationMs': audioDurationMs,
    'createdAt': createdAt.toIso8601String(),
    if (workJson != null) 'workJson': workJson,
    'status': status.name,
    'progress': progress,
    'message': message,
    if (error != null) 'error': error,
    if (taskId != null) 'taskId': taskId,
    'sentenceCount': sentenceCount,
    'saved': saved,
    'rawSaved': rawSaved,
    'origin': origin.name,
    if (importedFrom != null) 'importedFrom': importedFrom,
    if (elapsed != null) 'elapsedMs': elapsed!.inMilliseconds,
    'updatedAt': updatedAt.toIso8601String(),
    if (lrcPath != null) 'lrcPath': lrcPath,
    if (srtPath != null) 'srtPath': srtPath,
    'sourceLanguageCode': sourceLanguageCode,
    'sourceLanguageLabel': sourceLanguageLabel,
    'translationStatus': translationStatus.name,
    if (translatedLanguageCode != null)
      'translatedLanguageCode': translatedLanguageCode,
    if (translatedLanguageLabel != null)
      'translatedLanguageLabel': translatedLanguageLabel,
    if (translatedLrcPath != null) 'translatedLrcPath': translatedLrcPath,
    if (translatedSrtPath != null) 'translatedSrtPath': translatedSrtPath,
    'translatedCount': translatedCount,
    if (translationError != null) 'translationError': translationError,
  };

  factory AsrJob.fromJson(Map<String, dynamic> json) {
    final createdAt = _parseDate(json['createdAt']) ?? DateTime.now();
    final statusName = json['status']?.toString() ?? '';
    final status = AsrJobStatus.values.firstWhere(
      (value) => value.name == statusName,
      orElse: () => AsrJobStatus.failed,
    );
    final rawProgress = json['progress'];
    final progress = rawProgress is num
        ? rawProgress.toDouble()
        : double.tryParse('${rawProgress ?? 0}') ?? 0;
    final rawWork = json['workJson'];
    final elapsedMs = json['elapsedMs'];
    return AsrJob(
      workId: _parseInt(json['workId']) ?? 0,
      workTitle: json['workTitle']?.toString() ?? '',
      trackKey: json['trackKey']?.toString() ?? '',
      trackTitle: json['trackTitle']?.toString() ?? '',
      model: json['model']?.toString() ?? '',
      audioDurationMs: _parseInt(json['audioDurationMs']) ?? 0,
      createdAt: createdAt,
      workJson: rawWork is Map ? Map<String, dynamic>.from(rawWork) : null,
      status: status,
      progress: progress.clamp(0.0, 1.0),
      message: json['message']?.toString() ?? '',
      error: json['error']?.toString(),
      taskId: json['taskId']?.toString(),
      sentenceCount: _parseInt(json['sentenceCount']) ?? 0,
      saved: json['saved'] == true,
      rawSaved: json['rawSaved'] == true,
      origin: AsrJobOrigin.values.firstWhere(
        (value) => value.name == json['origin']?.toString(),
        orElse: () => AsrJobOrigin.generated,
      ),
      importedFrom: json['importedFrom']?.toString(),
      elapsed: elapsedMs is num
          ? Duration(milliseconds: elapsedMs.round())
          : null,
      updatedAt: _parseDate(json['updatedAt']) ?? createdAt,
      lrcPath: json['lrcPath']?.toString(),
      srtPath: json['srtPath']?.toString(),
      sourceLanguageCode: json['sourceLanguageCode']?.toString() ?? '',
      sourceLanguageLabel: json['sourceLanguageLabel']?.toString() ?? '',
      translationStatus: AsrTranslationStatus.values.firstWhere(
        (value) => value.name == json['translationStatus']?.toString(),
        orElse: () => AsrTranslationStatus.none,
      ),
      translatedLanguageCode: json['translatedLanguageCode']?.toString(),
      translatedLanguageLabel: json['translatedLanguageLabel']?.toString(),
      translatedLrcPath: json['translatedLrcPath']?.toString(),
      translatedSrtPath: json['translatedSrtPath']?.toString(),
      translatedCount: _parseInt(json['translatedCount']) ?? 0,
      translationError: json['translationError']?.toString(),
    );
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw);
    }
    return null;
  }

  static int? _parseInt(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    return int.tryParse('${raw ?? ''}');
  }

  /// 00:32 / 1:02:03 形式的时长文案。
  static String formatDuration(Duration value) {
    final totalSeconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  @override
  String toString() =>
      'AsrJob($trackKey, ${status.name}, $percent%, taskId=$taskId)';
}
