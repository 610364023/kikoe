import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/state/asr_state.dart';
import 'package:kikoe/ui/asr/asr_tasks_page.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

/// 只读的 ASR 状态假实现：直接返回给定任务列表，并记录取消/删除操作。
class _FakeAsrState extends AsrState {
  _FakeAsrState(super.services, {List<AsrJob> jobs = const []})
    : fakeJobs = [...jobs];

  List<AsrJob> fakeJobs;

  @override
  List<AsrJob> get jobs => List.unmodifiable(fakeJobs);

  @override
  List<AsrJob> get activeJobs =>
      fakeJobs.where((job) => job.isRunning).toList();

  @override
  void cancel(String trackKey) {
    for (final job in fakeJobs) {
      if (job.trackKey != trackKey) continue;
      job
        ..status = AsrJobStatus.canceled
        ..progress = 0
        ..error = null;
      break;
    }
    notifyListeners();
  }

  @override
  Future<void> removeJob(String trackKey) async {
    fakeJobs.removeWhere((job) => job.trackKey == trackKey);
    notifyListeners();
  }

  @override
  Future<void> clearFinished() async {
    fakeJobs.removeWhere((job) => !job.isRunning);
    notifyListeners();
  }
}

AsrJob _activeJob() =>
    AsrJob(
        workId: 1,
        workTitle: '测试作品：某位声优的耳语安眠作品',
        trackKey: 'track-key-1',
        trackTitle: '第 1 轨：测试曲目名称',
        model: 'qwen-audio-3.1-asr-flash-filetrans',
        audioDurationMs: 600000,
        createdAt: DateTime.now().subtract(const Duration(minutes: 2)),
      )
      ..status = AsrJobStatus.recognizing
      ..progress = 0.62
      ..message = '识别中'
      ..elapsed = const Duration(minutes: 1, seconds: 5);

AsrJob _doneJob({
  String trackKey = 'track-key-2',
  String trackTitle = '第 2 轨：已完成曲目',
  int sentenceCount = 5,
  String sourceLanguageLabel = '日语',
  AsrTranslationStatus translationStatus = AsrTranslationStatus.none,
  String? translationError,
}) =>
    AsrJob(
        workId: 1,
        workTitle: '测试作品：某位声优的耳语安眠作品',
        trackKey: trackKey,
        trackTitle: trackTitle,
        model: 'qwen-audio-3.1-asr-flash-filetrans',
        audioDurationMs: 300000,
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        workJson: TestData.work(0).toJson(),
        sourceLanguageLabel: sourceLanguageLabel,
        translationStatus: translationStatus,
        translationError: translationError,
      )
      ..status = AsrJobStatus.done
      ..progress = 1
      ..sentenceCount = sentenceCount
      ..saved = true;

AsrJob _failedJob() =>
    AsrJob(
        workId: 2,
        workTitle: '失败作品',
        trackKey: 'track-key-3',
        trackTitle: '第 3 轨：失败曲目',
        model: 'fun-asr',
        audioDurationMs: 100000,
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      )
      ..status = AsrJobStatus.failed
      ..progress = 0.5
      ..error = '上传失败：网络连接中断';

