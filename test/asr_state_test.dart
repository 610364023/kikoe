// AsrState 行为测试：默认 provider / 队列 / 取消 / 失败映射 / 重启恢复 /
// 持久化 / 翻译预热。使用假 AsrFiletransApi（不联网）与临时目录。
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/db/app_database.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/core/storage/secure_store.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/asr/asr_client.dart';
import 'package:kikoe/services/asr/asr_filetrans_models.dart';
import 'package:kikoe/services/asr/asr_filetrans_service.dart';
import 'package:kikoe/services/asr/asr_provider.dart';
import 'package:kikoe/services/asr/asr_service.dart';
import 'package:kikoe/services/asr/asr_task_store.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/asr_state.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

SubtitleDocument _document(String text, {int count = 3}) {
  return SubtitleDocument(
    cues: <SubtitleCue>[
      for (var i = 0; i < count; i++)
        SubtitleCue(
          start: Duration(seconds: i * 2),
          end: Duration(seconds: i * 2 + 1),
          text: '$text${i + 1}',
        ),
    ],
    format: SubtitleFormat.lrc,
    sourceLabel: 'ASR 生成',
  );
}

/// 可控的假文件转写实现：等待测试显式 complete/fail/cancel。
class _FakeFiletransApi implements AsrFiletransApi {
  final List<String> started = <String>[];
  final Map<String, AsrCancelToken> _tokens = <String, AsrCancelToken>{};
  final Map<String, AsrFiletransResult> _results =
      <String, AsrFiletransResult>{};
  final Map<String, Object> _errors = <String, Object>{};
  int cancelRemoteCalls = 0;

  /// 取消时抛 AsrException(canceled)（模拟 dio 取消映射）而非 AsrCanceledException。
  bool canceledAsException = false;
  final List<List<String>> progressStatuses = <List<String>>[];

  void complete(String trackKey, {bool saved = true}) {
    _results[trackKey] = AsrFiletransResult(
      document: _document('句'),
      sentenceCount: 3,
      lrcPath: saved ? '/tmp/$trackKey.asr.lrc' : null,
      srtPath: saved ? '/tmp/$trackKey.asr.srt' : null,
      elapsed: const Duration(seconds: 2),
    );
  }

  void fail(String trackKey, Object error) {
    _errors[trackKey] = error;
  }

  @override
  Future<AsrFiletransResult> transcribeFiletrans({
    required Work work,
    required PlayableTrack track,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
    void Function(String taskId)? onTaskSubmitted,
  }) async {
    started.add(track.key);
    onTaskSubmitted?.call('task-${track.key}');
    onProgress?.call(
      AsrProgressUpdate(
        status: AsrJobStatus.recognizing,
        progress: 0.6,
        message: '识别中…',
        taskId: 'task-${track.key}',
      ),
    );
    return _wait(track.key, cancelToken);
  }

  @override
  Future<AsrFiletransResult> resumeFiletrans({
    required int workId,
    required String trackKey,
    required String trackTitle,
    required String modelId,
    required String taskId,
    required int audioDurationMs,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
  }) async {
    started.add('resume:$trackKey');
    onProgress?.call(
      AsrProgressUpdate(
        status: AsrJobStatus.recognizing,
        progress: 0.6,
        message: '识别中…',
        taskId: taskId,
      ),
    );
    return _wait(trackKey, cancelToken);
  }

