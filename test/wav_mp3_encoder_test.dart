// WAV→MP3 本地压缩编码器单元测试。
//
// 全部在临时目录里运行时构造 WAV 样本，不依赖 ffmpeg / 网络 / 二进制 golden
// 文件；只断言输出文件非空、MP3 frame sync、结果字段与进度/取消行为。
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/asr/wav_mp3_encoder.dart';

late Directory _tempDir;
var _fileId = 0;

/// 生成每声道相同的正弦波 16-bit PCM（交错）。
Int16List _sinePcm16({
  required int sampleRate,
  required int frames,
  required int channels,
  double frequency = 440,
  double amplitude = 0.4,
}) {
  final samples = Int16List(frames * channels);
  for (var frame = 0; frame < frames; frame++) {
    final value =
        (math.sin(2 * math.pi * frequency * frame / sampleRate) *
                32767 *
                amplitude)
            .round();
    for (var channel = 0; channel < channels; channel++) {
      samples[frame * channels + channel] = value;
    }
  }
  return samples;
}

Uint8List _pcm16Bytes(Int16List samples) {
  final bytes = Uint8List(samples.length * 2);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < samples.length; i++) {
    view.setInt16(i * 2, samples[i], Endian.little);
  }
  return bytes;
}

Uint8List _pcm24Bytes(Int16List samples) {
  final bytes = Uint8List(samples.length * 3);
  for (var i = 0; i < samples.length; i++) {
    _writeInt24(bytes, i * 3, samples[i] << 8);
  }
  return bytes;
}

Uint8List _pcm8Bytes(Int16List samples) {
  final bytes = Uint8List(samples.length);
  for (var i = 0; i < samples.length; i++) {
    // 16-bit 有符号 → 8-bit 无符号（+128）。
    bytes[i] = ((samples[i] >> 8) + 128).clamp(0, 255).toInt();
  }
  return bytes;
}

Uint8List _int32Bytes(List<int> samples) {
  final bytes = Uint8List(samples.length * 4);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < samples.length; i++) {
    view.setInt32(i * 4, samples[i], Endian.little);
  }
  return bytes;
}

Uint8List _float32Bytes(List<double> samples) {
  final values = Float32List.fromList(samples);
  return Uint8List.fromList(values.buffer.asUint8List());
}

Uint8List _float64Bytes(List<double> samples) {
  final values = Float64List.fromList(samples);
  return Uint8List.fromList(values.buffer.asUint8List());
}

/// 直接写一个有符号 24-bit 值（低 3 字节）。
void _writeInt24(Uint8List bytes, int offset, int value) {
  bytes[offset] = value & 0xFF;
  bytes[offset + 1] = (value >> 8) & 0xFF;
  bytes[offset + 2] = (value >> 16) & 0xFF;
}

/// 运行时构造 WAV 文件字节。
///
/// [dataFirst] 为 true 时把 data 块放在 fmt 之前（合法但少见，用于覆盖解析）；
/// [includeData] 为 false 时只写 fmt 块（用于覆盖“缺少 data 块”报错）。
Uint8List _buildWav({
  required int sampleRate,
  required int channels,
  required int bitsPerSample,
  required Uint8List data,
  int formatCode = 1,
  bool extensible = false,
  bool dataFirst = false,
  bool includeData = true,
}) {
  final bytesPerSample = bitsPerSample ~/ 8;
  final blockAlign = channels * bytesPerSample;
  final byteRate = sampleRate * blockAlign;
  final fmtSize = extensible ? 40 : 16;
  final dataPad = data.length.isOdd ? 1 : 0;
  final dataChunkSize = includeData ? 8 + data.length + dataPad : 0;
  final riffSize = 4 + (8 + fmtSize) + dataChunkSize;
  final bytes = Uint8List(8 + riffSize);
  final view = ByteData.sublistView(bytes);

  void writeAscii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      bytes[offset + i] = text.codeUnitAt(i);
    }
  }

  writeAscii(0, 'RIFF');
  view.setUint32(4, riffSize, Endian.little);
  writeAscii(8, 'WAVE');

  var fmtOffset = 12;
  if (dataFirst && includeData) {
    writeAscii(12, 'data');
    view.setUint32(16, data.length, Endian.little);
    bytes.setRange(20, 20 + data.length, data);
    fmtOffset = 20 + data.length + dataPad;
  }
  writeAscii(fmtOffset, 'fmt ');
  view.setUint32(fmtOffset + 4, fmtSize, Endian.little);
  final body = fmtOffset + 8;
  view.setUint16(body, extensible ? 0xFFFE : formatCode, Endian.little);
  view.setUint16(body + 2, channels, Endian.little);
  view.setUint32(body + 4, sampleRate, Endian.little);
  view.setUint32(body + 8, byteRate, Endian.little);
  view.setUint16(body + 12, blockAlign, Endian.little);
  view.setUint16(body + 14, bitsPerSample, Endian.little);
  if (extensible) {
    view.setUint16(body + 16, 22, Endian.little);
    view.setUint16(body + 18, bitsPerSample, Endian.little);
    view.setUint32(body + 20, 0, Endian.little);
    // SubFormat GUID：Data1 为实际格式码，其余为固定尾巴。
    view.setUint32(body + 24, formatCode, Endian.little);
    bytes.setRange(body + 28, body + 40, <int>[
      0x00,
      0x00,
      0x10,
      0x00,
      0x80,
      0x00,
      0x00,
      0xAA,
      0x00,
      0x38,
      0x9B,
      0x71,
    ]);
  }
  if (!dataFirst && includeData) {
    final dataOffset = body + fmtSize;
    writeAscii(dataOffset, 'data');
    view.setUint32(dataOffset + 4, data.length, Endian.little);
    bytes.setRange(dataOffset + 8, dataOffset + 8 + data.length, data);
  }
  return bytes;
}

