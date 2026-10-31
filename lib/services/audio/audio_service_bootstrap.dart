import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import 'kiko_audio_handler.dart';

/// 后台播放初始化。
///
/// 在 `main()` 中调用：注册 [KikoAudioHandler]，让 Android 通知栏 / 锁屏
/// 媒体控制、耳机线控与后台播放可用。
///
/// 桌面端（Windows/Linux）没有 audio_service / just_audio 的原生实现，
/// 初始化失败时静默降级（[serviceAvailable] = false），不影响应用启动与 UI。
class AudioServiceBootstrap {
  AudioServiceBootstrap._();

  static bool _initialized = false;
  static bool _serviceAvailable = false;
  static KikoAudioHandler? _handler;

  /// 是否已经尝试过初始化（无论成功与否）。
  static bool get isInitialized => _initialized;

  /// 后台音频服务是否可用（桌面端通常为 false）。
  static bool get serviceAvailable => _serviceAvailable;

  /// 全局唯一的 AudioHandler。
  ///
  /// 即使初始化失败也会返回一个本地实例，保证播放控制器可以安全地
  /// 同步 [PlaybackState] / [MediaItem] 而不必判空。
  static KikoAudioHandler get handler => _handler ??= KikoAudioHandler();

  /// 初始化音频后台服务；失败时不阻塞应用启动（例如桌面端预览）。
  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      _handler = await AudioService.init<KikoAudioHandler>(
        builder: () => _handler ??= KikoAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.kikoe.kikoe.playback',
          androidNotificationChannelName: 'Kikoe 播放',
          androidNotificationChannelDescription: '后台播放与媒体控制',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          androidShowNotificationBadge: false,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
          fastForwardInterval: Duration(seconds: 15),
          rewindInterval: Duration(seconds: 15),
        ),
      );
      _serviceAvailable = true;
      debugPrint('[audio] AudioService 初始化完成');
    } catch (error) {
      _handler ??= KikoAudioHandler();
      _serviceAvailable = false;
      debugPrint('[audio] AudioService 不可用，已降级为无后台服务模式: $error');
    }
  }
}
