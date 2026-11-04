// AppServices 真实装配测试：不 mock 依赖，验证启动装配顺序与默认状态。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/constants.dart';

import 'helpers/test_env.dart';

void main() {
  test('bootstrap 装配完整、不发起网络请求、默认匿名', () async {
    await setUpTestEnvironment();
    final services = await AppServices.bootstrap();
    addTearDown(services.markerStore.dispose);

    expect(services.settings, isNotNull);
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

  test('bootstrap 读取已保存的服务器地址并同步到 API', () async {
    await setUpTestEnvironment(
      preferences: {
        StorageKeys.settings: jsonEncode({
          'serverUrl': 'http://192.168.1.20:8888',
        }),
      },
    );
    final services = await AppServices.bootstrap();
    addTearDown(services.markerStore.dispose);

    expect(services.settings.serverUrl, 'http://192.168.1.20:8888');
    expect(services.api.baseUrl, 'http://192.168.1.20:8888');
    expect(services.api.kind.name, 'kikoeru');
  });
}
