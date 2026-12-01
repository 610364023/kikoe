import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart'
    show
        AudioProcessingState,
        AudioServiceRepeatMode,
        AudioServiceShuffleMode,
        MediaAction,
        MediaControl,
        MediaItem,
        PlaybackState;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:just_audio/just_audio.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/storage/local_store.dart';
import '../../core/utils/lyric_key.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../data/api/kikoeru_api.dart';
import '../../data/models/collection.dart';
import '../../data/models/playback_marker.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/audio/audio_channel_bridge.dart';
import '../../services/audio/audio_keep_awake.dart';
import '../../services/audio/audio_service_bootstrap.dart';
import '../../services/audio/kiko_audio_handler.dart';
import '../../services/markers/marker_store.dart';
import '../../services/media/media_resolver.dart';
import '../../services/subtitle/subtitle_repository.dart';
import 'playback_controller.dart';

/// 创建播放控制器（`lib/app.dart` 固定按此签名调用）。
PlaybackController createPlaybackController(
  AppServices services, {
  MediaResolver? mediaResolver,
  void Function(HistoryEntry entry)? onHistory,
  AudioChannelBridge? audioChannelBridge,
}) => KikoPlaybackController(
  services,
  mediaResolver: mediaResolver ?? MediaResolver(services),
  onHistory: onHistory,
  audioChannelBridge: audioChannelBridge,
);