Future<File> _writeTempFile(String name, Uint8List bytes) async {
  final file = File('${_tempDir.path}/${_fileId++}_$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<File> _writeWavFile(
  String name, {
  required int sampleRate,
  required int channels,
  required int bitsPerSample,
  required Uint8List data,
  int formatCode = 1,
  bool extensible = false,
  bool dataFirst = false,
  bool includeData = true,
}) {
  return _writeTempFile(
    name,
    _buildWav(
      sampleRate: sampleRate,
      channels: channels,
      bitsPerSample: bitsPerSample,
      data: data,
      formatCode: formatCode,
      extensible: extensible,
      dataFirst: dataFirst,
      includeData: includeData,
    ),
  );
}

Future<Uint8List> _readHead(File file, [int count = 8]) async {
  final reader = await file.open();
  try {
    return await reader.read(count);
  } finally {
    await reader.close();
  }
}

bool _hasMp3FrameSync(Uint8List head) =>
    head.length >= 2 && head[0] == 0xFF && (head[1] & 0xE0) == 0xE0;

// MP3 码率表（列：MPEG-2.5 / 保留 / MPEG-2 / MPEG-1），与编码器一致。
const List<List<int>> _mp3Bitrates = <List<int>>[
  <int>[0, 0, 0, 0],
  <int>[8, 0, 8, 32],
  <int>[16, 0, 16, 40],
  <int>[24, 0, 24, 48],
  <int>[32, 0, 32, 56],
  <int>[40, 0, 40, 64],
  <int>[48, 0, 48, 80],
  <int>[56, 0, 56, 96],
  <int>[64, 0, 64, 112],
  <int>[0, 0, 80, 128],
  <int>[0, 0, 96, 160],
  <int>[0, 0, 112, 192],
  <int>[0, 0, 128, 224],
  <int>[0, 0, 144, 256],
  <int>[0, 0, 160, 320],
  <int>[0, 0, 0, 0],
];

/// 逐帧解析 MP3 字节流，断言帧头 padding 位与实际帧长一致、首尾正好衔接。
///
/// 这能抓住 Shine 浮点误差导致“padding 位=1 但少写 1 字节”的坏流：
/// 一旦某帧多算 1 字节，下一帧就会从错误位置读起，帧同步断言失败。
void _expectValidMp3Stream(Uint8List bytes) {
  const mpeg1Rates = <int>[44100, 48000, 32000];
  const mpeg2Rates = <int>[22050, 24000, 16000];
  const mpeg25Rates = <int>[11025, 12000, 8000];
  var offset = 0;
  var frameCount = 0;
  while (offset + 4 <= bytes.length) {
    expect(bytes[offset], 0xFF, reason: '帧同步丢失 @$offset');
    expect(bytes[offset + 1] & 0xE0, 0xE0, reason: '帧同步丢失 @$offset');
    final version = (bytes[offset + 1] >> 3) & 0x3;
    expect(version, isNot(1), reason: '保留的 MPEG 版本');
    expect((bytes[offset + 1] >> 1) & 0x3, 1, reason: '应为 Layer III');
    final bitrateIndex = bytes[offset + 2] >> 4;
    final rateIndex = (bytes[offset + 2] >> 2) & 0x3;
    final padding = (bytes[offset + 2] >> 1) & 0x1;
    final rates = version == 3
        ? mpeg1Rates
        : version == 2
        ? mpeg2Rates
        : mpeg25Rates;
    final sampleRate = rates[rateIndex];
    final bitrate = _mp3Bitrates[bitrateIndex][version];
    expect(bitrate, greaterThan(0), reason: '码率索引非法 @$offset');
    final frameLength =
        (version == 3 ? 144000 : 72000) * bitrate ~/ sampleRate + padding;
    expect(frameLength, greaterThan(4));
    expect(
      offset + frameLength,
      lessThanOrEqualTo(bytes.length),
      reason: '帧越界 @$offset',
    );
    offset += frameLength;
    frameCount++;
  }
  expect(offset, bytes.length, reason: '结尾残留 ${bytes.length - offset} 字节');
  expect(frameCount, greaterThan(0));
}

void main() {
  setUp(() async {
    _tempDir = await Directory.systemTemp.createTemp('wav_mp3_encoder_test_');
    _fileId = 0;
  });

  tearDown(() async {
    try {
      if (await _tempDir.exists()) {
        await _tempDir.delete(recursive: true);
      }
    } catch (_) {
      // 清理失败不影响测试结论。
    }
  });

  group('targetSampleRate', () {
    test('已支持的采样率原样返回', () {
      for (final rate in <int>[44100, 48000, 32000, 22050, 24000, 16000]) {
        expect(WavMp3Encoder.targetSampleRate(rate), rate);
      }
    });

    test('常见高/低采样率按映射表缩放', () {
      expect(WavMp3Encoder.targetSampleRate(88200), 44100);
      expect(WavMp3Encoder.targetSampleRate(96000), 48000);
      expect(WavMp3Encoder.targetSampleRate(176400), 44100);
      expect(WavMp3Encoder.targetSampleRate(192000), 48000);
      expect(WavMp3Encoder.targetSampleRate(8000), 16000);
      expect(WavMp3Encoder.targetSampleRate(11025), 22050);
      expect(WavMp3Encoder.targetSampleRate(12000), 24000);
    });

    test('其它采样率按区间就近缩放', () {
      expect(WavMp3Encoder.targetSampleRate(64000), 48000);
      expect(WavMp3Encoder.targetSampleRate(50000), 48000);
      expect(WavMp3Encoder.targetSampleRate(40000), 44100);
      expect(WavMp3Encoder.targetSampleRate(33000), 44100);
      expect(WavMp3Encoder.targetSampleRate(30000), 32000);
      expect(WavMp3Encoder.targetSampleRate(25000), 32000);
      expect(WavMp3Encoder.targetSampleRate(20000), 22050);
      expect(WavMp3Encoder.targetSampleRate(15999), 16000);
      expect(WavMp3Encoder.targetSampleRate(9000), 16000);
    });
  });

  group('readInfo', () {
    test('解析 44.1kHz / 16-bit / stereo PCM 头信息', () async {
      final data = _pcm16Bytes(
        _sinePcm16(sampleRate: 44100, frames: 44100, channels: 2),
      );
      final file = await _writeWavFile(
        'stereo.wav',
        sampleRate: 44100,
        channels: 2,
        bitsPerSample: 16,
        data: data,
      );

      final info = await WavMp3Encoder.readInfo(file);
      expect(info.format, 'pcm');
      expect(info.channels, 2);
      expect(info.sampleRate, 44100);
      expect(info.bitsPerSample, 16);
      expect(info.blockAlign, 4);
      expect(info.dataOffset, 44);
      expect(info.dataLength, 44100 * 2 * 2);
      expect(info.durationMs, 1000);
    });

    test('支持 WAVE_FORMAT_EXTENSIBLE 的 PCM 子格式', () async {
      final data = _pcm24Bytes(
        _sinePcm16(sampleRate: 48000, frames: 100, channels: 2),
      );
      final file = await _writeWavFile(
        'extensible.wav',
        sampleRate: 48000,
        channels: 2,
        bitsPerSample: 24,
        data: data,
        extensible: true,
      );

      final info = await WavMp3Encoder.readInfo(file);
      expect(info.format, 'pcm');
      expect(info.channels, 2);
      expect(info.sampleRate, 48000);
      expect(info.bitsPerSample, 24);
      expect(info.blockAlign, 6);
      expect(info.dataLength, 100 * 6);
      // fmt 40 字节：12 + 8 + 40 + 8。
      expect(info.dataOffset, 68);
    });

    test('data 块在 fmt 之前也能解析', () async {
      final data = _pcm16Bytes(
        _sinePcm16(sampleRate: 16000, frames: 1600, channels: 1),
      );
      final file = await _writeWavFile(
        'data-first.wav',
        sampleRate: 16000,
        channels: 1,
        bitsPerSample: 16,
        data: data,
        dataFirst: true,
      );

      final info = await WavMp3Encoder.readInfo(file);
      expect(info.sampleRate, 16000);
      expect(info.blockAlign, 2);
      expect(info.dataOffset, 20);
      expect(info.dataLength, 3200);
      expect(info.durationMs, 100);
    });

    test('奇数长度 data 块的 1 字节 padding 不影响解析', () async {
      // 8-bit mono 16001 帧：data 块长度为奇数，RIFF 规范要求补 1 字节。
      final data = _pcm8Bytes(
        _sinePcm16(sampleRate: 16000, frames: 16001, channels: 1),
      );
      final file = await _writeWavFile(
        'odd-data.wav',
        sampleRate: 16000,
        channels: 1,
        bitsPerSample: 8,
        data: data,
      );

      final info = await WavMp3Encoder.readInfo(file);
      expect(info.bitsPerSample, 8);
      expect(info.dataLength, 16001);
      expect(info.blockAlign, 1);
      expect(await file.length(), info.dataOffset + 16001 + 1);
    });

    test('ADPCM 等不支持的编码抛中文异常', () async {
      final file = await _writeWavFile(
        'adpcm.wav',
        sampleRate: 44100,
        channels: 2,
        bitsPerSample: 16,
        data: Uint8List(1024),
        formatCode: 2,
      );

      await expectLater(
        WavMp3Encoder.readInfo(file),
        throwsA(
          isA<WavMp3Exception>().having(
            (error) => error.message,
            'message',
            allOf(contains('不支持'), matches(RegExp(r'[\u4e00-\u9fff]'))),
          ),
        ),
      );
    });

    test('非 WAV 文件抛中文异常', () async {
      final file = await _writeTempFile(
        'not-a-wav.wav',
        Uint8List.fromList('this is not a wav file'.codeUnits),
      );

      await expectLater(
        WavMp3Encoder.readInfo(file),
        throwsA(
          isA<WavMp3Exception>().having(
            (error) => error.message,
            'message',
            contains('不是有效的 WAV 文件'),
          ),
        ),
      );
    });

    test('缺少 data 块抛中文异常', () async {
      final file = await _writeWavFile(
        'no-data.wav',
        sampleRate: 44100,
        channels: 1,
        bitsPerSample: 16,
        data: Uint8List(0),
        includeData: false,
      );

      await expectLater(
        WavMp3Encoder.readInfo(file),
        throwsA(
          isA<WavMp3Exception>().having(
            (error) => error.message,
            'message',
            contains('data'),
          ),
        ),
      );
    });

    test('data 块被截断抛中文异常', () async {
      final data = _pcm16Bytes(
        _sinePcm16(sampleRate: 44100, frames: 4410, channels: 1),
      );
      final file = await _writeWavFile(
        'truncated.wav',
        sampleRate: 44100,
        channels: 1,
        bitsPerSample: 16,
        data: data,
      );
      // 删掉尾部 100 字节：data 块声明长度超过实际文件长度。
      final truncated = await file.readAsBytes();
      await file.writeAsBytes(
        truncated.sublist(0, truncated.length - 100),
        flush: true,
      );

      await expectLater(
        WavMp3Encoder.readInfo(file),
        throwsA(
          isA<WavMp3Exception>().having(
            (error) => error.message,
            'message',
            contains('截断'),
          ),
        ),
      );
    });
  });

  group('decodeChunkForTesting', () {
    test('24-bit 符号扩展与右移 8 位不溢出', () async {
      final raw = Uint8List(4 * 3);
      _writeInt24(raw, 0, 0x7FFFFF); // 最大正数 → 32767
      _writeInt24(raw, 3, 0xFFFFFF); // -1 → -1
      _writeInt24(raw, 6, 0x800000); // 最小负数 → -32768
      _writeInt24(raw, 9, 0x123456); // 0x1234 = 4660
      final file = await _writeWavFile(
        'int24.wav',
        sampleRate: 48000,
        channels: 1,
        bitsPerSample: 24,
        data: raw,
      );

      final info = await WavMp3Encoder.readInfo(file);
      final wav = await file.readAsBytes();
      final data = Uint8List.sublistView(
        wav,
        info.dataOffset,
        info.dataOffset + info.dataLength,
      );
      expect(WavMp3Encoder.decodeChunkForTesting(data, info), <int>[
        32767,
        -1,
        -32768,
        4660,
      ]);
    });

    test('32-bit int PCM 右移 16 位取高 16 位', () async {
      final raw = _int32Bytes(<int>[0x7FFFFFFF, -0x80000000, 0x12345678]);
      final file = await _writeWavFile(
        'int32.wav',
        sampleRate: 48000,
        channels: 1,
        bitsPerSample: 32,
        data: raw,
      );

      final info = await WavMp3Encoder.readInfo(file);
      final wav = await file.readAsBytes();
      final data = Uint8List.sublistView(
        wav,
        info.dataOffset,
        info.dataOffset + info.dataLength,
      );
      expect(WavMp3Encoder.decodeChunkForTesting(data, info), <int>[
        32767,
        -32768,
        4660,
      ]);
    });

    test('float32 / float64 按 [-1,1] 缩放并 clamp', () async {
      final wav32 = await _writeWavFile(
        'float32.wav',
        sampleRate: 48000,
        channels: 1,
        bitsPerSample: 32,
        data: _float32Bytes(<double>[1.0, -1.0, 0.5, 0.0, 0.25]),
        formatCode: 3,
      );
      final info32 = await WavMp3Encoder.readInfo(wav32);
      final bytes32 = await wav32.readAsBytes();
      final data32 = Uint8List.sublistView(
        bytes32,
        info32.dataOffset,
        info32.dataOffset + info32.dataLength,
      );
      expect(WavMp3Encoder.decodeChunkForTesting(data32, info32), <int>[
        32767,
        -32768,
        16384,
        0,
        8192,
      ]);

      final float64 = await _writeWavFile(
        'float64.wav',
        sampleRate: 48000,
        channels: 1,
        bitsPerSample: 64,
        data: _float64Bytes(<double>[0.5, -0.5, 1.5]),
        formatCode: 3,
      );
      final info64 = await WavMp3Encoder.readInfo(float64);
      final bytes64 = await float64.readAsBytes();
      final data64 = Uint8List.sublistView(
        bytes64,
        info64.dataOffset,
        info64.dataOffset + info64.dataLength,
      );
      // 1.5 越界，clamp 到 32767。
      expect(WavMp3Encoder.decodeChunkForTesting(data64, info64), <int>[
        16384,
        -16384,
        32767,
      ]);
    });
  });

  group('encode', () {
    test('44.1kHz / 16-bit / stereo 1 秒正弦 → MP3', () async {
      final wavFile = await _writeWavFile(
        'input-44100.wav',
        sampleRate: 44100,
        channels: 2,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 44100, frames: 44100, channels: 2),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-44100.mp3');
      final progress = <double>[];

      final result = await WavMp3Encoder.encode(
        wavFile,
        mp3File,
        onProgress: progress.add,
      );

      expect(await mp3File.exists(), isTrue);
      expect(await mp3File.length(), greaterThan(0));
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      _expectValidMp3Stream(await mp3File.readAsBytes());
      expect(result.outputBytes, await mp3File.length());
      expect(result.sourceSampleRate, 44100);
      expect(result.sourceChannels, 2);
      expect(result.outputSampleRate, 44100);
      expect(result.outputChannels, 2);
      expect(result.bitrateKbps, 96);
      expect(result.resampled, isFalse);
      expect(result.durationMs, closeTo(1000, 5));
      expect(result.inputBytes, await wavFile.length());
      expect(progress, isNotEmpty);
      expect(progress.first, 0.0);
      expect(progress.last, 1.0);
      for (var i = 1; i < progress.length; i++) {
        expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
      }
    });

    test('48kHz mono 24-bit 输入可编码', () async {
      final wavFile = await _writeWavFile(
        'input-24bit.wav',
        sampleRate: 48000,
        channels: 1,
        bitsPerSample: 24,
        data: _pcm24Bytes(
          _sinePcm16(sampleRate: 48000, frames: 12000, channels: 1),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-24bit.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      expect(result.sourceSampleRate, 48000);
      expect(result.sourceChannels, 1);
      expect(result.outputSampleRate, 48000);
      expect(result.outputChannels, 1);
      expect(result.resampled, isFalse);
      expect(result.durationMs, closeTo(250, 5));
    });

    test('48kHz mono 32-bit float 输入可编码', () async {
      final frames = 12000;
      final samples = <double>[];
      for (var frame = 0; frame < frames; frame++) {
        samples.add(math.sin(2 * math.pi * 440 * frame / 48000) * 0.5);
      }
      final wavFile = await _writeWavFile(
        'input-float32.wav',
        sampleRate: 48000,
        channels: 1,
        bitsPerSample: 32,
        data: _float32Bytes(samples),
        formatCode: 3,
      );
      final mp3File = File('${_tempDir.path}/output-float32.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      expect(result.outputSampleRate, 48000);
      expect(result.outputChannels, 1);
      expect(result.resampled, isFalse);
    });

    test('96kHz stereo 重采样到 48kHz 且 resampled 为 true', () async {
      final wavFile = await _writeWavFile(
        'input-96k.wav',
        sampleRate: 96000,
        channels: 2,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 96000, frames: 24000, channels: 2),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-96k.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      expect(result.sourceSampleRate, 96000);
      expect(result.outputSampleRate, 48000);
      expect(result.resampled, isTrue);
      expect(result.durationMs, closeTo(250, 5));
    });

    test('8kHz mono 升采样到 16kHz 可编码', () async {
      final wavFile = await _writeWavFile(
        'input-8k.wav',
        sampleRate: 8000,
        channels: 1,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 8000, frames: 4000, channels: 1),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-8k.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      _expectValidMp3Stream(await mp3File.readAsBytes());
      expect(result.sourceSampleRate, 8000);
      expect(result.outputSampleRate, 16000);
      expect(result.outputChannels, 1);
      expect(result.resampled, isTrue);
      expect(result.durationMs, closeTo(500, 5));
    });

    test('多声道（5.1）输入平均混合为单声道且不崩溃', () async {
      final wavFile = await _writeWavFile(
        'input-6ch.wav',
        sampleRate: 48000,
        channels: 6,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 48000, frames: 12000, channels: 6),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-6ch.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      expect(result.sourceChannels, 6);
      expect(result.outputChannels, 1);
      expect(result.outputSampleRate, 48000);
      expect(result.resampled, isFalse);
    });

    test('32kHz 目标 + 96kbps 的 MP3 帧结构正确（padding 归一化）', () async {
      // Shine 在 32000Hz/96kbps 下受浮点误差影响会写出错误的 padding 位，
      // 编码器需把帧头 padding 归一化为实际帧长，否则解码器会错位。
      final wavFile = await _writeWavFile(
        'input-32k.wav',
        sampleRate: 32000,
        channels: 2,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 32000, frames: 8000, channels: 2),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-32k.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(result.outputSampleRate, 32000);
      expect(result.outputChannels, 2);
      expect(result.resampled, isFalse);
      _expectValidMp3Stream(await mp3File.readAsBytes());
    });

    test('11025Hz mono 升采样到 22050Hz 的 MP3 帧结构正确', () async {
      // 22050Hz/96kbps 是真正的“每帧非整数字节”组合，padding 位逐帧交替；
      // 顺便覆盖末尾帧的 32-bit 对齐补齐。
      final wavFile = await _writeWavFile(
        'input-11025.wav',
        sampleRate: 11025,
        channels: 1,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 11025, frames: 5513, channels: 1),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-11025.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(result.sourceSampleRate, 11025);
      expect(result.outputSampleRate, 22050);
      expect(result.outputChannels, 1);
      expect(result.resampled, isTrue);
      _expectValidMp3Stream(await mp3File.readAsBytes());
    });

    test('8-bit PCM 输入可编码', () async {
      final wavFile = await _writeWavFile(
        'input-8bit.wav',
        sampleRate: 16000,
        channels: 1,
        bitsPerSample: 8,
        data: _pcm8Bytes(
          _sinePcm16(sampleRate: 16000, frames: 8000, channels: 1),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-8bit.mp3');

      final result = await WavMp3Encoder.encode(wavFile, mp3File);

      expect(await mp3File.exists(), isTrue);
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      expect(result.sourceSampleRate, 16000);
      expect(result.outputSampleRate, 16000);
      expect(result.resampled, isFalse);
      expect(result.durationMs, closeTo(500, 5));
    });

    test('不支持的码率抛中文异常且不留下输出文件', () async {
      final wavFile = await _writeWavFile(
        'input-bitrate.wav',
        sampleRate: 44100,
        channels: 2,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 44100, frames: 4410, channels: 2),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-bitrate.mp3');

      await expectLater(
        WavMp3Encoder.encode(wavFile, mp3File, bitrateKbps: 999),
        throwsA(
          isA<WavMp3Exception>().having(
            (error) => error.message,
            'message',
            contains('不支持'),
          ),
        ),
      );
      expect(await mp3File.exists(), isFalse);
    });

    test('进度 > 0 后取消：抛“已取消”并删除未完成输出', () async {
      // 3 秒 44.1kHz stereo：data 约 517KB，会分成多块，保证能中途取消。
      final wavFile = await _writeWavFile(
        'input-cancel.wav',
        sampleRate: 44100,
        channels: 2,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 44100, frames: 44100 * 3, channels: 2),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-cancel.mp3');
      var canceled = false;
      var lastProgress = 0.0;

      await expectLater(
        WavMp3Encoder.encode(
          wavFile,
          mp3File,
          onProgress: (progress) {
            lastProgress = progress;
            if (progress > 0.1) {
              canceled = true;
            }
          },
          isCanceled: () => canceled,
        ),
        throwsA(
          isA<WavMp3CanceledException>().having(
            (error) => error.message,
            'message',
            '已取消',
          ),
        ),
      );

      expect(lastProgress, greaterThan(0.0));
      expect(await mp3File.exists(), isFalse);
    });

    test('encodeInBackground 完成并回传进度', () async {
      final wavFile = await _writeWavFile(
        'input-bg.wav',
        sampleRate: 44100,
        channels: 2,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 44100, frames: 44100 ~/ 2, channels: 2),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-bg.mp3');
      final progress = <double>[];

      final result = await WavMp3Encoder.encodeInBackground(
        wavFile,
        mp3File,
        onProgress: progress.add,
      );

      expect(await mp3File.exists(), isTrue);
      expect(await mp3File.length(), greaterThan(0));
      expect(_hasMp3FrameSync(await _readHead(mp3File)), isTrue);
      expect(progress, isNotEmpty);
      expect(progress.last, 1.0);
      expect(result.inputBytes, await wavFile.length());
      expect(result.outputBytes, await mp3File.length());
      expect(result.outputSampleRate, 44100);
      expect(result.outputChannels, 2);
      expect(result.resampled, isFalse);
    });

    test('encodeInBackground 取消后抛“已取消”并删除输出', () async {
      final wavFile = await _writeWavFile(
        'input-bg-cancel.wav',
        sampleRate: 44100,
        channels: 2,
        bitsPerSample: 16,
        data: _pcm16Bytes(
          _sinePcm16(sampleRate: 44100, frames: 44100 * 3, channels: 2),
        ),
      );
      final mp3File = File('${_tempDir.path}/output-bg-cancel.mp3');
      var canceled = false;
      var lastProgress = 0.0;

      await expectLater(
        WavMp3Encoder.encodeInBackground(
          wavFile,
          mp3File,
          onProgress: (progress) {
            lastProgress = progress;
            if (progress > 0.1) {
              canceled = true;
            }
          },
          isCanceled: () => canceled,
        ),
        throwsA(
          isA<WavMp3CanceledException>().having(
            (error) => error.message,
            'message',
            '已取消',
          ),
        ),
      );

      expect(lastProgress, greaterThan(0.0));
      expect(await mp3File.exists(), isFalse);
    });
  });
}
