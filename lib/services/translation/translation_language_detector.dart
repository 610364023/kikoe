import 'translation_models.dart';

/// 「文本是否已经是目标语言」的本地检测。
///
/// 用于翻译前短路：已经是目标语言的文本不发起网络请求，直接显示原文。
///
/// 规则（与任务约定一致）：
/// - 目标中文（简体 / 繁体）：不含日文假名、不含韩文，且汉字占非空白字符比例 ≥ 30%；
/// - 目标日文：包含假名（含半角假名与「々」）；
/// - 目标英文：ASCII 字符占非空白字符比例 ≥ 80%。
class TranslationLanguageDetector {
  TranslationLanguageDetector._();

  /// 判断 [text] 是否已经是 [target] 语言。
  static bool isTargetLanguage(String text, TranslationLanguage target) {
    final value = text.trim();
    if (value.isEmpty) return false;
    return switch (target) {
      TranslationLanguage.zhCN ||
      TranslationLanguage.zhTW => looksChinese(value),
      TranslationLanguage.ja => looksJapanese(value),
      TranslationLanguage.en => looksEnglish(value),
    };
  }

  /// 是否看起来已经是中文（简体 / 繁体均可）。
  static bool looksChinese(String text) {
    final value = text.trim();
    if (value.isEmpty) return false;
    if (_kana.hasMatch(value)) return false;
    if (_hangul.hasMatch(value)) return false;
    var total = 0;
    var han = 0;
    var nonAscii = 0;
    for (final rune in value.runes) {
      if (_isWhitespace(rune)) continue;
      total++;
      if (_isHan(rune)) han++;
      if (rune >= 0x80) nonAscii++;
    }
    if (total == 0 || han == 0) return false;
    if (han / total >= 0.3) return true;
    // 文档类文本（如带时间戳/编号的台本）ASCII 占比很高，但非 ASCII 字符
    // 几乎全是汉字时同样视为中文，避免把中文台本再送去翻译。
    return han >= 8 && nonAscii > 0 && han / nonAscii >= 0.9;
  }

  /// 是否包含日文假名（视为已经是日文）。
  static bool looksJapanese(String text) => _kana.hasMatch(text);

  /// ASCII 占比 ≥ 80% 视为已经是英文。
  static bool looksEnglish(String text) {
    var total = 0;
    var ascii = 0;
    for (final rune in text.runes) {
      if (_isWhitespace(rune)) continue;
      total++;
      if (rune < 0x80) ascii++;
    }
    if (total == 0) return false;
    return ascii / total >= 0.8;
  }

  // ---------------------------------------------------------------------------
  // 内部
  // ---------------------------------------------------------------------------

  /// 平假名、片假名（含半角）、长音符与「々」。
  static final RegExp _kana = RegExp(
    r'[\u3040-\u30FF\u31F0-\u31FF\uFF66-\uFF9D\u3005]',
  );

  /// 韩文（谚文音节、字母、兼容字母）。
  static final RegExp _hangul = RegExp(
    r'[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F]',
  );

  static bool _isHan(int rune) =>
      (rune >= 0x4E00 && rune <= 0x9FFF) ||
      (rune >= 0x3400 && rune <= 0x4DBF) ||
      (rune >= 0xF900 && rune <= 0xFAFF);

  static bool _isWhitespace(int rune) =>
      rune == 0x20 || rune == 0x09 || rune == 0x0A || rune == 0x0D;
}
