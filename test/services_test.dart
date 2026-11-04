import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/api_exception.dart';
import 'package:kikoe/data/models/auth.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/media/media_resolver.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/auth_state.dart';

import 'helpers/fake_api.dart';
import 'helpers/test_env.dart';

PlaybackTrack _track({
  String url = '/api/media/stream/1/2',
  String? lowQualityUrl = '/api/media/stream/1/3',
  String? localPath,
}) =>
    PlaybackTrack(
      workId: 1,
      workTitle: '作品',
      workNo: 'RJ00000001',
      trackKey: '1/2',
      trackTitle: '曲目',
      url: url,
      lowQualityUrl: lowQualityUrl,
      localPath: localPath,
      duration: const Duration(seconds: 60),
    );

void main() {
  late FakeKikoeruApi api;
  late AppSettings settings;
  late AuthState auth;
  late LyricCache cache;
  late SubtitleRepository subtitles;
  late AppServices services;
  late MediaResolver resolver;
  late TagCatalog tagCatalog;
  late MarkerStore markerStore;
  late PersistentPlaylistStore persistentPlaylist;

  setUp(() async {
    await setUpTestEnvironment();
    api = FakeKikoeruApi();
    settings = await AppSettings.load();
    auth = AuthState(api: api, settings: settings);
    cache = LyricCache();
    subtitles = SubtitleRepository(api: api, cache: cache);
    tagCatalog = TagCatalog(api: api);
    markerStore = MarkerStore();
    await markerStore.initialize();
    persistentPlaylist = PersistentPlaylistStore();
    services = AppServices(
      settings: settings,
      auth: auth,
      api: api,
      lyricCache: cache,
      subtitles: subtitles,
      tagCatalog: tagCatalog,
      markerStore: markerStore,
      persistentPlaylist: persistentPlaylist,
      dedicatedPlaylists: DedicatedPlaylistStore(),
    );
    resolver = MediaResolver(services);
  });

  tearDown(() {
    persistentPlaylist.dispose();
    markerStore.dispose();
    tagCatalog.dispose();
    auth.dispose();
  });

  group('MediaResolver', () {
    test('优先使用本地已下载文件', () async {
      final file = File(
          '${AppPaths.tmp.path}${Platform.pathSeparator}local_track.mp3');
      await file.writeAsBytes([1, 2, 3]);
      final resolved = await resolver.resolve(_track(localPath: file.path));
      expect(resolved.isLocal, isTrue);
      expect(resolved.localPath, file.path);
      expect(resolved.url, '');
      expect(resolved.fromCache, isTrue);
      expect(api.textCalls, isEmpty);
    });

    test('本地文件不存在时回退网络流', () async {
      final resolved = await resolver.resolve(
          _track(localPath: '/definitely/not/exist.mp3'));
      expect(resolved.isLocal, isFalse);
      expect(resolved.localPath, isNull);
      // 默认 preferLowQuality=true，回退到低码率地址。
      expect(resolved.url, contains('/api/media/stream/1/3'));
      expect(resolved.url, startsWith('https://api.asmr.one'));
    });

    test('allowLocal=false 时即使文件存在也走网络', () async {
      final file = File(
          '${AppPaths.tmp.path}${Platform.pathSeparator}local_track2.mp3');
      await file.writeAsBytes([1]);
      final resolved =
          await resolver.resolve(_track(localPath: file.path), allowLocal: false);
      expect(resolved.isLocal, isFalse);
      expect(resolved.url, isNotEmpty);
    });

    test('音质偏好：默认压缩省流，可切回原声', () async {
      api.setToken('tok');
      // 默认 preferLowQuality = true（移动端默认省流）。
      final low = await resolver.resolve(_track());
      expect(low.url, contains('/api/media/stream/1/3'));
      expect(low.headers['Authorization'], 'Bearer tok');
      expect(low.url, isNot(contains('token=')), reason: 'token 不再进 URL');

      settings.preferLowQuality = false;
      final lossless = await resolver.resolve(_track());
      expect(lossless.url, contains('/api/media/stream/1/2'));

      final compressed =
          await resolver.resolve(_track(), quality: AudioQuality.compressed);
      expect(compressed.url, contains('/api/media/stream/1/3'));
      final losslessOverride =
          await resolver.resolve(_track(), quality: AudioQuality.lossless);
      expect(losslessOverride.url, contains('/api/media/stream/1/2'));
    });

    test('低码率地址缺失时回退原始地址', () async {
      settings.preferLowQuality = true;
      final resolved = await resolver.resolve(_track(lowQualityUrl: null));
      expect(resolved.url, contains('/api/media/stream/1/2'));
    });

    test('未登录时 headers 为空', () async {
      final resolved = await resolver.resolve(_track());
      expect(resolved.headers, isEmpty);
    });
  });

  group('LyricCache', () {
    test('fileNameFor 文件名清洗', () {
      expect(LyricCache.fileNameFor(7, '1707990/1965671'),
          '7-1707990-1965671.lrc');
      expect(LyricCache.fileNameFor(7, '1707990/1965671', asr: true),
          '7-1707990-1965671.asr.lrc');
      expect(LyricCache.fileNameFor(1, 'a/b c@d#e'), '1-a-b-c-d-e.lrc');
      expect(LyricCache.fileNameFor(1, 'k.m4a'), '1-k.m4a.lrc');
    });

    test('write / read 往返（VTT → LRC 缓存）', () async {
      final doc = SubtitleDocument.parse('''WEBVTT

00:00:01.000 --> 00:00:03.000
你好

00:00:04.000 --> 00:00:06.000
再见
''');
      await cache.write(11, 'k1', doc);
      final file = await cache.fileFor(11, 'k1');
      expect(await file.exists(), isTrue);
      expect(file.path, contains('${Platform.pathSeparator}11'));
      final loaded = await cache.read(11, 'k1');
      expect(loaded, isNotNull);
      expect(loaded!.cues.length, 2);
      expect(loaded.cues.first.text, '你好');
      expect(loaded.sourceLabel, '本地缓存');
      expect(loaded.format, SubtitleFormat.lrc);
      expect(await cache.readAsr(11, 'k1'), isNull);
    });

    test('ASR 缓存单独存放，read 优先普通字幕', () async {
      final normal = SubtitleDocument.parse('''WEBVTT

00:00:01.000 --> 00:00:02.000
普通
''');
      await cache.write(12, 'k', normal);
      final asr = SubtitleDocument.parse('''WEBVTT

00:00:01.000 --> 00:00:02.000
ASR 结果
''');
      await cache.write(12, 'k', asr, asr: true);
      final asrDoc = await cache.readAsr(12, 'k');
      expect(asrDoc!.cues.single.text, 'ASR 结果');
      expect(asrDoc.sourceLabel, 'ASR 生成');
      final preferred = await cache.read(12, 'k');
      expect(preferred!.cues.single.text, '普通');
    });

    test('仅存在 ASR 缓存时 read 回退读取 ASR', () async {
      final asr = SubtitleDocument.parse('''WEBVTT

00:00:01.000 --> 00:00:02.000
仅 ASR
''');
      await cache.write(13, 'k', asr, asr: true);
      final loaded = await cache.read(13, 'k');
      expect(loaded!.cues.single.text, '仅 ASR');
    });

    test('纯文本缓存写入与读取', () async {
      final doc = SubtitleDocument.parse('第一行\n第二行');
      expect(doc.isSynced, isFalse);
      await cache.write(14, 'k', doc);
      final loaded = await cache.read(14, 'k');
      expect(loaded!.cues.length, 2);
      expect(loaded.cues.first.text, '第一行');
    });

    test('writeRaw / exists / delete / deleteWork', () async {
      await cache.writeRaw(15, 'k', 'raw-content');
      expect(await cache.exists(15, 'k'), isTrue);
      expect(await cache.exists(15, 'missing'), isFalse);
      final file = await cache.fileFor(15, 'k');
      expect(await file.readAsString(), 'raw-content');
      await cache.delete(15, 'k');
      expect(await cache.exists(15, 'k'), isFalse);
      await cache.writeRaw(15, 'k2', 'x');
      expect(await cache.exists(15, 'k2', asr: false), isTrue);
      await cache.deleteWork(15);
      expect(await cache.exists(15, 'k2'), isFalse);
    });

    test('空文件读取为 null', () async {
      final file = await cache.fileFor(16, 'empty');
      await file.create(recursive: true);
      expect(await cache.read(16, 'empty'), isNull);
    });

    test('sizeBytes 统计与 clear 清空', () async {
      await cache.writeRaw(20, 'a', 'x' * 100);
      await cache.writeRaw(20, 'b', 'y' * 100);
      expect(await cache.sizeBytes(), greaterThan(0));
      await cache.clear();
      expect(await cache.sizeBytes(), 0);
    });
  });

  group('SubtitleRepository', () {
    test('无网络且无缓存时返回 null', () async {
      expect(
        await subtitles.load(
          workId: 1,
          trackKey: 'k',
          subtitleUrl: '/api/media/stream/1/2',
          allowNetwork: false,
        ),
        isNull,
      );
      expect(api.textCalls, isEmpty);
    });

    test('网络获取 → 解析 → 写入缓存，二次读取命中缓存', () async {
      const url = '/api/media/stream/1/2';
      api.texts[url] = '''WEBVTT

00:00:01.000 --> 00:00:03.000
你好
''';
      final first =
          await subtitles.load(workId: 21, trackKey: 'k', subtitleUrl: url);
      expect(first, isNotNull);
      expect(first!.cues.single.text, '你好');
      expect(api.textCalls, [url]);
      expect(await cache.exists(21, 'k'), isTrue);

      api.texts[url] = '''WEBVTT

00:00:01.000 --> 00:00:03.000
已变更
''';
      final second =
          await subtitles.load(workId: 21, trackKey: 'k', subtitleUrl: url);
      expect(second!.cues.single.text, '你好', reason: '缓存优先');
      expect(api.textCalls.length, 1);

      final refreshed = await subtitles.load(
        workId: 21,
        trackKey: 'k',
        subtitleUrl: url,
        forceRefresh: true,
      );
      expect(refreshed!.cues.single.text, '已变更');
      expect(api.textCalls.length, 2);
    });

    test('网络失败时返回 null 不抛出', () async {
      api.failWith = ApiException('boom', type: ApiErrorType.network);
      final doc = await subtitles.load(
        workId: 22,
        trackKey: 'k',
        subtitleUrl: '/api/media/stream/1/2',
      );
      expect(doc, isNull);
    });

    test('缺少字幕地址时返回 null', () async {
      expect(await subtitles.load(workId: 23, trackKey: 'k'), isNull);
      expect(
        await subtitles.load(workId: 23, trackKey: 'k', subtitleUrl: ''),
        isNull,
      );
    });

    test('parseAndCache 空字幕不缓存', () async {
      final doc = await subtitles.parseAndCache(24, 'k', '   ');
      expect(doc, isNull);
      expect(await cache.exists(24, 'k'), isFalse);
    });

    test('parseAndCache asr 标记写入 ASR 缓存', () async {
      final doc = await subtitles.parseAndCache(
        25,
        'k',
        '''WEBVTT

00:00:02.000 --> 00:00:04.000
识别结果
''',
        asr: true,
      );
      expect(doc!.sourceLabel, 'ASR 生成');
      final cached = await cache.readAsr(25, 'k');
      expect(cached!.cues.single.text, '识别结果');
      expect(cached.sourceLabel, 'ASR 生成');
      await subtitles.delete(25, 'k');
      expect(await cache.readAsr(25, 'k'), isNull);
    });
  });

  group('AppServices', () {
    test('bootstrap 构建全部依赖且无会话时不报错', () async {
      final booted = await AppServices.bootstrap();
      expect(booted.settings.serverUrl, ApiDefaults.defaultBaseUrl);
      expect(booted.api.baseUrl, ApiDefaults.defaultBaseUrl);
      expect(booted.auth.api, same(booted.api));
      expect(booted.lyricCache, isNotNull);
      expect(booted.subtitles, isNotNull);
      expect(booted.tagCatalog, isNotNull);
      expect(booted.markerStore, isNotNull);
      expect(booted.markerStore.loaded, isTrue);
      expect(booted.persistentPlaylist, isNotNull);
      expect(booted.auth.status, AuthStatus.unauthenticated);
      booted.auth.dispose();
      booted.api.dispose();
    });
  });
}
