import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/api/api_exception.dart';
import 'package:kikoe/data/models/collection.dart';
import 'package:kikoe/data/models/review.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:kikoe/state/search_state.dart';

import 'helpers/fake_api.dart';
import 'helpers/test_data.dart';
import 'helpers/test_env.dart';

RemoteReview _remote(
  Work work, {
  int? rating,
  String? progress = 'marked',
  DateTime? updatedAt,
}) =>
    RemoteReview(
      work: work,
      rating: rating,
      progress: progress,
      updatedAt: updatedAt ?? DateTime(2026, 10, 30, 12),
    );

Future<void> _flushAsync() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  late FakeKikoeruApi api;
  late AppSettings settings;
  late AuthState auth;

  setUp(() async {
    await setUpTestEnvironment();
    settings = await AppSettings.load();
    api = FakeKikoeruApi(works: TestData.works());
    auth = AuthState(api: api, settings: settings);
  });

  tearDown(() {
    auth.dispose();
    api.dispose();
  });

  Future<CollectionState> makeCollection({bool loggedIn = true}) async {
    if (loggedIn) {
      final ok = await auth.login('user', 'pass');
      expect(ok, isTrue, reason: 'fake 登录应成功');
      expect(auth.isLoggedIn, isTrue);
    } else {
      await auth.logout();
      expect(auth.isLoggedIn, isFalse);
    }
    final collection = CollectionState(api: api, auth: auth);
    addTearDown(collection.dispose);
    await waitUntil(() => collection.loaded, reason: 'CollectionState 加载');
    return collection;
  }

  group('云端收藏同步状态', () {
    test('登录后可同步，未登录不发起云端请求且不报错', () async {
      final logged = await makeCollection();
      expect(logged.canSyncFavorites, isTrue);
      expect(logged.isSyncingFavorites, isFalse);
      expect(logged.lastFavoritesSyncedAt, isNull);
      expect(logged.favoritesSyncError, isNull);
      expect(logged.favoritesSyncUnavailable, isFalse);

      final anon = await makeCollection(loggedIn: false);
      expect(anon.canSyncFavorites, isFalse);
      await anon.syncFavorites();
      expect(anon.favoritesSyncError, isNull);
      expect(anon.favoritesSyncUnavailable, isFalse);
      expect(api.fetchMyReviewsCalls, 0);
      expect(anon.isSyncingFavorites, isFalse);
    });

    test('云端 → 本地：新增收藏并记录云端字段', () async {
      final collection = await makeCollection();
      final work = TestData.work(0);
      final updated = DateTime(2026, 10, 29, 8, 30);
      api.myReviews = [
        _remote(work, rating: 5, updatedAt: updated),
      ];

      await collection.syncFavorites();

      expect(collection.favorites.length, 1);
      final entry = collection.favorites.single;
      expect(entry.work.id, work.id);
      expect(entry.cloudRating, 5);
      expect(entry.cloudProgress, 'marked');
      expect(entry.cloudUpdatedAt, updated);
      expect(entry.cloudSynced, isTrue);
      expect(collection.lastFavoritesSyncedAt, isNotNull);
      expect(collection.favoritesSyncError, isNull);
    });

    test('云端 → 本地：已有本地收藏合并云端评分与进度', () async {
      final collection = await makeCollection();
      final work = TestData.work(0);
      // 先本地收藏（会触发一次云端推送）。
      await collection.toggleFavorite(work);
      await _flushAsync();
      api.putReviewCalls.clear();

      api.myReviews = [
        _remote(work, rating: 4),
      ];
      await collection.syncFavorites();

      expect(collection.favorites.length, 1);
      final entry = collection.favorites.single;
      expect(entry.cloudRating, 4);
      expect(entry.cloudProgress, 'marked');
      expect(entry.cloudSynced, isTrue);
    });

    test('只同步 marked 收藏：收听进度条目不会被当作收藏导入', () async {
      final collection = await makeCollection();
      final marked = TestData.work(0);
      final listening = TestData.work(1);
      final listened = TestData.work(2);
      api.myReviews = [
        _remote(marked),
        _remote(listening, progress: 'listening'),
        _remote(listened, progress: 'listened'),
      ];

      await collection.syncFavorites();

      expect(collection.favorites.map((e) => e.work.id), [marked.id]);
      expect(
        api.fetchMyReviewsFilters.every((filter) => filter == 'marked'),
        isTrue,
        reason: '分页请求都应带 filter=marked',
      );
    });

    test('本地 → 云端：推送未同步收藏（progress=marked）', () async {
      final collection = await makeCollection();
      final work = TestData.work(1);
      // 先让收藏时的自动推送失败，制造未同步条目。
      api.putReviewFails = true;
      await collection.toggleFavorite(work);
      await _flushAsync();
      expect(collection.favorites.single.cloudSynced, isFalse);
      api.putReviewFails = false;
      api.putReviewCalls.clear();
      api.myReviews = [];

      await collection.syncFavorites();

      expect(
        api.putReviewCalls.any(
          (c) => c.workId == work.id && c.progress == 'marked',
        ),
        isTrue,
      );
      expect(collection.favorites.single.cloudSynced, isTrue);
      expect(collection.favorites.single.cloudProgress, 'marked');
    });

    test('云端已删除：移除本地已同步项', () async {
      final collection = await makeCollection();
      api.myReviews = [_remote(TestData.work(0))];
      await collection.syncFavorites();
      expect(collection.favorites.length, 1);

      api.myReviews = [];
      await collection.syncFavorites();

      expect(collection.favorites, isEmpty);
    });

    test('分页拉取全部云端收藏（120 条 = 3 页）', () async {
      final collection = await makeCollection();
      api.myReviews = [
        for (var i = 0; i < 120; i++)
          _remote(Work(id: 1000 + i, title: '云端作品$i')),
      ];

      await collection.syncFavorites();

      expect(api.fetchMyReviewsCalls, 3);
      expect(collection.favorites.length, 120);
    });

    test('并发调用只执行一次同步', () async {
      final collection = await makeCollection();
      api.myReviews = [_remote(TestData.work(0))];
      api.delay = const Duration(milliseconds: 20);

      final first = collection.syncFavorites();
      final second = collection.syncFavorites();
      expect(collection.isSyncingFavorites, isTrue);
      await Future.wait([first, second]);

      expect(api.fetchMyReviewsCalls, 1);
      expect(collection.favorites.length, 1);
      expect(collection.isSyncingFavorites, isFalse);
    });

    test('接口失败时记录友好错误并标记同步不可用', () async {
      final collection = await makeCollection();
      api.failWith = ApiException('网络异常', type: ApiErrorType.network);

      await collection.syncFavorites();

      expect(collection.favoritesSyncError, isNotNull);
      expect(collection.favoritesSyncError, contains('网络'));
      expect(collection.favoritesSyncUnavailable, isTrue);
      expect(collection.isSyncingFavorites, isFalse);

      api.failWith = null;
      await collection.syncFavorites();
      expect(collection.favoritesSyncError, isNull);
      expect(collection.favoritesSyncUnavailable, isFalse);
    });

    test('自动同步：失败后重试，成功后 5 分钟内不重复请求', () async {
      final collection = await makeCollection();
      api.myReviews = [_remote(TestData.work(0))];
      api.failWith = ApiException('网络异常', type: ApiErrorType.network);

      await collection.autoSyncFavorites();
      expect(collection.favoritesSyncError, isNotNull);

      api.failWith = null;
      await collection.autoSyncFavorites();
      expect(collection.favoritesSyncError, isNull);
      final callsAfterSuccess = api.fetchMyReviewsCalls;

      await collection.autoSyncFavorites();
      expect(
        api.fetchMyReviewsCalls,
        callsAfterSuccess,
        reason: '冷却期内自动同步应跳过',
      );

      await collection.autoSyncFavorites(force: true);
      expect(api.fetchMyReviewsCalls, callsAfterSuccess + 1);
    });

    test('单条推送失败不阻塞整体同步，下次重试成功', () async {
      final collection = await makeCollection();
      final work = TestData.work(2);
      api.putReviewFails = true;
      await collection.toggleFavorite(work);
      await _flushAsync();

      await collection.syncFavorites();
      expect(collection.lastFavoritesSyncedAt, isNotNull);
      expect(collection.favorites.single.cloudSynced, isFalse);

      api.putReviewFails = false;
      await collection.syncFavorites();
      expect(collection.favorites.single.cloudSynced, isTrue);
    });
  });

  group('收藏/取消收藏与云端联动', () {
    test('登录后收藏立即推送 marked，取消收藏删除云端标记', () async {
      final collection = await makeCollection();
      final work = TestData.work(0);

      await collection.toggleFavorite(work);
      await waitUntil(
        () => api.putReviewCalls.isNotEmpty,
        reason: '收藏推送云端',
      );
      expect(api.putReviewCalls.first.workId, work.id);
      expect(api.putReviewCalls.first.progress, 'marked');
      await _flushAsync();
      expect(collection.favorites.single.cloudSynced, isTrue);

      await collection.removeFavorite(work.id);
      await waitUntil(
        () => api.deleteReviewCalls.isNotEmpty,
        reason: '取消收藏删除云端标记',
      );
      expect(api.deleteReviewCalls, contains(work.id));
      expect(collection.favorites, isEmpty);
    });

    test('未登录收藏只写本地，不发起云端请求', () async {
      final collection = await makeCollection(loggedIn: false);
      await collection.toggleFavorite(TestData.work(0));
      await _flushAsync();

      expect(api.putReviewCalls, isEmpty);
      expect(api.deleteReviewCalls, isEmpty);
      expect(collection.favorites.length, 1);
      expect(collection.favorites.single.cloudSynced, isFalse);
    });
  });

  group('FavoriteEntry 云端字段 JSON 兼容', () {
    test('新字段往返；旧数据缺省字段回退', () {
      final work = TestData.work(0);
      final entry = FavoriteEntry(
        work: work,
        addedAt: DateTime(2026, 10, 1),
        cloudRating: 5,
        cloudProgress: 'replay',
        cloudUpdatedAt: DateTime(2026, 10, 2),
        cloudSynced: true,
      );
      final restored = FavoriteEntry.fromJson(entry.toJson());
      expect(restored.cloudRating, 5);
      expect(restored.cloudProgress, 'replay');
      expect(restored.cloudUpdatedAt, DateTime(2026, 10, 2));
      expect(restored.cloudSynced, isTrue);

      // 旧版本 JSON 无 cloud* 字段。
      final legacy = FavoriteEntry.fromJson({
        'work': work.toJson(),
        'addedAt': DateTime(2026, 9, 1).toIso8601String(),
      });
      expect(legacy.cloudRating, isNull);
      expect(legacy.cloudProgress, isNull);
      expect(legacy.cloudUpdatedAt, isNull);
      expect(legacy.cloudSynced, isFalse);

      final cleared = entry.copyWith(clearCloudRating: true);
      expect(cleared.cloudRating, isNull);
      expect(cleared.cloudProgress, 'replay');
    });
  });
}
