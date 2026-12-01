// AppServices 真实装配测试：不 mock 依赖，验证启动装配顺序与默认状态。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/db/app_database.dart';
import 'package:kikoe/core/storage/secure_store.dart';

import 'helpers/test_env.dart';

void main() {
  test('bootstrap 装配完整、不发起网络请求、默认匿名且未完成欢迎页', () async {
    await setUpTestEnvironment();
    await SecureStore.instance.deleteAll();
    final services = await AppServices.bootstrap();
    addTearDown(services.markerStore.dispose);

    expect(services.settings, isNotNull);
    expect(services.settings.welcomeCompleted, isFalse);
    expect(services.api.baseUrl, services.settings.serverUrl);
    expect(services.auth.isLoggedIn, isFalse);
    expect(services.auth.user.loggedIn, isFalse);
    expect(services.tagCatalog, isNotNull);
    expect(services.subtitles, isNotNull);
    expect(services.lyricCache, isNotNull);
    expect(services.markerStore.all, isEmpty);
    expect(services.persistentPlaylist.tracks, isEmpty);
    expect(services.dedicatedPlaylists.playlists, isEmpty);
    expect(services.homeSearchMode.value, isFalse);
  });

  test('bootstrap 读取已保存的服务器地址并同步到 API（旧配置自动跳过欢迎页）', () async {
    await setUpTestEnvironment(
      preferences: {
        StorageKeys.settings: jsonEncode({
          'serverUrl': 'http://192.168.1.20:8888',
        }),
      },
    );
    await SecureStore.instance.deleteAll();
    final services = await AppServices.bootstrap();
    addTearDown(services.markerStore.dispose);

    expect(services.settings.serverUrl, 'http://192.168.1.20:8888');
    expect(services.settings.welcomeCompleted, isTrue);
    expect(services.api.baseUrl, 'http://192.168.1.20:8888');
    expect(services.api.kind.name, 'kikoeru');
  });

  test('bootstrap 识别安全存储或历史数据库中的老用户并跳过欢迎页', () async {
    await setUpTestEnvironment();
    await SecureStore.instance.deleteAll();
    await SecureStore.instance.write(
      StorageKeys.secureToken,
      jsonEncode({
        'token': 'stored-token',
        'user': {'name': 'legacy-user', 'group': 'user'},
      }),
    );
    final withAuth = await AppServices.bootstrap();
    addTearDown(withAuth.markerStore.dispose);
    expect(withAuth.settings.welcomeCompleted, isTrue);

    // 仅存在旧版 SQLite 用户数据时同样跳过欢迎页。
    await setUpTestEnvironment();
    await SecureStore.instance.deleteAll();
    await AppDatabase.instance.open();
    await AppDatabase.instance.writeDocument('legacy_scope', {'k': 1});
    final withDb = await AppServices.bootstrap();
    addTearDown(withDb.markerStore.dispose);
    expect(withDb.settings.welcomeCompleted, isTrue);
  });
}
