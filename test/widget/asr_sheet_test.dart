import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/asr/asr_filetrans_models.dart';
import 'package:kikoe/state/asr_state.dart';
import 'package:kikoe/ui/asr/asr_sheet.dart';

import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

/// 用注入 job 的方式构造 ASR 状态，避免任何网络/核心任务。
class _FakeAsrState extends AsrState {
  _FakeAsrState(
    super.services, {
    this.job,
    this.isConfigured = true,
    this.generateResult,
    String? targetLabel = '中文',
    this.translationAvailable = true,
  }) {
    translationTargetLabel = targetLabel == null ? null : () => targetLabel;
    lyricsTranslator = translationAvailable
        ? (lines) async => [for (final line in lines) '译：$line']
        : null;
  }

  AsrJob? job;
  SubtitleDocument? cached;
  bool isConfigured;
  AsrJob? generateResult;
  bool translationAvailable;
  Completer<void>? translateGate;
  void Function(AsrJob job)? onTranslate;

  final List<String> cancelled = <String>[];
  final List<String> generated = <String>[];
  final List<String> translateCalls = <String>[];

  @override
  bool get configured => isConfigured;

  @override
  bool get isDashscope => true;

  @override
  String get filetransModel => AsrFiletransModel.qwenAudio31.id;

  @override
  String get languageHint => 'ja';

  @override
  bool get autoSave => true;

  @override
  String get model => filetransModel;

  @override
  AsrJob? jobFor(String trackKey) => job;

  @override
  Future<SubtitleDocument?> loadCachedAsr(
    int workId,
    String lyricKey, {
    String? legacyKey,
    String? trackKey,
  }) async => cached;

  @override
  void cancel(String trackKey) => cancelled.add(trackKey);

  @override
  Future<bool> translateLyrics(String trackKey) async {
    translateCalls.add(trackKey);
    final gate = translateGate;
    if (gate != null) await gate.future;
    onTranslate?.call(job!);
    return true;
  }

  @override
  Future<AsrJob> generate({
    required Work work,
    required PlayableTrack track,
    bool force = false,
  }) async {
    generated.add(track.key);
    return generateResult ?? job!;
  }
}

AsrJob _makeJob(
  Work work,
  PlayableTrack track, {
  AsrJobStatus status = AsrJobStatus.queued,
  double progress = 0,
  String message = '',
  String? error,
  int sentenceCount = 0,
  bool saved = false,
  Duration? elapsed,
  SubtitleDocument? document,
  String? lrcPath,
  String? srtPath,
  String sourceLanguageLabel = '日语',
  AsrTranslationStatus translationStatus = AsrTranslationStatus.none,
  int translatedCount = 0,
  String? translatedLanguageLabel,
  String? translationError,
}) {
  return AsrJob(
    workId: work.id,
    workTitle: work.title,
    trackKey: track.key,
    trackTitle: track.title,
    model: AsrFiletransModel.qwenAudio31.id,
    audioDurationMs: track.duration.inMilliseconds,
    createdAt: DateTime.now().subtract(const Duration(minutes: 2)),
    status: status,
    progress: progress,
    message: message,
    error: error,
    sentenceCount: sentenceCount,
    saved: saved,
    elapsed: elapsed,
    document: document,
    lrcPath: lrcPath,
    srtPath: srtPath,
    sourceLanguageLabel: sourceLanguageLabel,
    translationStatus: translationStatus,
    translatedCount: translatedCount,
    translatedLanguageLabel: translatedLanguageLabel,
    translationError: translationError,
  );
}

SubtitleDocument _document(int count) => SubtitleDocument(
  cues: [
    for (var i = 0; i < count; i++)
      SubtitleCue(
        start: Duration(seconds: i * 5),
        end: Duration(seconds: i * 5 + 4),
        text: '第${i + 1}句台词',
      ),
  ],
  format: SubtitleFormat.lrc,
);

