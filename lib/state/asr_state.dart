import 'package:flutter/foundation.dart';

import '../app_services.dart';
import '../core/utils/subtitle_parser.dart';
import '../data/models/track.dart';
import '../data/models/work.dart';

/// ASR 任务状态。
enum AsrJobStatus { idle, preparing, transcribing, done, failed, canceled }

/// 单个曲目的 ASR 任务。
class AsrJob {
  AsrJob({
    required this.workId,
    required this.workTitle,
    required this.trackKey,
    required this.trackTitle,
    this.status = AsrJobStatus.idle,
    this.progress = 0,
    this.message = '',
    this.error,
    this.document,
    this.chunkIndex = 0,
    this.chunkCount = 0,
  });

  final int workId;
  final String workTitle;
  final String trackKey;
  final String trackTitle;
  AsrJobStatus status;
  double progress;
  String message;
  String? error;
  SubtitleDocument? document;
  int chunkIndex;
  int chunkCount;

  bool get isRunning =>
      status == AsrJobStatus.preparing || status == AsrJobStatus.transcribing;

  bool get isDone => status == AsrJobStatus.done;

  AsrJob copy() => AsrJob(
        workId: workId,
        workTitle: workTitle,
        trackKey: trackKey,
        trackTitle: trackTitle,
        status: status,
        progress: progress,
        message: message,
        error: error,
        document: document,
        chunkIndex: chunkIndex,
        chunkCount: chunkCount,
      );
}

/// ASR 歌词生成占位实现。
///
/// ASR 模块会替换本文件：调用 OpenAI 兼容的语音识别接口，
/// 对音频分段转写并合成为 LRC 字幕。
class AsrState extends ChangeNotifier {
  AsrState(this.services);

  final AppServices services;

  final Map<String, AsrJob> _jobs = {};

  List<AsrJob> get jobs => List.unmodifiable(_jobs.values);

  bool get configured => false;

  String get maskedApiKey => '';

  Future<void> initialize() async {}

  AsrJob? jobFor(String trackKey) => _jobs[trackKey];

  Future<void> setApiKey(String key) async {}

  Future<SubtitleDocument?> loadCachedAsr(int workId, String trackKey) async =>
      null;

  Future<AsrJob?> generate({
    required Work work,
    required PlayableTrack track,
  }) async =>
      null;

  void cancel(String trackKey) {}

  Future<void> deleteAsr(int workId, String trackKey) async {}

  Future<void> clearFinished() async {}
}
