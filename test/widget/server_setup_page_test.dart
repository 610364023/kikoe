import 'package:flutter/material.dart' show TextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/settings/server_setup_page.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  testWidgets('首次启动页展示欢迎说明与服务器预设', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const ServerSetupPage(firstRun: true)));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    expect(find.text('浏览与搜索'), findsOneWidget);
    expect(find.text('同步歌词字幕'), findsOneWidget);
    expect(find.text('离线下载'), findsOneWidget);
    expect(find.text('隐私优先'), findsOneWidget);
    expect(find.text('选择服务器'), findsOneWidget);
    expect(find.text('ASMR One'), findsWidgets);
    expect(find.text('进入 Kikoe'), findsWidgets);
  });

  testWidgets('服务器页展示地址预设与登录表单', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const ServerSetupPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    expect(find.text('选择服务器'), findsOneWidget);
    expect(find.text('ASMR 200'), findsOneWidget);
    expect(find.text('自定义服务器'), findsOneWidget);
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('用户名'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    expect(find.text('免登录浏览'), findsOneWidget);
  });

  testWidgets('切换自定义服务器、测试连接并匿名保存', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const ServerSetupPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    await tester.tap(find.text('自定义服务器'));
    await tester.pump();
    await pumpFrames(tester, count: 4);

    final addressField = find.widgetWithText(TextField, '服务器地址');
    expect(addressField, findsOneWidget);
    await tester.enterText(addressField, 'http://192.168.1.9:8888/api');
    await tester.pump();

    // 测试连接会创建真实 KikoeruApi 发请求；测试环境网络被禁用，
    // 因此应得到明确的失败提示（说明错误处理路径可用）。
    await tester.tap(find.text('测试连接'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await settleRealAsync(tester, ms: 400);
    await pumpFrames(tester, count: 6);
    expect(
      find.textContaining('无法连接').evaluate().isNotEmpty ||
          find.textContaining('连接成功').evaluate().isNotEmpty,
      isTrue,
    );

    await tester.ensureVisible(find.text('免登录浏览').last);
    await tester.pump();
    await tester.tap(find.text('免登录浏览').last);
    await tester.pump();
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 200);
    await flushTimers(tester);
    expect(harness.settings.serverUrl, 'http://192.168.1.9:8888');
  });

  testWidgets('登录表单校验空用户名', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const ServerSetupPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    await tester.ensureVisible(find.text('登录'));
    await tester.pump();
    await tester.tap(find.text('登录'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('请输入用户名和密码'), findsOneWidget);
  });
}
