// 下载引擎健壮性单测：自动重试 / 4xx 不重试 / 入队去重 / 磁盘空间预检 /
// 取消清理 / 重启恢复断点续传 / 已完成记录清除。
//
// 说明：
// - 使用假的 dio [HttpClientAdapter] 模拟支持 Range 的媒体服务器，不联网；
// - 通过 [DiskSpaceProbe.override] 注入磁盘剩余空间，避免真实探测；
// - 本文件自包含（自带 path_provider / SharedPreferences 测试环境），
//   不依赖 test/helpers 下其它模块正在升级的测试基础设施。
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/db/app_database.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/download.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/download/disk_space.dart';
import 'package:kikoe/services/download/download_service.dart';
import 'package:kikoe/services/download/network_status.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:kikoe/state/downloads_state.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 把 path_provider 指向临时目录。
class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.rootPath);

  final String rootPath;

  String _ensure(String name) {
    final dir = Directory('$rootPath${Platform.pathSeparator}$name');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getApplicationSupportPath() async => _ensure('support');

  @override
  Future<String?> getTemporaryPath() async => _ensure('tmp');

  @override
  Future<String?> getApplicationCachePath() async => _ensure('cache');

  @override
  Future<String?> getApplicationDocumentsPath() async => _ensure('documents');
}

/// 假媒体服务器：支持 Range、可注入 5xx 失败次数 / 固定状态码 / 分块延迟。
class _FakeMediaAdapter implements HttpClientAdapter {
  _FakeMediaAdapter(this.bytes);

  final List<int> bytes;

  /// 收到的 Range 请求头（用于断言断点续传）。
  final List<String> rangeHeaders = <String>[];

  int requests = 0;

  /// 前 N 次请求返回 500（测试自动重试）。
  int failFirst = 0;

  /// 固定状态码（测试 4xx 不重试）。
  int? fixedStatus;

  /// 每个数据块的发送延迟（测试暂停/取消时序）。
  Duration chunkDelay = Duration.zero;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests += 1;
    final range =
        options.headers['Range']?.toString() ??
        options.headers['range']?.toString();
    if (range != null) rangeHeaders.add(range);

    final status = fixedStatus ?? (requests <= failFirst ? 500 : null);
    if (status != null) {
      return ResponseBody(
        Stream<Uint8List>.value(Uint8List.fromList('error'.codeUnits)),
        status,
        headers: <String, List<String>>{
          HttpHeaders.contentTypeHeader: ['text/plain'],
        },
        statusMessage: 'ERR',
        isRedirect: false,
      );
    }

