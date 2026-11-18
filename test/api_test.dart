import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/utils/rj_utils.dart';
import 'package:kikoe/data/api/api_exception.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';

import 'helpers/fixtures.dart';

/// 拦截所有 HTTP 请求的 Dio 适配器，用于在完全离线的情况下验证请求构造。
class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object data, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

ResponseBody _textBody(String text, {int status = 200}) =>
    ResponseBody.fromString(
      text,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );

KikoeruApi _apiWith(
  _StubHttpAdapter adapter, {
  String? token,
  String? baseUrl,
}) {
  final api = KikoeruApi(baseUrl: baseUrl ?? ApiDefaults.defaultBaseUrl);
  if (token != null) api.setToken(token);
  api.dio.httpClientAdapter = adapter;
  return api;
}

void main() {
  group('KikoeruApi.normalizeBaseUrl', () {
    test('缺失 scheme / 尾斜杠 / 误填 /api', () {
      expect(KikoeruApi.normalizeBaseUrl(''), ApiDefaults.defaultBaseUrl);
      expect(KikoeruApi.normalizeBaseUrl('   '), ApiDefaults.defaultBaseUrl);
      expect(
        KikoeruApi.normalizeBaseUrl('api.asmr.one'),
        'https://api.asmr.one',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('  api.asmr.one  '),
        'https://api.asmr.one',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('api.asmr.one/'),
        'https://api.asmr.one',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('https://api.asmr.one'),
        'https://api.asmr.one',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('https://api.asmr.one///'),
        'https://api.asmr.one',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('https://api.asmr.one/api'),
        'https://api.asmr.one',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('https://api.asmr.one/api/'),
        'https://api.asmr.one',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('http://192.168.1.10:8888'),
        'http://192.168.1.10:8888',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('http://192.168.1.10:8888/api'),
        'http://192.168.1.10:8888',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('https://example.com/kikoeru/api'),
        'https://example.com/kikoeru',
      );
      expect(
        KikoeruApi.normalizeBaseUrl('192.168.1.10:8888'),
        'https://192.168.1.10:8888',
      );
    });
  });

  group('基础属性与 token', () {
    test('默认服务器、origin、apiBase、kind', () {
      final api = KikoeruApi();
      expect(api.baseUrl, ApiDefaults.defaultBaseUrl);
      expect(api.origin, 'https://api.asmr.one');
      expect(api.apiBase, 'https://api.asmr.one/api');
      expect(api.kind, ServerKind.asmrOne);
      expect(api.token, isNull);
      expect(api.authHeaders, isEmpty);
    });

    test('setToken / authHeaders', () {
      final api = KikoeruApi(baseUrl: 'http://192.168.1.2:8888');
      expect(api.kind, ServerKind.kikoeru);
      api.setToken('abc');
      expect(api.token, 'abc');
      expect(api.authHeaders, {'Authorization': 'Bearer abc'});
      api.setToken('');
      expect(api.authHeaders, isEmpty);
      api.setToken(null);
      expect(api.token, isNull);
    });

    test('authHeadersFor 只对同源 URL 发送鉴权（避免 CDN 泄漏 token）', () {
      final api = KikoeruApi(baseUrl: 'https://api.asmr.one');
      api.setToken('t');
      expect(api.authHeadersFor('https://api.asmr.one/api/cover/1.jpg'), {
        'Authorization': 'Bearer t',
      });
      expect(
        api.authHeadersFor('https://raw.kiko-play-niptan.one/a.mp3'),
        isEmpty,
      );
      expect(api.authHeadersFor(''), isEmpty);
      expect(api.authHeadersFor('not a uri'), isEmpty);
    });

    test('configure 归一化并重建 Dio（保留 token）', () {
      final api = KikoeruApi(baseUrl: 'https://api.asmr.one');
      api.setToken('t');
      api.configure(baseUrl: 'http://192.168.1.2:8888/api');
      expect(api.baseUrl, 'http://192.168.1.2:8888');
      expect(api.apiBase, 'http://192.168.1.2:8888/api');
      expect(api.token, 't');
      expect(api.dio.options.baseUrl, 'http://192.168.1.2:8888/api');
      api.configure(token: 't2');
      expect(api.token, 't2');
    });
  });

  group('coverUrl', () {
    test('优先使用接口返回的完整地址', () {
      final api = KikoeruApi(baseUrl: 'https://api.asmr.one');
      final work = Work.fromJson(Fixtures.work2Json());
      expect(api.coverUrl(work), work.thumbnailCoverUrl, reason: '默认尺寸为缩略图');
      expect(api.coverUrl(work, size: CoverSize.sam), work.samCoverUrl);
      expect(api.coverUrl(work, size: CoverSize.main), work.mainCoverUrl);
    });

    test('ASMR One 无封面字段时拼接 /api/cover', () {
      final api = KikoeruApi(baseUrl: 'https://api.asmr.one');
      const work = Work(id: 1707990, title: 'x');
      expect(
        api.coverUrl(work),
        'https://api.asmr.one/api/cover/1707990.jpg?type=240x240',
      );
      expect(
        api.coverUrl(work, size: CoverSize.sam),
        'https://api.asmr.one/api/cover/1707990.jpg?type=sam',
      );
      expect(
        api.coverUrl(work, size: CoverSize.main),
        'https://api.asmr.one/api/cover/1707990.jpg?type=main',
      );
    });

    test('自建 Kikoeru 无封面字段时拼接 /api/works/{id}/cover', () {
      final api = KikoeruApi(baseUrl: 'http://192.168.1.2:8888');
      const work = Work(id: 42, title: 'x');
      expect(api.coverUrl(work), 'http://192.168.1.2:8888/api/works/42/cover');
      expect(
        api.coverUrl(work, size: CoverSize.main),
        'http://192.168.1.2:8888/api/works/42/cover',
      );
      // 有接口地址时仍优先接口地址。
      const withCover = Work(
        id: 42,
        title: 'x',
        thumbnailCoverUrl: 'https://cdn.test/42.jpg',
      );
      expect(api.coverUrl(withCover), 'https://cdn.test/42.jpg');
    });
  });

  group('resolveMediaUrl', () {
    test('空值与绝对地址', () {
      final api = KikoeruApi(baseUrl: 'https://api.asmr.one');
      expect(api.resolveMediaUrl(null), '');
      expect(api.resolveMediaUrl(''), '');
      expect(
        api.resolveMediaUrl('/api/media/stream/1707990/1965673'),
        'https://api.asmr.one/api/media/stream/1707990/1965673',
      );
      const absolute =
          'https://raw.kiko-play-niptan.one/media/stream/daily/a.mp3';
      expect(api.resolveMediaUrl(absolute), absolute);
    });

    test('同源路径不再把 token 拼进 URL（鉴权走 header）', () {
      final api = _apiWith(
        _StubHttpAdapter((_) async => _jsonBody({})),
        token: 'tok',
      );
      final media = Uri.parse(api.resolveMediaUrl('/api/media/stream/1/2'));
      expect(media.host, 'api.asmr.one');
      expect(media.path, '/api/media/stream/1/2');
      expect(media.queryParameters, isEmpty);
      expect(api.authHeaders['Authorization'], 'Bearer tok');

      final cover = Uri.parse(api.resolveMediaUrl('/api/cover/1.jpg?type=sam'));
      expect(cover.queryParameters, {'type': 'sam'});
      expect(
        api.resolveMediaUrl('/api/works/1/cover'),
        isNot(contains('token=')),
      );
    });

    test('CDN / 非媒体接口不注入 token', () {
      final api = _apiWith(
        _StubHttpAdapter((_) async => _jsonBody({})),
        token: 'tok',
      );
      final cdn = api.resolveMediaUrl(
        'https://raw.kiko-play-niptan.one/media/stream/daily/a.mp3',
      );
      expect(cdn, isNot(contains('token=')));
      final health = api.resolveMediaUrl('/health');
      expect(health, 'https://api.asmr.one/health');
      expect(health, isNot(contains('token=')));
    });

    test('URL 自带 token 参数时保持原样（兼容旧服务端）', () {
      final api = _apiWith(
        _StubHttpAdapter((_) async => _jsonBody({})),
        token: 'tok',
      );
      final url = api.resolveMediaUrl('/api/media/stream/1/2?token=existing');
      expect(Uri.parse(url).queryParameters['token'], 'existing');
      expect(url, isNot(contains('token=tok')));
    });
  });

  group('请求构造与响应解析', () {
    test('fetchWorks 参数、请求头与 WorkPage 解析', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/works') {
          return _jsonBody(Fixtures.worksListJson());
        }
        return _jsonBody({'message': 'not found'}, status: 404);
      });
      final api = _apiWith(adapter);
      final page = await api.fetchWorks(
        page: 2,
        pageSize: 10,
        order: WorkOrder.dlCount,
        sort: SortDirection.asc,
        subtitleOnly: true,
      );
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(
        request.uri.toString(),
        startsWith('https://api.asmr.one/api/works?'),
      );
      expect(request.uri.queryParameters, {
        'page': '2',
        'pageSize': '10',
        'order': 'dl_count',
        'sort': 'asc',
        'subtitle': '1',
      });
      expect(request.headers['Accept'], 'application/json');
      expect(
        request.headers['User-Agent'],
        contains('Kikoe/${AppInfo.version}'),
      );
      expect(page.works.length, 1);
      expect(page.works.single.id, 1707990);
      expect(page.pagination.totalCount, 62976);
    });

    test('fetchWorks 注入 Bearer token', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(Fixtures.worksListJson()),
      );
      final api = _apiWith(adapter, token: 'secret');
      await api.fetchWorks();
      expect(adapter.requests.single.headers['Authorization'], 'Bearer secret');
    });

    test('fetchWork：优先单数接口', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/work/1707990') {
          return _jsonBody(Fixtures.workJson());
        }
        return _jsonBody({'message': 'nf'}, status: 404);
      });
      final api = _apiWith(adapter);
      final work = await api.fetchWork(1707990);
      expect(work.id, 1707990);
      expect(adapter.requests.length, 1);
      expect(adapter.requests.single.uri.path, '/api/work/1707990');
    });

    test('fetchWork：404 回退 /works/{id}', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/work/1707990') {
          return _jsonBody({'message': 'nf'}, status: 404);
        }
        if (options.uri.path == '/api/works/1707990') {
          return _jsonBody(Fixtures.workJson());
        }
        return _jsonBody({'message': 'nf'}, status: 404);
      });
      final api = _apiWith(adapter);
      final work = await api.fetchWork(1707990);
      expect(work.id, 1707990);
      expect(adapter.requests.map((r) => r.uri.path).toList(), [
        '/api/work/1707990',
        '/api/works/1707990',
      ]);
    });

    test('fetchTracks：404 回退 /works/{id}/tracks，并解析文件树', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/tracks/1707990') {
          return _jsonBody({'message': 'nf'}, status: 404);
        }
        if (options.uri.path == '/api/works/1707990/tracks') {
          return _jsonBody(Fixtures.tracksJson());
        }
        return _jsonBody({'message': 'nf'}, status: 404);
      });
      final api = _apiWith(adapter);
      final nodes = await api.fetchTracks(1707990);
      expect(nodes.length, 2);
      expect(adapter.requests.length, 2);
    });

    test('fetchTracks：支持 {data: [...]} 包装', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody({'data': Fixtures.tracksJson()}),
      );
      final api = _apiWith(adapter);
      final nodes = await api.fetchTracks(1);
      expect(nodes.length, 2);
    });

    test('fetchPlayableTracks 自动配对字幕并默认去重多版本', () async {
      final work = Work.fromJson(Fixtures.workJson());
      final nodes = Fixtures.tracksJson()
          .map((e) => TrackNode.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/tracks/1707990') {
          return _jsonBody(nodes.map((e) => e.toJson()).toList());
        }
        return _jsonBody({'message': 'nf'}, status: 404);
      });
      final api = _apiWith(adapter);
      final tracks = await api.fetchPlayableTracks(work);
      expect(tracks.length, 14, reason: 'mp3/wav 同名版本去重');
      expect(tracks.every((t) => t.hasSubtitle), isTrue);
      expect(tracks.every((t) => t.rawTitle.endsWith('.mp3')), isTrue);
      final all = await api.fetchPlayableTracks(work, dedupeVersions: false);
      expect(all.length, 28);
      final lossless = await api.fetchPlayableTracks(
        work,
        preferLossless: true,
      );
      expect(lossless.length, 14);
      expect(lossless.every((t) => t.rawTitle.endsWith('.wav')), isTrue);
    });

    test('searchWorks：优先使用 /search/{keyword}，一次成功即返回', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(Fixtures.worksListJson()),
      );
      final api = _apiWith(adapter);
      final page = await api.searchWorks(keyword: '复仇 式');
      expect(adapter.requests.length, 1);
      expect(adapter.requests.single.uri.path, startsWith('/api/search/'));
      expect(page.works.single.id, 1707990);
    });

    test('searchWorks：/search/{keyword} 失败回退 /search?keyword=', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path.startsWith('/api/search/')) {
          return _jsonBody({'message': 'nf'}, status: 404);
        }
        if (options.uri.path == '/api/search') {
          expect(options.uri.queryParameters['keyword'], '复仇 式');
          return _jsonBody(Fixtures.worksListJson());
        }
        return _jsonBody({'message': 'nf'}, status: 404);
      });
      final api = _apiWith(adapter);
      final page = await api.searchWorks(keyword: '复仇 式');
      expect(adapter.requests.length, 2);
      expect(adapter.requests[0].uri.path, startsWith('/api/search/'));
      expect(adapter.requests[1].uri.path, '/api/search');
      expect(page.works.single.id, 1707990);
    });

    test('searchWorks：两种 /search 都失败后回退 /works?keyword=', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/works') {
          expect(options.uri.queryParameters['keyword'], '复仇');
          return _jsonBody(Fixtures.worksListJson());
        }
        return _jsonBody({'message': 'nf'}, status: 404);
      });
      final api = _apiWith(adapter);
      final page = await api.searchWorks(keyword: '复仇');
      expect(adapter.requests.length, 3);
      expect(adapter.requests[2].uri.path, '/api/works');
      expect(page.works.length, 1);
    });

    test('searchWorks：三次尝试都 404 时抛出 notFound', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody({'message': 'nf'}, status: 404),
      );
      final api = _apiWith(adapter);
      await expectLater(
        api.searchWorks(keyword: 'x'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.notFound,
          ),
        ),
      );
      expect(adapter.requests.length, 3);
    });

    test('searchWorks：服务端 500 会继续回退', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/search') {
          return _jsonBody(Fixtures.worksListJson());
        }
        return _textBody('server exploded', status: 500);
      });
      final api = _apiWith(adapter);
      final page = await api.searchWorks(keyword: 'x');
      expect(adapter.requests.length, 2);
      expect(page.works.length, 1);
    });
    test('fetchTags / fetchCircles 解析列表', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path == '/api/tags') {
          return _jsonBody(Fixtures.tagsJson());
        }
        if (options.uri.path == '/api/circles') {
          return _jsonBody(Fixtures.circlesJson());
        }
        return _jsonBody({}, status: 404);
      });
      final api = _apiWith(adapter);
      final tags = await api.fetchTags();
      final circles = await api.fetchCircles();
      expect(tags, isNotEmpty);
      expect(tags.first.id, 509);
      expect(circles, isNotEmpty);
      expect(circles.first.id, 37739);
    });

    test('fetchText：返回纯文本，鉴权走 header 而不是 URL token', () async {
      final adapter = _StubHttpAdapter((options) async {
        expect(options.uri.queryParameters.containsKey('token'), isFalse);
        return _textBody('WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHi\n');
      });
      final api = _apiWith(adapter, token: 'tok');
      final text = await api.fetchText('/api/media/stream/1707990/1965673');
      expect(text, startsWith('WEBVTT'));
      expect(adapter.requests.single.headers['Authorization'], 'Bearer tok');
      expect(adapter.requests.single.uri.host, 'api.asmr.one');
    });

    test('fetchText：401 / 404 映射为对应错误', () async {
      final adapter = _StubHttpAdapter((options) async {
        if (options.uri.path.contains('401')) {
          return _textBody('unauthorized', status: 401);
        }
        return _textBody('nf', status: 404);
      });
      final api = _apiWith(adapter);
      await expectLater(
        api.fetchText('/api/media/401'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.unauthorized,
          ),
        ),
      );
      await expectLater(
        api.fetchText('/api/media/404'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.notFound,
          ),
        ),
      );
    });

    test('healthCheck：2xx 为 true，其他为 false', () async {
      var status = 200;
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody({}, status: status),
      );
      final api = _apiWith(adapter);
      expect(await api.healthCheck(), isTrue);
      status = 404;
      expect(await api.healthCheck(), isFalse);
      status = 500;
      expect(await api.healthCheck(), isFalse);
    });

    test('validateToken：请求成功为 true，401 为 false', () async {
      var authorized = true;
      final adapter = _StubHttpAdapter((options) async {
        if (!authorized) return _jsonBody({'message': 'expired'}, status: 401);
        return _jsonBody(Fixtures.worksListJson());
      });
      final api = _apiWith(adapter);
      expect(await api.validateToken(), isTrue);
      authorized = false;
      expect(await api.validateToken(), isFalse);
    });
  });

  group('登录', () {
    test('login 成功返回 AuthSession，并发送 JSON 请求体', () async {
      final adapter = _StubHttpAdapter((options) async {
        expect(options.method, 'POST');
        expect(options.uri.path, '/api/auth/me');
        expect(
          options.headers[Headers.contentTypeHeader],
          contains('application/json'),
        );
        final body = jsonDecode(options.data as String) as Map<String, dynamic>;
        expect(body, {'name': 'alice', 'password': 'pw'});
        return _jsonBody({
          'token': 'jwt-token',
          'user': {'name': 'alice', 'group': 'user'},
        });
      });
      final api = _apiWith(adapter);
      final session = await api.login(' alice ', 'pw');
      expect(session.token, 'jwt-token');
      expect(session.user.name, 'alice');
      expect(api.token, isNull, reason: 'token 由 AuthState 写入');
    });

    test('guestLogin 使用内置游客账号', () async {
      final adapter = _StubHttpAdapter((options) async {
        final body = jsonDecode(options.data as String) as Map<String, dynamic>;
        expect(body['name'], ApiDefaults.guestName);
        expect(body['password'], ApiDefaults.guestPassword);
        return _jsonBody({
          'token': 'guest-token',
          'user': {'name': 'guest'},
        });
      });
      final api = _apiWith(adapter);
      final session = await api.guestLogin();
      expect(session.token, 'guest-token');
      expect(session.user.isGuest, isTrue);
    });

    test('错误状态码映射', () async {
      var status = 401;
      var data = {'message': 'bad credentials'};
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(data, status: status),
      );
      final api = _apiWith(adapter);
      await expectLater(
        api.login('a', 'b'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.unauthorized)
              .having((e) => e.message, 'message', '账号或密码错误'),
        ),
      );
      status = 422;
      await expectLater(
        api.login('a', 'b'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.unauthorized,
          ),
        ),
      );
      status = 500;
      data = {'message': 'boom'};
      await expectLater(
        api.login('a', 'b'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.server)
              .having((e) => e.message, 'message', 'boom'),
        ),
      );
    });

    test('响应缺少 token 时抛出解析错误', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody({
          'user': {'name': 'x'},
        }),
      );
      final api = _apiWith(adapter);
      await expectLater(
        api.login('a', 'b'),
        throwsA(
          isA<ApiException>().having((e) => e.type, 'type', ApiErrorType.parse),
        ),
      );
    });
  });

  test('401 时调用 onUnauthorized 刷新 token 并自动重试一次', () async {
    var authorized = false;
    final adapter = _StubHttpAdapter((options) async {
      final header = options.headers['Authorization'];
      if (header == 'Bearer new-token') {
        return _jsonBody(Fixtures.worksListJson());
      }
      return _jsonBody({'message': 'expired'}, status: 401);
    });
    final api = _apiWith(adapter, token: 'old-token');
    var callbackCount = 0;
    api.onUnauthorized = () async {
      callbackCount++;
      authorized = true;
      api.setToken('new-token');
    };
    final page = await api.fetchWorks();
    expect(callbackCount, 1);
    expect(authorized, isTrue);
    expect(page.works.length, 1);
    expect(adapter.requests.length, 2);
    expect(adapter.requests.last.headers['Authorization'], 'Bearer new-token');
  });

  test('401 刷新后仍 401：最多重试一次，不无限递归', () async {
    final adapter = _StubHttpAdapter((options) async {
      return _jsonBody({'message': 'still expired'}, status: 401);
    });
    final api = _apiWith(adapter, token: 'old-token');
    var callbackCount = 0;
    api.onUnauthorized = () async {
      callbackCount++;
      api.setToken('new-token');
    };
    await expectLater(api.fetchWorks(), throwsA(isA<ApiException>()));
    expect(callbackCount, 1);
    expect(adapter.requests.length, 2, reason: '初始请求 + 一次重试');
  });

  group('fetchBytes（图片翻译用）', () {
    ResponseBody bytesBody(List<int> bytes, {int status = 200}) =>
        ResponseBody.fromBytes(
          bytes,
          status,
          headers: {
            Headers.contentTypeHeader: ['image/png'],
          },
        );

    test('同源地址带鉴权头并返回字节', () async {
      final adapter = _StubHttpAdapter(
        (options) async => bytesBody([1, 2, 3, 4]),
      );
      final api = _apiWith(
        adapter,
        token: 'tok',
        baseUrl: 'https://api.asmr.one',
      );
      final bytes = await api.fetchBytes(
        'https://api.asmr.one/api/cover/1.jpg?type=main',
      );
      expect(bytes, [1, 2, 3, 4]);
      expect(adapter.requests.single.headers['Authorization'], 'Bearer tok');
      expect(adapter.requests.single.responseType, ResponseType.bytes);
    });

    test('第三方 CDN 不携带鉴权头', () async {
      final adapter = _StubHttpAdapter((options) async => bytesBody([9]));
      final api = _apiWith(adapter, token: 'tok');
      await api.fetchBytes('https://cdn.example.com/image.png');
      expect(
        adapter.requests.single.headers.containsKey('Authorization'),
        isFalse,
      );
    });

    test('401 / 404 转换为 ApiException', () async {
      final unauthorized = _StubHttpAdapter(
        (options) async => bytesBody(const [], status: 401),
      );
      final api401 = _apiWith(unauthorized);
      await expectLater(
        api401.fetchBytes('https://api.asmr.one/api/cover/1.jpg'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.unauthorized,
          ),
        ),
      );

      final notFound = _StubHttpAdapter(
        (options) async => bytesBody(const [], status: 404),
      );
      final api404 = _apiWith(notFound);
      await expectLater(
        api404.fetchBytes('https://api.asmr.one/api/cover/1.jpg'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.notFound,
          ),
        ),
      );
    });

    test('空内容 / 超过大小上限时报错', () async {
      final empty = _StubHttpAdapter(
        (options) async => bytesBody(const <int>[]),
      );
      await expectLater(
        _apiWith(empty).fetchBytes('https://api.asmr.one/api/cover/1.jpg'),
        throwsA(isA<ApiException>()),
      );

      final big = _StubHttpAdapter(
        (options) async => bytesBody(List<int>.filled(32, 0)),
      );
      await expectLater(
        _apiWith(
          big,
        ).fetchBytes('https://api.asmr.one/api/cover/1.jpg', maxBytes: 16),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('图片过大'),
          ),
        ),
      );
    });
  });

  group('ApiException', () {
    test('fromDio：超时 / 网络 / 取消', () {
      final req = RequestOptions(path: '/x');
      final timeout = ApiException.fromDio(
        DioException(
          requestOptions: req,
          type: DioExceptionType.connectionTimeout,
        ),
      );
      expect(timeout.type, ApiErrorType.timeout);
      expect(timeout.friendlyMessage, '请求超时，请稍后重试');
      final network = ApiException.fromDio(
        DioException(
          requestOptions: req,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(network.type, ApiErrorType.network);
      expect(network.friendlyMessage, '网络连接失败，请检查网络或服务器地址');
      final canceled = ApiException.fromDio(
        DioException(requestOptions: req, type: DioExceptionType.cancel),
      );
      expect(canceled.type, ApiErrorType.canceled);
      expect(canceled.friendlyMessage, '请求已取消');
    });

    test('fromDio：HTTP 状态映射与服务器消息', () {
      ApiException fromStatus(int status, [Object? data]) {
        final req = RequestOptions(path: '/x');
        return ApiException.fromDio(
          DioException(
            requestOptions: req,
            type: DioExceptionType.badResponse,
            response: Response<dynamic>(
              requestOptions: req,
              statusCode: status,
              data: data,
            ),
          ),
        );
      }

      expect(fromStatus(401).type, ApiErrorType.unauthorized);
      expect(fromStatus(401).isAuthorization, isTrue);
      expect(fromStatus(403).type, ApiErrorType.forbidden);
      expect(fromStatus(404).type, ApiErrorType.notFound);
      expect(fromStatus(429).type, ApiErrorType.rateLimited);
      expect(fromStatus(500).type, ApiErrorType.server);
      expect(fromStatus(400).type, ApiErrorType.server);
      expect(fromStatus(401, {'message': 'token 过期'}).message, 'token 过期');
      expect(fromStatus(500, {'error': '内部错误'}).message, '内部错误');
      expect(fromStatus(500, {'detail': '明细'}).message, '明细');
      expect(fromStatus(500, 'plain error').message, 'plain error');
      expect(fromStatus(404).friendlyMessage, contains('资源不存在'));
      expect(fromStatus(429).friendlyMessage, '请求过于频繁，请稍后再试');
      final long = 'x' * 500;
      expect(fromStatus(500, long).message.length, 200);
    });

    test('friendlyMessage 覆盖所有类型', () {
      expect(
        ApiException('m', type: ApiErrorType.forbidden).friendlyMessage,
        '没有访问权限',
      );
      expect(
        ApiException('m', type: ApiErrorType.parse).friendlyMessage,
        '数据解析失败',
      );
      expect(
        ApiException('自定义', type: ApiErrorType.unknown).friendlyMessage,
        '自定义',
      );
      expect(ApiException('m').isAuthorization, isFalse);
      expect(ApiException('m', statusCode: 401).isAuthorization, isTrue);
      expect(
        ApiException('m', type: ApiErrorType.notFound).toString(),
        contains('ApiErrorType.notFound'),
      );
    });
  });

  group('RjUtils 与 API 集成场景', () {
    test('作品编号可直接用于搜索', () {
      expect(RjUtils.extract('RJ01707990'), 'RJ01707990');
      expect(RjUtils.isWorkCode('RJ01707990'), isTrue);
      expect(RjUtils.codeToId('RJ01707990'), 1707990);
    });
  });

  group('浏览排序 / 推荐 / 评价接口（第二十三轮）', () {
    test('fetchWorks：随机排序才携带 seed', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(Fixtures.worksListJson()),
      );
      final api = _apiWith(adapter);
      await api.fetchWorks(order: WorkOrder.random, seed: 7);
      expect(adapter.requests.last.uri.queryParameters['seed'], '7');

      await api.fetchWorks(order: WorkOrder.release, seed: 7);
      expect(
        adapter.requests.last.uri.queryParameters.containsKey('seed'),
        isFalse,
      );
    });

    test('fetchPopularWorks：POST /recommender/popular 与 body 字段', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(Fixtures.worksListJson()),
      );
      final api = _apiWith(adapter);
      final page = await api.fetchPopularWorks(
        page: 2,
        pageSize: 5,
        subtitleOnly: true,
      );
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/api/recommender/popular');
      final body = jsonDecode(request.data as String) as Map;
      expect(body['page'], 2);
      expect(body['pageSize'], 5);
      expect(body['subtitle'], 1);
      expect(body['localSubtitledWorks'], isEmpty);
      expect(page.works.single.id, 1707990);
    });

    test('fetchRecommendations：body 携带 recommenderUuid 与 keyword', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(Fixtures.worksListJson()),
      );
      final api = _apiWith(adapter);
      await api.fetchRecommendations(recommenderUuid: 'uuid-1', keyword: '耳かき');
      final request = adapter.requests.single;
      expect(request.uri.path, '/api/recommender/recommend-for-user');
      final body = jsonDecode(request.data as String) as Map;
      expect(body['recommenderUuid'], 'uuid-1');
      expect(body['keyword'], '耳かき');
      expect(body['withPlaylistStatus'], isEmpty);
    });

    test('searchWorks：GET 恒带 includeTranslationWorks', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(Fixtures.worksListJson()),
      );
      final api = _apiWith(adapter);
      await api.searchWorks(keyword: r'$tag:耳かき$');
      final query = adapter.requests.single.uri.queryParameters;
      expect(query['includeTranslationWorks'], 'true');
    });

    test('searchWorks：超长关键词改用 POST /search/', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody(Fixtures.worksListJson()),
      );
      final api = _apiWith(adapter);
      final keyword = 'x' * 501;
      await api.searchWorks(keyword: keyword, pageSize: 20);
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/api/search/');
      final body = jsonDecode(request.data as String) as Map;
      expect(body['keyword'], keyword);
      expect(body['pageSize'], 20);
    });

    test('fetchMyReviews：order / sort / filter 透传并携带 Bearer', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody({
          'works': [
            {
              'id': 1707990,
              'title': '作品',
              'userRating': 4,
              'review_text': '不错',
              'progress': 'marked',
              'updated_at': '2026-11-18T10:00:00Z',
            },
          ],
          'pagination': {'currentPage': 1, 'pageSize': 20, 'totalCount': 1},
        }),
      );
      final api = _apiWith(adapter, token: 'tok');
      final page = await api.fetchMyReviews(
        page: 1,
        pageSize: 20,
        filter: 'listening',
        order: 'userRating',
        sort: 'asc',
      );
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.path, '/api/review');
      expect(request.headers['Authorization'], 'Bearer tok');
      expect(request.uri.queryParameters, {
        'page': '1',
        'pageSize': '20',
        'order': 'userRating',
        'sort': 'asc',
        'filter': 'listening',
      });
      expect(page.reviews.single.rating, 4);
      expect(page.reviews.single.reviewText, '不错');
      expect(page.reviews.single.progress, 'marked');
      expect(page.reviews.single.updatedAt, isNotNull);
    });

    test('putReview：replaceAll 显式发送 null 以清空字段', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody({'message': 'ok'}),
      );
      final api = _apiWith(adapter, token: 'tok');
      await api.putReview(
        workId: 12,
        rating: null,
        reviewText: null,
        progress: null,
        replaceAll: true,
      );
      final request = adapter.requests.single;
      expect(request.method, 'PUT');
      expect(request.uri.path, '/api/review');
      final body = jsonDecode(request.data as String) as Map;
      expect(body, {
        'work_id': 12,
        'rating': null,
        'review_text': null,
        'progress': null,
      });
    });

    test('putReview：默认只发送非空字段（收藏同步不误清评价）', () async {
      final adapter = _StubHttpAdapter(
        (_) async => _jsonBody({'message': 'ok'}),
      );
      final api = _apiWith(adapter, token: 'tok');
      await api.putReview(workId: 12, progress: 'marked');
      final body = jsonDecode(adapter.requests.single.data as String) as Map;
      expect(body, {'work_id': 12, 'progress': 'marked'});
    });
  });
}
