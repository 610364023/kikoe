import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 原生音频声道控制桥接（Android ExoPlayer `MonoDownmixAudioProcessor`）。
///
/// 桌面端（Windows / Linux）或无原生通道的测试环境自动降级为空实现。
class AudioChannelBridge {
  AudioChannelBridge({Future<void> Function(bool enabled)? onSetMonoEnabled})
    : _onSetMonoEnabled = onSetMonoEnabled;

  static const MethodChannel _channel = MethodChannel('kikoe/audio_channel');

  final Future<void> Function(bool enabled)? _onSetMonoEnabled;

  Future<void> setMonoEnabled(bool enabled) async {
    final custom = _onSetMonoEnabled;
    if (custom != null) {
      await custom(enabled);
      return;
    }
    try {
      await _channel.invokeMethod<void>('setMonoEnabled', <String, Object>{
        'enabled': enabled,
      });
    } on MissingPluginException {
      // 桌面端与单元测试环境未注册原生通道，静默忽略。
    } on PlatformException catch (error) {
      debugPrint('[audio_channel] 设置声道合并失败（已忽略）: $error');
    }
  }
}
