/// RJ / BJ / VJ 作品编号相关工具。
library;

class RjUtils {
  RjUtils._();

  /// 支持的厂牌前缀：DLsite(RJ/RE/BJ/VJ)、Manga(RG)、GyaO(GE) 等。
  static final RegExp _codePattern = RegExp(
    r'^(RJ|BJ|VJ|RE|RG|GE)\d{6,8}$',
    caseSensitive: false,
  );

  /// 从任意文本中提取作品编号，例如 "RJ01707990 复仇" -> "RJ01707990"。
  static final RegExp _extractPattern = RegExp(
    r'(RJ|BJ|VJ|RE|RG|GE)(\d{6,8})',
    caseSensitive: false,
  );

  static String? extract(String? text) {
    if (text == null || text.isEmpty) return null;
    final match = _extractPattern.firstMatch(text);
    if (match == null) return null;
    return '${match.group(1)!.toUpperCase()}${match.group(2)!}';
  }

  static bool isWorkCode(String? text) {
    if (text == null) return false;
    return _codePattern.hasMatch(text.trim());
  }

  /// 仅保留数字部分。
  static int? codeToId(String? code) {
    if (code == null) return null;
    final match = RegExp(r'\d{6,8}').firstMatch(code);
    if (match == null) return null;
    return int.tryParse(match.group(0)!);
  }

  /// "1707990" -> "RJ01707990"（8 位补零）。
  static String idToCode(int id, {String prefix = 'RJ'}) {
    final raw = id.toString();
    final digits = raw.length >= 8 ? raw : raw.padLeft(8, '0');
    return '$prefix$digits';
  }

  /// 归一化用户输入：去除空格、统一大写。
  static String normalize(String input) =>
      input.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase();
}
