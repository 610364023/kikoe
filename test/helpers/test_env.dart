// path_provider_platform_interface 是 path_provider 的传递依赖；测试中仅用于
// 把应用私有目录指向临时目录。
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 把 path_provider 指向测试临时目录的假实现。
class TestPathProviderPlatform extends PathProviderPlatform {
  TestPathProviderPlatform(this.rootPath);

  final String rootPath;

  String _ensure(String name) {
    final dir = Directory('$rootPath${Platform.pathSeparator}$name');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getTemporaryPath() async => _ensure('tmp');

  @override
  Future<String?> getApplicationSupportPath() async => _ensure('support');

  @override
  Future<String?> getApplicationDocumentsPath() async => _ensure('documents');

  @override
  Future<String?> getApplicationCachePath() async => _ensure('cache');

  @override
  Future<String?> getLibraryPath() async => _ensure('library');

  @override
  Future<String?> getDownloadsPath() async => _ensure('downloads');
}

/// 初始化测试运行环境：
/// - 绑定 Flutter 测试消息通道；
/// - path_provider 指向独立临时目录；
/// - SharedPreferences 清空为给定值；
/// - 初始化 [AppPaths]（只初始化一次，多次调用复用首次目录）。
///
/// 返回本次使用的临时根目录。
Future<Directory> setUpTestEnvironment({
  Map<String, Object> preferences = const {},
}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final root = Directory.systemTemp.createTempSync('kikoe_test_');
  PathProviderPlatform.instance = TestPathProviderPlatform(root.path);
  SharedPreferences.setMockInitialValues(preferences);
  await AppPaths.init();
  return root;
}

/// 排空微任务队列（等待若干零延时事件循环）。
Future<void> pumpEventQueue({int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
