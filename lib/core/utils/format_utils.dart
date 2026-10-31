/// 各类格式化工具：时长、体积、日期、数字。
library;

import 'dart:math' as math;

import 'package:intl/intl.dart';

class FormatUtils {
  FormatUtils._();

  /// 413.472 -> "06:53"，超过一小时 -> "1:06:53"。
  static String duration(Duration d, {bool showHours = true}) {
    if (d.inMilliseconds < 0) return '00:00';
    final totalSeconds = d.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0 && showHours) {
      return '$hours:${_two(minutes)}:${_two(seconds)}';
    }
    return '${_two(minutes + hours * 60)}:${_two(seconds)}';  }

  /// 秒（double/int）转时长文案。
  static String durationSeconds(num? seconds, {bool showHours = true}) {
    if (seconds == null || seconds <= 0) return '--:--';
    return duration(
      Duration(milliseconds: (seconds * 1000).round()),
      showHours: showHours,
    );
  }

  /// 1:00:00 风格的短时长（用于列表尾部）。
  static String durationShort(num? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final d = Duration(milliseconds: (seconds * 1000).round());
    final hours = d.inHours;
    final minutes = d.inMinutes % 60;
    if (hours > 0) return '$hours小时$minutes分';
    if (minutes > 0) return '$minutes分${d.inSeconds % 60}秒';
    return '${d.inSeconds}秒';
  }

  /// 字节数格式化。
  static String bytes(num? value) {
    if (value == null || value <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = value.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    final digits = size >= 100 || unit == 0 ? 0 : (size >= 10 ? 1 : 2);
    return '${size.toStringAsFixed(digits)} ${units[unit]}';
  }

  /// 下载速度。
  static String speed(double bytesPerSecond) {
    if (bytesPerSecond <= 0) return '';
    return '${bytes(bytesPerSecond)}/s';
  }

  /// 剩余时间估算。
  static String remaining(Duration d) {
    if (d.inSeconds <= 0) return '即将完成';
    if (d.inHours > 0) {
      return '${d.inHours}小时${d.inMinutes % 60}分钟';
    }
    if (d.inMinutes > 0) {
      return '${d.inMinutes}分钟${d.inSeconds % 60}秒';
    }
    return '${d.inSeconds}秒';
  }

  static final Map<String, DateFormat> _dateCache = {};

  static DateFormat _format(String pattern) =>
      _dateCache.putIfAbsent(pattern, () => DateFormat(pattern));

  /// 解析 "2024-05-01" / ISO 时间。
  static DateTime? parseDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final value = raw.trim();
    try {
      return DateTime.parse(value);
    } catch (_) {
      try {
        return _format('yyyy-MM-dd').parseStrict(value);
      } catch (_) {
        return null;
      }
    }
  }

  static String date(String? raw, {String pattern = 'yyyy-MM-dd'}) {
    final parsed = parseDate(raw);
    if (parsed == null) return raw ?? '';
    return _format(pattern).format(parsed.toLocal());
  }

  /// 相对时间："3 分钟前"。
  static String relative(String? raw) {
    final parsed = parseDate(raw);
    if (parsed == null) return raw ?? '';
    final diff = DateTime.now().difference(parsed.toLocal());
    if (diff.inSeconds < 60) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    if (diff.inDays < 365) return '${diff.inDays ~/ 30} 个月前';
    return date(raw);
  }

  /// 销量/评价数：1.2万。
  static String count(num? value) {
    if (value == null) return '0';
    final v = value.toDouble();
    if (v >= 10000) {
      return '${(v / 10000).toStringAsFixed(1)}万';
    }
    return NumberFormat.decimalPattern('zh').format(value.round());
  }

  /// 评分：4.5。
  static String rating(num? value) {
    if (value == null || value <= 0) return '--';
    return value.toDouble().toStringAsFixed(2);
  }

  /// 价格（DLsite 点数）。
  static String price(num? value) {
    if (value == null || value <= 0) return '免费';
    return '¥${NumberFormat.decimalPattern('zh').format(value.round())}';
  }

  /// 进度百分比，0-100。
  static int percent(double ratio) =>
      (ratio.clamp(0.0, 1.0) * 100).round();

  static String percentText(double ratio) => '${percent(ratio)}%';

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// 把秒数向下取整到最近的 5 秒（用于显示）。
  static int floorSeconds(num seconds) =>
      math.max(0, seconds.toInt());
}
