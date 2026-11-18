// ignore_for_file: depend_on_referenced_packages
// 字幕导入/导出通道：通道协议 + 导入内容解析 + 桌面兜底写文件。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/services/files/file_transfer.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.rootPath);

  final String rootPath;

  String _ensure(String name) {
    final dir = Directory('$rootPath${Platform.pathSeparator}$name');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getApplicationSupportPath() async => _ensure('support');

  @override
  Future<String?> getTemporaryPath() async => _ensure('tmp');

  @override
  Future<String?> getApplicationCachePath() async => _ensure('cache');

  @override
  Future<String?> getApplicationDocumentsPath() async => _ensure('documents');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  final calls = <MethodCall>[];

  setUpAll(() async {
    root = Directory.systemTemp.createTempSync('kikoe_file_transfer_');
    PathProviderPlatform.instance = _TestPathProvider(root.path);
    await AppPaths.init();
  });

  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FileTransfer.channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'saveText':
              return <String, dynamic>{'name': '歌词.lrc', 'path': 'content://x'};
            case 'pickText':
              return <String, dynamic>{
                'name': '歌词.srt',
                'content': '1\n00:00:00,000 --> 00:00:01,000\n你好\n',
              };
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FileTransfer.channel, null);
  });

  test('saveText 传递文件名/MIME/内容并返回保存信息', () async {
    final saved = await const FileTransfer().saveText(
      suggestedName: '歌词.lrc',
      content: '[00:01.00]你好',
      mimeType: 'text/plain',
    );
    expect(saved, isNotNull);
    expect(saved!.name, '歌词.lrc');
    expect(saved.path, 'content://x');
    expect(calls.single.method, 'saveText');
    final args = calls.single.arguments as Map;
    expect(args['name'], '歌词.lrc');
    expect(args['content'], '[00:01.00]你好');
    expect(args['mimeType'], 'text/plain');
  });

  test('saveText 取消返回 null', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FileTransfer.channel, (call) async => null);
    expect(
      await const FileTransfer().saveText(
        suggestedName: 'a.lrc',
        content: 'x',
      ),
      isNull,
    );
  });

  test('saveText 平台错误转中文异常', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          FileTransfer.channel,
          (call) async =>
              throw PlatformException(code: 'write_failed', message: '无法写入'),
        );
    expect(
      () => const FileTransfer().saveText(suggestedName: 'a.lrc', content: 'x'),
      throwsA(
        isA<FileTransferException>().having(
          (error) => error.message,
          'message',
          '无法写入',
        ),
      ),
    );
  });

  test('pickTextFile 返回文件名与内容', () async {
    final picked = await const FileTransfer().pickTextFile();
    expect(picked, isNotNull);
    expect(picked!.name, '歌词.srt');
    expect(picked.extension, 'srt');
    expect(picked.content, contains('你好'));
    expect(calls.single.method, 'pickText');
  });

  test('平台不支持文件选择时提示改用剪贴板', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FileTransfer.channel, null);
    expect(
      () => const FileTransfer().pickTextFile(),
      throwsA(
        isA<FileTransferException>().having(
          (error) => error.message,
          'message',
          contains('剪贴板'),
        ),
      ),
    );
  });

  test('桌面兜底：导出写入应用 exports 目录', () async {
    // 不注册 mock handler：MethodChannel 抛 MissingPluginException。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FileTransfer.channel, null);
    final saved = await const FileTransfer().saveText(
      suggestedName: '兜底字幕.lrc',
      content: '[00:01.00]测试',
    );
    expect(saved, isNotNull);
    final file = File(saved!.path!);
    expect(await file.exists(), isTrue);
    expect(await file.readAsString(), '[00:01.00]测试');
    expect(saved.path, contains('exports'));
  });

  test('parseImportedContent 识别字幕与 ASR 原始 JSON', () {
    const transfer = FileTransfer();
    final lrc = transfer.parseImportedContent('[00:01.00]你好', 'a.lrc');
    expect(lrc?.subtitleText, '[00:01.00]你好');
    expect(lrc?.rawJson, isNull);
    final raw = transfer.parseImportedContent(
      '{"transcripts":[{"text":"你好"}]}',
      'raw.json',
    );
    expect(raw?.isRawJson, isTrue);
    expect(raw?.rawJson?['transcripts'], isA<List>());
    // 后缀是 json 但内容不是 JSON：按字幕文本处理。
    final invalid = transfer.parseImportedContent('不是 json', 'x.json');
    expect(invalid?.subtitleText, '不是 json');
    expect(transfer.parseImportedContent('   ', 'a.lrc'), isNull);
  });
}
