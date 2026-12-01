import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/state/playback/playback_controller.dart';

import 'test_data.dart';

/// 不依赖 just_audio / audio_service 的播放控制器假实现。
///
/// 仅维护内存状态：播放/暂停、队列、进度、歌词、定时与 A-B 循环，
/// 所有异步方法立即完成，便于 widget 测试断言 UI。
class FakePlaybackController extends PlaybackController {
  FakePlaybackController({required this.services});

  final AppServices services;

  // ---- 可被测试直接摆弄的内部状态 ----
  PlaybackTrack? _current;
  List<PlaybackTrack> _queue = <PlaybackTrack>[];
  int _currentIndex = -1;
  bool _playing = false;
  bool _buffering = false;
  bool _loading = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier<Duration>(
    Duration.zero,
  );
  final ValueNotifier<Duration> _bufferedNotifier = ValueNotifier<Duration>(
    Duration.zero,
  );
  double _speed = 1;
  double _volume = 1;
  bool _hasError = false;
  String? _errorMessage;
  RepeatMode _repeatMode = RepeatMode.all;
  bool _shuffle = false;
  SleepTimerState _sleepTimer = SleepTimerState.off;
  AbLoopState _abLoop = AbLoopState.off;
  Work? _currentWork;
  SubtitleDocument? _lyric;
  SubtitleDocument? _subtitleLyric;
  SubtitleDocument? _asrLyric;
  LyricSource _lyricSource = LyricSource.none;
  bool _monoChannelEnabled = false;
  final Map<int, Work> _works = {};

  // ---- 调用记录，便于交互断言 ----
  final List<String> calls = [];
  Work? lastWork;
  List<PlayableTrack> lastTracks = const [];

  @override
  KikoeruApi get api => services.api;

  @override
  SubtitleRepository get subtitles => services.subtitles;

  @override
  PlaybackTrack? get current => _current;

  @override
  List<PlaybackTrack> get queue => List.unmodifiable(_queue);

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
  Duration get duration => _duration;

  @override
  Duration get bufferedPosition => _buffered;

  @override
  ValueListenable<Duration> get bufferedPositionListenable => _bufferedNotifier;

  void _syncProgressNotifiers() {
    if (_positionNotifier.value != _position) {
      _positionNotifier.value = _position;
    }
    if (_bufferedNotifier.value != _buffered) {
      _bufferedNotifier.value = _buffered;
    }
  }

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
  bool get shuffleEnabled => _shuffle;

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
  bool get hasLyric => _lyric != null;

  /// 可选歌词来源（测试可覆盖）。
  List<LyricSource> lyricSources = const [
    LyricSource.subtitle,
    LyricSource.asr,
    LyricSource.none,
  ];

  @override
  Future<List<LyricSource>> availableLyricSources() async =>
      List.of(lyricSources);

  @override
  Future<void> selectLyricSource(LyricSource source) async {
    calls.add('selectLyricSource:${source.name}');
    _lyricSource = source;
    switch (source) {
      case LyricSource.none:
        _lyric = null;
      case LyricSource.subtitle:
        _lyric = _subtitleLyric;
      case LyricSource.asr:
        _lyric = _asrLyric;
      case LyricSource.asrTranslated:
        _lyric = _asrLyric;
      case LyricSource.local:
        _lyric = _subtitleLyric ?? _asrLyric;
    }
    notifyListeners();
  }

  @override
  Duration get totalDuration =>
      _queue.fold(Duration.zero, (sum, t) => sum + t.duration);

  // ---------------------------------------------------------------------------
  // 测试辅助：直接设置状态
  // ---------------------------------------------------------------------------

  /// 一次性设置当前曲目 / 队列 / 进度等（自动通知监听者）。
  void seed({
    PlaybackTrack? current,
    List<PlaybackTrack>? queue,
    int? currentIndex,
    bool? playing,
    bool? buffering,
    bool? loading,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    double? speed,
    double? volume,
    bool? hasError,
    String? errorMessage,
    RepeatMode? repeatMode,
    bool? shuffle,
    SleepTimerState? sleepTimer,
    AbLoopState? abLoop,
    Work? currentWork,
    SubtitleDocument? lyric,
    LyricSource? lyricSource,
  }) {
    if (current != null) _current = current;
    if (queue != null) _queue = List.of(queue);
    if (currentIndex != null) _currentIndex = currentIndex;
    if (playing != null) _playing = playing;
    if (buffering != null) _buffering = buffering;
    if (loading != null) _loading = loading;
    if (position != null) _position = position;
    if (duration != null) _duration = duration;
    if (buffered != null) _buffered = buffered;
    if (speed != null) _speed = speed;
    if (volume != null) _volume = volume;
    if (hasError != null) _hasError = hasError;
    if (errorMessage != null) _errorMessage = errorMessage;
    if (repeatMode != null) _repeatMode = repeatMode;
    if (shuffle != null) _shuffle = shuffle;
    if (sleepTimer != null) _sleepTimer = sleepTimer;
    if (abLoop != null) _abLoop = abLoop;
    if (currentWork != null) _currentWork = currentWork;
    if (lyric != null) _lyric = lyric;
    if (lyricSource != null) _lyricSource = lyricSource;
    _syncProgressNotifiers();
    notifyListeners();
  }

