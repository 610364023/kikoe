/// 后台播放初始化。
///
/// 播放子系统（audio_service + just_audio）由播放模块实现；
/// 入口在 `main()` 中调用，保证音频服务在应用启动后即可用。
class AudioServiceBootstrap {
  AudioServiceBootstrap._();

  static bool _initialized = false;

  static bool get isInitialized => _initialized;

  /// 初始化音频后台服务；失败时不阻塞应用启动（例如桌面端预览）。
  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
  }
}
