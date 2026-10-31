import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// 屏幕常亮控制（wakelock_plus 的薄封装）。
///
/// 播放模块根据「正在播放 && 设置 keepScreenOn」开关它；
/// 所有调用都做异常吞没，桌面/无插件环境下不会崩溃。
class AudioKeepAwake {
  AudioKeepAwake._();

  static bool _enabled = false;

  /// 当前是否已请求常亮。
  static bool get isEnabled => _enabled;

  /// 开关屏幕常亮；重复设置相同值会被忽略。
  static Future<void> setEnabled(bool enabled) async {
    if (_enabled == enabled) return;
    _enabled = enabled;
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (error) {
      debugPrint('[audio] 屏幕常亮设置失败（已忽略）: $error');
    }
  }

  /// 释放常亮（dispose 时调用）。
  static Future<void> release() => setEnabled(false);
}