    var start = 0;
    if (range != null) {
      final match = RegExp(r'bytes=(\d+)-').firstMatch(range);
      if (match != null) start = int.parse(match.group(1)!);
    }
    final total = bytes.length;
    final partial = range != null;
    final payload = bytes.sublist(start);
    late StreamController<Uint8List> controller;
    controller = StreamController<Uint8List>(
      onListen: () async {
        for (var i = 0; i < payload.length; i += 32 * 1024) {
          if (chunkDelay > Duration.zero) {
            await Future<void>.delayed(chunkDelay);
          }
          controller.add(
            Uint8List.fromList(
              payload.sublist(
                i,
                i + 32 * 1024 > payload.length ? payload.length : i + 32 * 1024,
              ),
            ),
          );
        }
        await controller.close();
      },
    );
    return ResponseBody(
      controller.stream,
      partial ? 206 : 200,
      headers: <String, List<String>>{
        HttpHeaders.contentLengthHeader: ['${total - start}'],
        if (partial)
          HttpHeaders.contentRangeHeader: ['bytes $start-${total - 1}/$total'],
        HttpHeaders.acceptRangesHeader: ['bytes'],
        HttpHeaders.contentTypeHeader: ['audio/mpeg'],
      },
      statusMessage: 'OK',
      isRedirect: false,
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 轮询等待条件成立（真实异步事件循环）。
Future<void> _waitFor(
  bool Function() condition,
  String reason, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > timeout) {
      throw StateError('timeout: $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory root;
  late AppSettings settings;
  late AppServices services;
  late _FakeMediaAdapter adapter;
  final fileBytes = List<int>.generate(200 * 1024, (i) => (i * 11) % 256);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('kikoe_dl_engine_');
    PathProviderPlatform.instance = _TestPathProvider(root.path);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppPaths.init();
    settings = await AppSettings.load();
    final api = KikoeruApi();
    adapter = _FakeMediaAdapter(fileBytes);
    api.dio.httpClientAdapter = adapter;
    final cache = LyricCache();
    services = AppServices(
      settings: settings,
      auth: AuthState(api: api, settings: settings),
      api: api,
      lyricCache: cache,
      subtitles: SubtitleRepository(api: api, cache: cache),
      tagCatalog: TagCatalog(api: api),
      markerStore: MarkerStore(),
      persistentPlaylist: PersistentPlaylistStore(),
      dedicatedPlaylists: DedicatedPlaylistStore(),
    );
  });

  setUp(() async {
    DiskSpaceProbe.override = (_) async => 10 * 1024 * 1024 * 1024;
    settings.downloadLimitMb = 0;
    settings.wifiOnlyDownloads = false;
    NetworkStatusProbe.isWifiOverride = () async => true;
    adapter.failFirst = 0;
    adapter.fixedStatus = null;
    adapter.chunkDelay = Duration.zero;
    adapter.requests = 0;
    adapter.rangeHeaders.clear();
    // 清理上一用例留下的下载文件、索引与歌词缓存，保证用例独立。
    try {
      await AppPaths.clearDirectory(AppPaths.downloads);
    } catch (_) {}
    try {
      await AppPaths.clearDirectory(AppPaths.lyrics);
    } catch (_) {}
    try {
      // 下载索引现在存于 SQLite documents 表，按 scope 清理即可。
      await AppDatabase.instance.deleteDocument(StorageKeys.downloadsIndex);
    } catch (_) {}
    DownloadManifestStore.instance.invalidate();
    // 让上一用例 dispose 后残留的微任务/落盘回调收尾，避免跨用例串扰。
    await Future<void>.delayed(const Duration(milliseconds: 30));
  });

  tearDownAll(() async {
    DiskSpaceProbe.override = null;
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  Work makeWork(int id) =>
      Work(id: id, title: '测试作品$id', sourceId: 'RJ0000$id');

  PlayableTrack makeTrack(Work work, String hash) {
    final node = TrackNode(
      type: 'audio',
      hash: hash,
      title: 'Track 1.mp3',
      workId: work.id,
      workTitle: work.title,
      mediaStreamUrl: 'https://media.example/file',
      mediaDownloadUrl: 'https://media.example/file',
      durationSeconds: 10,
      sizeBytes: fileBytes.length,
    );
    return PlayableTrack(work: work, audio: node, index: 0);
  }

  test('自动重试：5xx 前 2 次失败后成功（退避 2s/4s，最多 3 次）', () async {
    expect(DownloadEngine.retryDelays, const <Duration>[
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ]);
    DownloadEngine.debugRetryDelays = const <Duration>[
      Duration(milliseconds: 10),
      Duration(milliseconds: 20),
      Duration(milliseconds: 40),
    ];
    addTearDown(() => DownloadEngine.debugRetryDelays = null);

    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14001);
    adapter.failFirst = 2;
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14001/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () =>
          downloads.isTrackDownloaded('14001/1') ||
          downloads.tasks.any((t) => t.status == DownloadStatus.failed),
      'retry download complete',
      timeout: const Duration(seconds: 10),
    );
    expect(
      downloads.taskFor('14001/1')?.status,
      DownloadStatus.completed,
      reason: downloads.taskFor('14001/1')?.error,
    );
    expect(adapter.requests, greaterThanOrEqualTo(3));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('4xx 不重试：404 立即失败且只请求一次', () async {
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14002);
    adapter.fixedStatus = 404;
    final requestsBefore = adapter.requests;
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14002/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () => downloads.tasks.any((t) => t.status == DownloadStatus.failed),
      '4xx failed',
    );
    final task = downloads.taskFor('14002/1');
    expect(task?.status, DownloadStatus.failed);
    expect(task?.error, contains('404'));
    // 只统计本用例新增的请求（不受跨用例遗留任务影响）。
    expect(adapter.requests - requestsBefore, 1);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('入队去重：同一曲目重复调用只保留一个任务', () async {
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14003);
    final track = makeTrack(work, '14003/1');
    adapter.chunkDelay = const Duration(milliseconds: 30);
    await downloads.downloadTrack(work, track, includeSubtitle: false);
    await downloads.downloadTrack(work, track, includeSubtitle: false);
    await downloads.downloadTrack(work, track, includeSubtitle: false);
    final sameTrack = downloads.tasks.where((t) => t.trackKey == '14003/1');
    expect(sameTrack.length, 1);
    await _waitFor(
      () => downloads.isTrackDownloaded('14003/1'),
      'dedupe download complete',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('并发完成同一作品：manifest 不丢条目、文件全部落盘', () async {
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14006);
    adapter.chunkDelay = const Duration(milliseconds: 20);
    for (var index = 1; index <= 3; index++) {
      await downloads.downloadTrack(
        work,
        makeTrack(work, '14006/$index'),
        includeSubtitle: false,
      );
    }
    await _waitFor(
      () => downloads.downloadedWork(work.id)?.tracks.length == 3,
      'concurrent manifest merge',
      timeout: const Duration(seconds: 20),
    );
    final manifest = await DownloadManifestStore.instance.read(
      work.id,
      refresh: true,
    );
    expect(manifest, isNotNull);
    expect(manifest!.tracks.map((track) => track.key).toSet(), {
      '14006/1',
      '14006/2',
      '14006/3',
    });
    for (final track in manifest.tracks) {
      expect(File(track.localPath).existsSync(), isTrue);
    }
  }, timeout: const Timeout(Duration(seconds: 45)));

  test('manifest 主文件缺失时从 .bak 恢复并写回', () async {
    final store = DownloadManifestStore.instance;
    final work = makeWork(14007);
    final manifest = DownloadedWork(
      work: work,
      tracks: const <DownloadedTrack>[],
      downloadedAt: DateTime(2026, 11, 4),
    );
    await store.write(manifest);
    final file = await store.manifestFile(work.id);
    expect(await file.exists(), isTrue);
    // 模拟“已备份但尚未重命名”的崩溃现场。
    await file.rename('${file.path}.bak');
    final restored = await store.read(work.id, refresh: true);
    expect(restored?.work.id, work.id);
    expect(await file.exists(), isTrue, reason: '恢复后应写回正式 manifest');
  });

  test('启动清理孤立的 .part，保留近期文件', () async {
    final dir = await AppPaths.workDownloadDir(14008);
    final orphan = File('${dir.path}${Platform.pathSeparator}orphan.mp3.part');
    await orphan.writeAsBytes(<int>[1, 2, 3]);
    await orphan.setLastModified(
      DateTime.now().subtract(const Duration(hours: 2)),
    );
    final fresh = File('${dir.path}${Platform.pathSeparator}fresh.mp3.part');
    await fresh.writeAsBytes(<int>[4, 5]);

    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();

    expect(await orphan.exists(), isFalse, reason: '陈旧孤立断点应被清理');
    expect(await fresh.exists(), isTrue, reason: '近期断点可能仍在写入，应保留');
  });

  test('下载配额：已用空间 + 本次需求超过配额时任务失败并提示', () async {
    settings.downloadLimitMb = 1; // 1 MB
    final dir = await AppPaths.workDownloadDir(14009);
    final filler = File('${dir.path}${Platform.pathSeparator}filler.bin');
    await filler.writeAsBytes(List<int>.filled(950 * 1024, 0));
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14009);
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14009/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () => downloads.tasks.any(
        (task) =>
            task.status == DownloadStatus.failed &&
            (task.error?.contains('下载配额') ?? false),
      ),
      'quota failed',
    );
    final task = downloads.taskFor('14009/1');
    expect(task?.error, contains('下载配额'));
  });

  test('仅 Wi-Fi 下载：移动网络下任务失败并给出提示', () async {
    settings.wifiOnlyDownloads = true;
    NetworkStatusProbe.isWifiOverride = () async => false;
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14010);
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14010/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () => downloads.tasks.any(
        (task) =>
            task.status == DownloadStatus.failed &&
            (task.error?.contains('仅 Wi-Fi') ?? false),
      ),
      'wifi-only failed',
    );
    expect(downloads.taskFor('14010/1')?.error, contains('仅 Wi-Fi'));
  });

