import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 待翻译的图片（原始字节 + MIME 类型）。
///
/// 哔哩哔哩 Index-Translate 的公开接口使用 OpenAI 兼容的 `image_url` 格式，
/// 支持 `data:image/png;base64,...` data URL；[dataUrl] 负责生成该字符串。
class TranslationImage {
  const TranslationImage({required this.bytes, required this.mimeType});

  /// 图片字节（已按需压缩 / 缩放）。
  final Uint8List bytes;

  /// 图片 MIME 类型，如 `image/png`、`image/jpeg`。
  final String mimeType;

  /// 生成 OpenAI 兼容的 base64 data URL。
  String get dataUrl => 'data:$mimeType;base64,${base64Encode(bytes)}';

  /// 图片字节数。
  int get length => bytes.length;

  /// 接口支持的 MIME 类型（官方文档：PNG / JPEG / WEBP / BMP / GIF）。
  static const Set<String> supportedMimeTypes = <String>{
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/bmp',
    'image/gif',
  };

  /// 推荐的最长边上限（官方建议 512–2048，取 1600 兼顾文字可读性与体积）。
  static const int preferredMaxEdge = 1600;

  /// 超过该字节数时重新编码压缩，避免请求体过大。
  static const int softMaxBytes = 2500 * 1024;

  /// 压缩后仍超过该字节数则拒绝上传（避免慢请求与内存峰值）。
  static const int hardMaxBytes = 6 * 1024 * 1024;

  /// 根据文件头识别图片 MIME 类型；无法识别返回 null。
  static String? detectMimeType(Uint8List bytes) {
    bool startsWith(List<int> signature, [int offset = 0]) {
      if (bytes.length < offset + signature.length) return false;
      for (var i = 0; i < signature.length; i++) {
        if (bytes[offset + i] != signature[i]) return false;
      }
      return true;
    }

    if (startsWith(const <int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ])) {
      return 'image/png';
    }
    if (startsWith(const <int>[0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (startsWith(const <int>[0x47, 0x49, 0x46, 0x38])) return 'image/gif';
    if (startsWith(const <int>[0x52, 0x49, 0x46, 0x46]) &&
        startsWith(const <int>[0x57, 0x45, 0x42, 0x50], 8)) {
      return 'image/webp';
    }
    if (startsWith(const <int>[0x42, 0x4D])) return 'image/bmp';
    return null;
  }

  /// 把原始图片准备为可上传的 [TranslationImage]：
  ///
  /// - 识别 MIME 类型（识别失败抛 [FormatException]）；
  /// - 最长边超过 [preferredMaxEdge] 时按比例缩放；
  /// - 原始体积过大 / BMP / GIF 时统一重新编码为 PNG；
  /// - 压缩后仍超过 [hardMaxBytes] 时抛 [FormatException]。
  static Future<TranslationImage> prepare(
    Uint8List raw, {
    int maxEdge = preferredMaxEdge,
  }) async {
    if (raw.isEmpty) throw const FormatException('图片内容为空');
    final mime = detectMimeType(raw);
    if (mime == null) throw const FormatException('不支持的图片格式');
    final edge = maxEdge < 512 ? 512 : maxEdge;

    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(raw);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 || height <= 0) {
        throw const FormatException('图片尺寸异常');
      }
      final longest = math.max(width, height);
      final needsResize = longest > edge;
      final needsReencode =
          needsResize ||
          raw.length > softMaxBytes ||
          mime == 'image/bmp' ||
          mime == 'image/gif';
      if (!needsReencode) {
        return TranslationImage(bytes: raw, mimeType: mime);
      }
      final scale = needsResize ? edge / longest : 1.0;
      final targetWidth = math.max(1, (width * scale).round());
      final targetHeight = math.max(1, (height * scale).round());
      codec = await descriptor.instantiateCodec(
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException('图片编码失败');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (bytes.isEmpty) throw const FormatException('图片编码失败');
      if (bytes.length > hardMaxBytes) {
        throw const FormatException('图片过大，请换一张更小的图片');
      }
      return TranslationImage(bytes: bytes, mimeType: 'image/png');
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('图片解析失败，请换一张图片');
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}
