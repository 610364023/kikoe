/// 本地 WAV → MP3 压缩编码器（纯 Dart，基于 shine_dart，无原生依赖）。
///
/// ASR 上传前，把本地 `.wav`（可能是 96k/192k Hz、几百 MB）压缩成 MP3，
/// 显著减少上传时间与流量。MP3 只用于语音识别，默认 96 kbps 即可。
///
/// 设计要点：
/// - **流式**：以 256 KiB 为单位读取 `data` 字节，边解码、边重采样、边编码，
///   内存占用与文件大小无关；
/// - **WAV 格式**：RIFF/WAVE；PCM 8/16/24/32 bit、IEEE float 32/64 bit；
///   支持 `WAVE_FORMAT_EXTENSIBLE`（按 SubFormat GUID 识别实际子格式）；
/// - **声道**：单声道 → mono，双声道 → stereo；多声道（>2，如 5.1）把所有声道
///   平均混合为单声道，避免只取前两声道丢掉中置人声；
/// - **重采样**：Shine 只接受 44100/48000/32000/22050/24000/16000 Hz。
///   源采样率是目标整数倍时用块平均降采样（天然低通抗混叠），其余情况
///   （含整数倍升采样）用线性插值；跨块保留上一块末帧与小数相位，不会在
///   块边界重置；
/// - **取消**：按块轮询 [WavMp3Encoder.encode] 的 `isCanceled`，取消/失败时
///   删除未完成的输出文件，并抛出中文 [WavMp3Exception]；
/// - **后台**：[WavMp3Encoder.encodeInBackground] 在独立 isolate 中编码，
///   进度经 `SendPort` 回传，主 isolate 每 100ms 轮询取消；
/// - **MP3 输出**：不写 ID3 标签，并修正 shine_dart 的两处输出瑕疵（部分采样率/
///   码率组合的帧头 padding 位浮点误差、BitStream 32-bit 对齐导致的末尾帧
///   尾部字节缺失），保证输出是标准、可正常解码的 MP3。
///
/// 输出 MP3 不写 ID3 标签，调用方按 `audio/mpeg` 上传即可。
///
/// WAV 细节：`fmt ` 与 `data` 块的先后顺序任意；文件里有多个 `data` 块时
/// 只处理第一个；`fact`/`LIST`/`JUNK` 等块忽略；RIFF 总长度字段不参与校验
/// （部分录音文件该字段不可靠，以实际文件长度为准）。
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shine_dart/shine_dart.dart';

/// 每次从 WAV 读取的字节数（会向下对齐到 blockAlign）。
const int _readChunkBytes = 256 * 1024;

/// Shine 直接支持的采样率（顺序与 MPEG 版本无关）。
const List<int> _shineSampleRates = <int>[
  44100,
  48000,
  32000,
  22050,
  24000,
  16000,
];

/// WAV→MP3 压缩失败（[message] 为可直接展示的中文提示）。
class WavMp3Exception implements Exception {
  /// 用中文提示构造异常。
  const WavMp3Exception(this.message);

  /// 可直接展示给用户的中文提示。
  final String message;

  @override
  String toString() => message;
}

/// 用户取消导致的压缩失败，[message] 固定为“已取消”。
///
/// 调用方通常只需捕获 [WavMp3Exception]；需要区分取消时可单独捕获本类型。
class WavMp3CanceledException extends WavMp3Exception {
  /// 取消异常。
  const WavMp3CanceledException() : super('已取消');
}

/// WAV 文件头信息（只描述 `data` 块的位置与格式，不包含音频数据）。
class WavInfo {
  /// 构造 WAV 头信息。
  const WavInfo({
    required this.format,
    required this.channels,
    required this.sampleRate,
    required this.bitsPerSample,
    required this.dataOffset,
    required this.dataLength,
    required this.blockAlign,
    required this.durationMs,
  });

  /// 样本编码：`pcm`（整数 PCM）或 `float`（IEEE 浮点）。
  final String format;

  /// 源声道数。
  final int channels;

  /// 源采样率（Hz）。
  final int sampleRate;

  /// 每样本位数（容器位深，PCM 为 8/16/24/32，float 为 32/64）。
  final int bitsPerSample;

  /// `data` 块起始字节（文件绝对偏移）。
  final int dataOffset;

  /// `data` 块声明的字节数。
  final int dataLength;

  /// 每帧字节数（WAV 头里的 blockAlign；异常时用声道数×每样本字节数兜底）。
  final int blockAlign;

  /// 由 `dataLength / (sampleRate * blockAlign)` 计算的时长（毫秒）。
  final int durationMs;

  @override
  String toString() =>
      'WavInfo($format, $channels ch, $sampleRate Hz, $bitsPerSample bit, '
      'data [$dataOffset, ${dataOffset + dataLength}), ${durationMs}ms)';
}

/// WAV→MP3 压缩结果。
class WavMp3Result {
  /// 构造压缩结果。
  const WavMp3Result({
    required this.inputBytes,
    required this.outputBytes,
    required this.durationMs,
    required this.sourceSampleRate,
    required this.sourceChannels,
    required this.outputSampleRate,
    required this.outputChannels,
    required this.bitrateKbps,
    required this.resampled,
  });

  /// 源 WAV 文件字节数。
  final int inputBytes;

  /// 输出 MP3 文件字节数。
  final int outputBytes;

  /// 音频时长（毫秒，按源 `data` 块计算）。
  final int durationMs;

  /// 源采样率（Hz）。
  final int sourceSampleRate;

  /// 源声道数。
  final int sourceChannels;

  /// 输出采样率（Hz，Shine 支持的采样率之一）。
  final int outputSampleRate;

  /// 输出声道数（1 或 2）。
  final int outputChannels;

  /// 输出码率（kbps）。
  final int bitrateKbps;

  /// 是否发生了采样率转换（声道混合不计入）。
  final bool resampled;

