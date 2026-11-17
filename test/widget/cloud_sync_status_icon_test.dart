// 云端收藏离线图标：仅登录且同步失败时显示，点击可重试。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/data/api/api_exception.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:kikoe/state/search_state.dart';
import 'package:kikoe/ui/common/cloud_sync_status_icon.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_api.dart';
import '../helpers/test_env.dart';

void main() {
  late FakeKikoeruApi api;
  late AppSettings settings;
  late AuthState auth;
  late CollectionState collection;

  setUp(() async {
    await setUpTestEnvironment();
    settings = await AppSettings.load();
    api = FakeKikoeruApi();
    auth = AuthState(api: api, settings: settings);
    await auth.login('user', 'pass');
    collection = CollectionState(api: api, auth: auth);
    await waitUntil(() => collection.loaded, reason: 'collection 加载');
  });

  tearDown(() {
    collection.dispose();
    auth.dispose();
    api.dispose();
  });

  Widget wrap() => ChangeNotifierProvider<CollectionState>.value(
    value: collection,
    child: MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        appBar: AppBar(actions: const [CloudSyncStatusIcon()]),
        body: const SizedBox.shrink(),
      ),
    ),
  );

  testWidgets('同步成功 / 未登录：不显示离线图标', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pump();
    expect(find.byKey(const Key('cloud-sync-offline')), findsNothing);

    await tester.runAsync(() async {
      await auth.logout();
      await collection.syncFavorites();
    });
    await tester.pump();
    expect(find.byKey(const Key('cloud-sync-offline')), findsNothing);
    expect(collection.favoritesSyncError, isNull);
  });

  testWidgets('同步失败：右上角显示离线云图标，点击重试', (tester) async {
    await tester.pumpWidget(wrap());
    api.failWith = ApiException('网络异常', type: ApiErrorType.network);
    await tester.runAsync(() => collection.syncFavorites());
    await tester.pump();

    expect(find.byKey(const Key('cloud-sync-offline')), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(Icons.cloud_off_rounded));
    expect(icon.color, AppTheme.light().colorScheme.error);

    final callsBefore = api.fetchMyReviewsCalls;
    // 点击重试（真实异步环境里执行，等待其失败完成）。
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('cloud-sync-offline')));
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    expect(
      api.fetchMyReviewsCalls,
      greaterThan(callsBefore),
      reason: '点击图标应触发重试',
    );
    // 仍然失败：图标继续显示。
    expect(find.byKey(const Key('cloud-sync-offline')), findsOneWidget);
  });
}