/// 基于 just_audio + audio_service 的播放控制器。
///
/// 设计要点：
/// - 单曲加载：每次切歌只把当前曲目交给 just_audio，队列 / 下一首 / 随机
///   全部由控制器自行调度，避免异步解析 URL 与原生播放列表不同步。
/// - 桌面端（Windows/Linux 没有 just_audio 原生实现）自动降级为「演示模式」：
///   音频状态照常流转（进度/切歌/定时/AB 循环可用），UI 不会因
///   MissingPluginException 崩溃。
/// - 所有与原生播放器的交互都包裹 try/catch。
class KikoPlaybackController extends PlaybackController
    implements AudioPlaybackDriver {
  KikoPlaybackController(
    this.services, {
    required this.mediaResolver,
    void Function(HistoryEntry entry)? onHistory,
    AudioChannelBridge? audioChannelBridge,
  }) : _onHistory = onHistory,
       _subtitles = services.subtitles,
       _audioChannelBridge = audioChannelBridge ?? AudioChannelBridge() {
    _speed = services.settings.playbackSpeed.clamp(0.25, 3.0).toDouble();
    _audioAvailable = !_platformHasNoAudioSupport();
    _simulated = !_audioAvailable;
    _store = LocalJsonStore('playback_state');
    services.settings.addListener(_handleSettingsChanged);
    services.markerStore.addListener(_onMarkersChanged);
    try {
      AudioServiceBootstrap.handler.attachDriver(this);
    } catch (error) {
      debugPrint('[playback] 绑定 AudioHandler 失败: $error');
    }
    _syncHandlerQueue();
    unawaited(_restoreState());
  }

  // ---------------------------------------------------------------------------
  // 依赖
  // ---------------------------------------------------------------------------

  final AppServices services;
  final MediaResolver mediaResolver;
  final SubtitleRepository _subtitles;
  final AudioChannelBridge _audioChannelBridge;
  final void Function(HistoryEntry entry)? _onHistory;
  late final LocalJsonStore _store;

  // ---------------------------------------------------------------------------
  // 播放器 / 资源
  // ---------------------------------------------------------------------------

  AudioPlayer? _player;
  Future<AudioPlayer>? _playerFuture;
  bool _sessionConfigured = false;
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  /// 当前平台是否具备音频输出能力（桌面端为 false，进入演示模式）。
  bool _audioAvailable = true;

  /// 是否处于「无音频输出的演示模式」。
  bool _simulated = false;

  bool _disposed = false;

  /// 已成功装载到播放器的曲目 key（workId/trackKey）。
  String? _loadedSourceKey;

  // ---------------------------------------------------------------------------
  // 队列 / 状态
  // ---------------------------------------------------------------------------

  List<PlaybackTrack> _queue = <PlaybackTrack>[];
  int _currentIndex = -1;
  Work? _currentWork;
  final Map<int, Work> _workCache = <int, Work>{};

  bool _playing = false;
  bool _buffering = false;
  bool _loading = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _bufferedPosition = Duration.zero;
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier<Duration>(
    Duration.zero,
  );
  final ValueNotifier<Duration> _bufferedNotifier = ValueNotifier<Duration>(
    Duration.zero,
  );
  double _speed = 1.0;
  double _volume = 1.0;
  double _appliedVolume = 1.0;
  bool _hasError = false;
  String? _errorMessage;
  RepeatMode _repeatMode = RepeatMode.all;
  bool _shuffleEnabled = false;
  SleepTimerState _sleepTimer = SleepTimerState.off;
  AbLoopState _abLoop = AbLoopState.off;
  SubtitleDocument? _lyric;
  LyricSource _lyricSource = LyricSource.none;
  bool _monoChannelEnabled = false;

  // ---------------------------------------------------------------------------
  // 定时器 / 节流
  // ---------------------------------------------------------------------------

  Timer? _sleepTicker;
  Timer? _historyTicker;
  Timer? _simTicker;
  final Random _random = Random();
  DateTime _lastNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPositionNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastBufferedSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPersistAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLyricNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastNotificationSubtitle;
  bool _handlingCompletion = false;
  bool _abSeeking = false;
  bool _wakelockRequested = false;

  // ---------------------------------------------------------------------------
  // PlaybackController: 基础 getter
  // ---------------------------------------------------------------------------

  @override
  KikoeruApi get api => services.api;

  @override
  SubtitleRepository get subtitles => _subtitles;

  @override
  PlaybackTrack? get current =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
      ? _queue[_currentIndex]
      : null;

  @override
  List<PlaybackTrack> get queue => List<PlaybackTrack>.unmodifiable(_queue);

  @override
  int get currentIndex => _currentIndex;

  @override
  bool get isPlaying => _playing;

  @override
  bool get isBuffering => _buffering;

  @override
  bool get isLoading => _loading;

  @override
  Duration get position => _position;

  @override
  ValueListenable<Duration> get positionListenable => _positionNotifier;

  @override
  Duration get duration =>
      _duration > Duration.zero ? _duration : _estimatedDuration(current);

  @override
  Duration get bufferedPosition => _bufferedPosition;

  @override
  ValueListenable<Duration> get bufferedPositionListenable => _bufferedNotifier;

  @override
  double get speed => _speed;

  @override
  double get volume => _volume;

  @override
  bool get hasError => _hasError;

  @override
  String? get errorMessage => _errorMessage;

  @override
  RepeatMode get repeatMode => _repeatMode;

  @override
  bool get shuffleEnabled => _shuffleEnabled;

  @override
  bool get monoChannelEnabled => _monoChannelEnabled;

  @override
  SleepTimerState get sleepTimer => _sleepTimer;

  @override
  AbLoopState get abLoop => _abLoop;

  @override
  Work? get currentWork => _currentWork;

  @override
  SubtitleDocument? get lyric => _lyric;

  @override
  LyricSource get lyricSource => _lyricSource;

  @override
  Duration get totalDuration => _queue.fold(
    Duration.zero,
    (sum, track) => sum + _estimatedDuration(track),
  );

  // ---------------------------------------------------------------------------
  // 扩展 getter（UI 可选用，接口之外）
  // ---------------------------------------------------------------------------

  /// 当前平台是否可真正出声（桌面端为 false，进入演示模式）。
  bool get audioAvailable => _audioAvailable;

  /// 是否处于演示模式（无音频输出但 UI 状态照常流转）。
  bool get isSimulated => _simulated;

  /// 当前歌词行文本（无歌词时返回 null）。
  String? get currentLyricLine {
    final cue = _lyric?.cueAt(_position);
    if (cue == null) return null;
    final text = cue.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? null : text;
  }

  /// 当前歌词行索引（无歌词返回 -1）。
  int get currentLyricIndex => _lyric?.indexAt(_position) ?? -1;

  // ---------------------------------------------------------------------------
  // 播放控制
  // ---------------------------------------------------------------------------

  @override
  Future<void> playWork(
    Work work,
    List<PlayableTrack> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    _workCache[work.id] = work;
    final items = _buildTrackList(work, tracks);
    if (items.isEmpty) {
      await clearQueue();
      return;
    }
    _shuffleEnabled = shuffle;
    final index = startIndex.clamp(0, items.length - 1);
    await playQueue(items, startIndex: index);
    _syncHandlerQueue();
  }

  @override
  Future<void> playQueue(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
    bool play = true,
  }) async {
    if (_disposed) return;
    if (tracks.isEmpty) {
      await clearQueue();
      return;
    }
    _queue = List<PlaybackTrack>.of(tracks);
    final index = startIndex.clamp(0, _queue.length - 1);
    await _startTrack(index, autoPlay: play);
  }

  @override
  Future<void> playPersistentTracks(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
  }) async {
    if (_disposed || tracks.isEmpty) return;
    // 使用持久列表副本作为队列并从指定位置开始播放。
    await playQueue(List<PlaybackTrack>.of(tracks), startIndex: startIndex);
  }

  @override
  Future<void> playNow(PlaybackTrack track) async {
    if (_disposed) return;
    if (_queue.isEmpty) {
      _queue = <PlaybackTrack>[track];
      await _startTrack(0, autoPlay: true);
      return;
    }
    var insertAt = _currentIndex >= 0 ? _currentIndex + 1 : 0;
    insertAt = insertAt.clamp(0, _queue.length);
    _queue.insert(insertAt, track);
    await _startTrack(insertAt, autoPlay: true);
  }

  @override
  Future<void> togglePlay() async {
    if (_playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    if (current == null) {
      if (_queue.isNotEmpty) {
        await _startTrack(0, autoPlay: true);
      }
      return;
    }
    await _playNow();
  }

  @override
  Future<void> pause() => _pauseInternal();

  @override
  Future<void> next() async {
    if (_disposed || _queue.isEmpty) return;
    final index = _nextIndexForUser();
    if (index == null) return;
    final autoPlay = _playing;
    await _startTrack(index, autoPlay: autoPlay);
  }

  @override
  Future<void> previous({bool fromUser = true}) async {
    if (_disposed || _queue.isEmpty) return;
    if (fromUser && _position > const Duration(seconds: 4)) {
      await seek(Duration.zero);
      return;
    }
    var index = _currentIndex - 1;
    if (index < 0) {
      if (_repeatMode == RepeatMode.all) {
        index = _queue.length - 1;
      } else {
        await seek(Duration.zero);
        return;
      }
    }
    await _startTrack(index, autoPlay: _playing);
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed) return;
    final target = _clampPosition(position);
    _position = target;
    if (_audioAvailable) {
      final player = _player;
      if (player != null) {
        try {
          await player.seek(target);
        } on PlayerInterruptedException {
          // 被新的 seek / 切歌打断，忽略
        } catch (error) {
          _handlePlaybackFailure(error);
        }
      }
    }
    _positionChanged(force: true);
    _syncPlaybackState();
    _persist(immediate: true);
  }

  @override
  Future<void> setSpeed(double value) async {
    _speed = value.clamp(0.25, 3.0).toDouble();
    final player = _player;
    if (player != null) {
      try {
        await player.setSpeed(_speed);
      } catch (_) {}
    }
    try {
      services.settings.playbackSpeed = _speed;
    } catch (_) {}
    _notify(force: true);
    _syncPlaybackState();
  }

  @override
  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, 1.0).toDouble();
    _appliedVolume = _volume;
    final player = _player;
    if (player != null) {
      try {
        await player.setVolume(_volume);
      } catch (_) {}
    }
    _notify(force: true);
  }

  @override
  Future<void> setRepeatMode(RepeatMode mode) async {
    _repeatMode = mode;
    _notify(force: true);
    _syncPlaybackState();
    _persist(immediate: true);
  }

  @override
  Future<void> toggleShuffle() async {
    _shuffleEnabled = !_shuffleEnabled;
    _notify(force: true);
    _syncPlaybackState();
    _persist(immediate: true);
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    final track = current;
    if (track != null) _reportHistory(track, _position);
    _simTicker?.cancel();
    _simTicker = null;
    final player = _player;
    if (player != null) {
      try {
        await player.pause();
        await player.stop();
      } on PlayerInterruptedException {
        // 忽略
      } catch (error) {
        debugPrint('[playback] stop 失败: $error');
      }
    }
    _playing = false;
    _loading = false;
    _buffering = false;
    _position = Duration.zero;
    _bufferedPosition = Duration.zero;
    _syncPositionNotifier(force: true);
    _syncBufferedNotifier();
    _resetSleepTimer();
    _stopHistoryTicker();
    _evaluateWakelock();
    _syncPlaybackState();
    _notify(force: true);
    _persist(immediate: true);
  }

  @override
  Future<void> playAt(int index) async {
    if (_disposed) return;
    if (index < 0 || index >= _queue.length) return;
    await _startTrack(index, autoPlay: true);
  }

  @override
  Future<void> reloadLyric() async {
    final track = current;
    if (track == null) return;
    await _loadLyric(track);
  }

  @override
  Future<List<LyricSource>> availableLyricSources() async {
    final track = current;
    if (track == null) return const [LyricSource.none];
    final sources = <LyricSource>[LyricSource.none];
    if (track.subtitleUrl != null && track.subtitleUrl!.isNotEmpty) {
      sources.add(LyricSource.subtitle);
    }
    try {
      final lyricKey = LyricKey.normalize(track.trackTitle);
      final asr = await _subtitles.cache.readAsr(
        track.workId,
        lyricKey,
        trackKey: track.trackKey,
      );
      if (asr != null && asr.cues.isNotEmpty) sources.add(LyricSource.asr);
    } catch (_) {}
    try {
      final hasTranslation = await _subtitles.cache.hasAsrTranslation(
        track.workId,
        LyricKey.normalize(track.trackTitle),
      );
      if (hasTranslation) sources.add(LyricSource.asrTranslated);
    } catch (_) {}
    return sources;
  }

  @override
  Future<void> selectLyricSource(LyricSource source) async {
    if (_disposed) return;
    final track = current;
    if (track == null) return;
    if (source == LyricSource.local) {
      await _loadLyric(track);
      return;
    }
    if (source == LyricSource.none) {
      _lyric = null;
      _lyricSource = LyricSource.none;
      _notify(force: true);
      _maybeUpdateNotificationLyric(force: true);
      return;
    }
    final workId = track.workId;
    final trackKey = track.trackKey;
    SubtitleDocument? document;
    try {
      if (source == LyricSource.subtitle) {
        document = await _subtitles.load(
          workId: workId,
          trackKey: trackKey,
          subtitleUrl: track.subtitleUrl,
        );
      } else if (source == LyricSource.asr) {
        document = await _subtitles.cache.readAsr(
          workId,
          LyricKey.normalize(track.trackTitle),
          trackKey: trackKey,
        );
      } else if (source == LyricSource.asrTranslated) {
        document = await _subtitles.cache.readAsrTranslated(
          workId,
          LyricKey.normalize(track.trackTitle),
          trackKey: trackKey,
        );
      }
    } catch (error) {
      debugPrint('[playback] 选择字幕失败: $error');
    }
    if (_disposed) return;
    final nowTrack = current;
    if (nowTrack == null ||
        nowTrack.workId != workId ||
        nowTrack.trackKey != trackKey) {
      return;
    }
    if (document == null || document.cues.isEmpty) {
      _lyric = null;
      _lyricSource = LyricSource.none;
    } else {
      _lyric = document;
      _lyricSource = source;
    }
    _notify(force: true);
    _maybeUpdateNotificationLyric(force: true);
  }

  // ---------------------------------------------------------------------------
  // 队列管理
  // ---------------------------------------------------------------------------

  @override
  Future<void> addNext(PlaybackTrack track) async {
    if (_disposed) return;
    if (_queue.isEmpty) {
      _queue.add(track);
      _currentIndex = 0;
    } else {
      final at = (_currentIndex >= 0 ? _currentIndex + 1 : 0).clamp(
        0,
        _queue.length,
      );
      _queue.insert(at, track);
    }
    _afterQueueMutation();
  }

  @override
  Future<void> addToQueue(PlaybackTrack track) async {
    if (_disposed) return;
    _queue.add(track);
    if (_currentIndex < 0 && _queue.isNotEmpty) _currentIndex = 0;
    _afterQueueMutation();
  }

  @override
  Future<void> addAllNext(List<PlaybackTrack> tracks) async {
    if (_disposed || tracks.isEmpty) return;
    if (_queue.isEmpty) {
      _queue.addAll(tracks);
      _currentIndex = 0;
    } else {
      final at = (_currentIndex >= 0 ? _currentIndex + 1 : 0).clamp(
        0,
        _queue.length,
      );
      _queue.insertAll(at, tracks);
    }
    _afterQueueMutation();
  }

  @override
  Future<void> addAllToQueue(List<PlaybackTrack> tracks) async {
    if (_disposed || tracks.isEmpty) return;
    _queue.addAll(tracks);
    if (_currentIndex < 0 && _queue.isNotEmpty) _currentIndex = 0;
    _afterQueueMutation();
  }

  @override
  Future<void> removeAt(int index) async {
    if (_disposed || index < 0 || index >= _queue.length) return;
    final removingCurrent = index == _currentIndex;
    final wasPlaying = _playing;
    final removedTrack = removingCurrent ? _queue[index] : null;
    final removedPosition = _position;
    _queue.removeAt(index);
    if (_queue.isEmpty) {
      await clearQueue();
      return;
    }
    if (removingCurrent) {
      // 队列里已经没有被删曲目，先按它真实的位置记一次历史，再切到下一首，
      // 否则 _startTrack 会把“下一首”当成上一首记录。
      if (removedTrack != null) {
        _reportHistory(removedTrack, removedPosition);
      }
      final nextIndex = index.clamp(0, _queue.length - 1);
      await _startTrack(nextIndex, autoPlay: wasPlaying, reportPrevious: false);
    } else {
      if (index < _currentIndex) _currentIndex -= 1;
      _afterQueueMutation();
    }
  }

  @override
  Future<void> move(int oldIndex, int newIndex) async {
    if (_disposed) return;
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, _queue.length - 1);
    if (target == oldIndex) return;
    final currentTrack = current;
    final track = _queue.removeAt(oldIndex);
    _queue.insert(target, track);
    if (currentTrack != null) {
      final found = _queue.indexWhere((item) => identical(item, currentTrack));
      if (found >= 0) _currentIndex = found;
    }
    _afterQueueMutation();
  }

  @override
  Future<void> clearQueue() async {
    if (_disposed) return;
    if (_playing) {
      await _pauseInternal(recordHistory: false);
    }
    _simTicker?.cancel();
    _simTicker = null;
    final player = _player;
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
    }
    _loadedSourceKey = null;
    _queue = <PlaybackTrack>[];
    _currentIndex = -1;
    _currentWork = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    _bufferedPosition = Duration.zero;
    _syncPositionNotifier(force: true);
    _syncBufferedNotifier();
    _playing = false;
    _loading = false;
    _buffering = false;
    _hasError = false;
    _errorMessage = null;
    _lyric = null;
    _lyricSource = LyricSource.none;
    _syncMonoChannelForTrack(null);
    _lastNotificationSubtitle = null;
    _abLoop = AbLoopState.off;
    _resetSleepTimer();
    _stopHistoryTicker();
    _evaluateWakelock();
    _syncHandlerQueue();
    _notify(force: true);
    _persist(immediate: true);
  }

  @override
  Future<void> enqueueWork(
    Work work,
    List<PlayableTrack> tracks, {
    bool next = false,
  }) async {
    if (_disposed) return;
    final items = _buildTrackList(work, tracks);
    if (items.isEmpty) return;
    _workCache[work.id] = work;
    if (next && _currentIndex >= 0) {
      final at = (_currentIndex + 1).clamp(0, _queue.length);
      _queue.insertAll(at, items);
    } else {
      _queue.addAll(items);
      if (_currentIndex < 0 && _queue.isNotEmpty) _currentIndex = 0;
    }
    _afterQueueMutation();
  }

  // ---------------------------------------------------------------------------
  // 定时关闭 / A-B 循环
  // ---------------------------------------------------------------------------

  @override
  void setSleepTimer(SleepTimerMode mode, {Duration? duration, bool? fadeOut}) {
    if (_disposed) return;
    _sleepTicker?.cancel();
    _sleepTicker = null;
    final fade = fadeOut ?? _sleepTimer.fadeOut;
    if (mode == SleepTimerMode.off) {
      _sleepTimer = SleepTimerState.off.copyWith(fadeOut: fade);
      _notify(force: true);
      return;
    }
    if (mode == SleepTimerMode.endOfTrack) {
      _sleepTimer = SleepTimerState(mode: mode, fadeOut: fade);
      try {
        services.settings.sleepFadeOut = fade;
      } catch (_) {}
      _notify(force: true);
      return;
    }
    var total = duration ?? _sleepTimer.remaining;
    if (total == null || total <= Duration.zero) {
      total = const Duration(minutes: 30);
    }
    final endsAt = DateTime.now().add(total);
    _sleepTimer = SleepTimerState(
      mode: SleepTimerMode.duration,
      endsAt: endsAt,
      remaining: total,
      fadeOut: fade,
    );
    try {
      services.settings.sleepFadeOut = fade;
    } catch (_) {}
    _sleepTicker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _tickSleepTimer(),
    );
    _notify(force: true);
  }

  @override
  void cancelSleepTimer() {
    if (_disposed) return;
    _resetSleepTimer(notify: true);
  }

  @override
  void markLoopPointA() => setLoopPointA(_position);

  @override
  void markLoopPointB() {
    setLoopPointB(_position);
    final loop = _abLoop;
    if (!loop.enabled && loop.isComplete) {
      _abLoop = loop.copyWith(enabled: true);
      _notify(force: true);
    }
  }

  @override
  void setLoopPointA(Duration? value) {
    if (_disposed) return;
    if (value == null) {
      _abLoop = AbLoopState.off;
      _notify(force: true);
      return;
    }
    final next = _clampPosition(value);
    var b = _abLoop.b;
    if (b != null && next >= b) {
      b = null;
    }
    final loop = AbLoopState(
      a: next,
      b: b,
      enabled: _abLoop.enabled && b != null && b > next,
    );
    _abLoop = loop;
    _notify(force: true);
  }

  @override
  void setLoopPointB(Duration? value) {
    if (_disposed) return;
    if (value == null) {
      _abLoop = AbLoopState(a: _abLoop.a, enabled: false);
      _notify(force: true);
      return;
    }
    final next = _clampPosition(value);
    final a = _abLoop.a;
    // 校验 A < B：无效标记直接忽略，由 UI 提示用户。
    if (a != null && next <= a) return;
    if (next <= Duration.zero) return;
    _abLoop = AbLoopState(
      a: a,
      b: next,
      enabled: _abLoop.enabled && a != null && next > a,
    );
    _notify(force: true);
  }

  @override
  void clearAbLoop() {
    if (_disposed) return;
    _abLoop = AbLoopState.off;
    _notify(force: true);
  }

  @override
  void setAbLoopEnabled(bool enabled) {
    if (_disposed) return;
    final loop = _abLoop;
    final nextEnabled = enabled && loop.isComplete;
    if (loop.enabled == nextEnabled) return;
    _abLoop = loop.copyWith(enabled: nextEnabled);
    _notify(force: true);
    if (nextEnabled) {
      final a = _abLoop.a;
      final b = _abLoop.b;
      if (a != null && b != null && (_position < a || _position > b)) {
        unawaited(seek(a));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 播放标记（点 / 时间段）
  // ---------------------------------------------------------------------------

  @override
  MarkerStore get markerStore => services.markerStore;

  @override
  List<PlaybackMarker> get markers {
    final track = current;
    if (track == null) return const <PlaybackMarker>[];
    return services.markerStore.forTrack(track.workId, track.trackKey);
  }

  @override
  List<PlaybackMarker> get workMarkers {
    final track = current;
    if (track == null) return const <PlaybackMarker>[];
    return services.markerStore.forWork(track.workId);
  }

  void _onMarkersChanged() {
    _notify(force: true);
  }

  String _newMarkerId() {
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    return 'mk_${stamp}_${_random.nextInt(0x7fffffff).toRadixString(16)}';
  }

  @override
  Future<PlaybackMarker?> savePointMarker(String name) async {
    if (_disposed) return null;
    final track = current;
    if (track == null) return null;
    final start = _abLoop.a ?? _position;
    final marker = PlaybackMarker(
      id: _newMarkerId(),
      workId: track.workId,
      workTitle: track.workTitle,
      trackKey: track.trackKey,
      trackTitle: track.trackTitle,
      kind: MarkerKind.point,
      name: name.trim().isEmpty
          ? '标记点 ${PlaybackMarker.formatTime(start)}'
          : name.trim(),
      start: start,
      createdAt: DateTime.now(),
    );
    await services.markerStore.add(marker);
    clearAbLoop();
    return marker;
  }

  @override
  Future<PlaybackMarker?> saveSegmentMarker(String name) async {
    if (_disposed) return null;
    final track = current;
    final loop = _abLoop;
    if (track == null || !loop.isComplete) return null;
    final marker = PlaybackMarker(
      id: _newMarkerId(),
      workId: track.workId,
      workTitle: track.workTitle,
      trackKey: track.trackKey,
      trackTitle: track.trackTitle,
      kind: MarkerKind.segment,
      name: name.trim().isEmpty
          ? '片段 ${PlaybackMarker.formatTime(loop.a!)}-${PlaybackMarker.formatTime(loop.b!)}'
          : name.trim(),
      start: loop.a!,
      end: loop.b,
      createdAt: DateTime.now(),
    );
    await services.markerStore.add(marker);
    clearAbLoop();
    return marker;
  }

  @override
  Future<void> applyMarkerLoop(PlaybackMarker marker) async {
    if (_disposed) return;
    if (!marker.isSegment) {
      await seek(marker.start);
      return;
    }
    setLoopPointA(marker.start);
    setLoopPointB(marker.end);
    setAbLoopEnabled(true);
    await seek(marker.start);
  }

  @override
  Future<void> deleteMarker(String id) => services.markerStore.remove(id);

  @override
  Future<void> renameMarker(String id, String name) =>
      services.markerStore.rename(id, name);

  @override
  Future<String?> exportMarkers() async {
    final track = current;
    try {
      return await services.markerStore.exportToFile(workId: track?.workId);
    } catch (error) {
      debugPrint('[markers] 导出失败: $error');
      return null;
    }
  }

  @override
  Future<void> setMonoChannelEnabled(bool enabled) async {
    if (_disposed) return;
    final track = current;
    if (_monoChannelEnabled != enabled) {
      _monoChannelEnabled = enabled;
      _notify(force: true);
    }
    unawaited(_audioChannelBridge.setMonoEnabled(enabled));
    if (track != null) {
      await services.audioChannels.setMonoForTrack(track, enabled);
    }
  }

  void _syncMonoChannelForTrack(PlaybackTrack? track) {
    final enabled =
        track != null && services.audioChannels.isMonoForTrack(track);
    _monoChannelEnabled = enabled;
    unawaited(_audioChannelBridge.setMonoEnabled(enabled));
  }

  // ---------------------------------------------------------------------------
  // AudioPlaybackDriver（通知栏 / 媒体按钮转发）
  // ---------------------------------------------------------------------------

  @override
  bool get driverIsPlaying => _playing;

  @override
  Future<void> driverPlay() => play();

  @override
  Future<void> driverPause() => pause();

  @override
  Future<void> driverSkipToNext() => next();

  @override
  Future<void> driverSkipToPrevious() => previous();

  @override
  Future<void> driverSeek(Duration position) => seek(position);

  @override
  Future<void> driverPlayAt(int index) => playAt(index);

  @override
  Future<void> driverSetSpeed(double speed) => setSpeed(speed);

  @override
  Future<void> driverSetRepeatMode(AudioServiceRepeatMode mode) {
    final mapped = switch (mode) {
      AudioServiceRepeatMode.none => RepeatMode.off,
      AudioServiceRepeatMode.one => RepeatMode.one,
      AudioServiceRepeatMode.all => RepeatMode.all,
      AudioServiceRepeatMode.group => RepeatMode.all,
    };
    return setRepeatMode(mapped);
  }

  @override
  Future<void> driverSetShuffleMode(bool enabled) async {
    if (_shuffleEnabled == enabled) return;
    await toggleShuffle();
  }

  @override
  Future<void> driverStop() => stop();

  // ---------------------------------------------------------------------------
  // 内部：播放器生命周期
  // ---------------------------------------------------------------------------

  bool _platformHasNoAudioSupport() {
    if (kIsWeb) return true;
    try {
      return Platform.isWindows || Platform.isLinux;
    } catch (_) {
      return false;
    }
  }

  Future<AudioPlayer> _ensurePlayer() {
    final existing = _player;
    if (existing != null) return Future<AudioPlayer>.value(existing);
    return _playerFuture ??= _createPlayer();
  }

  Future<AudioPlayer> _createPlayer() async {
    await _ensureAudioSession();
    final existing = _player;
    if (existing != null) return existing;
    final player = AudioPlayer(
      handleInterruptions: true,
      handleAudioSessionActivation: true,
      useLazyPreparation: true,
    );
    _player = player;
    _subscriptions.add(player.positionStream.listen(_onPlayerPosition));
    _subscriptions.add(player.bufferedPositionStream.listen(_onPlayerBuffered));
    _subscriptions.add(player.durationStream.listen(_onPlayerDuration));
    _subscriptions.add(player.playerStateStream.listen(_onPlayerState));
    _subscriptions.add(player.speedStream.listen(_onPlayerSpeed));
    _subscriptions.add(player.errorStream.listen(_onPlayerError));
    return player;
  }

  Future<void> _ensureAudioSession() async {
    if (_sessionConfigured) return;
    _sessionConfigured = true;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (error) {
      debugPrint('[playback] 音频会话配置失败（已忽略）: $error');
    }
  }

  Future<AudioSource> _buildAudioSource(
    PlaybackTrack track,
    ResolvedMedia resolved,
  ) async {
    if (resolved.isLocal) {
      return AudioSource.file(resolved.localPath!);
    }
    File? cacheFile;
    try {
      cacheFile = await _cacheFileFor(track, resolved.url);
    } catch (error) {
      debugPrint('[playback] 生成缓存路径失败（改为直接流播）: $error');
    }
    if (cacheFile != null) {
      try {
        if (await cacheFile.exists() && await cacheFile.length() > 0) {
          return AudioSource.file(cacheFile.path);
        }
      } catch (_) {}
    }
    final headers = resolved.headers.isEmpty ? null : resolved.headers;
    if (services.settings.enableStreamCache &&
        cacheFile != null &&
        resolved.url.isNotEmpty) {
      // ignore: experimental_member_use
      return LockCachingAudioSource(
        Uri.parse(resolved.url),
        headers: headers,
        cacheFile: cacheFile,
      );
    }
    return AudioSource.uri(Uri.parse(resolved.url), headers: headers);
  }

  Future<File> _cacheFileFor(PlaybackTrack track, String url) async {
    final directory = AppPaths.audioCache;
    final normalizedKey = track.trackKey.replaceAll(
      RegExp(r'[^A-Za-z0-9._-]'),
      '-',
    );
    final extension = _extensionFromUrls(url, track.localPath);
    return File(
      '${directory.path}${Platform.pathSeparator}${track.workId}-$normalizedKey.$extension',
    );
  }

  String _extensionFromUrls(String url, String? fallback) {
    for (final candidate in <String>[url, fallback ?? '']) {
      if (candidate.isEmpty) continue;
      final uri = Uri.tryParse(candidate);
      final path = uri?.path ?? candidate;
      final name = path.split('/').last;
      final dot = name.lastIndexOf('.');
      if (dot > 0 && dot < name.length - 1) {
        final extension = name.substring(dot + 1).toLowerCase();
        if (RegExp(r'^[a-z0-9]{1,5}$').hasMatch(extension)) return extension;
      }
    }
    return 'audio';
  }

  // ---------------------------------------------------------------------------
  // 内部：播放 / 切歌
  // ---------------------------------------------------------------------------

  Future<void> _startTrack(
    int index, {
    bool autoPlay = true,
    Duration? initialPosition,
    bool reportPrevious = true,
  }) async {
    if (_disposed) return;
    if (index < 0 || index >= _queue.length) return;
    // 明确要求「不自动播放」时（如 playQueue(play:false)），先停掉旧曲目，
    // 否则 just_audio 在 playing 状态下换源会自动继续播放。
    if (!autoPlay) {
      await _pauseInternal(recordHistory: false);
      if (_disposed) return;
    }

    final previousTrack = current;
    if (reportPrevious && previousTrack != null) {
      _reportHistory(previousTrack, _position);
    }

    _currentIndex = index;
    final track = _queue[index];
    _currentWork = _workCache.putIfAbsent(
      track.workId,
      () => _workFromTrack(track),
    );
    // 记录到「持久播放列表」（资料库播放列表页展示；自动去重）。
    unawaited(services.persistentPlaylist.record(track));
    _syncMonoChannelForTrack(track);
    _position = initialPosition ?? Duration.zero;
    _duration = _estimatedDuration(track);
    _bufferedPosition = Duration.zero;
    _syncPositionNotifier(force: true);
    _syncBufferedNotifier();
    _loading = true;
    _buffering = false;
    _hasError = false;
    _errorMessage = null;
    _handlingCompletion = false;
    _loadedSourceKey = null;
    _abLoop = AbLoopState.off;
    _lyric = null;
    _lyricSource = LyricSource.none;
    _lastNotificationSubtitle = null;
    if (!_audioAvailable) {
      _playing = false;
      _simTicker?.cancel();
      _simTicker = null;
    }
    _notify(force: true);
    _syncHandlerQueue();
    unawaited(_loadLyric(track));
    _startHistoryTicker();
    _persist(immediate: true);

    if (!_audioAvailable) {
      _loading = false;
      _bufferedPosition = _duration;
      _syncBufferedNotifier();
      _syncPlaybackState();
      _notify(force: true);
      if (autoPlay) _simulatePlay();
      return;
    }

    try {
      final player = await _ensurePlayer();
      if (_disposed || _currentIndex != index) return;
      final resolved = await mediaResolver.resolve(track);
      if (_disposed || _currentIndex != index) return;
      if (!resolved.isLocal && resolved.url.isEmpty) {
        _setPlaybackError('无可用播放源，请检查网络或下载状态');
        return;
      }
      final source = await _buildAudioSource(track, resolved);
      if (_disposed || _currentIndex != index) return;
      final loadedDuration = await player.setAudioSource(
        source,
        initialPosition: _position,
        preload: true,
      );
      if (_disposed || _currentIndex != index) return;
      _loading = false;
      _buffering = false;
      _loadedSourceKey = _sourceKey(track);
      if (loadedDuration != null && loadedDuration > Duration.zero) {
        _duration = loadedDuration;
      }
      try {
        await player.setSpeed(_speed);
      } catch (_) {}
      try {
        await player.setVolume(_volume);
        _appliedVolume = _volume;
      } catch (_) {}
      _syncHandlerQueue();
      _notify(force: true);
      _persist(immediate: true);
      if (autoPlay) {
        await _playNow();
      } else {
        _syncPlaybackState();
      }
    } on PlayerInterruptedException {
      // 被新的切歌操作打断，忽略。
    } catch (error) {
      if (_disposed) return;
      _handlePlaybackFailure(error, resumePlayback: autoPlay);
    }
  }

  Future<void> _playNow() async {
    if (_disposed) return;
    final track = current;
    if (track == null) {
      if (_queue.isNotEmpty) {
        await _startTrack(0, autoPlay: true);
      }
      return;
    }
    final total = duration;
    final atEnd = total > Duration.zero && _position >= total;
    if (atEnd) {
      // 已播到结尾时再次播放：从头开始，避免 just_audio 立刻再次 completed。
      _position = Duration.zero;
      _syncPositionNotifier(force: true);
    }
    if (!_audioAvailable) {
      if (atEnd) {
        _duration = total;
        _bufferedPosition = Duration.zero;
        _syncBufferedNotifier();
      }
      _simulatePlay();
      return;
    }
    final player = _player;
    if (player == null || _loadedSourceKey != _sourceKey(track)) {
      final index = _currentIndex >= 0 ? _currentIndex : 0;
      if (index < 0 || index >= _queue.length) return;
      final resume = _resumePosition();
      await _startTrack(index, autoPlay: true, initialPosition: resume);
      return;
    }
    _playing = true;
    _hasError = false;
    _errorMessage = null;
    if (atEnd) {
      try {
        await player.seek(Duration.zero);
      } catch (_) {}
    }
    _startHistoryTicker();
    _evaluateWakelock();
    _notify(force: true);
    _syncPlaybackState();
    unawaited(_playPlayerSafely(player));
  }

  Future<void> _playPlayerSafely(AudioPlayer player) async {
    try {
      await player.play();
    } on PlayerInterruptedException {
      // 忽略：被暂停 / 切歌打断。
    } catch (error) {
      if (_disposed) return;
      _handlePlaybackFailure(error, resumePlayback: false);
    }
  }

  Duration _resumePosition() {
    final position = _position;
    final total = duration;
    if (position <= Duration.zero) return Duration.zero;
    if (total > Duration.zero && position >= total) return Duration.zero;
    return position;
  }

  Future<void> _pauseInternal({bool recordHistory = true}) async {
    if (_disposed) return;
    _simTicker?.cancel();
    _simTicker = null;
    final player = _player;
    if (player != null && _audioAvailable) {
      try {
        await player.pause();
      } on PlayerInterruptedException {
        // 忽略
      } catch (error) {
        debugPrint('[playback] pause 失败: $error');
      }
    }
    final wasPlaying = _playing;
    _playing = false;
    _loading = false;
    _buffering = false;
    if (recordHistory && wasPlaying) {
      final track = current;
      if (track != null) _reportHistory(track, _position);
    }
    _stopHistoryTicker();
    _evaluateWakelock();
    _syncPlaybackState();
    _notify(force: true);
    _persist(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // 内部：事件回调（just_audio 流）
  // ---------------------------------------------------------------------------

  void _onPlayerPosition(Duration value) {
    if (_disposed || _simulated) return;
    _position = _clampPosition(value);
    _positionChanged();
  }

  void _onPlayerBuffered(Duration value) {
    if (_disposed) return;
    if (value == _bufferedPosition) return;
    _bufferedPosition = value;
    _syncBufferedNotifier();
    _syncPlaybackStateThrottled();
  }

  void _onPlayerDuration(Duration? value) {
    if (_disposed || value == null || value <= Duration.zero) return;
    if (value == _duration) return;
    _duration = value;
    _syncHandlerQueue();
    _notify(force: true);
  }

  void _onPlayerState(PlayerState state) {
    if (_disposed || _simulated) return;
    final wasPlaying = _playing;
    _playing = state.playing;
    _buffering = state.processingState == ProcessingState.buffering;
    _loading = state.processingState == ProcessingState.loading;
    if (state.processingState == ProcessingState.ready) {
      _loading = false;
    }
    if (state.processingState == ProcessingState.completed) {
      // 部分平台在 completed 事件里已把 playing 置为 false，这里用事件前的
      // 播放意图决定是否继续，避免自动连播/单曲循环静默失效。
      unawaited(_handleCompletion(continuePlaying: wasPlaying));
    }
    if (wasPlaying != _playing) {
      if (_playing) {
        _startHistoryTicker();
      } else {
        _stopHistoryTicker();
        final track = current;
        if (track != null) _reportHistory(track, _position);
        _persist(immediate: true);
      }
      _evaluateWakelock();
    }
    _notify();
    _syncPlaybackState();
  }

  void _onPlayerSpeed(double value) {
    if (_disposed) return;
    if ((value - _speed).abs() < 0.001) return;
    _speed = value;
    _notify();
  }

  void _onPlayerError(PlayerException error) {
    if (_disposed) return;
    _handlePlaybackFailure(error, resumePlayback: false);
  }

  // ---------------------------------------------------------------------------
  // 内部：错误 / 降级 / 演示模式
  // ---------------------------------------------------------------------------

  void _handlePlaybackFailure(Object error, {bool resumePlayback = false}) {
    if (_disposed) return;
    if (error is PlayerInterruptedException) return;
    if (error is MissingPluginException ||
        error is UnimplementedError ||
        error is UnsupportedError) {
      _degradeToSimulation(error, resumePlayback: resumePlayback);
      return;
    }
    final message = error is PlayerException
        ? (error.message ?? '音频解码失败（${error.code}）')
        : error.toString();
    _setPlaybackError('播放失败：$message');
  }

  void _degradeToSimulation(Object error, {bool resumePlayback = false}) {
    if (_disposed || !_audioAvailable) {
      if (resumePlayback) _simulatePlay();
      return;
    }
    debugPrint('[playback] 当前平台没有音频输出实现，切换演示模式: $error');
    _audioAvailable = false;
    _simulated = true;
    _loading = false;
    _buffering = false;
    _hasError = false;
    _errorMessage = null;
    _duration = _estimatedDuration(current);
    _bufferedPosition = _duration;
    _loadedSourceKey = null;
    _syncBufferedNotifier();
    _syncPlaybackState();
    _notify(force: true);
    if (resumePlayback) _simulatePlay();
  }

  void _setPlaybackError(String message) {
    if (_disposed) return;
    _hasError = true;
    _errorMessage = message;
    _loading = false;
    _buffering = false;
    _playing = false;
    _simTicker?.cancel();
    _simTicker = null;
    _stopHistoryTicker();
    _evaluateWakelock();
    _syncPlaybackState();
    _notify(force: true);
    _persist(immediate: true);
  }

  void _simulatePlay() {
    if (_disposed) return;
    final track = current;
    if (track == null) return;
    _simulated = true;
    _playing = true;
    _loading = false;
    _buffering = false;
    _hasError = false;
    _errorMessage = null;
    if (_duration <= Duration.zero) _duration = _estimatedDuration(track);
    _startHistoryTicker();
    _evaluateWakelock();
    _notify(force: true);
    _syncPlaybackState();
    _simTicker?.cancel();
    _simTicker = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _onSimulationTick(),
    );
  }

  void _onSimulationTick() {
    if (_disposed || !_playing) return;
    final total = duration;
    final stepMs = (250 * _speed).round().clamp(50, 1000);
    final next = _position + Duration(milliseconds: stepMs);
    if (total > Duration.zero && next >= total) {
      _position = total;
      _positionChanged(force: true);
      unawaited(_handleCompletion());
      return;
    }
    _position = next;
    _positionChanged();
  }

  // ---------------------------------------------------------------------------
  // 内部：完成 / 下一首
  // ---------------------------------------------------------------------------

  Future<void> _handleCompletion({bool? continuePlaying}) async {
    if (_disposed || _handlingCompletion) return;
    final track = current;
    if (track == null) return;
    final shouldContinue = continuePlaying ?? (_playing || _simulated);
    _handlingCompletion = true;
    try {
      _simTicker?.cancel();
      _simTicker = null;
      _position = duration;
      _syncPositionNotifier(force: true);
      _reportHistory(track, duration);

      // 定时关闭：播完当前曲目。
      if (_sleepTimer.mode == SleepTimerMode.endOfTrack) {
        _resetSleepTimer(notify: true);
        await _pauseInternal(recordHistory: false);
        return;
      }
      // 单曲循环。
      if (_repeatMode == RepeatMode.one) {
        await seek(Duration.zero);
        if (_audioAvailable) {
          await _playNow();
        } else {
          _simulatePlay();
        }
        return;
      }
      // 用户关闭了「自动连播」。
      if (!services.settings.autoPlayNext) {
        await _pauseInternal(recordHistory: false);
        return;
      }
      final nextIndex = _nextIndexForAuto();
      if (nextIndex != null) {
        await _startTrack(nextIndex, autoPlay: shouldContinue);
      } else {
        await _pauseInternal(recordHistory: false);
        _notify(force: true);
      }
    } finally {
      _handlingCompletion = false;
    }
  }

  int? _nextIndexForAuto() {
    if (_queue.isEmpty) return null;
    if (_shuffleEnabled) {
      if (_queue.length <= 1) return null;
      var next = _random.nextInt(_queue.length);
      if (next == _currentIndex) next = (next + 1) % _queue.length;
      return next;
    }
    final next = _currentIndex + 1;
    if (next < _queue.length) return next;
    return _repeatMode == RepeatMode.all ? 0 : null;
  }

  int? _nextIndexForUser() {
    if (_queue.isEmpty) return null;
    if (_shuffleEnabled) {
      if (_queue.length == 1) return 0;
      var next = _random.nextInt(_queue.length);
      if (next == _currentIndex) next = (next + 1) % _queue.length;
      return next;
    }
    final next = _currentIndex + 1;
    if (next < _queue.length) return next;
    return _repeatMode == RepeatMode.all ? 0 : null;
  }

  // ---------------------------------------------------------------------------
  // 内部：位置 / A-B / 歌词联动
  // ---------------------------------------------------------------------------

  void _positionChanged({bool force = false}) {
    if (_disposed) return;
    _applyAbLoopIfNeeded();
    _maybeUpdateNotificationLyric();
    _syncPositionNotifier(force: force);
    _persist();
  }

  void _syncPositionNotifier({bool force = false}) {
    if (_disposed) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastPositionNotifyAt).inMilliseconds < 220) {
      return;
    }
    _lastPositionNotifyAt = now;
    if (_positionNotifier.value != _position) {
      _positionNotifier.value = _position;
    }
  }

  void _syncBufferedNotifier() {
    if (_disposed) return;
    if (_bufferedNotifier.value != _bufferedPosition) {
      _bufferedNotifier.value = _bufferedPosition;
    }
  }

  void _applyAbLoopIfNeeded() {
    if (_abSeeking) return;
    final loop = _abLoop;
    if (!loop.enabled || !loop.isComplete) return;
    final b = loop.b!;
    if (_position < b) return;
    final a = loop.a!;
    _abSeeking = true;
    unawaited(
      seek(a).whenComplete(() {
        _abSeeking = false;
      }),
    );
  }

  void _maybeUpdateNotificationLyric({bool force = false}) {
    if (_disposed) return;
    if (!services.settings.showLyricInNotification) return;
    final track = current;
    if (track == null) return;
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastLyricNotifyAt) <
            const Duration(milliseconds: 900)) {
      return;
    }
    final line = currentLyricLine;
    final target = (line == null || line.isEmpty) ? track.subtitle : line;
    if (!force && target == _lastNotificationSubtitle) return;
    _lastLyricNotifyAt = now;
    _lastNotificationSubtitle = target;
    try {
      AudioServiceBootstrap.handler.updateMediaItemSubtitle(
        target.isEmpty ? null : target,
      );
    } catch (_) {}
  }

  Future<void> _loadLyric(PlaybackTrack track) async {
    final workId = track.workId;
    final trackKey = track.trackKey;
    final lyricKey = LyricKey.normalize(track.trackTitle);
    _lyric = null;
    _lyricSource = LyricSource.none;
    _notify(force: true);
    try {
      final asrDocument = await _subtitles.cache.readAsr(
        workId,
        lyricKey,
        trackKey: trackKey,
      );
      final translatedDocument = await _subtitles.cache.readAsrTranslated(
        workId,
        lyricKey,
        trackKey: trackKey,
      );
      final document = await _subtitles.load(
        workId: workId,
        trackKey: trackKey,
        subtitleUrl: track.subtitleUrl,
      );
      if (_disposed) return;
      final nowTrack = current;
      if (nowTrack == null ||
          nowTrack.workId != workId ||
          nowTrack.trackKey != trackKey) {
        return;
      }
      // 默认优先级：内嵌字幕 > ASR 译文（用户语言）> ASR 原文。
      // 注意：SubtitleRepository.load 的缓存读取会回退到 ASR LRC，
      // 因此 raw 与 ASR 原文一致时应视为 ASR 来源，不能当内嵌字幕。
      final subtitleEchoesAsr =
          document != null &&
          asrDocument != null &&
          document.raw != null &&
          asrDocument.raw != null &&
          document.raw == asrDocument.raw;
      SubtitleDocument? resolved;
      var source = LyricSource.none;
      if (document != null && document.cues.isNotEmpty && !subtitleEchoesAsr) {
        resolved = document;
        source = LyricSource.subtitle;
      } else if (translatedDocument != null &&
          translatedDocument.cues.isNotEmpty) {
        resolved = translatedDocument;
        source = LyricSource.asrTranslated;
      } else if (asrDocument != null && asrDocument.cues.isNotEmpty) {
        resolved = asrDocument;
        source = LyricSource.asr;
      } else if (document != null && document.cues.isNotEmpty) {
        resolved = document;
        source = LyricSource.asr;
      }
      if (resolved == null || resolved.cues.isEmpty) {
        _lyric = null;
        _lyricSource = LyricSource.none;
      } else {
        _lyric = resolved;
        _lyricSource = source;
      }
      _notify(force: true);
      _maybeUpdateNotificationLyric(force: true);
    } catch (error) {
      debugPrint('[playback] 加载歌词失败: $error');
    }
  }

  // ---------------------------------------------------------------------------
  // 内部：历史 / 持久化
  // ---------------------------------------------------------------------------

  void _reportHistory(PlaybackTrack track, Duration position) {
    final callback = _onHistory;
    if (callback == null) return;
    try {
      final total = _duration > Duration.zero
          ? _duration
          : _estimatedDuration(track);
      final totalMs = total.inMilliseconds;
      final positionMs = totalMs > 0
          ? position.inMilliseconds.clamp(0, totalMs).toInt()
          : position.inMilliseconds.clamp(0, 1 << 31);
      callback(
        HistoryEntry(
          work: _workCache.putIfAbsent(
            track.workId,
            () => _workFromTrack(track),
          ),
          trackKey: track.trackKey,
          trackTitle: track.trackTitle,
          trackIndex: track.index,
          trackCount: track.trackCount > 0 ? track.trackCount : _queue.length,
          positionMs: positionMs,
          durationMs: totalMs,
          updatedAt: DateTime.now(),
        ),
      );
    } catch (error) {
      debugPrint('[playback] 上报播放历史失败: $error');
    }
  }

  void _startHistoryTicker() {
    _historyTicker?.cancel();
    _historyTicker = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_disposed || !_playing) return;
      final track = current;
      if (track != null) _reportHistory(track, _position);
      _persist();
    });
  }

  void _stopHistoryTicker() {
    _historyTicker?.cancel();
    _historyTicker = null;
  }

  void _persist({bool immediate = false}) {
    final now = DateTime.now();
    if (!immediate &&
        now.difference(_lastPersistAt) < const Duration(seconds: 5)) {
      return;
    }
    _lastPersistAt = now;
    try {
      _store.write(<String, dynamic>{
        'queue': _queue.map((track) => track.toJson()).toList(),
        'currentIndex': _currentIndex,
        'positionMs': _position.inMilliseconds,
        'updatedAt': now.toIso8601String(),
      });
    } catch (error) {
      debugPrint('[playback] 保存播放状态失败: $error');
    }
  }

  Future<void> _restoreState() async {
    try {
      final data = await _store.read();
      final rawQueue = data['queue'];
      if (rawQueue is! List || rawQueue.isEmpty) return;
      final items = <PlaybackTrack>[];
      for (final entry in rawQueue) {
        if (entry is Map) {
          try {
            items.add(PlaybackTrack.fromJson(Map<String, dynamic>.from(entry)));
          } catch (_) {}
        }
      }
      if (items.isEmpty || _disposed) return;
      _queue = items;
      final storedIndex = int.tryParse('${data['currentIndex']}') ?? 0;
      _currentIndex = storedIndex.clamp(0, items.length - 1);
      final storedPosition = Duration(
        milliseconds: int.tryParse('${data['positionMs']}') ?? 0,
      );
      _duration = _estimatedDuration(current);
      _position = _clampPosition(storedPosition);
      _bufferedPosition = Duration.zero;
      _syncPositionNotifier(force: true);
      _syncBufferedNotifier();
      final track = current;
      if (track != null) {
        _currentWork = _workCache.putIfAbsent(
          track.workId,
          () => _workFromTrack(track),
        );
        _syncMonoChannelForTrack(track);
        unawaited(_loadLyric(track));
      }
      _loadedSourceKey = null;
      _notify(force: true);
      _syncHandlerQueue();
      debugPrint(
        '[playback] 已恢复队列 ${_queue.length} 首，当前索引 $_currentIndex，位置 ${_position.inSeconds}s（不自动播放）',
      );
    } catch (error) {
      debugPrint('[playback] 恢复播放状态失败: $error');
    }
  }

  // ---------------------------------------------------------------------------
  // 内部：队列辅助
  // ---------------------------------------------------------------------------

  List<PlaybackTrack> _buildTrackList(Work work, List<PlayableTrack> tracks) {
    final result = <PlaybackTrack>[];
    for (final track in tracks) {
      result.add(
        buildPlaybackTrack(
          work: work,
          playableTrack: track,
          trackCount: tracks.length,
          coverUrl: work.coverUrl,
          quality: services.settings.preferLowQuality ? 'low' : 'high',
        ),
      );
    }
    return result;
  }

  Work _workFromTrack(PlaybackTrack track) => Work(
    id: track.workId,
    title: track.workTitle,
    sourceId: track.workNo.isEmpty ? null : track.workNo,
  );

  void _afterQueueMutation() {
    if (_disposed) return;
    _ensureValidIndex();
    final track = current;
    if (track != null) {
      _currentWork = _workCache.putIfAbsent(
        track.workId,
        () => _workFromTrack(track),
      );
    } else {
      _currentWork = null;
    }
    _syncHandlerQueue();
    _notify(force: true);
    _persist(immediate: true);
  }

  void _ensureValidIndex() {
    if (_queue.isEmpty) {
      _currentIndex = -1;
      return;
    }
    if (_currentIndex < 0) {
      _currentIndex = 0;
    } else if (_currentIndex >= _queue.length) {
      _currentIndex = _queue.length - 1;
    }
  }

  Duration _estimatedDuration(PlaybackTrack? track) {
    if (track == null) return Duration.zero;
    if (track.duration > Duration.zero) return track.duration;
    return track.effectiveDuration;
  }

  Duration _clampPosition(Duration value) {
    final total = _duration > Duration.zero ? _duration : duration;
    if (value <= Duration.zero) return Duration.zero;
    if (total > Duration.zero && value > total) return total;
    return value;
  }

  String _sourceKey(PlaybackTrack track) => '${track.workId}/${track.trackKey}';

  // ---------------------------------------------------------------------------
  // 内部：定时关闭
  // ---------------------------------------------------------------------------

  void _tickSleepTimer() {
    if (_disposed) return;
    final endsAt = _sleepTimer.endsAt;
    if (endsAt == null) return;
    final remaining = endsAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _sleepTicker?.cancel();
      _sleepTicker = null;
      unawaited(_expireSleepTimer());
      return;
    }
    _sleepTimer = _sleepTimer.copyWith(remaining: remaining);
    _notify(force: true);
  }

  Future<void> _expireSleepTimer() async {
    if (_disposed) return;
    final fade = _sleepTimer.fadeOut;
    _sleepTimer = SleepTimerState.off.copyWith(fadeOut: fade);
    _notify(force: true);
    if (fade && _playing) {
      await _fadeOutAndPause();
    } else {
      await _pauseInternal(recordHistory: true);
    }
  }

  Future<void> _fadeOutAndPause() async {
    final player = _player;
    if (player != null && _audioAvailable) {
      const steps = 20;
      final startVolume = _appliedVolume;
      for (var step = 1; step <= steps; step++) {
        if (_disposed || !_playing) break;
        final volume = (startVolume * (1 - step / steps)).clamp(0.0, 1.0);
        try {
          await player.setVolume(volume);
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await _pauseInternal(recordHistory: true);
      try {
        await player.setVolume(_volume);
      } catch (_) {}
      _appliedVolume = _volume;
    } else {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!_disposed) await _pauseInternal(recordHistory: true);
    }
  }

  void _resetSleepTimer({bool notify = false}) {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    final fade = _sleepTimer.fadeOut;
    _sleepTimer = SleepTimerState.off.copyWith(fadeOut: fade);
    if (notify) _notify(force: true);
  }

  // ---------------------------------------------------------------------------
  // 内部：设置 / 常亮
  // ---------------------------------------------------------------------------

  void _handleSettingsChanged() {
    if (_disposed) return;
    _evaluateWakelock();
    _maybeUpdateNotificationLyric(force: false);
    // 若当前媒体条目的副标题与设置不一致（例如刚切换歌词通知开关），同步一次。
    try {
      final track = current;
      if (track != null) {
        final target = services.settings.showLyricInNotification
            ? (currentLyricLine ?? track.subtitle)
            : track.subtitle;
        if (target != _lastNotificationSubtitle) {
          _lastNotificationSubtitle = target;
          AudioServiceBootstrap.handler.updateMediaItemSubtitle(
            target.isEmpty ? null : target,
          );
        }
      }
    } catch (_) {}
  }

  void _evaluateWakelock() {
    if (_disposed) return;
    final should = _playing && services.settings.keepScreenOn;
    if (should == _wakelockRequested) return;
    _wakelockRequested = should;
    unawaited(AudioKeepAwake.setEnabled(should));
  }

  // ---------------------------------------------------------------------------
  // 内部：通知栏同步
  // ---------------------------------------------------------------------------

  void _syncHandlerQueue() {
    try {
      final handler = AudioServiceBootstrap.handler;
      handler.syncQueue(
        _queue.map((track) => _mediaItemFor(track)).toList(growable: false),
      );
      handler.syncQueueTitle(
        _queue.isEmpty ? '' : (_currentWork?.title ?? _queue.first.workTitle),
      );
      final track = current;
      handler.syncMediaItem(
        track == null ? null : _mediaItemFor(track, isCurrent: true),
      );
      _syncPlaybackState();
    } catch (error) {
      debugPrint('[playback] 同步通知栏失败: $error');
    }
  }

  MediaItem _mediaItemFor(PlaybackTrack track, {bool isCurrent = false}) {
    final work =
        _workCache[track.workId] ??
        (track.workId == _currentWork?.id ? _currentWork : null);
    var cover = work == null
        ? (track.coverUrl ?? '')
        : services.api.coverUrl(work, size: CoverSize.sam);
    if (cover.isEmpty) cover = track.coverUrl ?? '';
    var resolvedCover = '';
    try {
      resolvedCover = services.api.resolveMediaUrl(cover);
    } catch (_) {
      resolvedCover = cover;
    }
    Uri? artUri = resolvedCover.isEmpty ? null : Uri.tryParse(resolvedCover);
    final trackDuration = track.duration > Duration.zero
        ? track.duration
        : null;
    final currentDuration = isCurrent && _duration > Duration.zero
        ? _duration
        : null;
    final displaySubtitle =
        isCurrent && services.settings.showLyricInNotification
        ? (currentLyricLine ?? track.subtitle)
        : track.subtitle;
    return MediaItem(
      id: '${track.workId}/${track.trackKey}',
      title: track.trackTitle,
      artist: track.workTitle,
      album: track.groupPath.isEmpty ? track.workTitle : track.groupPath,
      duration: currentDuration ?? trackDuration,
      artUri: artUri,
      artHeaders: artUri == null
          ? null
          : services.api.authHeadersFor(artUri.toString()),
      displaySubtitle: displaySubtitle.isEmpty ? null : displaySubtitle,
      extras: <String, dynamic>{
        'workId': track.workId,
        'workNo': track.workNo,
        'workTitle': track.workTitle,
        'trackKey': track.trackKey,
        'trackTitle': track.trackTitle,
        'subtitleUrl': track.subtitleUrl ?? '',
        'localPath': track.localPath ?? '',
      },
    );
  }

  void _syncPlaybackState() {
    try {
      final handler = AudioServiceBootstrap.handler;
      final track = current;
      final controls = track == null
          ? const <MediaControl>[]
          : <MediaControl>[
              MediaControl.skipToPrevious,
              _playing ? MediaControl.pause : MediaControl.play,
              MediaControl.skipToNext,
            ];
      final processing = track == null
          ? AudioProcessingState.idle
          : _hasError
          ? AudioProcessingState.error
          : _loading
          ? AudioProcessingState.loading
          : _buffering
          ? AudioProcessingState.buffering
          : (!_playing && _duration > Duration.zero && _position >= _duration)
          ? AudioProcessingState.completed
          : AudioProcessingState.ready;
      handler.syncPlaybackState(
        PlaybackState(
          processingState: processing,
          playing: _playing && !_hasError,
          controls: controls,
          androidCompactActionIndices: controls.isEmpty
              ? null
              : const <int>[0, 1, 2],
          systemActions: const <MediaAction>{
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
          },
          updatePosition: _position,
          bufferedPosition: _bufferedPosition,
          speed: _speed,
          errorCode: _hasError ? 1 : null,
          errorMessage: _hasError ? _errorMessage : null,
          repeatMode: switch (_repeatMode) {
            RepeatMode.off => AudioServiceRepeatMode.none,
            RepeatMode.one => AudioServiceRepeatMode.one,
            RepeatMode.all => AudioServiceRepeatMode.all,
          },
          shuffleMode: _shuffleEnabled
              ? AudioServiceShuffleMode.all
              : AudioServiceShuffleMode.none,
          queueIndex: (_currentIndex >= 0 && _currentIndex < _queue.length)
              ? _currentIndex
              : null,
        ),
      );
    } catch (error) {
      debugPrint('[playback] 同步播放状态失败: $error');
    }
  }

  void _syncPlaybackStateThrottled() {
    final now = DateTime.now();
    if (now.difference(_lastBufferedSyncAt).inMilliseconds < 1000) return;
    _lastBufferedSyncAt = now;
    _syncPlaybackState();
  }

  // ---------------------------------------------------------------------------
  // 通知 / 生命周期
  // ---------------------------------------------------------------------------

  void _notify({bool force = false}) {
    if (_disposed) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastNotifyAt).inMilliseconds < 220) return;
    _lastNotifyAt = now;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final track = current;
    if (track != null) _reportHistory(track, _position);
    services.settings.removeListener(_handleSettingsChanged);
    services.markerStore.removeListener(_onMarkersChanged);
    try {
      AudioServiceBootstrap.handler.detachDriver(this);
    } catch (_) {}
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _stopHistoryTicker();
    _simTicker?.cancel();
    _simTicker = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    unawaited(AudioKeepAwake.release());
    unawaited(_audioChannelBridge.setMonoEnabled(false));
    unawaited(services.audioChannels.flush());
    unawaited(_store.flush());
    _positionNotifier.dispose();
    _bufferedNotifier.dispose();
    final player = _player;
    _player = null;
    if (player != null) {
      unawaited(() async {
        try {
          await player.dispose();
        } catch (error) {
          debugPrint('[playback] 释放播放器失败: $error');
        }
      }());
    }
    super.dispose();
  }
}