  /// 体积压缩比（输入/输出，输出为 0 时返回 0）。
  double get compressionRatio => outputBytes > 0 ? inputBytes / outputBytes : 0;

  @override
  String toString() =>
      'WavMp3Result(${inputBytes}B -> ${outputBytes}B, ${durationMs}ms, '
      '${sourceSampleRate}Hz/${sourceChannels}ch -> '
      '${outputSampleRate}Hz/${outputChannels}ch @${bitrateKbps}kbps)';
}

/// WAV→MP3 本地压缩编码器。
///
/// 典型用法（ASR 上传前）：
/// ```dart
/// final info = await WavMp3Encoder.readInfo(wavFile);
/// if (info.durationMs > 60 * 1000) {
///   final result = await WavMp3Encoder.encodeInBackground(
///     wavFile,
///     mp3File,
///     onProgress: (p) => setState(() => _progress = p),
///     isCanceled: () => _canceled,
///   );
/// }
/// ```
class WavMp3Encoder {
  const WavMp3Encoder._();

  /// 解析 WAV 头，返回 [WavInfo]。
  ///
  /// 支持 PCM(1)、IEEE float(3) 与 WAVE_FORMAT_EXTENSIBLE(0xFFFE) 的子格式
  /// PCM/float；整数支持 8/16/24/32 bit，浮点支持 32/64 bit。ADPCM 等编码
  /// 抛 [WavMp3Exception]（中文提示含“不支持”）。文件被截断、头非法则抛
  /// [WavMp3Exception]。
  static Future<WavInfo> readInfo(File file) async {
    RandomAccessFile? reader;
    try {
      reader = await file.open();
      final fileLength = await reader.length();
      if (fileLength < 12) {
        throw const WavMp3Exception('不是有效的 WAV 文件（文件过短）');
      }
      await reader.setPosition(0);
      final header = await _readExact(reader, 12);
      if (header.length < 12 ||
          _ascii(header, 0, 4) != 'RIFF' ||
          _ascii(header, 8, 12) != 'WAVE') {
        throw const WavMp3Exception('不是有效的 WAV 文件');
      }

      _WavFormat? format;
      int? dataOffset;
      int? dataLength;
      var offset = 12;
      while (offset + 8 <= fileLength) {
        await reader.setPosition(offset);
        final chunkHeader = await _readExact(reader, 8);
        if (chunkHeader.length < 8) {
          break;
        }
        final chunkId = _ascii(chunkHeader, 0, 4);
        final chunkSize = ByteData.sublistView(
          chunkHeader,
        ).getUint32(4, Endian.little);
        final bodyOffset = offset + 8;
        final bodyEnd = bodyOffset + chunkSize;
        if (bodyEnd > fileLength) {
          // 关键块被截断要报错；已经拿到 fmt+data 之后尾部的垃圾块可忽略。
          if (chunkId == 'data') {
            throw const WavMp3Exception('WAV 文件 data 数据块被截断（文件不完整）');
          }
          if (format == null || dataOffset == null) {
            throw const WavMp3Exception('不是有效的 WAV 文件（数据块被截断）');
          }
          break;
        }
        if (chunkId == 'fmt ') {
          // 只解析第一个 fmt 块；fmt 通常 16/18/40 字节，后面的扩展字段忽略。
          if (format == null) {
            if (chunkSize < 16) {
              throw const WavMp3Exception('WAV 文件 fmt 格式块不完整');
            }
            await reader.setPosition(bodyOffset);
            final fmtBytes = await _readExact(reader, math.min(chunkSize, 64));
            if (fmtBytes.length < 16) {
              throw const WavMp3Exception('WAV 文件 fmt 格式块不完整');
            }
            format = _parseFmtChunk(fmtBytes);
          }
        } else if (chunkId == 'data') {
          // 多个 data 块只处理第一个；后续 data 块忽略（避免重复编码）。
          if (dataOffset == null) {
            dataOffset = bodyOffset;
            dataLength = chunkSize;
          }
        }
        offset = bodyEnd + (chunkSize.isOdd ? 1 : 0);
        if (format != null && dataOffset != null && dataLength != null) {
          break;
        }
      }

      if (format == null) {
        throw const WavMp3Exception('WAV 文件缺少 fmt 格式块');
      }
      if (dataOffset == null || dataLength == null) {
        throw const WavMp3Exception('WAV 文件缺少 data 数据块');
      }
      if (dataLength <= 0) {
        throw const WavMp3Exception('WAV 文件 data 数据块为空');
      }
      if (dataLength < format.blockAlign) {
        throw const WavMp3Exception('WAV 文件 data 数据块不完整（不足一帧采样）');
      }
      final durationMs =
          (dataLength * 1000 / (format.sampleRate * format.blockAlign)).round();
      return WavInfo(
        format: format.format,
        channels: format.channels,
        sampleRate: format.sampleRate,
        bitsPerSample: format.bitsPerSample,
        dataOffset: dataOffset,
        dataLength: dataLength,
        blockAlign: format.blockAlign,
        durationMs: durationMs,
      );
    } on WavMp3Exception {
      rethrow;
    } on FileSystemException catch (error) {
      throw WavMp3Exception('无法读取 WAV 文件：${error.message}');
    } finally {
      try {
        await reader?.close();
      } catch (_) {
        // 关闭失败不影响解析结果。
      }
    }
  }

  /// 选择 Shine 支持的目标采样率。
  ///
  /// Shine 支持 44100/48000/32000/22050/24000/16000 Hz，已支持则原样返回；
  /// 常见高/低采样率按下表映射，其它按区间就近缩放：
  /// 88200→44100、96000→48000、176400→44100、192000→48000、
  /// 8000→16000、11025→22050、12000→24000；
  /// 其余：>48000→48000、>32000→44100、>24000→32000、>16000→22050、否则→16000。
  @visibleForTesting
  static int targetSampleRate(int sourceRate) {
    if (_shineSampleRates.contains(sourceRate)) {
      return sourceRate;
    }
    switch (sourceRate) {
      case 88200:
        return 44100;
      case 96000:
        return 48000;
      case 176400:
        return 44100;
      case 192000:
        return 48000;
      case 8000:
        return 16000;
      case 11025:
        return 22050;
      case 12000:
        return 24000;
    }
    if (sourceRate > 48000) {
      return 48000;
    }
    if (sourceRate > 32000) {
      return 44100;
    }
    if (sourceRate > 24000) {
      return 32000;
    }
    if (sourceRate > 16000) {
      return 22050;
    }
    return 16000;
  }

