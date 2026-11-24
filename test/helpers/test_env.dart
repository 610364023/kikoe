// path_provider_platform_interface 是 path_provider 的传递依赖；测试中仅用于
// 把应用私有目录指向临时目录。
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 加载真实系统字体作为默认字体（覆盖 flutter_test 的方块测试字体）。
///
/// - widget 测试：真实字体度量避免「测试字体过宽」导致的假性 overflow；
/// - 截图测试：中文/日文能正常渲染。
///
/// 字体来源必须是**环境无关**的：测试断言不得依赖具体字体的像素度量，
/// 因为 CI（ubuntu-latest）默认没有 CJK 字体，会退化为 flutter_test 的方块字体。
/// 用 `KIKOE_TEST_SKIP_FONTS=1` 可复现 CI 行为（full suite 必须同样全绿），
/// `KIKOE_TEST_FONT=<path>` 可指定字体文件。
Future<void> loadTestFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  if (Platform.environment['KIKOE_TEST_SKIP_FONTS'] == '1') return;
  final override = Platform.environment['KIKOE_TEST_FONT'];
  final candidates = <String>[
    if (override != null && override.isNotEmpty) override,
    r'C:\Windows\Fonts\simhei.ttf',
    r'C:\Windows\Fonts\msyh.ttc',
    r'C:\Windows\Fonts\segoeui.ttf',
    '/System/Library/Fonts/PingFang.ttc',
    '/System/Library/Fonts/STHeiti Light.ttc',
    '/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
    '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc',
  ];
  for (final path in candidates) {
    final file = File(path);
    if (!file.existsSync()) continue;
    try {
      final bytes = file.readAsBytesSync();
      // 同时注册到 Roboto 与测试字体的族名，确保 app 主题与默认文本都能命中。
      for (final family in ['Roboto', 'FlutterTest']) {
        final loader = FontLoader(family)
          ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
      return;
    } catch (_) {
      // 该字体不可用则尝试下一个。
    }
  }
  // 不再静默退化：没有真实字体时 test 字体度量与本地开发机不同，
  // 见到这条日志先检查是否有断言依赖了具体字体宽度。
  debugPrint(
    '[test] 未找到系统 CJK 字体，使用 flutter_test 方块测试字体。'
    '测试断言必须与字体度量无关（可用 KIKOE_TEST_FONT 指定字体文件）。',
  );
}

bool _fontsLoaded = false;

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
  await loadTestFonts();
  final root = Directory.systemTemp.createTempSync('kikoe_test_');
  PathProviderPlatform.instance = TestPathProviderPlatform(root.path);
  SharedPreferences.setMockInitialValues(preferences);
  await AppPaths.init();
  return root;
}

/// 排空微任务队列（等待若干零延时事件循环）。
Future<void> pumpTestEventQueue({int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// 轮询等待异步状态就绪（避免依赖固定 pump 次数）。
Future<void> waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
  String? reason,
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > timeout) {
      throw StateError('waitUntil timeout: ${reason ?? 'condition not met'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
