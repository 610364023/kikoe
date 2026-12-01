import 'package:flutter/foundation.dart';

import '../../core/utils/subtitle_parser.dart';
import '../../data/api/kikoeru_api.dart';
import '../../data/models/playback_marker.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/markers/marker_store.dart';
import '../../services/subtitle/subtitle_repository.dart';

/// 循环模式。
enum RepeatMode {
  off('不循环'),
  one('单曲循环'),
  all('列表循环');

  const RepeatMode(this.label);

  final String label;
}

/// 定时关闭模式。
enum SleepTimerMode {
  off('关闭'),
  duration('倒计时'),
  endOfTrack('播完当前');

  const SleepTimerMode(this.label);

  final String label;
}

/// 定时关闭状态。
@immutable
class SleepTimerState {
  const SleepTimerState({
    this.mode = SleepTimerMode.off,
    this.endsAt,
    this.remaining,
    this.fadeOut = true,
  });

  final SleepTimerMode mode;
  final DateTime? endsAt;

  /// 剩余时间（每秒更新）。
  final Duration? remaining;
  final bool fadeOut;

  bool get isActive => mode != SleepTimerMode.off;

  String get label {
    if (!isActive) return '未开启';
    if (mode == SleepTimerMode.endOfTrack) return '播完当前曲目';
    final r = remaining ?? Duration.zero;
    if (r.inSeconds <= 0) return '即将关闭';
    if (r.inHours > 0) {
      return '${r.inHours}:${(r.inMinutes % 60).toString().padLeft(2, '0')}:${(r.inSeconds % 60).toString().padLeft(2, '0')}';
    }
    return '${r.inMinutes}:${(r.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  SleepTimerState copyWith({
    SleepTimerMode? mode,
    DateTime? endsAt,
    Duration? remaining,
    bool? fadeOut,
    bool clearEndsAt = false,
  }) => SleepTimerState(
    mode: mode ?? this.mode,
    endsAt: clearEndsAt ? null : (endsAt ?? this.endsAt),
    remaining: clearEndsAt ? null : (remaining ?? this.remaining),
    fadeOut: fadeOut ?? this.fadeOut,
  );

  static const SleepTimerState off = SleepTimerState();
}

/// A-B 循环状态。
@immutable
class AbLoopState {
  const AbLoopState({this.a, this.b, this.enabled = false});

  final Duration? a;
  final Duration? b;
  final bool enabled;

  bool get hasA => a != null;

  bool get isComplete => a != null && b != null && b! > a!;

  /// 已标记区间时长。
  Duration? get length => isComplete ? b! - a! : null;

  AbLoopState copyWith({
    Duration? a,
    Duration? b,
    bool? enabled,
    bool clearA = false,
    bool clearB = false,
  }) => AbLoopState(
    a: clearA ? null : (a ?? this.a),
    b: clearB ? null : (b ?? this.b),
    enabled: enabled ?? this.enabled,
  );

  static const AbLoopState off = AbLoopState();
}

/// 歌词来源。
///
/// - [subtitle]：内嵌字幕（作品原始语言）；
/// - [asr]：ASR 生成的原文歌词（带语言标注）；
/// - [asrTranslated]：ASR 原文经手动翻译生成的译文歌词（用户语言）；
/// - [local]：自动选择（优先内嵌字幕，其次 ASR 译文，最后 ASR 原文）；
/// - [none]：关闭歌词。
enum LyricSource { none, subtitle, asr, asrTranslated, local }

/// 播放控制器接口。
///
/// 播放模块负责具体实现（audio_service + just_audio）；
/// 其他页面只依赖该接口，因此可以独立开发、测试。
abstract class PlaybackController extends ChangeNotifier {
  // ---------------------------------------------------------------------------
  // 状态
  // ---------------------------------------------------------------------------

  KikoeruApi get api;

  SubtitleRepository get subtitles;

  PlaybackTrack? get current;

  List<PlaybackTrack> get queue;

  int get currentIndex;

  bool get isPlaying;

  bool get isBuffering;

  bool get isLoading;

  Duration get position;

  /// 仅订阅播放位置变化的高频通知器（避免进度推进触发整页重建）。
  ValueListenable<Duration> get positionListenable;

  Duration get duration;

  Duration get bufferedPosition;

  /// 仅订阅缓冲进度变化的高频通知器。
  ValueListenable<Duration> get bufferedPositionListenable;

  double get speed;

  double get volume;

  bool get hasError;

  String? get errorMessage;

  RepeatMode get repeatMode;

  bool get shuffleEnabled;

  SleepTimerState get sleepTimer;

  AbLoopState get abLoop;

  /// 当前曲目对应的作品（尽量从本地缓存取，可能为空）。
  Work? get currentWork;

  /// 当前曲目的字幕（可能为空）。
  SubtitleDocument? get lyric;

  LyricSource get lyricSource;

