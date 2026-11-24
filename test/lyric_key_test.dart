import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/lyric_key.dart';

void main() {
  group('LyricKey', () {
    test('stemOf 去掉音频/字幕扩展名，保留无扩展名标题', () {
      expect(LyricKey.stemOf('01 トラック.mp3'), '01 トラック');
      expect(LyricKey.stemOf('01 トラック.WAV'), '01 トラック');
      expect(LyricKey.stemOf('01 トラック'), '01 トラック');
      expect(LyricKey.stemOf('01. トラック'), '01. トラック');
      expect(LyricKey.stemOf('file.v2.mp3'), 'file.v2');
      expect(LyricKey.stemOf('  '), '');
    });

    test('normalize 同主文件名不同后缀/大小写/空白得到同一 key', () {
      final expected = LyricKey.normalize('01 Track  Name.wav');
      expect(expected, '01 track name');
      expect(LyricKey.normalize('01 track name.mp3'), expected);
      expect(LyricKey.normalize('01  TRACK NAME.FLAC'), expected);
      expect(LyricKey.normalize('01 Track Name.vtt'), expected);
      expect(LyricKey.normalize('01 Track Name'), expected);
    });

    test('主文件名含点号：只在最后一个点后的可识别扩展名前切分', () {
      // `foo.bar.mp3` 的主文件名是 `foo.bar`，不能按第一个点切成 `foo`。
      expect(LyricKey.stemOf('foo.bar.mp3'), 'foo.bar');
      expect(LyricKey.stemOf('foo.bar.WAV'), 'foo.bar');
      expect(LyricKey.stemOf('foo.bar'), 'foo.bar');
      expect(LyricKey.normalize('foo.bar.mp3'), 'foo.bar');
      expect(LyricKey.normalize('foo.bar'), 'foo.bar');
      // 同主文件名不同后缀共享同一 key。
      expect(
        LyricKey.normalize('Foo.Bar.mp3'),
        LyricKey.normalize('foo.bar.wav'),
      );
      expect(LyricKey.normalize('foo.bar.vtt'), 'foo.bar');
      // 非扩展名的点号后缀原样保留。
      expect(LyricKey.stemOf('01. トラック'), '01. トラック');
      expect(LyricKey.normalize('第1話.2'), '第1話.2');
      expect(LyricKey.normalize('file.v2'), 'file.v2');
    });

    test('normalize 幂等：播放页与 ASR 由展示名/文件名算出的 key 一致', () {
      for (final title in <String>[
        'foo.bar.mp3',
        'foo.bar',
        '01 Track Name.wav',
        '01  TRACK NAME.FLAC',
        'file.v2',
        '01. トラック',
        '第1話.2',
        '01  Track  Name',
      ]) {
        final key = LyricKey.normalize(title);
        expect(LyricKey.normalize(key), key, reason: title);
      }
    });

    test('扩展名识别', () {
      expect(LyricKey.extensionOf('a.MP3'), 'mp3');
      expect(LyricKey.extensionOf('a.b.c'), 'c');
      expect(LyricKey.extensionOf('noext'), '');
      expect(LyricKey.extensionOf('01. 标题'), '');
      expect(LyricKey.isAudioFileName('x.wav'), isTrue);
      expect(LyricKey.isAudioFileName('x.vtt'), isFalse);
      expect(LyricKey.isSubtitleFileName('x.SRT'), isTrue);
    });

    test('storageToken 安全化非法字符并保留中文', () {
      expect(LyricKey.storageToken('a/b:c*d?e'), 'a_b_c_d_e');
      expect(LyricKey.storageToken('第1轨 测试'), '第1轨 测试');
      expect(LyricKey.storageToken(''), 'track');
      expect(LyricKey.storageToken('  ..  '), 'track');
      final long = 'あ' * 200;
      final token = LyricKey.storageToken(long);
      expect(token.length, lessThan(100));
      expect(token, isNot(equals(LyricKey.storageToken('${long}x'))));
    });

    test('fileNameWithExtension 使用展示主文件名', () {
      expect(LyricKey.fileNameWithExtension('01 标题.mp3', 'lrc'), '01 标题.lrc');
      expect(LyricKey.fileNameWithExtension('01 标题', '.srt'), '01 标题.srt');
      expect(LyricKey.fileNameWithExtension('', 'json'), 'lyrics.json');
    });
  });
}