  /// 流式把 [wavFile] 转成 MP3 写入 [mp3File]。
  ///
  /// - [bitrateKbps]：MP3 码率，默认 96（立体声）。单声道建议传 64；
  ///   Shine 对采样率/码率组合有限制，不支持时抛中文异常。
  /// - [onProgress]：0.0~1.0，按已处理的源 `data` 字节比例回调；开头回调 0.0，
  ///   完成时回调 1.0。
  /// - [isCanceled]：每处理一块检查一次；返回 true 时停止并抛
  ///   [WavMp3CanceledException]（message 为“已取消”）。
  ///
  /// 失败或取消时删除未完成的 [mp3File]；成功时返回 [WavMp3Result]。
  /// 输出 MP3 不含 ID3 标签。
  static Future<WavMp3Result> encode(
    File wavFile,
    File mp3File, {
    int bitrateKbps = 96,
    void Function(double progress)? onProgress,
    bool Function()? isCanceled,
  }) async {
    final info = await readInfo(wavFile);
    if (isCanceled?.call() ?? false) {
      throw const WavMp3CanceledException();
    }

    final outputChannels = _outputChannelCount(info.channels);
    final targetRate = targetSampleRate(info.sampleRate);
    final resampled = targetRate != info.sampleRate;
    final encoderChannels = outputChannels == 1
        ? Channels.pcmMono
        : Channels.pcmStereo;

    if (shineCheckConfig(targetRate, bitrateKbps) < 0) {
      throw WavMp3Exception(
        '不支持的 MP3 参数：Shine 编码器不支持 $targetRate Hz / '
        '$bitrateKbps kbps 的采样率与码率组合',
      );
    }
    final ShineT? initialized = shineInitialise(
      ShineConfig(
        wave: ShineWave(channels: encoderChannels, samplerate: targetRate),
        mpeg: ShineMpeg(
          mode: outputChannels == 1 ? StereoMode.mono : StereoMode.stereo,
          bitr: bitrateKbps,
        ),
      ),
    );
    if (initialized == null) {
      throw WavMp3Exception(
        '无法初始化 MP3 编码器：Shine 不支持 $targetRate Hz / '
        '$bitrateKbps kbps 的采样率与码率组合',
      );
    }
    final ShineT encoder = initialized;

    final _Resampler? resampler = _createResampler(
      sourceRate: info.sampleRate,
      targetRate: targetRate,
      channels: outputChannels,
    );

    final passSamples = shineSamplesPerPass(encoder) * outputChannels;
    final passBuffer = Int16List(passSamples);
    var passFill = 0;
    var writtenBytes = 0;
    final frameBitCounter = _FrameBitCounter(
      sampleRate: targetRate,
      bitrateKbps: bitrateKbps,
    );

    RandomAccessFile? input;
    RandomAccessFile? output;
    var outputCreated = false;
    var succeeded = false;
    var lastReported = -1.0;

    void reportProgress(double value) {
      final progress = value.clamp(0.0, 1.0).toDouble();
      if ((progress - lastReported).abs() < 0.0005) {
        return;
      }
      lastReported = progress;
      onProgress?.call(progress);
    }

    try {
      input = await wavFile.open();
      output = await mp3File.open(mode: FileMode.write);
      outputCreated = true;

      /// 编码一帧并立刻写盘；返回前把帧头的 padding 位与实际帧长对齐
      /// （仅当该帧从 buffer 第 0 字节开始时才需要，见 [_normalizeFramePadding]）。
      Future<void> writeEncodedFrame(ShineEncodeResult encoded) async {
        if (encoded.length <= 0) {
          return;
        }
        if (frameBitCounter.pendingBits == 0) {
          _normalizeFramePadding(encoded.buffer, encoded.length);
        }
        await output!.writeFrom(encoded.buffer, 0, encoded.length);
        writtenBytes += encoded.length;
        frameBitCounter.countFrame();
      }

      /// 把交错 16-bit PCM 喂给 Shine：攒满一个 pass（1152 或 576 帧/声道）
      /// 就编码一帧并立刻写盘，避免把整段音频留在内存里。
      Future<void> writeSamples(Int16List samples) async {
        var offset = 0;
        while (offset < samples.length) {
          final count = math.min(
            passSamples - passFill,
            samples.length - offset,
          );
          passBuffer.setRange(passFill, passFill + count, samples, offset);
          passFill += count;
          offset += count;
          if (passFill == passSamples) {
            await writeEncodedFrame(
              shineEncodeBufferInterleaved(encoder, passBuffer),
            );
            passFill = 0;
          }
        }
      }

      reportProgress(0.0);
      var processedBytes = 0;
      while (processedBytes < info.dataLength) {
        if (isCanceled?.call() ?? false) {
          throw const WavMp3CanceledException();
        }
        final remaining = info.dataLength - processedBytes;
        var want = math.min(_readChunkBytes, remaining);
        // 按帧对齐，保证解码不以半个样本收尾。
        want -= want % info.blockAlign;
        if (want <= 0) {
          break;
        }
        await input.setPosition(info.dataOffset + processedBytes);
        final bytes = await _readExact(input, want);
        if (bytes.length < want) {
          throw const WavMp3Exception('读取 WAV 文件失败：data 数据块被截断');
        }
        final decoded = _decodeChunk(bytes, info);
        final mixed = _downmix(decoded, info.channels, outputChannels);
        final chunk = resampler?.process(mixed) ?? mixed;
        await writeSamples(chunk);
        processedBytes += bytes.length;
        reportProgress(processedBytes / info.dataLength);
      }

      final tail = resampler?.finish();
      if (tail != null && tail.isNotEmpty) {
        await writeSamples(tail);
      }

      // 最后不足一个 pass 的样本补零，编码出完整一帧。
      if (passFill > 0) {
        passBuffer.fillRange(passFill, passSamples, 0);
        await writeEncodedFrame(
          shineEncodeBufferInterleaved(encoder, passBuffer),
        );
        passFill = 0;
      }

      // Shine 的 BitStream 以 32-bit 字写出，最后一帧帧尾不足一个字的比特会
      // 留在缓存里，直接结束会少写 0~3 字节（末尾帧被截断）。再编码一个静音帧，
      // 缓存中属于上一帧的字节会先落盘：只写这部分补齐，静音帧本身丢弃。
      final pendingBits = frameBitCounter.pendingBits;
      final missingBytes = pendingBits % 8 == 0 ? pendingBits ~/ 8 : 0;
      if (missingBytes > 0) {
        passBuffer.fillRange(0, passSamples, 0);
        final extra = shineEncodeBufferInterleaved(encoder, passBuffer);
        if (extra.length >= missingBytes) {
          await output.writeFrom(extra.buffer, 0, missingBytes);
          writtenBytes += missingBytes;
        }
      } else {
        final flushed = shineFlush(encoder);
        if (flushed.length > 0) {
          await output.writeFrom(flushed.buffer, 0, flushed.length);
          writtenBytes += flushed.length;
        }
      }
      await output.flush();

      reportProgress(1.0);
      succeeded = true;
      return WavMp3Result(
        inputBytes: await wavFile.length(),
        outputBytes: writtenBytes,
        durationMs: info.durationMs,
        sourceSampleRate: info.sampleRate,
        sourceChannels: info.channels,
        outputSampleRate: targetRate,
        outputChannels: outputChannels,
        bitrateKbps: bitrateKbps,
        resampled: resampled,
      );
    } on WavMp3Exception {
      rethrow;
    } on FileSystemException catch (error) {
      throw WavMp3Exception('本地 MP3 压缩失败：${error.message}');
    } catch (error) {
      throw WavMp3Exception('本地 MP3 压缩失败：$error');
    } finally {
      try {
        await input?.close();
      } catch (_) {
        // 忽略关闭异常。
      }
      try {
        await output?.close();
      } catch (_) {
        // 忽略关闭异常。
      }
      try {
        shineClose(encoder);
      } catch (_) {
        // 忽略关闭异常。
      }
      if (!succeeded && outputCreated) {
        await _deleteOutputQuietly(mp3File);
      }
    }
  }

