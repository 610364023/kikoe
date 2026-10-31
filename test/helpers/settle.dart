import 'package:flutter_test/flutter_test.dart';

/// 允许真实异步（文件 IO / 插件调用）推进一小段时间后，再推进一帧。
///
/// Widget 测试运行在 FakeAsync 时间线上，真实的文件系统回调不会自动推进；
/// 对于会在 initState 里做本地 IO 的页面，用它来避免异步任务悬挂到用例结束。
Future<void> settleRealAsync(WidgetTester tester, {int ms = 80}) async {
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: ms)),
  );
  await tester.pump();
}
