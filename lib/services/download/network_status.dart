import 'package:connectivity_plus/connectivity_plus.dart';

/// 网络类型探测（仅用于「仅 Wi-Fi 下载」开关）。
///
/// - 探测失败时按“允许”处理，避免因系统权限/插件异常导致下载完全不可用；
/// - 测试通过 [isWifiOverride] 注入，不依赖真实网络。
class NetworkStatusProbe {
  NetworkStatusProbe._();

  static Future<bool> Function()? isWifiOverride;

  static Future<bool> isWifi() async {
    final override = isWifiOverride;
    if (override != null) {
      try {
        return await override();
      } catch (_) {
        return true;
      }
    }
    try {
      final results = await Connectivity().checkConnectivity();
      return results.any(
        (result) =>
            result == ConnectivityResult.wifi ||
            result == ConnectivityResult.ethernet,
      );
    } catch (_) {
      return true;
    }
  }
}