  /// 在后台 isolate 中执行 [encode]，避免编码（纯 Dart，CPU 密集）卡住 UI。
  ///
  /// 进度通过 `SendPort` 回传；[isCanceled] 在主 isolate 每 100ms 轮询一次，
  /// 取消时通知后台 isolate 停编并删除输出（若后台 3 秒内未响应则强制 kill）。
  /// 参数与 [encode] 相同，异常统一为中文 [WavMp3Exception]。
  static Future<WavMp3Result> encodeInBackground(
    File wavFile,
    File mp3File, {
    int bitrateKbps = 96,
    void Function(double progress)? onProgress,
    bool Function()? isCanceled,
  }) async {
    if (isCanceled?.call() ?? false) {
      throw const WavMp3CanceledException();
    }
    final events = ReceivePort();
    final errors = ReceivePort();
    final exits = ReceivePort();
    final subscriptions = <StreamSubscription<dynamic>>[];
    final completer = Completer<WavMp3Result>();
    Isolate? isolate;
    SendPort? workerControl;
    var cancelRequested = false;
    var cancelDelivered = false;
    var isolateCrashed = false;
    Timer? pollTimer;
    Timer? killTimer;
    Timer? exitTimer;

    void requestCancel() {
      final control = workerControl;
      if (control == null || cancelDelivered) {
        // 后台 isolate 可能还没把控制端口号传回来，ready 消息到达后会补发。
        return;
      }
      cancelDelivered = true;
      control.send(const <String, Object?>{'type': 'cancel'});
    }

    void completeError(Object error) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }

    subscriptions.add(
      events.listen((dynamic message) {
        if (message is! Map) {
          return;
        }
        final type = message['type'];
        if (type == 'ready') {
          final control = message['control'];
          if (control is SendPort) {
            workerControl = control;
            if (cancelRequested) {
              requestCancel();
            }
          }
        } else if (type == 'progress') {
          final value = message['value'];
          if (value is num) {
            try {
              onProgress?.call(value.toDouble().clamp(0.0, 1.0).toDouble());
            } catch (error) {
              completeError(WavMp3Exception('进度回调失败：$error'));
            }
          }
        } else if (type == 'result') {
          if (cancelRequested) {
            completeError(const WavMp3CanceledException());
            return;
          }
          try {
            completer.complete(_resultFromMessage(message));
          } catch (error) {
            completeError(WavMp3Exception('解析后台编码结果失败：$error'));
          }
        } else if (type == 'error') {
          final text = message['message'];
          final messageText = text is String && text.isNotEmpty ? text : '未知错误';
          if (cancelRequested || message['canceled'] == true) {
            completeError(const WavMp3CanceledException());
          } else {
            completeError(WavMp3Exception(messageText));
          }
        }
      }),
    );
    subscriptions.add(
      errors.listen((dynamic message) {
        isolateCrashed = true;
        final detail = message is List && message.isNotEmpty
            ? message.first
            : message;
        completeError(WavMp3Exception('本地 MP3 压缩失败（后台编码异常）：$detail'));
      }),
    );
    subscriptions.add(
      exits.listen((dynamic _) {
        if (completer.isCompleted) {
          return;
        }
        // 正常情况下先收到 result 消息；留一点宽限期避免误报。
        exitTimer = Timer(const Duration(milliseconds: 300), () {
          if (!completer.isCompleted) {
            isolateCrashed = true;
            completeError(const WavMp3Exception('本地 MP3 压缩失败（后台编码进程异常退出）'));
          }
        });
      }),
    );

