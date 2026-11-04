import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../app_services.dart';
import '../../core/storage/local_store.dart';
import '../download/download_utils.dart';

/// 流媒体文件缓存：把一首网络曲目完整缓存到 `AppPaths.audioCache`，
/// 供“边听边缓存”场景使用（播放模块也可自行写入该目录）。
///
/// 文件名由 URL 的 SHA-1 决定，避免不同曲目/音质互相覆盖。
class MediaCache {
  MediaCache(this.services);

  final AppServices services;

  static String keyForUrl(String url) =>
      sha1.convert(utf8.encode(url)).toString();

  static String fileNameForUrl(String url) {
    final ext = fileExtension(url);
    return '${keyForUrl(url)}${ext.isEmpty ? '.cache' : ext}';
  }

  Future<Directory?> _directory() async {
    try {
      return AppPaths.audioCache;
    } catch (_) {
      return null;
    }
  }

  /// 查找某个网络地址是否已有完整缓存文件。
  Future<File?> lookup(String url) async {
    if (url.isEmpty) return null;
    final dir = await _directory();
    if (dir == null) return null;
    final file = File(
      '${dir.path}${Platform.pathSeparator}${fileNameForUrl(url)}',
    );
    try {
      if (await file.exists() && await file.length() > 0) return file;
    } catch (_) {}
    return null;
  }

  /// 下载并缓存网络文件（支持从上次中断的 .part 继续）。
  ///
  /// 不保证并发安全；调用方应避免对同一 URL 同时调用。
  Future<File> storeFromUrl(String url) async {
    final dir = await _directory();
    if (dir == null) throw StateError('本地目录尚未初始化');
    final resolved = services.api.resolveMediaUrl(url);
    if (resolved.isEmpty) throw ArgumentError('缓存地址为空');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${fileNameForUrl(resolved)}',
    );
    try {
      if (await file.exists() && await file.length() > 0) return file;
    } catch (_) {}
    final part = File('${file.path}.part');
    var received = 0;
    try {
      if (await part.exists()) received = await part.length();
    } catch (_) {}
    final headers = <String, String>{...services.api.authHeadersFor(resolved)};
    if (received > 0) headers['Range'] = 'bytes=$received-';
    final response = await services.api.dio.get<ResponseBody>(
      resolved,
      options: Options(
        responseType: ResponseType.stream,
        headers: headers,
        receiveTimeout: const Duration(minutes: 15),
        sendTimeout: const Duration(seconds: 60),
        validateStatus: (status) =>
            status != null && (status < 400 || status == 416),
      ),
    );
    if ((response.statusCode ?? 0) == 416) {
      try {
        await part.delete();
      } catch (_) {}
      throw StateError('缓存断点已失效');
    }
    final body = response.data;
    if (body == null) throw StateError('缓存响应为空');
    final partial = response.statusCode == 206 && received > 0;
    if (!partial) received = 0;
    final sink = part.openWrite(
      mode: partial && received > 0 ? FileMode.append : FileMode.write,
    );
    var bytes = received;
    try {
      await for (final chunk in body.stream) {
        sink.add(chunk);
        bytes += chunk.length;
      }
    } finally {
      try {
        await sink.flush();
      } catch (_) {}
      try {
        await sink.close();
      } catch (_) {}
    }
    if (bytes <= 0) {
      try {
        await part.delete();
      } catch (_) {}
      throw StateError('缓存内容为空');
    }
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
    await part.rename(file.path);
    return file;
  }

  /// 缓存目录大小（字节）。
  Future<int> size() async {
    try {
      return await AppPaths.directorySize(AppPaths.audioCache);
    } catch (_) {
      return 0;
    }
  }
}