  /// 便捷：用一条假曲目 + 歌词初始化，供播放页 / 迷你播放器测试。
  void seedPlayingTrack({
    bool withLyric = true,
    PlaybackTrack? track,
    SubtitleDocument? lyric,
  }) {
    final current = track ?? TestData.playbackTrack();
    _queue = TestData.playbackQueue();
    _current = current;
    _currentIndex = 0;
    _duration = current.duration;
    _position = const Duration(seconds: 2);
    _buffered = const Duration(seconds: 30);
    _playing = true;
    _subtitleLyric = lyric ?? (withLyric ? TestData.lyric() : null);
    _asrLyric = null;
    _lyric = _subtitleLyric;
    _lyricSource = withLyric ? LyricSource.subtitle : LyricSource.none;
    _currentWork = TestData.work(0);
    _works[current.workId] = TestData.work(0);
    _syncProgressNotifiers();
    notifyListeners();
  }

  void push() => notifyListeners();

  void fail(String message) {
    _hasError = true;
    _errorMessage = message;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 播放控制（内存实现）
  // ---------------------------------------------------------------------------

  @override
  Future<void> playWork(
    Work work,
    List<PlayableTrack> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    calls.add('playWork');
    lastWork = work;
    lastTracks = tracks;
    _currentWork = work;
    _works[work.id] = work;
    _queue = [
      for (final track in tracks)
        buildPlaybackTrack(
          work: work,
          playableTrack: track,
          trackCount: tracks.length,
          coverUrl: work.coverUrl,
        ),
    ];
    if (_queue.isEmpty) {
      _current = null;
      _currentIndex = -1;
    } else {
      _currentIndex = startIndex.clamp(0, _queue.length - 1);
      _current = _queue[_currentIndex];
      _duration = _current!.duration;
    }
    _playing = _queue.isNotEmpty;
    _position = Duration.zero;
    _shuffle = shuffle;
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> playQueue(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
    bool play = true,
  }) async {
    calls.add('playQueue');
    _queue = List.of(tracks);
    if (_queue.isEmpty) {
      _current = null;
      _currentIndex = -1;
      _playing = false;
    } else {
      _currentIndex = startIndex.clamp(0, _queue.length - 1);
      _current = _queue[_currentIndex];
      _duration = _current!.duration;
      _playing = play;
    }
    _position = Duration.zero;
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> playNow(PlaybackTrack track) async {
    calls.add('playNow');
    final existing = _queue.indexWhere((t) => t.trackKey == track.trackKey);
    if (existing >= 0) {
      _currentIndex = existing;
    } else {
      final insertAt = (_currentIndex < 0 ? 0 : _currentIndex + 1).clamp(
        0,
        _queue.length,
      );
      _queue.insert(insertAt, track);
      _currentIndex = insertAt;
    }
    _current = track;
    _duration = track.duration;
    _position = Duration.zero;
    _playing = true;
    _works[track.workId] ??= TestData.work(0, id: track.workId);
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> togglePlay() async {
    calls.add('togglePlay');
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> next() async {
    calls.add('next');
    if (_queue.isEmpty) return;
    _currentIndex = _currentIndex < 0 ? 0 : (_currentIndex + 1) % _queue.length;
    _current = _queue[_currentIndex];
    _duration = _current!.duration;
    _position = Duration.zero;
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> previous({bool fromUser = true}) async {
    calls.add('previous');
    if (_queue.isEmpty) return;
    _currentIndex = _currentIndex <= 0 ? _queue.length - 1 : _currentIndex - 1;
    _current = _queue[_currentIndex];
    _duration = _current!.duration;
    _position = Duration.zero;
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inMilliseconds}');
    _position = position;
    _syncProgressNotifiers();
  }

  @override
  Future<void> setSpeed(double value) async {
    calls.add('setSpeed:$value');
    _speed = value;
    notifyListeners();
  }

  @override
  Future<void> setVolume(double value) async {
    calls.add('setVolume:$value');
    _volume = value;
    notifyListeners();
  }

  @override
  Future<void> setRepeatMode(RepeatMode mode) async {
    calls.add('setRepeatMode:${mode.name}');
    _repeatMode = mode;
    notifyListeners();
  }

  @override
  Future<void> toggleShuffle() async {
    calls.add('toggleShuffle');
    _shuffle = !_shuffle;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _playing = false;
    _position = Duration.zero;
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> playAt(int index) async {
    calls.add('playAt:$index');
    if (index < 0 || index >= _queue.length) return;
    _currentIndex = index;
    _current = _queue[index];
    _duration = _current!.duration;
    _position = Duration.zero;
    _playing = true;
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> reloadLyric() async {
    calls.add('reloadLyric');
  }

  // ---------------------------------------------------------------------------
  // 队列管理
  // ---------------------------------------------------------------------------

  void _insertNext(PlaybackTrack track) {
    final insertAt = (_currentIndex < 0 ? 0 : _currentIndex + 1).clamp(
      0,
      _queue.length,
    );
    _queue.insert(insertAt, track);
    notifyListeners();
  }

  @override
  Future<void> addNext(PlaybackTrack track) async {
    calls.add('addNext');
    _insertNext(track);
  }

  @override
  Future<void> addToQueue(PlaybackTrack track) async {
    calls.add('addToQueue');
    _queue.add(track);
    notifyListeners();
  }

  @override
  Future<void> addAllNext(List<PlaybackTrack> tracks) async {
    calls.add('addAllNext:${tracks.length}');
    final insertAt = (_currentIndex < 0 ? 0 : _currentIndex + 1).clamp(
      0,
      _queue.length,
    );
    _queue.insertAll(insertAt, tracks);
    notifyListeners();
  }

  @override
  Future<void> addAllToQueue(List<PlaybackTrack> tracks) async {
    calls.add('addAllToQueue:${tracks.length}');
    _queue.addAll(tracks);
    notifyListeners();
  }

  @override
  Future<void> removeAt(int index) async {
    calls.add('removeAt:$index');
    if (index < 0 || index >= _queue.length) return;
    _queue.removeAt(index);
    if (_queue.isEmpty) {
      _current = null;
      _currentIndex = -1;
      _playing = false;
    } else if (index < _currentIndex) {
      _currentIndex--;
    } else if (index == _currentIndex) {
      _currentIndex = _currentIndex.clamp(0, _queue.length - 1);
      _current = _queue[_currentIndex];
    }
    notifyListeners();
  }

  @override
  Future<void> move(int oldIndex, int newIndex) async {
    calls.add('move:$oldIndex->$newIndex');
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    // 与真实 KikoPlaybackController.move 一致：ReorderableListView 的
    // newIndex 是「移除前」的插入位，向下拖动时需要先 -1。
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, _queue.length - 1);
    if (target == oldIndex) return;
    final track = _queue.removeAt(oldIndex);
    _queue.insert(target, track);
    final currentKey = _current?.trackKey;
    if (currentKey != null) {
      _currentIndex = _queue.indexWhere((t) => t.trackKey == currentKey);
    }
    notifyListeners();
  }

  @override
  Future<void> clearQueue() async {
    calls.add('clearQueue');
    _queue = <PlaybackTrack>[];
    _current = null;
    _currentIndex = -1;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> enqueueWork(
    Work work,
    List<PlayableTrack> tracks, {
    bool next = false,
  }) async {
    calls.add('enqueueWork:${next ? 'next' : 'tail'}');
    final items = [
      for (final track in tracks)
        buildPlaybackTrack(work: work, playableTrack: track),
    ];
    if (next) {
      await addAllNext(items);
    } else {
      await addAllToQueue(items);
    }
  }

  // ---------------------------------------------------------------------------
  // 定时关闭 / A-B 循环
  // ---------------------------------------------------------------------------

  @override
  void setSleepTimer(SleepTimerMode mode, {Duration? duration, bool? fadeOut}) {
    calls.add('setSleepTimer:${mode.name}');
    _sleepTimer = SleepTimerState(
      mode: mode,
      remaining: duration,
      endsAt: duration == null ? null : DateTime.now().add(duration),
      fadeOut: fadeOut ?? true,
    );
    notifyListeners();
  }

  @override
  void cancelSleepTimer() {
    calls.add('cancelSleepTimer');
    _sleepTimer = SleepTimerState.off;
    notifyListeners();
  }

  @override
  void markLoopPointA() {
    calls.add('markLoopPointA');
    _abLoop = _abLoop.copyWith(a: _position);
    notifyListeners();
  }

  @override
  void markLoopPointB() {
    calls.add('markLoopPointB');
    _abLoop = _abLoop.copyWith(b: _position);
    notifyListeners();
  }

  @override
  void setLoopPointA(Duration? value) {
    calls.add('setLoopPointA');
    _abLoop = _abLoop.copyWith(a: value, clearA: value == null);
    notifyListeners();
  }

  @override
  void setLoopPointB(Duration? value) {
    calls.add('setLoopPointB');
    _abLoop = _abLoop.copyWith(b: value, clearB: value == null);
    notifyListeners();
  }

  @override
  void clearAbLoop() {
    calls.add('clearAbLoop');
    _abLoop = AbLoopState.off;
    notifyListeners();
  }

  @override
  void setAbLoopEnabled(bool enabled) {
    calls.add('setAbLoopEnabled:$enabled');
    _abLoop = _abLoop.copyWith(enabled: enabled);
    notifyListeners();
  }

  /// 当前曲目对应的作品（供详情页等查找）。
  Work? workFor(int workId) => _works[workId];

  // ---------------------------------------------------------------------------
  // 标记（点 / 段时间）
  // ---------------------------------------------------------------------------

  int _markerSeq = 0;

  @override
  MarkerStore get markerStore => services.markerStore;

  @override
  List<PlaybackMarker> get markers {
    final track = _current;
    if (track == null) return const [];
    return markerStore.forTrack(track.workId, track.trackKey);
  }

  @override
  List<PlaybackMarker> get workMarkers {
    final work = _currentWork;
    if (work == null) return const [];
    return markerStore.forWork(work.id);
  }

  PlaybackMarker _buildMarker({
    required MarkerKind kind,
    required String name,
    required Duration start,
    Duration? end,
  }) {
    final track = _current!;
    final work = _currentWork!;
    _markerSeq++;
    return PlaybackMarker(
      id: 'marker-$_markerSeq',
      workId: work.id,
      workTitle: work.title,
      trackKey: track.trackKey,
      trackTitle: track.trackTitle,
      kind: kind,
      name: name.trim().isEmpty
          ? (kind == MarkerKind.point ? '标记点' : '标记时间段')
          : name.trim(),
      start: start,
      end: end,
      createdAt: DateTime(2026, 1, 1, 12),
    );
  }

  @override
  Future<PlaybackMarker?> savePointMarker(String name) async {
    calls.add('savePointMarker:$name');
    if (_current == null || _currentWork == null) return null;
    final marker = _buildMarker(
      kind: MarkerKind.point,
      name: name,
      start: _abLoop.a ?? _position,
    );
    await markerStore.add(marker);
    notifyListeners();
    return marker;
  }

  @override
  Future<PlaybackMarker?> saveSegmentMarker(String name) async {
    calls.add('saveSegmentMarker:$name');
    final a = _abLoop.a;
    final b = _abLoop.b;
    if (_current == null || _currentWork == null || a == null || b == null) {
      return null;
    }
    if (b <= a) return null;
    final marker = _buildMarker(
      kind: MarkerKind.segment,
      name: name,
      start: a,
      end: b,
    );
    await markerStore.add(marker);
    notifyListeners();
    return marker;
  }

  @override
  Future<void> applyMarkerLoop(PlaybackMarker marker) async {
    calls.add('applyMarkerLoop:${marker.id}');
    if (marker.isSegment) {
      setLoopPointA(marker.start);
      setLoopPointB(marker.end);
      setAbLoopEnabled(true);
      await seek(marker.start);
    } else {
      await seek(marker.start);
    }
  }

  @override
  Future<void> playPersistentTracks(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
  }) async {
    calls.add('playPersistentTracks:$startIndex');
    if (tracks.isEmpty) return;
    _queue = List.of(tracks);
    _currentIndex = startIndex.clamp(0, tracks.length - 1);
    _current = _queue[_currentIndex];
    _position = Duration.zero;
    _duration = _current!.duration;
    _playing = true;
    _syncProgressNotifiers();
    notifyListeners();
  }

  @override
  Future<void> deleteMarker(String id) async {
    calls.add('deleteMarker:$id');
    await markerStore.remove(id);
    notifyListeners();
  }

  @override
  Future<void> renameMarker(String id, String name) async {
    calls.add('renameMarker:$id:$name');
    await markerStore.rename(id, name);
    notifyListeners();
  }

  @override
  bool get monoChannelEnabled => _monoChannelEnabled;

  @override
  Future<void> setMonoChannelEnabled(bool enabled) async {
    calls.add('setMonoChannelEnabled:$enabled');
    _monoChannelEnabled = enabled;
    final track = _current;
    if (track != null) {
      await services.audioChannels.setMonoForTrack(track, enabled);
    }
    notifyListeners();
  }

  @override
  Future<String?> exportMarkers() async {
    calls.add('exportMarkers');
    final work = _currentWork;
    if (work == null) return null;
    return markerStore.exportToFile(workId: work.id);
  }

  @override
  void dispose() {
    _positionNotifier.dispose();
    _bufferedNotifier.dispose();
    super.dispose();
  }
}