void main() {
  late TestHarness harness;
  late Work work;
  late PlayableTrack track;
  late List<MethodCall> clipboardCalls;
  Directory? tempDir;

  setUp(() async {
    harness = await TestHarness.create();
    work = TestData.work(0);
    track = TestData.playableTracks(forWork: work).first;
    clipboardCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') clipboardCalls.add(call);
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    if (tempDir != null && tempDir!.existsSync()) {
      try {
        tempDir!.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows 上文件可能仍被测试进程短暂占用，忽略清理失败。
      }
    }
    harness.dispose();
  });

  Future<void> pumpSheet(WidgetTester tester, AsrState asr) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppServices>.value(value: harness.services),
          ChangeNotifierProvider<AsrState>.value(value: asr),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: SingleChildScrollView(
              child: AsrSheet(work: work, track: track),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('进行中：阶段/进度/文案/后台提示/取消', (tester) async {
    final asr = _FakeAsrState(
      harness.services,
      job: _makeJob(
        work,
        track,
        status: AsrJobStatus.recognizing,
        progress: 0.42,
        message: '识别中…',
        elapsed: const Duration(seconds: 12),
      ),
    );
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    expect(tester.takeException(), isNull);
    // 头部标题不截断（多行完整）。
    final titleWidget = tester.widget<Text>(find.text(track.title).first);
    expect(titleWidget.maxLines, isNull);
    expect(titleWidget.overflow, isNull);
    // 状态/百分比/进度条。
    expect(find.text('识别中'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey<String>('asr-sheet-progress')),
    );
    expect(progress.value, closeTo(0.42, 0.001));
    // 四阶段提示。
    expect(find.text('准备'), findsOneWidget);
    expect(find.text('上传'), findsOneWidget);
    expect(find.text('识别'), findsOneWidget);
    expect(find.text('字幕'), findsOneWidget);
    // 阶段文案包含已用时。
    expect(find.textContaining('已用时'), findsOneWidget);
    expect(find.textContaining('ASR 任务'), findsOneWidget);

    // 取消。
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-cancel')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('asr-sheet-cancel')));
    await tester.pump();
    expect(asr.cancelled, contains(AsrState.keyForTitle(track.title)));
  });

  testWidgets('完成：句数/已保存/前 8 行预览/重新生成/字幕文件入口提示', (tester) async {
    tempDir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('asr_sheet_test_'),
    );
    final srtFile = File('${tempDir!.path}/result.srt');
    await tester.runAsync(
      () => srtFile.writeAsString('1\n00:00:00,000 --> 00:00:04,000\n第一句台词\n'),
    );
    final asr = _FakeAsrState(
      harness.services,
      job: _makeJob(
        work,
        track,
        status: AsrJobStatus.done,
        progress: 1,
        sentenceCount: 12,
        saved: true,
        document: _document(10),
        lrcPath: '${tempDir!.path}/result.lrc',
        srtPath: srtFile.path,
      ),
    );
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('共 12 句'), findsOneWidget);
    expect(find.textContaining('已保存 LRC / SRT'), findsOneWidget);
    // 前 8 行带时间戳，第 9 句不展示。
    expect(find.text('第1句台词'), findsOneWidget);
    expect(find.text('第8句台词'), findsOneWidget);
    expect(find.text('第9句台词'), findsNothing);
    expect(find.text('00:05'), findsWidgets);

    // 导出/编辑不在播放页（生成面板）出现，引导到资料库「字幕文件」。
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-copy-srt')),
      findsNothing,
    );
    expect(find.textContaining('字幕文件'), findsOneWidget);
    expect(find.textContaining('导出 LRC/SRT'), findsOneWidget);
    // 重新生成入口。
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-regenerate')),
      findsOneWidget,
    );
  });

  testWidgets('完成·歌词语言标注与翻译按钮：显示/翻译中/完成提示', (tester) async {
    final job = _makeJob(
      work,
      track,
      status: AsrJobStatus.done,
      progress: 1,
      sentenceCount: 2,
      saved: true,
      document: _document(2),
      sourceLanguageLabel: '日语',
    );
    final asr = _FakeAsrState(harness.services, job: job);
    asr.translateGate = Completer<void>();
    asr.onTranslate = (_) => job.translatedLanguageLabel = '中文';
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    expect(tester.takeException(), isNull);
    // 语言标注。
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-language')),
      findsOneWidget,
    );
    expect(find.textContaining('歌词语言：日语'), findsOneWidget);
    // 翻译按钮（目标语言 中文）。
    final translateButton = find.byKey(
      const ValueKey<String>('asr-sheet-translate'),
    );
    expect(translateButton, findsOneWidget);
    expect(find.text('翻译为 中文'), findsOneWidget);

    // 点击：调用 translateLyrics，期间按钮禁用显示「翻译中…」。
    await tester.tap(translateButton);
    await tester.pump();
    expect(asr.translateCalls, contains(track.key));
    expect(find.text('翻译中…'), findsOneWidget);
    expect(tester.widget<FilledButton>(translateButton).onPressed, isNull);

    // 完成：语言行出现译文提示，按钮变「重新翻译」，并弹成功 snackbar。
    asr.translateGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('已生成中文译文歌词（可在播放页 选择字幕 切换）'), findsOneWidget);
    expect(find.text('重新翻译'), findsOneWidget);
    expect(find.text('已生成中文译文歌词，可在播放页选择字幕'), findsOneWidget);
  });

  testWidgets('完成·翻译不可用：按钮禁用并显示提示', (tester) async {
    final asr = _FakeAsrState(
      harness.services,
      job: _makeJob(
        work,
        track,
        status: AsrJobStatus.done,
        progress: 1,
        sentenceCount: 2,
        saved: true,
        document: _document(2),
        sourceLanguageLabel: '日语',
      ),
      translationAvailable: false,
    );
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    expect(tester.takeException(), isNull);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('asr-sheet-translate')),
    );
    expect(button.onPressed, isNull);
    expect(find.textContaining('翻译不可用'), findsOneWidget);
    expect(find.textContaining('歌词字幕'), findsOneWidget);
  });

  testWidgets('完成·已有译文：语言行提示与重新翻译按钮', (tester) async {
    final asr = _FakeAsrState(
      harness.services,
      job: _makeJob(
        work,
        track,
        status: AsrJobStatus.done,
        progress: 1,
        sentenceCount: 2,
        saved: true,
        document: _document(2),
        sourceLanguageLabel: '日语',
        translatedLanguageLabel: '中文',
      ),
    );
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('歌词语言：日语'), findsOneWidget);
    expect(find.textContaining('已生成中文译文歌词（可在播放页 选择字幕 切换）'), findsOneWidget);
    expect(find.text('重新翻译'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-copy-bilingual')),
      findsNothing,
    );
  });

  testWidgets('失败：错误信息/重试/去设置', (tester) async {
    final asr = _FakeAsrState(
      harness.services,
      job: _makeJob(
        work,
        track,
        status: AsrJobStatus.failed,
        progress: 0.3,
        error: 'FILE_DOWNLOAD_FAILED',
      ),
      generateResult: _makeJob(work, track, status: AsrJobStatus.queued),
    );
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    expect(tester.takeException(), isNull);
    expect(find.text('生成失败'), findsOneWidget);
    expect(find.textContaining('FILE_DOWNLOAD_FAILED'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-retry')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-settings')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('asr-sheet-retry')));
    await tester.pump();
    expect(asr.generated, contains(track.key));
  });

  testWidgets('未配置：提示去设置且开始按钮禁用', (tester) async {
    final asr = _FakeAsrState(harness.services, isConfigured: false);
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('尚未配置百炼 API Key'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('asr-sheet-settings')),
      findsOneWidget,
    );
    final start = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('asr-sheet-start')),
    );
    expect(start.onPressed, isNull);
  });

  testWidgets('未生成状态：导入按钮打开导入面板（本地文件/剪贴板/同作品）', (tester) async {
    final asr = _FakeAsrState(harness.services, isConfigured: false);
    addTearDown(asr.dispose);
    await pumpSheet(tester, asr);

    final importButton = find.byKey(
      const ValueKey<String>('asr-sheet-import'),
    );
    expect(importButton, findsOneWidget);
    await tester.tap(importButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('导入歌词'), findsOneWidget);
    expect(find.text('本地文件'), findsOneWidget);
    expect(find.text('剪贴板'), findsOneWidget);
    expect(find.text('同作品已有字幕'), findsOneWidget);
    expect(find.textContaining('LRC / SRT / VTT / TXT'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // 让候选字幕的异步扫描完成，避免悬挂。
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 600));
  });
}