  /// 播放列表总时长。
  Duration get totalDuration;

  // ---------------------------------------------------------------------------
  // 播放控制
  // ---------------------------------------------------------------------------

  /// 播放一组曲目（例如整个作品）。
  Future<void> playWork(
    Work work,
    List<PlayableTrack> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  });

  /// 用完整队列替换当前队列并开始播放。
  Future<void> playQueue(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
    bool play = true,
  });

  /// 用「持久播放列表」（资料库/最近播放）作为当前队列，从 [startIndex] 播放。
  ///
  /// 资料库播放列表页调用；与 [playQueue] 的区别仅是语义（不改变来源），
  /// 队列内容即传入的持久列表副本。
  Future<void> playPersistentTracks(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
  });

  /// 立即播放单曲（不改变队列时自动插入到当前队列）。
  Future<void> playNow(PlaybackTrack track);

  Future<void> togglePlay();

  Future<void> play();

  Future<void> pause();

  Future<void> next();

  Future<void> previous({bool fromUser = true});

  Future<void> seek(Duration position);

  Future<void> setSpeed(double value);

  Future<void> setVolume(double value);

  Future<void> setRepeatMode(RepeatMode mode);

  Future<void> toggleShuffle();

  Future<void> stop();

  /// 跳到队列中的指定位置。
  Future<void> playAt(int index);

  /// 重新加载当前曲目的歌词（切换字幕后调用）。
  Future<void> reloadLyric();

  // ---------------------------------------------------------------------------
  // 临时播放列表管理
  // ---------------------------------------------------------------------------

  /// 插入到下一首播放。
  Future<void> addNext(PlaybackTrack track);

  Future<void> addToQueue(PlaybackTrack track);

  Future<void> addAllNext(List<PlaybackTrack> tracks);

  Future<void> addAllToQueue(List<PlaybackTrack> tracks);

  Future<void> removeAt(int index);

  Future<void> move(int oldIndex, int newIndex);

  Future<void> clearQueue();

  /// 把作品追加到队列（不立即播放）。
  Future<void> enqueueWork(
    Work work,
    List<PlayableTrack> tracks, {
    bool next = false,
  });

  // ---------------------------------------------------------------------------
  // 定时关闭 / A-B 循环
  // ---------------------------------------------------------------------------

  void setSleepTimer(SleepTimerMode mode, {Duration? duration, bool? fadeOut});

  void cancelSleepTimer();

  /// 将 A 点设置为当前位置。
  void markLoopPointA();

  /// 将 B 点设置为当前位置。
  void markLoopPointB();

  void setLoopPointA(Duration? value);

  void setLoopPointB(Duration? value);

  void clearAbLoop();

  void setAbLoopEnabled(bool enabled);

  // ---------------------------------------------------------------------------
  // 播放标记（点 / 时间段）
  // ---------------------------------------------------------------------------

  /// 标记本地存储（供管理菜单导出等使用）。
  MarkerStore get markerStore;

  /// 当前曲目的标记（按时间升序）。
  List<PlaybackMarker> get markers;

  /// 当前作品的标记（跨曲目）。
  List<PlaybackMarker> get workMarkers;

  /// 保存「标记点」：优先取 A 点，否则当前播放位置；保存后回到初始状态。
  Future<PlaybackMarker?> savePointMarker(String name);

  /// 保存「标记时间段」（需已标记完整 A/B）；保存后回到初始状态。
  Future<PlaybackMarker?> saveSegmentMarker(String name);

  /// 使用标记进行 A-B 循环（点则跳转，段则标记 A/B 并循环）。
  Future<void> applyMarkerLoop(PlaybackMarker marker);

  Future<void> deleteMarker(String id);

  Future<void> renameMarker(String id, String name);

  /// 导出当前作品标记为 JSON 文件，返回文件路径。
  Future<String?> exportMarkers();

  /// 当前曲目可选的字幕来源（含 none；subtitle / asr 仅在有资源时出现）。
  Future<List<LyricSource>> availableLyricSources();

  /// 手动选择歌词来源：none=关闭歌词；subtitle=内嵌字幕；asr=ASR 缓存；
  /// local=恢复自动（优先内嵌，其次 ASR）。
  Future<void> selectLyricSource(LyricSource source);

  /// 是否正在使用外部字幕（供界面提示）。
  bool get hasLyric => lyric != null;

  // ---------------------------------------------------------------------------
  // 声道合并（单声道）
  // ---------------------------------------------------------------------------

  /// 当前曲目是否开启声道合并（按文件持久化）。
  bool get monoChannelEnabled => false;

  /// 设置当前曲目的声道合并开关并按文件记录。
  Future<void> setMonoChannelEnabled(bool enabled);

  /// 切换当前曲目的声道合并开关。
  Future<void> toggleMonoChannel() =>
      setMonoChannelEnabled(!monoChannelEnabled);
}