  Future<AsrFiletransResult> _wait(
    String trackKey,
    AsrCancelToken? token,
  ) async {
    if (token != null) _tokens[trackKey] = token;
    while (true) {
      if (token?.isCanceled ?? false) {
        if (canceledAsException) {
          throw const AsrException('已取消', kind: AsrErrorKind.canceled);
        }
        throw const AsrCanceledException();
      }
      final result = _results.remove(trackKey);
      if (result != null) return result;
      final error = _errors.remove(trackKey);
      if (error != null) throw error;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  @override
  Future<bool> cancelRemoteTask({
    required String baseUrl,
    required String apiKey,
    required String modelId,
    required String taskId,
  }) async {
    cancelRemoteCalls += 1;
    return true;
  }
}

Work _work(int id) => Work(id: id, title: '作品$id');

PlayableTrack _track(Work work, String hash, {int seconds = 60}) {
  return PlayableTrack(
    work: work,
    audio: TrackNode(
      type: 'audio',
      hash: hash,
      title: '$hash.mp3',
      workId: work.id,
      workTitle: work.title,
      durationSeconds: seconds.toDouble(),
      mediaStreamUrl: 'https://media.example/file',
      mediaDownloadUrl: 'https://media.example/file',
    ),
    index: 0,
  );
}

Future<void> _waitUntil(
  bool Function() predicate, {
  String reason = 'condition',
  Duration timeout = const Duration(seconds: 8),
}) async {
  final watch = Stopwatch()..start();
  while (!predicate()) {
    if (watch.elapsed > timeout) {
      fail('等待超时：$reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory root;
  late AppServices services;
  late _FakeFiletransApi fake;
  late AsrState state;
  late LocalJsonStore store;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('kikoe_asr_state_');
    PathProviderPlatform.instance = _TestPathProvider(root.path);
    await AppPaths.init();
  });

  tearDownAll(() async {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    try {
      await SecureStore.instance.deleteAll();
    } catch (_) {}
    // 每个用例清空任务文档（JSON 文件已迁移到 SQLite）。
    await AppDatabase.instance.deleteDocument('asr_tasks_test');
    store = LocalJsonStore('asr_tasks_test');

    final settings = await AppSettings.load();
    final api = KikoeruApi();
    final cache = LyricCache();
    final persistentPlaylist = PersistentPlaylistStore();
    await persistentPlaylist.initialize();
    final dedicatedPlaylists = DedicatedPlaylistStore();
    await dedicatedPlaylists.initialize();
    services = AppServices(
      settings: settings,
      auth: AuthState(api: api, settings: settings),
      api: api,
      lyricCache: cache,
      subtitles: SubtitleRepository(api: api, cache: cache),
      tagCatalog: TagCatalog(api: api),
      markerStore: MarkerStore(),
      persistentPlaylist: persistentPlaylist,
      dedicatedPlaylists: dedicatedPlaylists,
    );
    fake = _FakeFiletransApi();
    state = AsrState(
      services,
      taskStore: AsrTaskStore(store: store),
      filetransApi: fake,
    );
    await state.initialize();
    await state.setAsrApiKey('sk-test-dashscope-dummy');
  });

  tearDown(() async {
    await state.flushPersistence();
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  test('默认 provider 为 dashscope；filetransModel/languageHint', () async {
    expect(state.provider, AsrProvider.dashscope);
    expect(state.isDashscope, isTrue);
    expect(state.model, AsrFiletransModel.defaultId);
    expect(state.filetransModel, AsrFiletransModel.defaultId);
    expect(state.languageHint, 'ja');
    expect(state.configured, isTrue);

    state.setFiletransModel('fun-asr');
    expect(state.filetransModel, 'fun-asr');
    expect(state.model, 'fun-asr');
    state.setFiletransModel('unknown-model');
    expect(state.filetransModel, AsrFiletransModel.defaultId);

    state.setLanguageHint('zh');
    expect(state.languageHint, 'zh');
    expect(state.filetransConfig.modelId, AsrFiletransModel.defaultId);
    expect(state.filetransConfig.languageHint, 'zh');
    // 敏感词过滤设置项已移除：配置对象不再暴露该开关，服务层固定传关闭。

    // 切到 OpenAI 后模型/Key 独立。
    state.setProvider(AsrProvider.openai);
    expect(state.isDashscope, isFalse);
    expect(state.model, AsrProviderDefaults.openaiModel);
    expect(state.configured, isFalse, reason: 'OpenAI Key 未设置');
    state.setProvider(AsrProvider.dashscope);
    expect(state.configured, isTrue);
  });

  test('未配置 Key 时 generate 直接失败并给百炼提示', () async {
    await state.clearAsrApiKey();
    final work = _work(1);
    final job = await state.generate(work: work, track: _track(work, '1/1'));
    expect(job.status, AsrJobStatus.failed);
    expect(job.error, contains('阿里云百炼'));
    expect(fake.started, isEmpty);
  });

  test('单任务队列：第二个任务 queued，第一个完成后自动开始', () async {
    final work = _work(2);
    final futureA = state.generate(work: work, track: _track(work, '2/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: 'A 开始');
    expect(fake.started, <String>['2/1']);

    final futureB = state.generate(work: work, track: _track(work, '2/2'));
    await _waitUntil(
      () => state.jobFor('2/2')?.status == AsrJobStatus.queued,
      reason: 'B 排队',
    );
    expect(state.activeJobs.length, 2);
    expect(fake.started.length, 1);
    expect(state.jobs.first.trackKey, '2/1');

    fake.complete('2/1');
    final jobA = await futureA;
    expect(jobA.status, AsrJobStatus.done);
    expect(jobA.percent, 100);
    expect(jobA.sentenceCount, 3);
    expect(jobA.saved, isTrue);

    await _waitUntil(() => fake.started.contains('2/2'), reason: 'B 开始');
    fake.complete('2/2');
    final jobB = await futureB;
    expect(jobB.status, AsrJobStatus.done);
    expect(state.activeJobs, isEmpty);
  });

  test('取消排队任务：立即 canceled，不占用队列', () async {
    final work = _work(3);
    final futureA = state.generate(work: work, track: _track(work, '3/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: 'A 开始');
    final futureB = state.generate(work: work, track: _track(work, '3/2'));
    await _waitUntil(
      () => state.jobFor('3/2')?.status == AsrJobStatus.queued,
      reason: 'B 排队',
    );
    state.cancel('3/2');
    final jobB = await futureB;
    expect(jobB.status, AsrJobStatus.canceled);
    expect(state.jobFor('3/2')?.isRunning, isFalse);
    fake.complete('3/1');
    expect((await futureA).status, AsrJobStatus.done);
  });

  test('取消运行中任务：调用远程取消接口并标记 canceled', () async {
    final work = _work(4);
    final future = state.generate(work: work, track: _track(work, '4/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: '开始');
    await _waitUntil(
      () => state.jobFor('4/1')?.taskId != null,
      reason: 'taskId 已写入',
    );
    expect(state.jobFor('4/1')?.taskId, 'task-4/1');
    state.cancel('4/1');
    final job = await future;
    expect(job.status, AsrJobStatus.canceled);
    await _waitUntil(() => fake.cancelRemoteCalls > 0, reason: '远程取消被调用');
    expect(state.jobFor('4/1')?.error, isNull);
  });

  test('失败：AsrException 与未知异常都映射为 failed', () async {
    final work = _work(5);
    final futureA = state.generate(work: work, track: _track(work, '5/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: 'A 开始');
    fake.fail('5/1', const AsrException('百炼服务异常（500），请稍后重试'));
    final jobA = await futureA;
    expect(jobA.status, AsrJobStatus.failed);
    expect(jobA.error, contains('500'));
    expect(jobA.stageMessage, contains('500'));

    final futureB = state.generate(work: work, track: _track(work, '5/2'));
    await _waitUntil(() => fake.started.contains('5/2'), reason: 'B 开始');
    fake.fail('5/2', StateError('boom'));
    final jobB = await futureB;
    expect(jobB.status, AsrJobStatus.failed);
    expect(jobB.error, contains('boom'));
  });

  test('失败但已拿到 taskId：再次 generate 复用远端任务而不重新上传', () async {
    final work = _work(9);
    final future = state.generate(work: work, track: _track(work, '9/1'));
    await _waitUntil(() => fake.started.contains('9/1'), reason: '首次提交');
    fake.fail('9/1', const AsrException('网络中断', kind: AsrErrorKind.network));
    final failed = await future;
    expect(failed.status, AsrJobStatus.failed);
    expect(failed.taskId, 'task-9/1');

    fake.started.clear();
    final resumedFuture = state.generate(
      work: work,
      track: _track(work, '9/1'),
    );
    await _waitUntil(
      () => fake.started.contains('resume:9/1'),
      reason: '应走 resumeFiletrans',
    );
    expect(fake.started, isNot(contains('9/1')), reason: '不应重新上传');
    fake.complete('9/1');
    final done = await resumedFuture;
    expect(done.status, AsrJobStatus.done);
  });

  test('完成结果持久化；重启恢复：done/有 taskId/无 taskId 三种', () async {
    final work = _work(6);
    // 生成并完成一个任务，写盘。
    final future = state.generate(work: work, track: _track(work, '6/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: '6/1 开始');
    fake.complete('6/1');
    await future;
    await state.flushPersistence();

    // 预算被识别缓存（重启后 done 任务可预览）。
    await services.lyricCache.write(6, '6/1', _document('缓存'), asr: true);

    // 先销毁旧 state（其 dispose 会落盘），再预置恢复用任务，避免被旧状态覆盖。
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 40));

    // 再预置两条恢复用任务：有 taskId（继续轮询）与无 taskId（中断）。
    final restoredStore = AsrTaskStore(store: LocalJsonStore('asr_tasks_test'));
    final stored = await restoredStore.load();
    stored.add(
      AsrJob(
        workId: 7,
        workTitle: '作品7',
        trackKey: '7/1',
        trackTitle: '7/1',
        model: AsrFiletransModel.defaultId,
        audioDurationMs: 60000,
        createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        status: AsrJobStatus.recognizing,
        progress: 0.6,
        taskId: 'task-resume',
      ),
    );
    stored.add(
      AsrJob(
        workId: 8,
        workTitle: '作品8',
        trackKey: '8/1',
        trackTitle: '8/1',
        model: AsrFiletransModel.defaultId,
        audioDurationMs: 60000,
        createdAt: DateTime.now().subtract(const Duration(minutes: 4)),
        status: AsrJobStatus.uploading,
        progress: 0.3,
      ),
    );
    await restoredStore.save(stored);
    await restoredStore.flush();

    // 重新创建 AsrState，模拟应用重启。
    fake = _FakeFiletransApi();
    final restarted = AsrState(
      services,
      taskStore: AsrTaskStore(store: LocalJsonStore('asr_tasks_test')),
      filetransApi: fake,
    );
    await restarted.initialize();

    // 无 taskId → 中断失败；有 taskId → 恢复轮询。
    await _waitUntil(
      () => restarted.jobFor('8/1')?.status == AsrJobStatus.failed,
      reason: '无 taskId 标记中断',
    );
    expect(restarted.jobFor('8/1')?.error, contains('应用重启，任务已中断'));
    await _waitUntil(
      () => fake.started.contains('resume:7/1'),
      reason: '恢复轮询开始',
    );
    expect(restarted.jobFor('7/1')?.status, AsrJobStatus.recognizing);
    expect(restarted.jobFor('7/1')?.taskId, 'task-resume');
    fake.complete('7/1');
    await _waitUntil(
      () => restarted.jobFor('7/1')?.status == AsrJobStatus.done,
      reason: '恢复任务完成',
    );
    // done 任务缓存重新加载。
    final restoredDone = restarted.jobFor('6/1');
    expect(restoredDone?.status, AsrJobStatus.done);
    expect(restoredDone?.document, isNotNull);
    expect(restarted.jobFor('6/1')?.sentenceCount, 3);
    await restarted.flushPersistence();
    restarted.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  test('取消时底层抛 AsrException(canceled) 也标记为 canceled', () async {
    fake.canceledAsException = true;
    final work = _work(11);
    final future = state.generate(work: work, track: _track(work, '11/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: '开始');
    state.cancel('11/1');
    final job = await future;
    expect(job.status, AsrJobStatus.canceled);
    expect(job.error, isNull);
  });

  test('removeJob 删除记录但保留字幕缓存；clearFinished 只清已结束', () async {
    final work = _work(9);
    final future = state.generate(work: work, track: _track(work, '9/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: '开始');
    await state.removeJob('9/1');
    expect(state.jobFor('9/1'), isNull);
    expect((await future).status, isNot(AsrJobStatus.done));

    // clearFinished：完成一个任务后清空记录。
    final doneFuture = state.generate(work: work, track: _track(work, '9/2'));
    await _waitUntil(() => fake.started.contains('9/2'), reason: '9/2 开始');
    fake.complete('9/2');
    await doneFuture;
    expect(state.jobs, isNotEmpty);
    await state.clearFinished();
    expect(state.jobs, isEmpty);
  });

  test('完成后预热歌词翻译；保存的 LRC/SRT 路径进入任务', () async {
    final captured = <List<String>>[];
    final work = _work(10);
    final future = state.generate(work: work, track: _track(work, '10/1'));
    await _waitUntil(() => fake.started.isNotEmpty, reason: '开始');
    fake.complete('10/1');
    final job = await future;
    expect(job.status, AsrJobStatus.done);
    expect(job.lrcPath, isNotNull);
    expect(job.srtPath, isNotNull);
    expect(job.saved, isTrue);
    expect(job.stageMessage, contains('共 3 句'));

    final warmer = state.lyricsTranslationWarmer;
    expect(warmer, isNull);
    state.lyricsTranslationWarmer = (lines) async => captured.add(lines);
    await state.warmLyricsTranslation(job.document!);
    expect(captured.single.length, 3);
  });

  group('AsrTaskStore 持久化', () {
    AsrJob makeJob(int index, {AsrJobStatus status = AsrJobStatus.done}) =>
        AsrJob(
          workId: index,
          workTitle: '作品$index',
          trackKey: '$index/1',
          trackTitle: '曲目$index',
          model: 'qwen-audio-3.1-asr-flash-filetrans',
          audioDurationMs: 1000 + index,
          createdAt: DateTime(2026, 11, 2, 12, index % 60),
          status: status,
          progress: status == AsrJobStatus.done ? 1 : 0.5,
          message: '状态$index',
          sentenceCount: index,
          saved: status == AsrJobStatus.done,
          lrcPath: status == AsrJobStatus.done ? '/tmp/$index.lrc' : null,
          srtPath: status == AsrJobStatus.done ? '/tmp/$index.srt' : null,
        );

    test('save/load round-trip、80 条上限与 clear', () async {
      final failedJob = makeJob(3, status: AsrJobStatus.failed)..error = '服务异常';
      final store = AsrTaskStore();
      await store.save(<AsrJob>[
        makeJob(1),
        makeJob(2, status: AsrJobStatus.recognizing)..taskId = 'task-2',
        failedJob,
      ]);
      await store.flush();

      final decoded = await AppDatabase.instance.readDocument(
        AsrTaskStore.storeName,
      );
      expect(decoded, isNotNull);
      expect(jsonEncode(decoded).contains('document'), isFalse);

      final restored = await AsrTaskStore().load();
      expect(restored.length, 3);
      expect(restored.firstWhere((j) => j.trackKey == '2/1').taskId, 'task-2');
      expect(restored.firstWhere((j) => j.trackKey == '3/1').error, '服务异常');

      await store.save(<AsrJob>[for (var i = 0; i < 85; i++) makeJob(i)]);
      await store.flush();
      final capped = await AsrTaskStore().load();
      expect(capped.length, AsrTaskStore.maxTasks);
      expect(capped.last.trackKey, '79/1');

      await store.clear();
      expect(await store.load(), isEmpty);
    });

    test('损坏条目跳过与缺失字段容错', () async {
      final store = LocalJsonStore(AsrTaskStore.storeName);
      store.write(<String, dynamic>{
        'version': 1,
        'tasks': <dynamic>[
          makeJob(1).toJson(),
          'not-a-map',
          <String, dynamic>{'workId': 2},
          <String, dynamic>{'trackKey': '', 'workId': 3},
          makeJob(4).toJson(),
        ],
      });
      await store.flush();
      final restored = await AsrTaskStore().load();
      expect(restored.map((job) => job.trackKey), <String>['1/1', '4/1']);

      final minimal = AsrJob.fromJson(<String, dynamic>{
        'workId': 9,
        'trackKey': '9/1',
      });
      expect(minimal.status, AsrJobStatus.failed);
      expect(minimal.saved, isFalse);
    });
  });
}
