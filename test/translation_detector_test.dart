import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/translation/translation_language_detector.dart';
import 'package:kikoe/services/translation/translation_models.dart';

void main() {
  group('looksChinese', () {
    test('常见中文（含标点/换行）判定为已是中文', () {
      expect(TranslationLanguageDetector.looksChinese('你好，这是中文台本。'), isTrue);
      expect(
        TranslationLanguageDetector.looksChinese('第一段\n第二段：今天也要加油！'),
        isTrue,
      );
    });

    test('日文（含假名）不判为中文', () {
      expect(TranslationLanguageDetector.looksChinese('こんにちは'), isFalse);
      expect(TranslationLanguageDetector.looksChinese('漢字とひらがな'), isFalse);
      expect(TranslationLanguageDetector.looksChinese('カタカナ'), isFalse);
    });

    test('韩文不判为中文', () {
      expect(TranslationLanguageDetector.looksChinese('안녕하세요'), isFalse);
    });

    test('英文不判为中文', () {
      expect(TranslationLanguageDetector.looksChinese('Hello world'), isFalse);
    });

    test('CJK 占比不足 30% 时不判为中文', () {
      expect(
        TranslationLanguageDetector.looksChinese('中文abc def ghi jkl mno pqr'),
        isFalse,
      );
    });

    test('空字符串返回 false', () {
      expect(TranslationLanguageDetector.looksChinese(''), isFalse);
      expect(TranslationLanguageDetector.looksChinese('   '), isFalse);
    });
  });

  group('looksJapanese', () {
    test('含假名（平假名 / 片假名 / 半角）判定为日文', () {
      expect(TranslationLanguageDetector.looksJapanese('こんにちは'), isTrue);
      expect(TranslationLanguageDetector.looksJapanese('テスト'), isTrue);
      expect(TranslationLanguageDetector.looksJapanese('ｺﾝﾆﾁﾊ'), isTrue);
      expect(TranslationLanguageDetector.looksJapanese('時々'), isTrue);
    });

    test('纯汉字 / 英文不判为日文', () {
      expect(TranslationLanguageDetector.looksJapanese('中文汉字'), isFalse);
      expect(TranslationLanguageDetector.looksJapanese('Hello'), isFalse);
      expect(TranslationLanguageDetector.looksJapanese(''), isFalse);
    });
  });

  group('looksEnglish', () {
    test('ASCII 占比 ≥ 80% 判为英文', () {
      expect(TranslationLanguageDetector.looksEnglish('Hello, world!'), isTrue);
      expect(TranslationLanguageDetector.looksEnglish('ASMR 123'), isTrue);
      expect(TranslationLanguageDetector.looksEnglish('123456'), isTrue);
    });

    test('中文 / 日文不判为英文', () {
      expect(TranslationLanguageDetector.looksEnglish('你好世界'), isFalse);
      expect(TranslationLanguageDetector.looksEnglish('こんにちは'), isFalse);
      expect(TranslationLanguageDetector.looksEnglish('Hello 你好世界'), isFalse);
      // 英文占绝对多数时视为英文（≥80%）。
      expect(
        TranslationLanguageDetector.looksEnglish('Hello world 你好'),
        isTrue,
      );
    });

    test('空字符串返回 false', () {
      expect(TranslationLanguageDetector.looksEnglish(''), isFalse);
    });
  });

  group('isTargetLanguage 调度', () {
    test('中文目标：中文跳过、日文不跳过', () {
      expect(
        TranslationLanguageDetector.isTargetLanguage(
          '这是中文',
          TranslationLanguage.zhCN,
        ),
        isTrue,
      );
      expect(
        TranslationLanguageDetector.isTargetLanguage(
          'これは日本語',
          TranslationLanguage.zhCN,
        ),
        isFalse,
      );
    });

    test('繁体目标：简体中文也视为已是中文（不重复翻译）', () {
      expect(
        TranslationLanguageDetector.isTargetLanguage(
          '这是已经写好的中文',
          TranslationLanguage.zhTW,
        ),
        isTrue,
      );
    });

    test('日文目标：含假名即跳过', () {
      expect(
        TranslationLanguageDetector.isTargetLanguage(
          'これは日本語',
          TranslationLanguage.ja,
        ),
        isTrue,
      );
      expect(
        TranslationLanguageDetector.isTargetLanguage(
          '中文汉字',
          TranslationLanguage.ja,
        ),
        isFalse,
      );
    });

    test('英文目标：英文跳过、日文不跳过', () {
      expect(
        TranslationLanguageDetector.isTargetLanguage(
          'Hello there',
          TranslationLanguage.en,
        ),
        isTrue,
      );
      expect(
        TranslationLanguageDetector.isTargetLanguage(
          'こんにちは',
          TranslationLanguage.en,
        ),
        isFalse,
      );
    });
  });
}
