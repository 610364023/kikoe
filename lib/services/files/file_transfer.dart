import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/storage/local_store.dart';

/// 文件读写失败（可直接展示给用户）。
class FileTransferException implements Exception {
  const FileTransferException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 用户选择保存后的文件。
class SavedTextFile {
  const SavedTextFile({required this.name, this.path});

  /// 文件名（含扩展名）。
  final String name;

  /// 平台路径（Android 为 content:// URI，桌面为绝对路径）。
  final String? path;
}

/// 用户选择的待导入文本文件。
class PickedTextFile {
  const PickedTextFile({required this.name, required this.content});

  /// 文件名（含扩展名）。
  final String name;

  /// UTF-8 / GB18030 解码后的文本内容。
  final String content;

  /// 扩展名（小写，不含点）。
  String get extension {
    final index = name.lastIndexOf('.');
    if (index <= 0 || index == name.length - 1) return '';
    return name.substring(index + 1).toLowerCase();
  }
}

/// 导入文件解析结果：普通字幕文本或 ASR 原始返回 JSON。
class ParsedImportedFile {
  const ParsedImportedFile({this.subtitleText, this.rawJson});

  /// 字幕文本（LRC/SRT/VTT/纯文本）。
  final String? subtitleText;

  /// ASR 原始返回数据（`.json`）。
  final Map<String, dynamic>? rawJson;

  bool get isRawJson => rawJson != null;
}

/// 字幕文件导入 / 导出通道。
///
/// - Android：通过平台通道拉起系统「另存为 / 打开文件」界面（SAF），
///   无需存储权限；
/// - 桌面等不支持系统文件选择器的平台：导出退化为写入应用目录
///   `exports/`，导入提示改用剪贴板；
/// - 单元/组件测试可 mock [channel]。
class FileTransfer {
  const FileTransfer();

  /// 平台通道名（与 `android/.../MainActivity.kt` 保持一致）。
  static const String channelName = 'kikoe/file_transfer';

  /// 平台通道。
  static const MethodChannel channel = MethodChannel(channelName);

  /// 导出文本到用户选择的位置。
  ///
  /// 返回 null 表示用户取消。
  Future<SavedTextFile?> saveText({
    required String suggestedName,
    required String content,
    String mimeType = 'text/plain',
  }) async {
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(
        'saveText',
        <String, dynamic>{
          'name': suggestedName,
          'content': content,
          'mimeType': mimeType,
        },
      );
      if (result == null) return null;
      return SavedTextFile(
        name: result['name']?.toString() ?? suggestedName,
        path: result['path']?.toString(),
      );
    } on MissingPluginException {
      return _saveToAppExports(suggestedName, content);
    } on PlatformException catch (error) {
      throw FileTransferException(error.message ?? '保存文件失败');
    }
  }

  /// 让用户选择一个文本文件并读取内容。
  ///
  /// 返回 null 表示用户取消；平台不支持时抛 [FileTransferException]。
  Future<PickedTextFile?> pickTextFile({
    List<String> mimeTypes = const <String>[
      'text/*',
      'application/json',
      'application/octet-stream',
    ],
  }) async {
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(
        'pickText',
        <String, dynamic>{'mimeTypes': mimeTypes},
      );
      if (result == null) return null;
      final content = result['content']?.toString() ?? '';
      if (content.isEmpty) {
        throw const FileTransferException('文件内容为空');
      }
      return PickedTextFile(
        name: result['name']?.toString() ?? 'import.txt',
        content: content,
      );
    } on MissingPluginException {
      throw const FileTransferException('当前平台不支持选择文件，可改用「从剪贴板导入」');
    } on PlatformException catch (error) {
      throw FileTransferException(error.message ?? '读取文件失败');
    }
  }

  /// 解析导入的文本：标准字幕（LRC/SRT/VTT）直接用；
  /// JSON 尝试解析 ASR 原始返回数据。
  ParsedImportedFile? parseImportedContent(String content, String fileName) {
    final text = content.trim();
    if (text.isEmpty) return null;
    final lower = fileName.toLowerCase();
    final looksJson = lower.endsWith('.json') || text.startsWith('{');
    if (looksJson) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          return ParsedImportedFile(
            rawJson: Map<String, dynamic>.from(decoded),
          );
        }
      } catch (_) {
        // 不是 JSON：继续按字幕文本解析。
      }
    }
    return ParsedImportedFile(subtitleText: text);
  }

  Future<SavedTextFile> _saveToAppExports(String name, String content) async {
    try {
      final dir = Directory(
        '${AppPaths.root.path}${Platform.pathSeparator}exports',
      );
      if (!await dir.exists()) await dir.create(recursive: true);
      var fileName = name.trim().isEmpty ? 'lyrics.txt' : name.trim();
      var file = File('${dir.path}${Platform.pathSeparator}$fileName');
      var index = 1;
      while (await file.exists()) {
        final dot = fileName.lastIndexOf('.');
        final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
        final ext = dot > 0 ? fileName.substring(dot) : '';
        file = File('${dir.path}${Platform.pathSeparator}$stem ($index)$ext');
        index += 1;
      }
      await file.writeAsString(content, flush: true);
      return SavedTextFile(name: file.uri.pathSegments.last, path: file.path);
    } catch (error) {
      throw FileTransferException('保存文件失败：$error');
    }
  }
}