  test('Wi-Fi 恢复后自动重试被网络限制的任务', () async {
    settings.wifiOnlyDownloads = true;
    NetworkStatusProbe.isWifiOverride = () async => false;
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14011);
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14011/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () => downloads.taskFor('14011/1')?.status == DownloadStatus.failed,
      'wifi blocked',
    );

    NetworkStatusProbe.isWifiOverride = () async => true;
    await downloads.retryWifiBlocked();
    await _waitFor(
      () => downloads.taskFor('14011/1')?.status == DownloadStatus.completed,
      'wifi resumed',
    );
    expect(downloads.taskFor('14011/1')?.error ?? '', isEmpty);
  });

  test('磁盘空间不足：任务失败并给出明确错误、不发请求', () async {
    DiskSpaceProbe.override = (_) async => 1024; // 1KB
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14004);
    final requestsBefore = adapter.requests;
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14004/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () => downloads.tasks.any((t) => t.status == DownloadStatus.failed),
      'disk space failed',
    );
    final task = downloads.taskFor('14004/1');
    expect(task?.error, contains('磁盘空间不足'));
    expect(adapter.requests, requestsBefore);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('取消：移除任务记录并清理 .part 临时文件', () async {
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14005);
    adapter.chunkDelay = const Duration(milliseconds: 80);
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14005/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () => (downloads.taskFor('14005/1')?.receivedBytes ?? 0) > 0,
      'download started',
      timeout: const Duration(seconds: 10),
    );
    final task = downloads.taskFor('14005/1')!;
    final part = File('${task.localPath}.part');
    await downloads.cancelTask(task.id);
    await _waitFor(
      () => downloads.taskFor('14005/1') == null,
      'canceled task removed',
      timeout: const Duration(seconds: 10),
    );
    expect(await part.exists(), isFalse);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('重启恢复：从 .part 断点续传（Range）并完成', () async {
    final work = makeWork(14006);
    final track = makeTrack(work, '14006/1');
    final dir = Directory(
      '${AppPaths.downloads.path}${Platform.pathSeparator}${work.id}',
    );
    await dir.create(recursive: true);
    final localPath = '${dir.path}${Platform.pathSeparator}14006-1.mp3';
    await File('$localPath.part').writeAsBytes(fileBytes.sublist(0, 70000));
    final task = DownloadTask(
      id: 'restore_1',
      workId: work.id,
      workTitle: work.title,
      trackKey: track.key,
      trackTitle: track.title,
      url: 'https://media.example/file',
      localPath: localPath,
      kind: DownloadKind.audio,
      totalBytes: fileBytes.length,
      receivedBytes: 0,
      status: DownloadStatus.downloading,
      durationSeconds: 10,
      createdAt: DateTime.now(),
    );
    final store = LocalJsonStore(StorageKeys.downloadsIndex);
    store.write(<String, dynamic>{
      'version': 2,
      'tasks': [
        <String, dynamic>{
          'task': task.toJson(),
          'rawTitle': 'Track 1.mp3',
          'includeSubtitle': false,
        },
      ],
    });
    await store.flush();
    await store.dispose();

    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    await _waitFor(
      () =>
          downloads.isTrackDownloaded('14006/1') ||
          downloads.tasks.any((t) => t.status == DownloadStatus.failed),
      'restored download complete',
      timeout: const Duration(seconds: 20),
    );
    expect(downloads.isWorkDownloaded(work.id), isTrue);
    expect(
      adapter.rangeHeaders.any((value) => value.contains('bytes=70000-')),
      isTrue,
      reason: adapter.rangeHeaders.join(','),
    );
    expect(await File(localPath).readAsBytes(), fileBytes);
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('已完成任务记录可恢复并可清除', () async {
    final downloads = DownloadsState(services);
    addTearDown(downloads.dispose);
    await downloads.initialize();
    final work = makeWork(14007);
    await downloads.downloadTrack(
      work,
      makeTrack(work, '14007/1'),
      includeSubtitle: false,
    );
    await _waitFor(
      () => downloads.isTrackDownloaded('14007/1'),
      'download complete',
    );
    expect(downloads.completedTaskCount, greaterThanOrEqualTo(1));
    final before = downloads.completedTaskCount;
    await downloads.clearCompleted();
    expect(downloads.completedTaskCount, 0);
    expect(before, greaterThanOrEqualTo(1));
  }, timeout: const Timeout(Duration(seconds: 30)));
}
