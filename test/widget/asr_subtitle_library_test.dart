// 已生成字幕管理页 / 资料库入口 / 字幕编辑页基础交互。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/ui/asr/asr_subtitle_editor_page.dart';
import 'package:kikoe/ui/asr/asr_subtitle_library_page.dart';
import 'package:kikoe/ui/library/collection_page.dart';

import '../helpers/test_app.dart';

SubtitleDocument _document() => SubtitleDocument(
  cues: <SubtitleCue>[
    SubtitleCue(
      start: Duration.zero,
      end: const Duration(seconds: 2),
      text: '第一句字幕',
    ),
    SubtitleCue(
      start: const Duration(seconds: 3),
      end: const Duration(seconds: 5),
      text: '第二句字幕',
    ),
  ],
  format: SubtitleFormat.lrc,
);

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
    await harness.asr.importLyrics(
      workId: 900,
      workTitle: '字幕测试作品',
      trackTitle: '01 字幕测试曲目',
      document: _document(),
      importedFrom: '本地文件 test.lrc',
      modelName: '导入文件',
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> drainUntil(
    WidgetTester tester,
    bool Function() ready, {
    int maxRounds = 40,
    int ms = 20,
  }) async {
    for (var i = 0; i < maxRounds; i++) {
      if (ready()) return;
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: ms)),
      );
      await tester.pump();
    }
  }

  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    bool Function()? until,
  }) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(page));
    await pumpFrames(tester, count: 6);
    await drainUntil(
      tester,
      until ?? () => false,
      maxRounds: until != null ? 40 : 4,
    );
    await pumpFrames(tester, count: 4);
  }

  testWidgets('字幕文件页：列出已生成字幕、来源/句数/范围与操作菜单', (tester) async {
    await pumpPage(
      tester,
      const AsrSubtitleLibraryPage(),
      until: () => find.text('01 字幕测试曲目').evaluate().isNotEmpty,
    );

    expect(find.text('字幕文件'), findsOneWidget);
    expect(find.text('01 字幕测试曲目'), findsOneWidget);
    expect(find.text('字幕测试作品'), findsOneWidget);
    expect(find.textContaining('导入'), findsWidgets);
    expect(find.text('2 句'), findsOneWidget);
    expect(find.textContaining('全部同名音频'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('asr-subtitle-menu-01 字幕测试曲目')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 点击条目进入编辑页。
    await tester.tap(find.text('01 字幕测试曲目'));
    await pumpFrames(tester, count: 10);
    await drainUntil(tester, () => find.text('第一句字幕').evaluate().isNotEmpty);
    expect(find.byType(AsrSubtitleEditorPage), findsOneWidget);
    expect(find.text('编辑字幕'), findsOneWidget);
    expect(find.text('第一句字幕'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('字幕文件页：导出菜单展示 LRC/SRT/原始数据选项', (tester) async {
    await pumpPage(
      tester,
      const AsrSubtitleLibraryPage(),
      until: () => find
          .byKey(const ValueKey<String>('asr-subtitle-menu-01 字幕测试曲目'))
          .evaluate()
          .isNotEmpty,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('asr-subtitle-menu-01 字幕测试曲目')),
    );
    await pumpFrames(tester, count: 8);
    expect(find.text('导出歌词'), findsOneWidget);
    expect(find.text('生效音频范围'), findsOneWidget);
    expect(find.text('导入替换'), findsOneWidget);
    expect(find.text('删除字幕'), findsOneWidget);

    await tester.tap(find.text('导出歌词'));
    await pumpFrames(tester, count: 8);
    expect(find.text('LRC 歌词'), findsOneWidget);
    expect(find.text('SRT 字幕'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('asr-export-raw')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('字幕文件页：生效音频范围空文件列表时给出提示与重试', (tester) async {
    await pumpPage(
      tester,
      const AsrSubtitleLibraryPage(),
      until: () => find
          .byKey(const ValueKey<String>('asr-subtitle-menu-01 字幕测试曲目'))
          .evaluate()
          .isNotEmpty,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('asr-subtitle-menu-01 字幕测试曲目')),
    );
    await pumpFrames(tester, count: 8);
    await tester.tap(find.text('生效音频范围'));
    await pumpFrames(tester, count: 8);
    await drainUntil(
      tester,
      () => find.textContaining('没有找到同主文件名的音频').evaluate().isNotEmpty,
    );
    await pumpFrames(tester, count: 4);

    expect(find.text('生效音频范围'), findsWidgets);
    // 假 API 的作品文件树里没有同名音频（不同曲目名）→ 提示并可重新获取。
    expect(find.textContaining('没有找到同主文件名的音频'), findsOneWidget);
    expect(find.text('重新获取文件列表'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('资料库右上角按钮进入字幕文件页', (tester) async {
    await pumpPage(tester, const CollectionPage());

    final button = find.byKey(const ValueKey<String>('library-subtitles'));
    expect(button, findsOneWidget);
    await tester.tap(button);
    await pumpFrames(tester, count: 10);
    await drainUntil(
      tester,
      () => find.byType(AsrSubtitleLibraryPage).evaluate().isNotEmpty,
    );

    expect(find.text('字幕文件'), findsOneWidget);
    expect(find.byType(AsrSubtitleLibraryPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('字幕编辑页：可修改行文本并保存，标记已编辑', (tester) async {
    final entry = await tester.runAsync(
      () => harness.asr.subtitleEntryFor(900, '01 字幕测试曲目'),
    );
    expect(entry, isNotNull);
    await pumpPage(
      tester,
      AsrSubtitleEditorPage(
        workId: 900,
        lyricKey: entry!.lyricKey,
        trackTitle: entry.trackTitle,
        workTitle: entry.workTitle,
      ),
      until: () => find
          .byKey(const ValueKey<String>('asr-editor-text-0'))
          .evaluate()
          .isNotEmpty,
    );

    final field = find.byKey(const ValueKey<String>('asr-editor-text-0'));
    expect(field, findsOneWidget);
    await tester.enterText(field, '手动编辑后的第一句');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('asr-editor-save')));
    await pumpFrames(tester, count: 10);
    await drainUntil(tester, () => false, maxRounds: 20);

    final updated = await tester.runAsync(
      () => harness.asr.subtitleEntryFor(900, entry.lyricKey),
    );
    expect(updated?.edited, isTrue);
    final document = await tester.runAsync(
      () => harness.asr.loadSubtitleDocument(900, entry.lyricKey),
    );
    expect(document?.cues.first.text, '手动编辑后的第一句');
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
    await tester.pump(const Duration(milliseconds: 600));
  });
}
