import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/state/playback/playback_controller.dart';
import 'package:kikoe/state/playback/player_controller.dart';
import 'package:kikoe/ui/asr/asr_sheet.dart';
import 'package:kikoe/ui/player/lyric_source_sheet.dart';
import 'package:kikoe/ui/player/player_page.dart';
import 'package:kikoe/ui/shell/app_shell.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

/// 用于验证「退出播放页」行为的入口页：push PlayerPage 到根 Navigator。
class _PlayerLauncher extends StatelessWidget {
  const _PlayerLauncher();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          key: const Key('open-player'),
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const PlayerPage())),
          child: const Text('打开播放页'),
        ),
      ),
    );
  }
}

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpPlayer(
    WidgetTester tester, {
    double width = 390,
    double height = 844,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
  }

  Future<void> pumpLauncher(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(harness.app(const _PlayerLauncher()));
    await pumpFrames(tester, count: 4);
  }

  Future<void> openPlayerFromLauncher(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('open-player')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await drainImageCacheTimers(tester);
  }

  Future<void> enterLyricsMode(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('player-lyrics-preview')));
    await pumpFrames(tester, count: 8);
  }

  Future<void> settleDialog(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> openLyricSourceSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('player-lyric-source')));
    await tester.pump();
    // 面板会读取 ASR 语言标注 sidecar（真实文件 IO），先给真实异步机会完成，
    // 再推进弹层动画。
    await settleRealAsync(tester, ms: 150);
    await tester.pump(const Duration(milliseconds: 400));
    await settleRealAsync(tester, ms: 60);
    await tester.pump();
  }

  testWidgets('无播放内容时显示空状态', (tester) async {
    await pumpPlayer(tester);

    expect(find.text('正在播放'), findsWidgets);
    expect(find.text('暂无播放内容'), findsOneWidget);
    expect(find.text('去作品详情页选择曲目开始播放'), findsOneWidget);
  });

  testWidgets('封面模式：单屏固定 / 真实比例封面 / 三行歌词预览', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    expect(find.textContaining('雨夜咖啡馆'), findsWidgets);
    expect(find.text('Track1 第1轨'), findsWidgets);
    // 本轮已移除封面 CV 叠字与顶栏分享按钮；作品名剔除【】内容。
    expect(find.textContaining('CV：'), findsNothing);
    expect(find.byKey(const Key('player-share')), findsNothing);
    expect(find.textContaining('【'), findsNothing);
    // 第五轮：标题区三行（曲目名 / 作品名 / 路径）各自独立。
    expect(find.byKey(const Key('player-track-title')), findsOneWidget);
    expect(find.byKey(const Key('player-work-title')), findsOneWidget);
    expect(find.byKey(const Key('player-path')), findsOneWidget);
    expect(find.textContaining('雨夜咖啡馆 · mp3'), findsNothing);

    for (final key in [
      'player-back',
      'player-more',
      'player-cover',
      'player-cover-box',
      'player-track-title',
      'player-work-title',
      'player-path',
      'player-lyrics-preview-area',
      'player-lyrics-preview',
      'player-bottom-controls',
      'player-sleep',
      'player-ab-loop',
      'player-favorite',
      'player-lyric-source',
      'player-work-detail',
      'player-seek',
      'player-queue',
      'player-previous',
      'player-next',
      'player-repeat',
      'player-play-pause',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: '缺少 Key: $key');
    }
    final coverBox = tester.widget<AspectRatio>(
      find.byKey(const Key('player-cover-box')),
    );
    expect(coverBox.aspectRatio, closeTo(4 / 3, 0.02));
    expect(find.textContaining('夜里下起了小雨'), findsWidgets);
    expect(find.byType(Scrollable), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360x640 / 393x852 / 800x1280 封面与歌词模式均无 overflow', (
    tester,
  ) async {
    harness.playback.seedPlayingTrack();
    for (final size in [
      const Size(360, 640),
      const Size(393, 852),
      const Size(800, 1280),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(harness.app(PlayerPage(key: ValueKey(size))));
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 40);
      await pumpFrames(tester, count: 4);
      await drainImageCacheTimers(tester);
      expect(tester.takeException(), isNull, reason: '封面模式 $size 异常');
      expect(find.byKey(const Key('player-cover')), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);

      await enterLyricsMode(tester);
      expect(tester.takeException(), isNull, reason: '歌词模式 $size 异常');
      expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
      expect(find.byType(ListView), findsOneWidget);
      expect(find.byKey(const Key('player-cover')), findsNothing);
    }
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('播放 / 暂停 / 上一首 / 下一首 / 循环交互', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-play-pause')));
    await tester.pump();
    expect(harness.playback.calls, contains('togglePlay'));

    await tester.tap(find.byKey(const Key('player-next')));
    await tester.pump();
    expect(harness.playback.calls, contains('next'));

    await tester.tap(find.byKey(const Key('player-previous')));
    await tester.pump();
    expect(harness.playback.calls, contains('previous'));

    await tester.tap(find.byKey(const Key('player-repeat')));
    await tester.pump();
    expect(
      harness.playback.calls.any((c) => c.startsWith('setRepeatMode:')),
      isTrue,
    );
  });

  testWidgets('进度条拖动 seek；封面滑动微调本轮已禁用（无 overlay / 不 seek）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.drag(
      find.byKey(const Key('player-seek')),
      const Offset(80, 0),
    );
    await tester.pump();
    expect(harness.playback.calls.any((c) => c.startsWith('seek:')), isTrue);

    // 封面区滑动不再出现刻度遮罩，也不产生 seek。
    await harness.playback.seek(const Duration(seconds: 2));
    harness.playback.calls.clear();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('player-cover'))),
    );
    await gesture.moveBy(const Offset(70, 0));
    await tester.pump();
    expect(find.byKey(const Key('player-scrub-overlay')), findsNothing);
    await gesture.up();
    await tester.pump();
    expect(harness.playback.calls, isEmpty);
    expect(harness.playback.position, const Duration(seconds: 2));
  });

  testWidgets('「更多」菜单仅剩定时/倍速/音量/音质（无随机/选择字幕/A-B）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-more')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('定时关闭'), findsWidgets);
    expect(find.text('播放速度'), findsWidgets);
    expect(find.text('音量'), findsWidgets);
    expect(find.text('音质与缓存'), findsWidgets);
    expect(find.text('随机播放'), findsNothing);
    expect(find.text('选择字幕'), findsNothing);
    expect(find.text('A-B 循环'), findsNothing);

    // 关闭菜单，避免后续交互被遮挡。
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('播放模式按钮四态循环：列表循环→单次→循环→单曲→随机', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // Fake 默认列表循环（repeat.all）：点击顺序 all → one → shuffle → once → all。
    expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);

    await tester.tap(find.byKey(const Key('player-repeat')));
    await tester.pump();
    expect(harness.playback.calls, contains('setRepeatMode:one'));
    expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);

    await tester.tap(find.byKey(const Key('player-repeat')));
    await tester.pump();
    expect(find.byIcon(Icons.shuffle_rounded), findsOneWidget);
    expect(harness.playback.shuffleEnabled, isTrue);

    await tester.tap(find.byKey(const Key('player-repeat')));
    await tester.pump();
    expect(find.byIcon(Icons.playlist_play_rounded), findsOneWidget);
    expect(harness.playback.shuffleEnabled, isFalse);

    await tester.tap(find.byKey(const Key('player-repeat')));
    await tester.pump();
    expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);
  });

  testWidgets('「作品详情」按钮关闭播放页，并在主框架内打开详情（保留底栏与迷你播放器）', (
    tester,
  ) async {
    harness.playback.seedPlayingTrack();
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(harness.app(const AppShell()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 4);

    // 点迷你播放器进入播放页（压在根 Navigator 上，全屏无底栏）。
    await tester.tap(find.byKey(const Key('mini-player')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    expect(find.byType(PlayerPage), findsOneWidget);

    await tester.tap(find.byKey(const Key('player-work-detail')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await drainImageCacheTimers(tester);

    // 回归：详情页必须回到 AppShell 内部 Navigator，而不是压在根 Navigator 上。
    expect(find.byType(PlayerPage), findsNothing);
    expect(find.byType(WorkDetailPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget, reason: '详情页应保留底部导航栏');
    expect(
      find.byKey(const Key('mini-player')),
      findsOneWidget,
      reason: '详情页应保留迷你播放器',
    );
  });

  testWidgets('次级行「字幕」按钮：选择字幕面板（含生成 ASR 入口）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await openLyricSourceSheet(tester);

    expect(find.text('选择字幕'), findsWidgets);
    expect(find.byKey(const Key('lyric-source-subtitle')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-asr')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-none')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-close')), findsOneWidget);
    // 第五轮：菜单底部新增「生成 ASR 歌词」tile。
    expect(find.byKey(const Key('lyric-source-generate-asr')), findsOneWidget);

    final subtitleTile = tester.widget<ListTile>(
      find.byKey(const Key('lyric-source-subtitle')),
    );
    expect(subtitleTile.selected, isTrue);

    await tester.tap(find.byKey(const Key('lyric-source-none')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(harness.playback.calls, contains('selectLyricSource:none'));
    expect(harness.playback.lyricSource, LyricSource.none);
    // 关闭字幕后封面模式不再渲染歌词预览区。
    expect(find.byKey(const Key('player-lyrics-preview-area')), findsNothing);
    expect(find.byKey(const Key('player-lyrics-preview')), findsNothing);
  });

  testWidgets('选择字幕 →「生成 ASR 歌词」打开 ASR 面板', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await openLyricSourceSheet(tester);

    await tester.tap(find.byKey(const Key('lyric-source-generate-asr')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    expect(find.byType(AsrSheet), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AsrSheet), findsNothing);
  });

  testWidgets('选择字幕：ASR 译文来源与「翻译 ASR 歌词」动作', (tester) async {
    harness.playback.seedPlayingTrack();
    harness.playback.lyricSources = const [
      LyricSource.subtitle,
      LyricSource.asr,
      LyricSource.asrTranslated,
      LyricSource.none,
    ];
    harness.asr.translationTargetCode = () => 'zh';
    harness.asr.translationTargetLabel = () => '中文';
    harness.asr.lyricsTranslator = (lines) async => List<String>.from(lines);

    await pumpPlayer(tester);
    await openLyricSourceSheet(tester);

    expect(find.byKey(const Key('lyric-source-asr')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-asrTranslated')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-translate')), findsOneWidget);
    // 已存在 ASR 译文来源时，动作显示为「重新翻译」。
    expect(find.text('重新翻译 ASR 歌词'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lyric-source-asrTranslated')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(harness.playback.calls, contains('selectLyricSource:asrTranslated'));
    expect(harness.playback.lyricSource, LyricSource.asrTranslated);
    await drainImageCacheTimers(tester);
  });

  testWidgets('选择字幕：无译文时显示「翻译 ASR 歌词到 中文」动作', (tester) async {
    harness.playback.seedPlayingTrack();
    harness.asr.translationTargetCode = () => 'zh';
    harness.asr.translationTargetLabel = () => '中文';
    harness.asr.lyricsTranslator = (lines) async => List<String>.from(lines);

    await pumpPlayer(tester);
    await openLyricSourceSheet(tester);

    expect(find.byKey(const Key('lyric-source-asr')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-asrTranslated')), findsNothing);
    expect(find.byKey(const Key('lyric-source-translate')), findsOneWidget);
    expect(find.text('翻译 ASR 歌词到 中文'), findsOneWidget);
    await drainImageCacheTimers(tester);
  });

  test('选择字幕来源语言标注文案', () {
    final meta = AsrLyricMeta(
      sourceCode: 'ja',
      sourceLabel: '日语',
      translations: const [AsrLyricTranslation(code: 'zh', label: '中文')],
    );
    expect(lyricSourceSheetLabel(LyricSource.subtitle, meta), '内嵌字幕');
    expect(lyricSourceSheetLabel(LyricSource.asr, meta), 'ASR 歌词（日语）');
    expect(
      lyricSourceSheetLabel(LyricSource.asrTranslated, meta),
      'ASR 译文（中文）',
    );
    expect(lyricSourceSheetLabel(LyricSource.none, meta), '关闭歌词');
  });

  test(
    'PlayerController：availableLyricSources 含 asrTranslated 且可切换加载译文',
    () async {
      final services = harness.services;
      final cache = services.lyricCache;
      final base = TestData.playbackTrack();
      final track = PlaybackTrack(
        workId: base.workId,
        workTitle: base.workTitle,
        workNo: base.workNo,
        trackKey: base.trackKey,
        trackTitle: base.trackTitle,
        url: base.url,
        duration: base.duration,
        index: base.index,
        trackCount: base.trackCount,
        groupPath: base.groupPath,
      );
      final original = SubtitleDocument.parse(
        'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\n原文一句\n',
      );
      final translated = SubtitleDocument.parse(
        'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\n译文一句\n',
      );
      await cache.write(track.workId, track.trackKey, original, asr: true);
      await cache.writeAsrVariant(
        track.workId,
        track.trackKey,
        translated,
        'zh',
      );
      await cache.writeAsrMeta(
        track.workId,
        track.trackKey,
        AsrLyricMeta(
          sourceCode: 'ja',
          sourceLabel: '日语',
          translations: const [AsrLyricTranslation(code: 'zh', label: '中文')],
        ),
      );
      // 先确认缓存层本身可读。
      expect(await cache.readAsr(track.workId, track.trackKey), isNotNull);
      expect(
        await cache.readAsrTranslated(track.workId, track.trackKey),
        isNotNull,
      );
      expect(
        await cache.hasAsrTranslation(track.workId, track.trackKey),
        isTrue,
      );

      final controller = createPlaybackController(
        services,
        mediaResolver: harness.mediaResolver,
      );
      try {
        await controller.playQueue([track]);
        await controller.reloadLyric();
        final sources = await controller.availableLyricSources();
        expect(sources, contains(LyricSource.asr));
        expect(sources, contains(LyricSource.asrTranslated));
        // 无内嵌字幕时默认优先译文。
        expect(controller.lyricSource, LyricSource.asrTranslated);
        expect(controller.lyric!.cues.first.text, '译文一句');

        await controller.selectLyricSource(LyricSource.asr);
        expect(controller.lyricSource, LyricSource.asr);
        expect(controller.lyric!.cues.first.text, '原文一句');

        await controller.selectLyricSource(LyricSource.asrTranslated);
        expect(controller.lyricSource, LyricSource.asrTranslated);
        expect(controller.lyric!.cues.first.text, '译文一句');
      } finally {
        controller.dispose();
      }
    },
  );

  testWidgets('A-B 单击三态循环，并在进度条显示 A/B 标记', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    expect(harness.playback.abLoop.a, const Duration(seconds: 2));
    expect(find.byKey(const Key('progress-ab-a')), findsOneWidget);
    expect(find.byKey(const Key('progress-ab-b')), findsNothing);

    await harness.playback.seek(const Duration(seconds: 10));
    await tester.pump();
    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    expect(harness.playback.abLoop.b, const Duration(seconds: 10));
    expect(harness.playback.abLoop.enabled, isTrue);
    expect(find.byKey(const Key('progress-ab-b')), findsOneWidget);
    expect(find.byKey(const Key('progress-ab-band')), findsOneWidget);

    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    expect(harness.playback.abLoop.a, isNull);
    expect(find.byKey(const Key('progress-ab-a')), findsNothing);
    expect(find.byKey(const Key('progress-ab-band')), findsNothing);
  });

  testWidgets('长按 A-B：标记管理面板 / 保存标记点 / 进度条标记', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.longPress(find.byKey(const Key('player-ab-loop')));
    await settleDialog(tester);
    expect(find.byKey(const Key('marker-panel')), findsOneWidget);
    expect(find.textContaining('暂无播放标记'), findsOneWidget);
    await tester.tap(find.byKey(const Key('marker-panel-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('marker-panel')), findsNothing);

    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    await tester.longPress(find.byKey(const Key('player-ab-loop')));
    await settleDialog(tester);
    expect(find.text('保存标记点'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await settleDialog(tester);

    expect(harness.playback.markerStore.all.length, 1);
    expect(harness.playback.markerStore.all.single.kind, MarkerKind.point);
    expect(find.byKey(const Key('progress-marker-marker-1')), findsOneWidget);
  });

  testWidgets('长按 A-B：完整 A/B 后保存标记时间段', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-ab-loop'))); // A=2s
    await tester.pump();
    await harness.playback.seek(const Duration(seconds: 12));
    await tester.pump();
    await tester.tap(find.byKey(const Key('player-ab-loop'))); // B=12s
    await tester.pump();
    expect(harness.playback.abLoop.isComplete, isTrue);

    await tester.longPress(find.byKey(const Key('player-ab-loop')));
    await settleDialog(tester);
    expect(find.text('保存标记时间段'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await settleDialog(tester);

    expect(harness.playback.markerStore.all.length, 1);
    final marker = harness.playback.markerStore.all.single;
    expect(marker.kind, MarkerKind.segment);
    expect(marker.isSegment, isTrue);
    expect(marker.start, const Duration(seconds: 2));
    expect(marker.end, const Duration(seconds: 12));
  });

  testWidgets('点击歌词预览进入歌词模式；回到封面；点行 seek', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await enterLyricsMode(tester);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    // 第六轮：歌词页顶栏仅保留 lyrics-close，取消来源 chip / 回封面按钮。
    expect(find.byKey(const Key('lyrics-close')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-source')), findsNothing);
    expect(find.byKey(const Key('lyrics-back-to-cover')), findsNothing);
    expect(find.byType(ListView), findsOneWidget);
    expect(find.byKey(const ValueKey('lyrics-line-0')), findsOneWidget);
    expect(find.byKey(const Key('player-cover')), findsNothing);
    expect(find.byKey(const Key('player-share')), findsNothing);
    expect(find.byKey(const Key('player-play-pause')), findsOneWidget);

    harness.playback.calls.clear();
    await tester.tap(find.byKey(const ValueKey('lyrics-line-1')));
    await tester.pump();
    expect(harness.playback.calls.any((c) => c.startsWith('seek:')), isTrue);
  });

  testWidgets('歌词模式 lyrics-close 直接退出播放页', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpLauncher(tester);
    await openPlayerFromLauncher(tester);
    expect(find.byType(PlayerPage), findsOneWidget);

    await enterLyricsMode(tester);
    await tester.tap(find.byKey(const Key('lyrics-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);

    expect(find.byType(PlayerPage), findsNothing);
    expect(find.byKey(const Key('open-player')), findsOneWidget);
  });

  testWidgets('系统返回键先退出歌词模式，再退出播放页', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpLauncher(tester);
    await openPlayerFromLauncher(tester);
    await enterLyricsMode(tester);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    expect(find.byType(PlayerPage), findsOneWidget, reason: '第一次返回只关闭歌词');
    expect(find.byKey(const Key('lyrics-close')), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);

    expect(find.byType(PlayerPage), findsNothing);
    expect(find.byKey(const Key('open-player')), findsOneWidget);
  });

  testWidgets('封面提供图片语义标签', (tester) async {
    final handle = tester.ensureSemantics();
    harness.playback.seedPlayingTrack();
    await pumpLauncher(tester);
    await openPlayerFromLauncher(tester);
    final semantics = tester.getSemantics(
      find.byKey(const Key('player-cover')),
    );
    expect(semantics.label, contains('播放封面'));
    handle.dispose();
  });

  testWidgets('封面模式下滑手势退出播放页', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpLauncher(tester);
    await openPlayerFromLauncher(tester);

    await tester.drag(
      find.byKey(const Key('player-cover')),
      const Offset(0, 260),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);

    expect(find.byType(PlayerPage), findsNothing);
    expect(find.byKey(const Key('open-player')), findsOneWidget);
  });

  testWidgets('无歌词封面模式：不渲染歌词预览区，也无生成 ASR 文案', (tester) async {
    harness.playback.seedPlayingTrack(withLyric: false);
    await pumpPlayer(tester);

    expect(find.byKey(const Key('player-lyrics-preview-area')), findsNothing);
    expect(find.byKey(const Key('player-lyrics-preview')), findsNothing);
    expect(find.byKey(const Key('player-lyrics-empty')), findsNothing);
    expect(find.textContaining('生成 ASR'), findsNothing);
    expect(find.text('暂无歌词'), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
  });

  testWidgets('歌词模式空态：选择关闭字幕后仅显示暂无歌词', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await enterLyricsMode(tester);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);

    await openLyricSourceSheet(tester);
    await tester.tap(find.byKey(const Key('lyric-source-none')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.text('暂无歌词'), findsOneWidget);
    expect(find.byKey(const Key('lyrics-empty-asr')), findsNothing);
    expect(find.byKey(const Key('lyrics-generate-asr')), findsNothing);
    expect(find.textContaining('生成 ASR'), findsNothing);
  });

  testWidgets('缓冲时播放键外围显示环形进度', (tester) async {
    harness.playback.seedPlayingTrack();
    harness.playback.seed(buffering: true);
    await pumpPlayer(tester);

    expect(
      find.descendant(
        of: find.byKey(const Key('player-play-pause')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
  });

  testWidgets('歌词模式默认跟随（跟随时不显示恢复按钮）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await enterLyricsMode(tester);

    expect(find.byKey(const Key('lyrics-follow-button')), findsNothing);
    expect(find.byKey(const ValueKey('lyrics-line-0')), findsOneWidget);
  });

  testWidgets('定时关闭面板可打开并选择播完当前', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-sleep')));
    await pumpFrames(tester, count: 6);
    expect(find.text('定时关闭'), findsWidgets);
    expect(find.text('播完当前曲目'), findsWidgets);

    await tester.tap(find.text('播完当前曲目'));
    await tester.pump();
    expect(harness.playback.calls.any((c) => c.contains('endOfTrack')), isTrue);
  });

  testWidgets('沉浸式播放列表显示队列曲目并可关闭', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const Key('player-queue-list')), findsOneWidget);
    expect(find.text('播放列表'), findsWidgets);
    expect(find.textContaining('当前播放队列 · 3 首'), findsOneWidget);
    expect(find.text('Track2 第2轨'), findsWidgets);
    expect(find.text('Track3 第3轨'), findsWidgets);
    expect(find.byKey(const Key('player-queue-item-1')), findsOneWidget);
    expect(find.byKey(const Key('player-queue-close')), findsOneWidget);
    // 第六轮：移除「最近播放」分区，每项之间有分割线。
    expect(find.textContaining('最近播放'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('player-queue-list')),
        matching: find.byType(Divider),
      ),
      findsNWidgets(2),
    );

    await tester.tap(find.byKey(const Key('player-queue-close')));
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const Key('player-queue-list')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
  });

  testWidgets('播放列表按钮高亮：同宽占位、白色圆 + 图标反色，前后控件不位移', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    final queueFinder = find.byKey(const Key('player-queue'));
    final nextFinder = find.byKey(const Key('player-next'));
    final inactiveRect = tester.getRect(queueFinder);
    final nextRect = tester.getRect(nextFinder);
    final inactiveIcon = tester.widget<Icon>(
      find.descendant(of: queueFinder, matching: find.byType(Icon)),
    );

    await tester.tap(queueFinder);
    await pumpFrames(tester, count: 6);
    final activeQueueFinder = find.byKey(const Key('player-queue'));
    expect(tester.getRect(activeQueueFinder), inactiveRect);
    expect(tester.getRect(nextFinder), nextRect);
    final activeIcon = tester.widget<Icon>(
      find.descendant(of: activeQueueFinder, matching: find.byType(Icon)),
    );
    expect(activeIcon.color, Colors.black);
    expect(inactiveIcon.color, isNot(Colors.black));

    await tester.tap(find.byKey(const Key('player-queue-close')));
    await pumpFrames(tester, count: 6);
    expect(tester.getRect(find.byKey(const Key('player-queue'))), inactiveRect);
  });

  testWidgets('播放列表项菜单：下一首 / 上移 / 下移 / 从队列移除', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);

    await tester.tap(find.byKey(const Key('player-queue-item-more-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('player-queue-menu-next')), findsOneWidget);
    expect(find.byKey(const Key('player-queue-menu-up')), findsOneWidget);
    expect(find.byKey(const Key('player-queue-menu-down')), findsOneWidget);
    expect(find.byKey(const Key('player-queue-menu-remove')), findsOneWidget);

    await tester.tap(find.byKey(const Key('player-queue-menu-remove')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(harness.playback.calls, contains('removeAt:1'));
    expect(harness.playback.queue.length, 2);

    // 上移 / 下移。
    await tester.tap(find.byKey(const Key('player-queue-item-more-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('player-queue-menu-up')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(harness.playback.calls, contains('move:1->0'));
  });

  testWidgets('清空播放队列：确认后保留队列页并显示空态', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);

    await tester.tap(find.byKey(const Key('player-queue-clear')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('清空播放队列'), findsOneWidget);
    await tester.tap(find.byKey(const Key('player-queue-clear-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 4);

    expect(harness.playback.calls, contains('clearQueue'));
    expect(harness.playback.queue, isEmpty);
    expect(find.textContaining('队列是空的'), findsOneWidget);
    expect(find.byKey(const Key('player-queue-close')), findsOneWidget);
  });

  testWidgets('歌词页即时切换；左右滑动返回封面（拖动中两层并存）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // 进入歌词为即时切换（无整页滑入动画，也无旧回封面按钮）。
    await enterLyricsMode(tester);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.byKey(const Key('player-cover')), findsNothing);
    expect(find.byKey(const Key('lyrics-back-to-cover')), findsNothing);

    // 右滑：拖动过程中封面与歌词两层交叉可见。
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('lyrics-fullscreen'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);

    // 左滑同样可返回封面。
    await enterLyricsMode(tester);
    final gesture2 = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('lyrics-fullscreen'))),
    );
    await tester.pump();
    await gesture2.moveBy(const Offset(-100, 0));
    await tester.pump();
    await gesture2.moveBy(const Offset(-100, 0));
    await tester.pump();
    await gesture2.moveBy(const Offset(-100, 0));
    await tester.pump();
    await gesture2.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
  });

  testWidgets('三段布局：底部控制栏单实例、切换/滑动时位置不变，仅中间内容交叉', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    final pauseFinder = find.byKey(const Key('player-play-pause'));
    final bottomFinder = find.byKey(const Key('player-bottom-controls'));
    final pauseRect = tester.getRect(pauseFinder);
    final bottomRect = tester.getRect(bottomFinder);

    // 进入歌词：顶部 160ms 交叉淡化期间两层顶栏可共存。
    await tester.tap(find.byKey(const Key('player-lyrics-preview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const Key('lyrics-close')), findsOneWidget);
    expect(find.byKey(const Key('player-back')), findsOneWidget);
    // 底部控制栏始终只有一份。
    expect(bottomFinder, findsOneWidget);
    expect(pauseFinder, findsOneWidget);
    expect(find.byKey(const Key('player-queue')), findsOneWidget);
    expect(find.byKey(const Key('player-ab-loop')), findsOneWidget);
    expect(find.byKey(const Key('player-favorite')), findsOneWidget);
    expect(find.byKey(const Key('player-lyric-source')), findsOneWidget);
    expect(find.byKey(const Key('player-work-detail')), findsOneWidget);

    // 顶栏淡入完成后只剩歌词顶栏。
    await tester.pump(const Duration(milliseconds: 200));
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const Key('player-back')), findsNothing);
    expect(find.byKey(const Key('lyrics-close')), findsOneWidget);
    expect(tester.getRect(pauseFinder), pauseRect);
    expect(tester.getRect(bottomFinder), bottomRect);

    // 滑动返回过程中：只有中间内容层出现两份，底部控制栏仍单实例且位置不变。
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('lyrics-fullscreen'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
    expect(bottomFinder, findsOneWidget);
    expect(pauseFinder, findsOneWidget);
    expect(tester.getRect(pauseFinder), pauseRect);
    expect(tester.getRect(bottomFinder), bottomRect);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
    expect(bottomFinder, findsOneWidget);
    expect(tester.getRect(pauseFinder), pauseRect);
    expect(tester.getRect(bottomFinder), bottomRect);
  });

  testWidgets('跟随按钮为不透明暗色圆底（Material alpha >= 0.8）', (tester) async {
    harness.playback.seedPlayingTrack(lyric: TestData.longLyric());
    await pumpPlayer(tester);
    await enterLyricsMode(tester);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);

    // 长歌词列表滚动后退出跟随。
    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, -600),
      1200,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);

    final followKey = find.byKey(const Key('lyrics-follow-button'));
    expect(followKey, findsOneWidget);
    final materials = find.ancestor(
      of: followKey,
      matching: find.byType(Material),
    );
    final colors = tester
        .widgetList<Material>(materials)
        .map((m) => m.color)
        .whereType<Color>();
    expect(
      colors.any((color) => color.a >= 0.8),
      isTrue,
      reason: '跟随按钮应使用不透明暗色圆底',
    );
    expect(
      find.descendant(
        of: followKey,
        matching: find.byIcon(Icons.vertical_align_center_rounded),
      ),
      findsOneWidget,
    );
  });
  testWidgets('标题/队列文本不截断；超长标题三尺寸无 overflow', (tester) async {
    final longTitle = '这是一个非常长的曲目标题用来验证不截断与跑马灯' * 3;
    harness.playback.seedPlayingTrack(
      track: TestData.playbackTrack(title: longTitle),
    );

    for (final size in [
      const Size(360, 640),
      const Size(393, 852),
      const Size(800, 1280),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(harness.app(PlayerPage(key: ValueKey(size))));
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 40);
      await pumpFrames(tester, count: 4);
      expect(tester.takeException(), isNull, reason: '长标题 $size 异常');
      expect(find.byKey(const Key('player-track-title')), findsOneWidget);

      final trackTitle = tester.widget<Text>(
        find
            .descendant(
              of: find.byKey(const Key('player-track-title')),
              matching: find.byType(Text),
            )
            .first,
      );
      expect(trackTitle.maxLines, isNull);
      expect(trackTitle.overflow, isNot(TextOverflow.ellipsis));
      final workTitle = tester.widget<Text>(
        find
            .descendant(
              of: find.byKey(const Key('player-work-title')),
              matching: find.byType(Text),
            )
            .first,
      );
      expect(workTitle.maxLines, isNull);
      final pathText = tester.widget<Text>(
        find.byKey(const Key('player-path')),
      );
      expect(pathText.maxLines, isNull);
    }

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // 队列项标题同样不截断。
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 8);
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);
    final queueTitle = tester.widget<Text>(find.text(longTitle).first);
    expect(queueTitle.maxLines, isNull);
  });

  testWidgets('歌词单语言显示且无文字阴影', (tester) async {
    harness.playback.seedPlayingTrack();
    const original0 = '夜里下起了小雨，街道安静得只剩下雨声。';
    await pumpPlayer(tester);

    // 封面预览只显示当前歌词文件的语言文本，不再混合原文/译文。
    expect(find.text(original0), findsWidgets);
    final previewTexts = tester.widgetList<Text>(
      find.descendant(
        of: find.byKey(const Key('player-lyrics-preview')),
        matching: find.byType(Text),
      ),
    );
    expect(previewTexts, isNotEmpty);
    for (final text in previewTexts) {
      expect(text.style?.shadows ?? const <Shadow>[], isEmpty);
      expect(text.maxLines, isNull);
      expect(text.overflow, isNot(TextOverflow.ellipsis));
    }

    // 小屏下预览经 FittedBox 自适应，不溢出。
    tester.view.physicalSize = const Size(360, 640);
    await pumpFrames(tester, count: 4);
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(390, 844);
    await pumpFrames(tester, count: 4);

    await enterLyricsMode(tester);
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.text(original0), findsOneWidget);

    final fullscreenWidgets = find.byKey(const Key('lyrics-fullscreen'));
    final animatedStyles = tester.widgetList<AnimatedDefaultTextStyle>(
      find.descendant(
        of: fullscreenWidgets,
        matching: find.byType(AnimatedDefaultTextStyle),
      ),
    );
    expect(animatedStyles, isNotEmpty);
    for (final widget in animatedStyles) {
      expect(widget.style.shadows ?? const <Shadow>[], isEmpty);
      // 单语言：不再有译文下方的 13.5px 原文小字。
      expect(widget.style.fontSize, isNot(closeTo(13.5, 0.01)));
    }
    final activeStyle = tester
        .widget<AnimatedDefaultTextStyle>(
          find
              .ancestor(
                of: find.text(original0),
                matching: find.byType(AnimatedDefaultTextStyle),
              )
              .first,
        )
        .style;
    expect(activeStyle.fontSize, 19);
    expect(activeStyle.fontWeight, FontWeight.w700);

    final fullscreenTexts = tester.widgetList<Text>(
      find.descendant(of: fullscreenWidgets, matching: find.byType(Text)),
    );
    for (final text in fullscreenTexts) {
      expect(text.style?.shadows ?? const <Shadow>[], isEmpty);
      expect(text.maxLines, isNull);
      expect(text.overflow, isNot(TextOverflow.ellipsis));
    }
  });

  testWidgets('播放来源列表名显示在播放页顶栏', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    expect(find.byKey(const Key('player-work-title-bar')), findsOneWidget);
    expect(find.byKey(const Key('player-playlist-title')), findsNothing);

    harness.playbackSource.setPlaylistName('我的播放列表');
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const Key('player-playlist-title')), findsOneWidget);
    expect(find.text('我的播放列表'), findsWidgets);

    harness.playbackSource.clear();
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const Key('player-work-title-bar')), findsOneWidget);
  });
  testWidgets('收藏按钮切换收藏状态', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-favorite')));
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await flushTimers(tester);

    final workId = harness.playback.currentWork!.id;
    expect(harness.collection.isFavorite(workId), isTrue);
  });

  testWidgets('播放错误显示提示', (tester) async {
    harness.playback.seedPlayingTrack();
    harness.playback.fail('网络连接失败');
    await pumpPlayer(tester);

    expect(find.textContaining('网络连接失败'), findsWidgets);
  });
}
