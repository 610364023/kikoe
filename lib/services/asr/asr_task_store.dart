import '../../core/storage/local_store.dart';
import 'asr_job.dart';

/// ASR 任务持久化（`LocalJsonStore('asr_tasks')`）。
///
/// 只保存任务元数据（[AsrJob.toJson] 不含 SubtitleDocument / 音频），
/// 最多保留最近 [maxTasks] 条；写入由 [LocalJsonStore] 内部节流合并。
class AsrTaskStore {
  AsrTaskStore({LocalJsonStore? store})
    : _store = store ?? LocalJsonStore(storeName);

  /// 本地存储文件名（不含扩展名）。
  static const String storeName = 'asr_tasks';

  /// 最多保留的任务条数。
  static const int maxTasks = 80;

  static const int _version = 1;

  final LocalJsonStore _store;

  /// 读取全部任务记录；损坏数据自动跳过。
  Future<List<AsrJob>> load() async {
    Map<String, dynamic> data;
    try {
      data = await _store.read();
    } catch (_) {
      return <AsrJob>[];
    }
    final raw = data['tasks'];
    if (raw is! List) return <AsrJob>[];
    final jobs = <AsrJob>[];
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final job = AsrJob.fromJson(Map<String, dynamic>.from(item));
        if (job.trackKey.isEmpty) continue;
        jobs.add(job);
      } catch (_) {
        // 单条损坏不影响其他任务恢复。
      }
    }
    return jobs;
  }

  /// 保存任务列表（截断至 [maxTasks] 条）。
  Future<void> save(List<AsrJob> jobs) async {
    final entries = jobs
        .take(maxTasks)
        .map((job) => job.toJson())
        .toList(growable: false);
    try {
      _store.write(<String, dynamic>{
        'version': _version,
        'updatedAt': DateTime.now().toIso8601String(),
        'tasks': entries,
      });
    } catch (_) {
      // 持久化失败不影响进行中的任务。
    }
  }

  /// 立即落盘。
  Future<void> flush() async {
    try {
      await _store.flush();
    } catch (_) {}
  }

  /// 清空存储。
  Future<void> clear() async {
    try {
      await _store.clear();
    } catch (_) {}
  }

  Future<void> dispose() async {
    try {
      await _store.dispose();
    } catch (_) {}
  }
}
