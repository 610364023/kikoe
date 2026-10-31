import '../../app_services.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../data/api/kikoeru_api.dart';
import '../../data/models/collection.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/media/media_resolver.dart';
import '../../services/subtitle/subtitle_repository.dart';
import 'playback_controller.dart';

/// 播放控制器占位实现。
///
/// 播放模块会替换本文件：接入 audio_service + just_audio，实现完整播放能力。
/// 这里保持可编译、可运行（无音频能力的降级实现）。
PlaybackController createPlaybackController(
  AppServices services, {
  MediaResolver? mediaResolver,
  void Function(HistoryEntry entry)? onHistory,
}) =>
    StubPlaybackController(
      services,
      mediaResolver: mediaResolver ?? MediaResolver(services),
      onHistory: onHistory,
    );

class StubPlaybackController extends PlaybackController {
  StubPlaybackController(
    this.services, {
    required this.mediaResolver,
    this.onHistory,
  }) : _subtitles = services.subtitles;

  final AppServices services;
  final MediaResolver mediaResolver;
  final void Function(HistoryEntry entry)? onHistory;
  final SubtitleRepository _subtitles;

  @override
  KikoeruApi get api => services.api;

  @override
  SubtitleRepository get subtitles => _subtitles;

  @override
  PlaybackTrack? get current => null;

  @override
  List<PlaybackTrack> get queue => const [];

  @override
  int get currentIndex => -1;

  @override
  bool get isPlaying => false;

  @override
  bool get isBuffering => false;

  @override
  bool get isLoading => false;

  @override
  Duration get position => Duration.zero;

  @override
  Duration get duration => Duration.zero;

  @override
  Duration get bufferedPosition => Duration.zero;

  @override
  double get speed => 1;

  @override
  double get volume => 1;

  @override
  bool get hasError => false;

  @override
  String? get errorMessage => null;

  @override
  RepeatMode get repeatMode => RepeatMode.all;

  @override
  bool get shuffleEnabled => false;

  @override
  SleepTimerState get sleepTimer => SleepTimerState.off;

  @override
  AbLoopState get abLoop => AbLoopState.off;

  @override
  Work? get currentWork => null;

  @override
  SubtitleDocument? get lyric => null;

  @override
  LyricSource get lyricSource => LyricSource.none;

  @override
  Duration get totalDuration => Duration.zero;

  @override
  Future<void> playWork(Work work, List<PlayableTrack> tracks,
      {int startIndex = 0, bool shuffle = false}) async {}

  @override
  Future<void> playQueue(List<PlaybackTrack> tracks,
      {int startIndex = 0, bool play = true}) async {}

  @override
  Future<void> playNow(PlaybackTrack track) async {}

  @override
  Future<void> togglePlay() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> previous({bool fromUser = true}) async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setSpeed(double value) async {}

  @override
  Future<void> setVolume(double value) async {}

  @override
  Future<void> setRepeatMode(RepeatMode mode) async {}

  @override
  Future<void> toggleShuffle() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> playAt(int index) async {}

  @override
  Future<void> reloadLyric() async {}

  @override
  Future<void> addNext(PlaybackTrack track) async {}

  @override
  Future<void> addToQueue(PlaybackTrack track) async {}

  @override
  Future<void> addAllNext(List<PlaybackTrack> tracks) async {}

  @override
  Future<void> addAllToQueue(List<PlaybackTrack> tracks) async {}

  @override
  Future<void> removeAt(int index) async {}

  @override
  Future<void> move(int oldIndex, int newIndex) async {}

  @override
  Future<void> clearQueue() async {}

  @override
  Future<void> enqueueWork(Work work, List<PlayableTrack> tracks,
      {bool next = false}) async {}

  @override
  void setSleepTimer(SleepTimerMode mode, {Duration? duration, bool? fadeOut}) {}

  @override
  void cancelSleepTimer() {}

  @override
  void markLoopPointA() {}

  @override
  void markLoopPointB() {}

  @override
  void setLoopPointA(Duration? value) {}

  @override
  void setLoopPointB(Duration? value) {}

  @override
  void clearAbLoop() {}

  @override
  void setAbLoopEnabled(bool enabled) {}
}