void main() {
  late TestHarness harness;
  late _FakeAsrState asr;

  setUp(() async {
    harness = await TestHarness.create(
      asrBuilder: (services) => asr = _FakeAsrState(services),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpPage(WidgetTester tester, {double height = 844}) async {
    await setPhoneSurface(tester);
    if (height != 844) {
      tester.view.physicalSize = Size(390, height);
      tester.view.devicePixelRatio = 1.0;
    }
    await tester.pumpWidget(harness.app(const AsrTasksPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 120);
  }

  testWidgets('空态：暂无 ASR 任务', (tester) async {
    await pumpPage(tester);

    expect(find.text('ASR 任务'), findsOneWidget);
    expect(find.text('暂无 ASR 任务'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('进行中任务卡：曲目/作品/状态/进度/百分比/取消', (tester) async {
    asr.fakeJobs = [_activeJob()];
    await pumpPage(tester);

    expect(find.text('第 1 轨：测试曲目名称'), findsOneWidget);
    expect(find.text('测试作品：某位声优的耳语安眠作品'), findsOneWidget);
    expect(find.text('识别中'), findsWidgets);
    expect(find.text('62%'), findsOneWidget);
    expect(find.textContaining('已用时'), findsWidgets);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    final cancelButton = find.byKey(
      const ValueKey('asr-task-cancel-track-key-1'),
    );
    expect(cancelButton, findsOneWidget);

    await tester.tap(cancelButton);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);

    expect(asr.fakeJobs.single.status, AsrJobStatus.canceled);
    expect(find.text('已取消'), findsWidgets);
  });

  testWidgets('终态任务卡：句数 / 错误 / 时间 / 打开作品 / 删除记录', (tester) async {
    asr.fakeJobs = [
      _doneJob(
        sourceLanguageLabel: '日语',
        translationStatus: AsrTranslationStatus.done,
      ),
      _failedJob(),
    ];
    await pumpPage(tester);

    expect(find.text('第 2 轨：已完成曲目'), findsOneWidget);
    expect(find.text('共 5 句 · 已保存 LRC / SRT'), findsOneWidget);
    expect(find.text('歌词语言：日语'), findsOneWidget);
    expect(find.text('已生成中文译文歌词'), findsOneWidget);
    expect(find.text('上传失败：网络连接中断'), findsOneWidget);
    expect(find.text('打开作品'), findsOneWidget);
    expect(find.text('删除记录'), findsNWidgets(2));
    expect(find.text('已完成'), findsWidgets);
    expect(find.text('失败'), findsWidgets);

    // 删除失败任务记录（确认弹窗）。
    await tester.tap(find.text('删除记录').last);
    await pumpFrames(tester, count: 6);
    expect(find.text('删除任务记录'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 120);

    expect(asr.fakeJobs.length, 1);
    expect(find.text('第 3 轨：失败曲目'), findsNothing);
  });

  testWidgets('done 卡歌词语言 + 翻译状态：running / done / failed / none', (
    tester,
  ) async {
    asr.fakeJobs = [
      _doneJob(
        trackKey: 'lang-en',
        trackTitle: '英语原词任务',
        sourceLanguageLabel: '英语',
      ),
      _doneJob(
        trackKey: 'trans-running',
        trackTitle: '翻译中任务',
        translationStatus: AsrTranslationStatus.running,
      ),
      _doneJob(
        trackKey: 'trans-done',
        trackTitle: '翻译完成任务',
        translationStatus: AsrTranslationStatus.done,
      ),
      _doneJob(
        trackKey: 'trans-failed-error',
        trackTitle: '翻译失败带错误任务',
        translationStatus: AsrTranslationStatus.failed,
        translationError: '翻译服务未配置',
      ),
      _doneJob(
        trackKey: 'trans-failed',
        trackTitle: '翻译失败任务',
        translationStatus: AsrTranslationStatus.failed,
      ),
    ];
    await pumpPage(tester, height: 2000);

    // 语言标注始终展示（含非日语源语言）。
    expect(find.text('歌词语言：英语'), findsOneWidget);
    expect(find.text('歌词语言：日语'), findsNWidgets(4));
    // 翻译状态：running / done / failed(带错误) / failed(默认文案)。
    expect(find.text('翻译歌词中…'), findsOneWidget);
    expect(find.text('已生成中文译文歌词'), findsOneWidget);
    expect(find.text('翻译服务未配置'), findsOneWidget);
    expect(find.text('翻译失败'), findsOneWidget);
  });

  testWidgets('done 卡提供导出/编辑入口，导出弹层含三种格式', (tester) async {
    asr.fakeJobs = [_doneJob()];
    await pumpPage(tester);

    final exportKey = const ValueKey('asr-task-export-track-key-2');
    final editKey = const ValueKey('asr-task-edit-track-key-2');
    expect(find.byKey(exportKey), findsOneWidget);
    expect(find.byKey(editKey), findsOneWidget);

    await tester.tap(find.byKey(exportKey));
    await pumpFrames(tester, count: 8);
    expect(find.text('导出歌词'), findsOneWidget);
    expect(find.text('LRC 歌词'), findsOneWidget);
    expect(find.text('SRT 字幕'), findsOneWidget);
    expect(find.textContaining('ASR 原始数据'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('done 卡编辑入口打开字幕编辑页', (tester) async {
    asr.fakeJobs = [_doneJob()];
    await pumpPage(tester);

    await tester.tap(find.byKey(const ValueKey('asr-task-edit-track-key-2')));
    await pumpFrames(tester, count: 10);
    expect(find.text('编辑字幕'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('历史记录可一键清除', (tester) async {
    asr.fakeJobs = [_doneJob(), _activeJob()];
    await pumpPage(tester);

    await tester.tap(find.byTooltip('清除历史记录'));
    await pumpFrames(tester, count: 6);
    expect(find.text('清除历史记录'), findsWidgets);
    await tester.tap(find.text('清除'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 120);

    expect(asr.fakeJobs.length, 1);
    expect(asr.fakeJobs.single.isRunning, isTrue);
    expect(find.text('第 2 轨：已完成曲目'), findsNothing);
  });
}
