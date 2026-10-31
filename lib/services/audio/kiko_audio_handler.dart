import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

/// 媒体按钮 / 通知栏 / 锁屏对播放器的回调。
///
/// 播放控制器实现该接口，AudioHandler 只负责把系统事件转发给它，
/// 从而避免 services 层与 state 层互相依赖具体实现。
abstract class AudioPlaybackDriver {
  bool get driverIsPlaying;

  Future<void> driverPlay();

  Future<void> driverPause();

  Future<void> driverSkipToNext();

  Future<void> driverSkipToPrevious();

  Future<void> driverSeek(Duration position);

  Future<void> driverPlayAt(int index);

  Future<void> driverSetSpeed(double speed);

  Future<void> driverSetRepeatMode(AudioServiceRepeatMode mode);

  Future<void> driverSetShuffleMode(bool enabled);

  Future<void> driverStop();
}

/// 应用唯一的 [BaseAudioHandler]。
///
/// 由 [AudioServiceBootstrap] 在 `main()` 中创建并注册；
/// 播放控制器通过 [attachDriver] 绑定实际的播放引擎。
class KikoAudioHandler extends BaseAudioHandler {
  AudioPlaybackDriver? _driver;

  /// 当前是否已绑定播放驱动。
  bool get hasDriver => _driver != null;

  /// 绑定播放驱动（播放控制器创建时调用）。
  void attachDriver(AudioPlaybackDriver driver) {
    _driver = driver;
  }

  /// 解绑播放驱动（播放控制器销毁时调用）。
  void detachDriver(AudioPlaybackDriver driver) {
    if (identical(_driver, driver)) {
      _driver = null;
    }
  }

  // ---------------------------------------------------------------------------
  // 系统事件转发
  // ---------------------------------------------------------------------------

  Future<void> _forward(
    Future<void> Function(AudioPlaybackDriver driver) action, {
    bool driverRequired = true,
  }) async {
    final driver = _driver;
    if (driverRequired && driver == null) return;
    try {
      if (driver != null) await action(driver);
    } catch (error) {
      debugPrint('[audio_handler] 转发系统播放事件失败: $error');
    }
  }

  @override
  Future<void> play() => _forward((driver) => driver.driverPlay());

  @override
  Future<void> pause() => _forward((driver) => driver.driverPause());

  @override
  Future<void> skipToNext() => _forward((driver) => driver.driverSkipToNext());

  @override
  Future<void> skipToPrevious() =>
      _forward((driver) => driver.driverSkipToPrevious());

  @override
  Future<void> skipToQueueItem(int index) =>
      _forward((driver) => driver.driverPlayAt(index));

  @override
  Future<void> seek(Duration position) =>
      _forward((driver) => driver.driverSeek(position));

  @override
  Future<void> setSpeed(double speed) =>
      _forward((driver) => driver.driverSetSpeed(speed));

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _forward((driver) => driver.driverSetRepeatMode(repeatMode));

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) => _forward(
    (driver) => driver.driverSetShuffleMode(
      shuffleMode != AudioServiceShuffleMode.none,
    ),
  );

  @override
  Future<void> stop() => _forward((driver) => driver.driverStop());

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    final driver = _driver;
    if (driver == null) return;
    switch (button) {
      case MediaButton.media:
        if (driver.driverIsPlaying) {
          await _forward((d) => d.driverPause());
        } else {
          await _forward((d) => d.driverPlay());
        }
      case MediaButton.next:
        await _forward((d) => d.driverSkipToNext());
      case MediaButton.previous:
        await _forward((d) => d.driverSkipToPrevious());
    }
  }

  // ---------------------------------------------------------------------------
  // 状态同步（由播放控制器调用）
  // ---------------------------------------------------------------------------

  /// 同步通知栏队列。
  void syncQueue(List<MediaItem> items) {
    queue.add(List<MediaItem>.of(items));
  }

  /// 同步队列标题（通常是作品名）。
  void syncQueueTitle(String title) {
    queueTitle.add(title);
  }

  /// 同步当前媒体条目（标题 / 封面 / extras / 歌词副标题）。
  void syncMediaItem(MediaItem? item) {
    mediaItem.add(item);
  }

  /// 同步播放状态（播放/暂停、缓冲、进度、循环/随机模式等）。
  void syncPlaybackState(PlaybackState state) {
    playbackState.add(state);
  }

  /// 仅更新当前媒体条目的通知副标题（歌词行）。
  void updateMediaItemSubtitle(String? subtitle) {
    final current = mediaItem.valueOrNull;
    if (current == null) return;
    final normalized = (subtitle == null || subtitle.trim().isEmpty)
        ? null
        : subtitle.trim();
    if (current.displaySubtitle == normalized) return;
    mediaItem.add(current.copyWith(displaySubtitle: normalized));
  }
}
