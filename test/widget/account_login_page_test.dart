import 'package:flutter/material.dart' show Scrollable, TextField, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/settings/account_login_page.dart';
import 'package:kikoe/ui/settings/settings_page.dart';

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

  Future<void> pumpLoginPage(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const AccountLoginPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);
  }

  testWidgets('登录框位于服务器选择上方且无冗余免登录说明', (tester) async {
    await pumpLoginPage(tester);

    expect(find.text('服务器与账号'), findsOneWidget);
    expect(find.textContaining('免登录'), findsNothing);
    expect(find.textContaining('登录不是必填项'), findsNothing);
    expect(find.textContaining('欢迎使用 Kikoe'), findsNothing);

    final loginCardRect = tester.getRect(
      find.byKey(const ValueKey<String>('account-login-card')),
    );
    final serverCard = find.byKey(
      const ValueKey<String>('account-server-card'),
    );
    await tester.scrollUntilVisible(
      serverCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final serverCardRect = tester.getRect(serverCard);
    expect(loginCardRect.top, lessThan(serverCardRect.top));
    await flushTimers(tester);
  });

  testWidgets('登录表单校验空用户名并支持账号登录与失败提示', (tester) async {
    await pumpLoginPage(tester);

    final submitBtn = find.byKey(
      const ValueKey<String>('account-login-submit'),
    );
    await tester.tap(submitBtn);
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('请输入用户名和密码'), findsOneWidget);

    harness.api.loginSucceeds = false;
    await tester.enterText(find.widgetWithText(TextField, '用户名'), 'alice');
    await tester.enterText(find.widgetWithText(TextField, '密码'), 'wrong');
    await tester.pump();
    await tester.tap(submitBtn);
    await tester.pump();
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 6);
    expect(find.text('登录状态已失效，请重新登录'), findsOneWidget);

    harness.api.loginSucceeds = true;
    await tester.enterText(find.widgetWithText(TextField, '密码'), 'correct');
    await tester.pump();
    await tester.tap(submitBtn);
    await tester.pump();
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 6);

    expect(harness.auth.isLoggedIn, isTrue);
    expect(harness.auth.user.name, 'alice');
    await flushTimers(tester);
  });

  testWidgets('切换自定义服务器隐藏游客登录、测试连接并保存地址', (tester) async {
    await pumpLoginPage(tester);

    expect(
      find.byKey(const ValueKey<String>('account-login-guest')),
      findsOneWidget,
    );

    final customServer = find.text('自定义服务器');
    await tester.scrollUntilVisible(
      customServer,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(customServer),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(customServer);
    await tester.pump();
    await pumpFrames(tester, count: 4);

    expect(
      find.byKey(const ValueKey<String>('account-login-guest')),
      findsNothing,
    );

    final addressField = find.widgetWithText(TextField, '服务器地址');
    expect(addressField, findsOneWidget);
    await tester.enterText(addressField, 'http://192.168.1.9:8888/api');
    await tester.pump();

    await tester.ensureVisible(find.text('测试连接'));
    await tester.pump();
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

    final saveBtn = find.byKey(const ValueKey<String>('account-server-save'));
    await tester.ensureVisible(saveBtn);
    await tester.pump();
    await tester.tap(saveBtn);
    await tester.pump();
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 200);
    await flushTimers(tester);
    expect(harness.settings.serverUrl, 'http://192.168.1.9:8888');
  });

  testWidgets('从设置页进入登录页展示新版 AccountLoginPage', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const SettingsPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    await tester.tap(find.text('登录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await pumpFrames(tester, count: 6);

    expect(find.byType(AccountLoginPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('account-login-card')),
      findsOneWidget,
    );
    await flushTimers(tester);
  });
}
