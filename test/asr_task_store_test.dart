// ASR 任务持久化测试：round-trip / 截断 / 损坏容错 / 清空。全部使用临时目录，不联网。
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/services/asr/asr_job.dart';
import 'package:kikoe/services/asr/asr_task_store.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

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

AsrJob _job(int index, {AsrJobStatus status = AsrJobStatus.done}) => AsrJob(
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

void main() {
  late Directory root;
  late String storePath;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('kikoe_asr_store_');
    PathProviderPlatform.instance = _TestPathProvider(root.path);
  });

  tearDownAll(() async {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    final storesDir = Directory(
      '${root.path}${Platform.pathSeparator}support'
      '${Platform.pathSeparator}stores',
    );
    if (!storesDir.existsSync()) storesDir.createSync(recursive: true);
    storePath =
        '${storesDir.path}${Platform.pathSeparator}'
        '${AsrTaskStore.storeName}.json';
    final file = File(storePath);
    if (file.existsSync()) file.deleteSync();
  });

  test('save/load round-trip：字段完整、document 不落盘', () async {
    final failedJob = _job(3, status: AsrJobStatus.failed)..error = '服务异常';
    final jobs = <AsrJob>[
      _job(1),
      _job(2, status: AsrJobStatus.recognizing)..taskId = 'task-2',
      failedJob,
    ];
    final store = AsrTaskStore();
    await store.save(jobs);
    await store.flush();

    final raw = File(storePath).readAsStringSync();
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    expect(decoded['version'], 1);
    expect((decoded['tasks'] as List<dynamic>).length, 3);
    expect(raw.contains('document'), isFalse);

    final restored = await AsrTaskStore().load();
    expect(restored.length, 3);
    final first = restored.firstWhere((job) => job.trackKey == '1/1');
    expect(first.workId, 1);
    expect(first.workTitle, '作品1');
    expect(first.model, 'qwen-audio-3.1-asr-flash-filetrans');
    expect(first.audioDurationMs, 1001);
    expect(first.status, AsrJobStatus.done);
    expect(first.sentenceCount, 1);
    expect(first.saved, isTrue);
    expect(first.lrcPath, '/tmp/1.lrc');
    expect(first.srtPath, '/tmp/1.srt');
    final running = restored.firstWhere((job) => job.trackKey == '2/1');
    expect(running.status, AsrJobStatus.recognizing);
    expect(running.taskId, 'task-2');
    expect(running.isRunning, isTrue);
    final failed = restored.firstWhere((job) => job.trackKey == '3/1');
    expect(failed.status, AsrJobStatus.failed);
    expect(failed.error, '服务异常');
  });

  test('最多保留 80 条', () async {
    final store = AsrTaskStore();
    await store.save(<AsrJob>[for (var i = 0; i < 85; i++) _job(i)]);
    await store.flush();
    final restored = await store.load();
    expect(restored.length, AsrTaskStore.maxTasks);
    expect(restored.first.trackKey, '0/1');
    expect(restored.last.trackKey, '79/1');
  });

  test('损坏条目跳过，不影响其他任务', () async {
    final store = LocalJsonStore(AsrTaskStore.storeName);
    store.write(<String, dynamic>{
      'version': 1,
      'tasks': <dynamic>[
        _job(1).toJson(),
        'not-a-map',
        <String, dynamic>{'workId': 2},
        <String, dynamic>{'trackKey': '', 'workId': 3},
        _job(4).toJson(),
      ],
    });
    await store.flush();
    final restored = await AsrTaskStore().load();
    expect(restored.map((job) => job.trackKey), <String>['1/1', '4/1']);
  });

  test('clear 清空存储', () async {
    final store = AsrTaskStore();
    await store.save(<AsrJob>[_job(1)]);
    await store.flush();
    expect(await store.load(), isNotEmpty);
    await store.clear();
    expect(await store.load(), isEmpty);
  });

  test('缺失字段容错：最小 JSON 可恢复为 failed 状态的占位任务', () {
    final job = AsrJob.fromJson(<String, dynamic>{
      'workId': 9,
      'trackKey': '9/1',
    });
    expect(job.workId, 9);
    expect(job.trackKey, '9/1');
    expect(job.status, AsrJobStatus.failed);
    expect(job.progress, 0);
    expect(job.saved, isFalse);
  });
}