    try {
      try {
        isolate = await Isolate.spawn<List<Object?>>(
          _isolateMain,
          <Object?>[events.sendPort, wavFile.path, mp3File.path, bitrateKbps],
          onError: errors.sendPort,
          onExit: exits.sendPort,
          debugName: 'wav-mp3-encoder',
        );
      } catch (error) {
        throw WavMp3Exception('无法启动后台 MP3 压缩任务：$error');
      }

      if (isCanceled != null) {
        pollTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
          if (completer.isCompleted) {
            timer.cancel();
            return;
          }
          if (cancelRequested) {
            return;
          }
          if (isCanceled()) {
            cancelRequested = true;
            requestCancel();
            killTimer = Timer(const Duration(seconds: 3), () {
              if (!completer.isCompleted) {
                isolateCrashed = true;
                isolate?.kill(priority: Isolate.immediate);
              }
            });
          }
        });
      }

      return await completer.future;
    } on WavMp3Exception {
      rethrow;
    } catch (error) {
      if (cancelRequested) {
        throw const WavMp3CanceledException();
      }
      throw WavMp3Exception('本地 MP3 压缩失败：$error');
    } finally {
      pollTimer?.cancel();
      killTimer?.cancel();
      exitTimer?.cancel();
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      events.close();
      errors.close();
      exits.close();
      isolate?.kill(priority: Isolate.immediate);
      if (cancelRequested || isolateCrashed) {
        // 兜底：后台进程被 kill / 崩溃时可能没机会删掉半成品。
        await _deleteOutputQuietly(mp3File);
      }
    }
  }

  /// 仅供单元测试：把 [info] 对应的 data 字节块解码为交错 16-bit PCM。
  ///
  /// 生产路径使用同一套 [_decodeChunk] 分块解码，这里暴露出来便于断言
  /// 24-bit / float 等格式的缩放与符号扩展是否正确。
  @visibleForTesting
  static Int16List decodeChunkForTesting(Uint8List bytes, WavInfo info) =>
      _decodeChunk(bytes, info);

  /// 从 result 消息还原 [WavMp3Result]（isolate 返回的是 map）。
  static WavMp3Result _resultFromMessage(Map<dynamic, dynamic> message) {
    int readInt(String key) {
      final value = message[key];
      if (value is! num) {
        throw FormatException('后台编码结果缺少字段 $key');
      }
      return value.toInt();
    }

    return WavMp3Result(
      inputBytes: readInt('inputBytes'),
      outputBytes: readInt('outputBytes'),
      durationMs: readInt('durationMs'),
      sourceSampleRate: readInt('sourceSampleRate'),
      sourceChannels: readInt('sourceChannels'),
      outputSampleRate: readInt('outputSampleRate'),
      outputChannels: readInt('outputChannels'),
      bitrateKbps: readInt('bitrateKbps'),
      resampled: message['resampled'] == true,
    );
  }

  /// 后台 isolate 入口：只做文件 IO 与编码，不碰 Flutter binding。
  static Future<void> _isolateMain(List<Object?> args) async {
    final events = args[0] as SendPort;
    final wavPath = args[1] as String;
    final mp3Path = args[2] as String;
    final bitrateKbps = args[3] as int;
    final control = ReceivePort();
    var canceled = false;
    control.listen((dynamic message) {
      if (message is Map && message['type'] == 'cancel') {
        canceled = true;
      }
    });
    events.send(<String, Object?>{
      'type': 'ready',
      'control': control.sendPort,
    });
    try {
      final result = await encode(
        File(wavPath),
        File(mp3Path),
        bitrateKbps: bitrateKbps,
        onProgress: (progress) => events.send(<String, Object?>{
          'type': 'progress',
          'value': progress,
        }),
        isCanceled: () => canceled,
      );
      events.send(<String, Object?>{
        'type': 'result',
        'inputBytes': result.inputBytes,
        'outputBytes': result.outputBytes,
        'durationMs': result.durationMs,
        'sourceSampleRate': result.sourceSampleRate,
        'sourceChannels': result.sourceChannels,
        'outputSampleRate': result.outputSampleRate,
        'outputChannels': result.outputChannels,
        'bitrateKbps': result.bitrateKbps,
        'resampled': result.resampled,
      });
    } on WavMp3CanceledException {
      events.send(const <String, Object?>{
        'type': 'error',
        'message': '已取消',
        'canceled': true,
      });
    } on WavMp3Exception catch (error) {
      events.send(<String, Object?>{
        'type': 'error',
        'message': error.message,
        'canceled': false,
      });
    } catch (error) {
      events.send(<String, Object?>{
        'type': 'error',
        'message': '本地 MP3 压缩失败：$error',
        'canceled': false,
      });
    } finally {
      control.close();
    }
  }

  /// 根据源声道数决定输出声道：1→mono，2→stereo，>2→平均混合为 mono。
  static int _outputChannelCount(int sourceChannels) {
    if (sourceChannels == 1) {
      return 1;
    }
    if (sourceChannels == 2) {
      return 2;
    }
    return 1;
  }

  /// 按源/目标采样率创建重采样器；采样率相同时返回 null（直接透传）。
  static _Resampler? _createResampler({
    required int sourceRate,
    required int targetRate,
    required int channels,
  }) {
    if (sourceRate == targetRate) {
      return null;
    }
    if (sourceRate % targetRate == 0) {
      return _BlockAverageResampler(
        factor: sourceRate ~/ targetRate,
        channels: channels,
      );
    }
    return _LinearResampler(
      sourceRate: sourceRate,
      targetRate: targetRate,
      channels: channels,
    );
  }

  /// 解析 `fmt ` 块。返回的 blockAlign 至少为“声道数×每样本字节数”。
  static _WavFormat _parseFmtChunk(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final rawFormat = data.getUint16(0, Endian.little);
    final channels = data.getUint16(2, Endian.little);
    final sampleRate = data.getUint32(4, Endian.little);
    final declaredBlockAlign = data.getUint16(12, Endian.little);
    final bitsPerSample = data.getUint16(14, Endian.little);

    var formatCode = rawFormat;
    if (rawFormat == 0xFFFE) {
      // WAVE_FORMAT_EXTENSIBLE：cbSize + validBits + channelMask + SubFormat GUID。
      if (bytes.length < 40) {
        throw const WavMp3Exception('WAV 文件 WAVE_FORMAT_EXTENSIBLE 格式块不完整');
      }
      final cbSize = data.getUint16(16, Endian.little);
      if (cbSize < 22) {
        throw const WavMp3Exception('WAV 文件 WAVE_FORMAT_EXTENSIBLE 格式块不完整');
      }
      formatCode = data.getUint16(24, Endian.little);
    }

    if (channels == 0 || channels > 32) {
      throw WavMp3Exception('不支持的 WAV 声道数：$channels');
    }
    if (sampleRate == 0) {
      throw const WavMp3Exception('WAV 文件采样率无效');
    }

    final String format;
    final int bytesPerSample;
    if (formatCode == 1) {
      if (bitsPerSample != 8 &&
          bitsPerSample != 16 &&
          bitsPerSample != 24 &&
          bitsPerSample != 32) {
        throw WavMp3Exception(
          '不支持的 WAV 位深：$bitsPerSample bit（PCM 仅支持 8/16/24/32 bit）',
        );
      }
      format = 'pcm';
      bytesPerSample = bitsPerSample ~/ 8;
    } else if (formatCode == 3) {
      if (bitsPerSample != 32 && bitsPerSample != 64) {
        throw WavMp3Exception(
          '不支持的 WAV 位深：$bitsPerSample bit（IEEE float 仅支持 32/64 bit）',
        );
      }
      format = 'float';
      bytesPerSample = bitsPerSample ~/ 8;
    } else {
      final shown = rawFormat == 0xFFFE
          ? '0xFFFE/0x${formatCode.toRadixString(16).toUpperCase()}'
          : '0x${rawFormat.toRadixString(16).toUpperCase()}';
      throw WavMp3Exception(
        '不支持的 WAV 音频编码（format $shown），仅支持 PCM 与 IEEE float',
      );
    }

    final minBlockAlign = channels * bytesPerSample;
    final blockAlign =
        declaredBlockAlign >= minBlockAlign && declaredBlockAlign > 0
        ? declaredBlockAlign
        : minBlockAlign;
    return _WavFormat(
      format: format,
      channels: channels,
      sampleRate: sampleRate,
      bitsPerSample: bitsPerSample,
      blockAlign: blockAlign,
    );
  }

  /// 解码一块 data 字节为交错 16-bit PCM（长度 = 帧数 × 源声道数）。
  static Int16List _decodeChunk(Uint8List bytes, WavInfo info) {
    final channels = info.channels;
    final bits = info.bitsPerSample;
    final bytesPerSample = bits ~/ 8;
    final stride = info.blockAlign;
    final frames = bytes.length ~/ stride;
    final output = Int16List(frames * channels);
    final tight = stride == channels * bytesPerSample;
    final offset = bytes.offsetInBytes;

    if (info.format == 'pcm') {
      if (bits == 16 && tight && offset.isEven) {
        // 紧凑布局的小端 16-bit：直接按 Int16List 视图拷贝。
        output.setAll(0, bytes.buffer.asInt16List(offset, frames * channels));
      } else if (bits == 32 && tight && offset % 4 == 0) {
        final source = bytes.buffer.asInt32List(offset, frames * channels);
        for (var i = 0; i < source.length; i++) {
          output[i] = source[i] >> 16;
        }
      } else if (bits == 8) {
        for (var frame = 0; frame < frames; frame++) {
          final base = frame * stride;
          for (var channel = 0; channel < channels; channel++) {
            // 8-bit PCM 是无符号：减 128 后左移 8 位。
            output[frame * channels + channel] =
                (bytes[base + channel] - 128) << 8;
          }
        }
      } else if (bits == 16) {
        final data = ByteData.sublistView(bytes);
        for (var frame = 0; frame < frames; frame++) {
          final base = frame * stride;
          for (var channel = 0; channel < channels; channel++) {
            output[frame * channels + channel] = data.getInt16(
              base + channel * bytesPerSample,
              Endian.little,
            );
          }
        }
      } else if (bits == 24) {
        for (var frame = 0; frame < frames; frame++) {
          final base = frame * stride;
          for (var channel = 0; channel < channels; channel++) {
            final at = base + channel * bytesPerSample;
            var value =
                bytes[at] | (bytes[at + 1] << 8) | (bytes[at + 2] << 16);
            // 24-bit 符号扩展：最高位为 1 时补成负数，再右移 8 位取高 16 位。
            if (value & 0x800000 != 0) {
              value -= 0x1000000;
            }
            output[frame * channels + channel] = value >> 8;
          }
        }
      } else if (bits == 32) {
        final data = ByteData.sublistView(bytes);
        for (var frame = 0; frame < frames; frame++) {
          final base = frame * stride;
          for (var channel = 0; channel < channels; channel++) {
            output[frame * channels + channel] =
                data.getInt32(base + channel * bytesPerSample, Endian.little) >>
                16;
          }
        }
      }
    } else if (bits == 32 && tight && offset % 4 == 0) {
      final source = bytes.buffer.asFloat32List(offset, frames * channels);
      for (var i = 0; i < source.length; i++) {
        output[i] = _floatToPcm16(source[i]);
      }
    } else if (bits == 64 && tight && offset % 8 == 0) {
      final source = bytes.buffer.asFloat64List(offset, frames * channels);
      for (var i = 0; i < source.length; i++) {
        output[i] = _floatToPcm16(source[i]);
      }
    } else {
      final data = ByteData.sublistView(bytes);
      for (var frame = 0; frame < frames; frame++) {
        final base = frame * stride;
        for (var channel = 0; channel < channels; channel++) {
          final at = base + channel * bytesPerSample;
          final value = bits == 32
              ? data.getFloat32(at, Endian.little)
              : data.getFloat64(at, Endian.little);
          output[frame * channels + channel] = _floatToPcm16(value);
        }
      }
    }
    return output;
  }

  /// 浮点样本 [-1, 1] → 16-bit 整数，越界 clamp，NaN 视为静音。
  static int _floatToPcm16(double value) {
    final scaled = value * 32768.0;
    if (scaled.isNaN) {
      return 0;
    }
    if (scaled <= -32768.0) {
      return -32768;
    }
    if (scaled >= 32767.0) {
      return 32767;
    }
    return scaled.round();
  }

  /// 声道下混：源声道数与输出相同则原样返回。
  static Int16List _downmix(
    Int16List input,
    int sourceChannels,
    int targetChannels,
  ) {
    if (sourceChannels == targetChannels) {
      return input;
    }
    final frames = input.length ~/ sourceChannels;
    final output = Int16List(frames * targetChannels);
    if (targetChannels == 1) {
      // 多声道平均：5.1/7.1 的中置人声也能保留。
      for (var frame = 0; frame < frames; frame++) {
        var sum = 0;
        final base = frame * sourceChannels;
        for (var channel = 0; channel < sourceChannels; channel++) {
          sum += input[base + channel];
        }
        output[frame] = (sum / sourceChannels).round();
      }
    } else {
      // 兜底：只取前两声道（当前策略下不会走到这里）。
      for (var frame = 0; frame < frames; frame++) {
        final base = frame * sourceChannels;
        output[frame * 2] = input[base];
        output[frame * 2 + 1] = input[base + 1];
      }
    }
    return output;
  }

  /// 直接从 [RandomAccessFile] 读满 [count] 字节（读到 EOF 时返回实际长度）。
  static Future<Uint8List> _readExact(
    RandomAccessFile reader,
    int count,
  ) async {
    final result = Uint8List(count);
    var offset = 0;
    while (offset < count) {
      final chunk = await reader.read(count - offset);
      if (chunk.isEmpty) {
        break;
      }
      result.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    if (offset == count) {
      return result;
    }
    return Uint8List.sublistView(result, 0, offset);
  }

  /// 取 4 字节 ASCII chunk id。
  static String _ascii(Uint8List bytes, int start, int end) =>
      String.fromCharCodes(bytes, start, end);

  /// 把 MP3 帧头的 padding 位与实际帧长对齐（修正 shine_dart 的浮点取整问题）。
  ///
  /// Shine 用浮点计算每帧槽数，16 kHz/96 kbps、32 kHz/96 kbps 等“每帧字节数
  /// 本应为整数”的组合会出现 431.999… 的误差：padding 位写成 1，实际却只写了
  /// 432 字节。标准解码器按“base+padding = 433 字节”切帧，后续帧全部错位
  /// （ffprobe 报 `Invalid frame size`）。这里按实际写出的帧长重算 padding 位，
  /// 只改帧头 1 bit，payload 不动。
  static void _normalizeFramePadding(Uint8List frame, int length) {
    if (length < 4 || frame[0] != 0xFF || (frame[1] & 0xE0) != 0xE0) {
      return;
    }
    final version = (frame[1] >> 3) & 0x3;
    if (version == 1 || ((frame[1] >> 1) & 0x3) != 1) {
      // 保留版本或非 Layer III：不处理。
      return;
    }
    final bitrateIndex = frame[2] >> 4;
    final sampleRateIndex = (frame[2] >> 2) & 0x3;
    if (bitrateIndex >= bitrates.length || sampleRateIndex >= 3) {
      return;
    }
    final bitrate = bitrates[bitrateIndex][version];
    final sampleRate = switch (version) {
      3 => samplerates[sampleRateIndex],
      2 => samplerates[sampleRateIndex + 3],
      _ => samplerates[sampleRateIndex + 6],
    };
    if (bitrate <= 0 || sampleRate <= 0) {
      return;
    }
    // MPEG-1 每帧 1152 样本（144000 系数）；MPEG-2/2.5 每帧 576 样本（72000）。
    final coefficient = version == 3 ? 144000 : 72000;
    final padding = length - coefficient * bitrate ~/ sampleRate;
    if (padding != 0 && padding != 1) {
      return;
    }
    frame[2] = (frame[2] & 0xFD) | (padding << 1);
  }

  /// 删除输出文件；Windows 上句柄释放有延迟，失败时短暂重试。
  static Future<void> _deleteOutputQuietly(File file) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      try {
        if (!await file.exists()) {
          return;
        }
        await file.delete();
        return;
      } on FileSystemException {
        if (attempt >= 39) {
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }
}

/// WAV `fmt ` 块解析结果。
class _WavFormat {
  const _WavFormat({
    required this.format,
    required this.channels,
    required this.sampleRate,
    required this.bitsPerSample,
    required this.blockAlign,
  });

  final String format;
  final int channels;
  final int sampleRate;
  final int bitsPerSample;
  final int blockAlign;
}

/// 复算 Shine 每帧的 bit 数，用于判断末尾帧是否被 32-bit 字边界截断。
///
/// Shine 每帧输出 `whole_slots + padding` 字节，`padding` 由小数槽位累积
/// 交替决定；这里只复算容量（不碰音频数据），从而得到累计 bit 数：
/// bit 数不是 32 的整数倍时，最后一帧的尾部 1~3 字节还在 BitStream 缓存里。
class _FrameBitCounter {
  _FrameBitCounter({required this.sampleRate, required this.bitrateKbps}) {
    // MPEG-1（32k/44.1k/48k）每帧 1152 样本，MPEG-2（16k/22.05k/24k）576。
    final samplesPerFrame = sampleRate >= 32000 ? 1152 : 576;
    final averageBytes =
        (samplesPerFrame / sampleRate) * (1000.0 * bitrateKbps / 8);
    _wholeSlots = averageBytes.floor();
    _fraction = averageBytes - _wholeSlots;
    _slotLag = -_fraction;
  }

  /// 目标采样率（Shine 支持的采样率之一）。
  final int sampleRate;

  /// MP3 码率（kbps）。
  final int bitrateKbps;

  late final int _wholeSlots;
  late final double _fraction;
  double _slotLag = 0;
  int _totalBits = 0;

  /// 已编码帧累计 bit 数对 32 取余（0/8/16/24，即缓存中尚未落盘的 bit 数）。
  int get pendingBits => _totalBits % 32;

  /// 记录又编码了一帧。
  void countFrame() {
    var padding = 0;
    if (_fraction != 0) {
      padding = _slotLag <= (_fraction - 1.0) ? 1 : 0;
      _slotLag += padding - _fraction;
    }
    _totalBits += 8 * (_wholeSlots + padding);
  }
}

/// 重采样器接口（输入/输出均为交错 16-bit PCM）。
abstract class _Resampler {
  /// 处理一块输入，返回本块产生的输出。
  Int16List process(Int16List input);

  /// 输入结束后吐出剩余输出。
  Int16List finish();
}

/// 整数倍降采样：每 [factor] 帧求平均得到一帧。
///
/// 块平均本身就是低通滤波，天然抑制降采样混叠；跨块用累加器延续，
/// 不会在块边界丢掉半组样本。
class _BlockAverageResampler extends _Resampler {
  _BlockAverageResampler({required this.factor, required this.channels})
    : _accumulator = List<int>.filled(channels, 0);

  /// 降采样倍数（源采样率 / 目标采样率）。
  final int factor;

  /// 声道数。
  final int channels;

  final List<int> _accumulator;
  int _count = 0;

  @override
  Int16List process(Int16List input) {
    final frames = input.length ~/ channels;
    final values = <int>[];
    for (var frame = 0; frame < frames; frame++) {
      final base = frame * channels;
      for (var channel = 0; channel < channels; channel++) {
        _accumulator[channel] += input[base + channel];
      }
      _count++;
      if (_count == factor) {
        for (var channel = 0; channel < channels; channel++) {
          values.add((_accumulator[channel] / factor).round());
          _accumulator[channel] = 0;
        }
        _count = 0;
      }
    }
    return Int16List.fromList(values);
  }

  @override
  Int16List finish() {
    if (_count == 0) {
      return Int16List(0);
    }
    // 末尾不足一组的样本也输出平均，避免短文件变静音（误差 < 1 个目标帧）。
    final values = List<int>.filled(channels, 0);
    for (var channel = 0; channel < channels; channel++) {
      values[channel] = (_accumulator[channel] / _count).round();
      _accumulator[channel] = 0;
    }
    _count = 0;
    return Int16List.fromList(values);
  }
}

/// 通用线性插值重采样（含整数倍升采样与非整数倍降采样）。
///
/// 用全局小数相位 `_nextOutPos`（单位：源帧）定位输出样本，跨块保留上一帧
/// 与相位，块边界连续；精度对 ASR 足够。
class _LinearResampler extends _Resampler {
  _LinearResampler({
    required this.sourceRate,
    required this.targetRate,
    required this.channels,
  }) : _step = sourceRate / targetRate,
       _previous = Int16List(channels);

  /// 源采样率。
  final int sourceRate;

  /// 目标采样率。
  final int targetRate;

  /// 声道数。
  final int channels;

  /// 每个输出样本在源时间轴上前进的帧数。
  final double _step;

  final Int16List _previous;
  bool _hasPrevious = false;
  double _nextOutPos = 0.0;
  int _inputFrames = 0;
  int _emittedFrames = 0;

  @override
  Int16List process(Int16List input) {
    final frames = input.length ~/ channels;
    if (frames == 0) {
      return Int16List(0);
    }
    final values = <int>[];
    for (var frame = 0; frame < frames; frame++) {
      final base = frame * channels;
      final currentIndex = _inputFrames;
      if (!_hasPrevious) {
        // 第一个源帧：输出位置 0（可能还有更多落在同一帧上的输出）。
        while (_nextOutPos <= currentIndex) {
          for (var channel = 0; channel < channels; channel++) {
            values.add(input[base + channel]);
          }
          _emittedFrames++;
          _nextOutPos += _step;
        }
      } else {
        final previousIndex = currentIndex - 1;
        // 只输出落在 [上一帧, 当前帧) 区间的位置，跨块部分留到下一块。
        while (_nextOutPos < currentIndex) {
          final fraction = _nextOutPos - previousIndex;
          for (var channel = 0; channel < channels; channel++) {
            final from = _previous[channel];
            final to = input[base + channel];
            values.add((from + (to - from) * fraction).round());
          }
          _emittedFrames++;
          _nextOutPos += _step;
        }
      }
      for (var channel = 0; channel < channels; channel++) {
        _previous[channel] = input[base + channel];
      }
      _hasPrevious = true;
      _inputFrames++;
    }
    return Int16List.fromList(values);
  }

  @override
  Int16List finish() {
    if (!_hasPrevious) {
      return Int16List(0);
    }
    final targetFrames = (_inputFrames * targetRate / sourceRate).round();
    final values = <int>[];
    // 末尾不足一个插值区间的输出用最后一帧延音补齐。
    while (_emittedFrames < targetFrames) {
      for (var channel = 0; channel < channels; channel++) {
        values.add(_previous[channel]);
      }
      _emittedFrames++;
    }
    return Int16List.fromList(values);
  }
}
