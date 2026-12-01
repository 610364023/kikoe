import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/theme/glass.dart';
import 'package:kikoe/core/utils/lyric_key.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/state/playback/playback_controller.dart';
import 'package:kikoe/state/playback/player_controller.dart';
import 'package:kikoe/ui/asr/asr_sheet.dart';
import 'package:kikoe/ui/common/marquee_text.dart';
import 'package:kikoe/ui/common/work_cover.dart';
import 'package:kikoe/ui/navigation/app_routes.dart';
import 'package:kikoe/ui/player/lyric_source_sheet.dart';
import 'package:kikoe/ui/player/player_common.dart';
import 'package:kikoe/ui/player/player_cover_area.dart';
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

/// 用于验证播放页真实路由（[AppRoutes.player]）行为的入口页。
///
/// 与 [_PlayerLauncher] 的 [MaterialPageRoute] 不同，真实播放页路由带自底部
/// 上滑过渡，且必须保持下层界面处于舞台中，才能在下滑时透出原界面。
class _PlayerRouteLauncher extends StatelessWidget {
  const _PlayerRouteLauncher();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          key: const Key('open-player-route'),
          onPressed: () => unawaited(AppRoutes.openPlayer(context)),
          child: const Text('打开播放页（真实路由）'),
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

  Future<void> pumpRouteLauncher(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(harness.app(const _PlayerRouteLauncher()));
    await pumpFrames(tester, count: 4);
  }

  Future<void> openPlayerFromRoute(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('open-player-route')));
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

  /// 长按拖动队列曲目行（移动端默认长按约 500ms 后进入拖动）。
  ///
  /// 松手后悬浮代理需先回位（250ms）才会回调 onReorder，随后 controller
  /// 通知重建；全程手动 pump（跑马灯 / 自动跟随等无限动画下禁用 settle）。
  Future<void> longPressDragQueueItem(
    WidgetTester tester,
    int fromIndex,
    Offset target,
  ) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(Key('player-queue-item-$fromIndex'))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.byKey(const Key('player-queue-drag-proxy')),
      findsOneWidget,
      reason: '长按后应进入拖动状态并出现悬浮代理',
    );
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await pumpFrames(tester, count: 4);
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
    // 封面页顶栏不再显示标题（标题行只属于歌词页）。
    expect(find.byKey(const Key('player-work-title-bar')), findsNothing);
    expect(find.byKey(const Key('player-playlist-title')), findsNothing);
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

  testWidgets('360x640 / 375x667 / 393x852 / 800x1280 封面与歌词模式均无 overflow', (
    tester,
  ) async {
    harness.playback.seedPlayingTrack();
    for (final size in [
      const Size(360, 640),
      const Size(375, 667),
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
    expect(find.text('睡眠模式'), findsWidgets);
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

  testWidgets('「作品详情」按钮关闭播放页，并在主框架内打开详情（保留底栏与迷你播放器）', (tester) async {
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
      final lyricKey = LyricKey.normalize(track.trackTitle);
      await cache.write(track.workId, lyricKey, original, asr: true);
      await cache.writeAsrVariant(track.workId, lyricKey, translated, 'zh');
      await cache.writeAsrMeta(
        track.workId,
        lyricKey,
        AsrLyricMeta(
          sourceCode: 'ja',
          sourceLabel: '日语',
          translations: const [AsrLyricTranslation(code: 'zh', label: '中文')],
        ),
      );
      // 先确认缓存层本身可读。
      expect(await cache.readAsr(track.workId, lyricKey), isNotNull);
      expect(await cache.readAsrTranslated(track.workId, lyricKey), isNotNull);
      expect(await cache.hasAsrTranslation(track.workId, lyricKey), isTrue);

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

  test('PlayerController：主文件名含点号时仍能加载 ASR 歌词（foo.bar.mp3 → foo.bar）', () async {
    final services = harness.services;
    final cache = services.lyricCache;
    final base = TestData.playbackTrack();
    // 播放页标题已去掉扩展名，但主文件名本身含点号。
    final track = PlaybackTrack(
      workId: base.workId,
      workTitle: base.workTitle,
      workNo: base.workNo,
      trackKey: base.trackKey,
      trackTitle: 'foo.bar',
      url: base.url,
      duration: base.duration,
      index: base.index,
      trackCount: base.trackCount,
      groupPath: base.groupPath,
    );
    final document = SubtitleDocument.parse(
      'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\n点号主文件名歌词\n',
    );
    // ASR 侧按原始文件名（含扩展名）归属歌词，必须与播放页的 key 一致。
    final asrKey = LyricKey.normalize('foo.bar.mp3');
    expect(asrKey, 'foo.bar');
    await cache.write(track.workId, asrKey, document, asr: true);
    await cache.writeAsrMeta(
      track.workId,
      asrKey,
      AsrLyricMeta(sourceCode: 'ja', sourceLabel: '日语'),
    );

    final controller = createPlaybackController(
      services,
      mediaResolver: harness.mediaResolver,
    );
    try {
      await controller.playQueue([track]);
      await controller.reloadLyric();
      expect(
        await controller.availableLyricSources(),
        contains(LyricSource.asr),
      );
      expect(controller.lyricSource, LyricSource.asr);
      expect(controller.lyric!.cues.first.text, '点号主文件名歌词');
    } finally {
      controller.dispose();
    }
  });

  test(
    'PlayerController.move：ReorderableListView 索引语义（向下减 1），当前曲目不变',
    () async {
      final controller = createPlaybackController(
        harness.services,
        mediaResolver: harness.mediaResolver,
      );
      try {
        // 控制器构造时会异步恢复上次播放状态，先让这次恢复落定；全新测试
        // 目录下为空，不会覆盖下面构造的队列。
        await Future<void>.delayed(const Duration(milliseconds: 50));
        // 用 addToQueue 构造队列：不触发加载音频 / 记录持久播放列表等
        // 一次性异步，专注于 move 的索引语义。
        final tracks = TestData.playbackQueue();
        for (final track in tracks) {
          await controller.addToQueue(track);
        }
        expect(controller.queue.length, 3);
        expect(controller.current!.trackKey, tracks[0].trackKey);

        // 向下拖动：列表给出「移除前」的插入位 2，真实实现内部减 1 → index 1。
        await controller.move(0, 2);
        expect(controller.queue.map((track) => track.trackKey).toList(), [
          tracks[1].trackKey,
          tracks[0].trackKey,
          tracks[2].trackKey,
        ]);
        expect(controller.current!.trackKey, tracks[0].trackKey);
        expect(controller.currentIndex, 1);

        // 拖到队尾：newIndex == 队列长度 3 → 落点 index 2。
        await controller.move(1, 3);
        expect(controller.queue.map((track) => track.trackKey).toList(), [
          tracks[1].trackKey,
          tracks[2].trackKey,
          tracks[0].trackKey,
        ]);
        expect(controller.current!.trackKey, tracks[0].trackKey);
        expect(controller.currentIndex, 2);

        // 向上拖动：newIndex 即最终位置 0。
        await controller.move(2, 0);
        expect(controller.queue.map((track) => track.trackKey).toList(), [
          tracks[0].trackKey,
          tracks[1].trackKey,
          tracks[2].trackKey,
        ]);
        expect(controller.current!.trackKey, tracks[0].trackKey);
        expect(controller.currentIndex, 0);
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
    // 歌词页顶部标题区：两行标题（作品名 / 文件名），不再有封面。
    expect(find.byKey(const Key('player-work-title-bar')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-track-title')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-heading-cover')), findsNothing);
    expect(find.byType(PlayerCoverThumb), findsNothing);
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

  testWidgets('真实播放页路由下滑过程中下层界面保持渲染（非黑屏）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpRouteLauncher(tester);
    await openPlayerFromRoute(tester);

    expect(find.byType(PlayerPage), findsOneWidget);
    // 播放页路由必须保持下层页面处于舞台中（非 opaque）。若路由 opaque，
    // Overlay 会把下层移出舞台，下滑时播放页下方只能看到黑色。
    expect(
      find.byKey(const Key('open-player-route')),
      findsOneWidget,
      reason: '播放页路由不应遮挡下层页面的渲染',
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('player-cover'))),
    );
    // 位移低于退出阈值（屏高 16%），松手后应回弹。
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();

    expect(find.byType(PlayerPage), findsOneWidget);
    expect(
      find.byKey(const Key('open-player-route')),
      findsOneWidget,
      reason: '下划过程中下层界面应保持可见',
    );

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);

    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byKey(const Key('open-player-route')), findsOneWidget);
  });

  testWidgets('无歌词封面模式：不渲染歌词预览区，标题行正常显示', (tester) async {
    harness.playback.seedPlayingTrack(withLyric: false);
    await pumpPlayer(tester);

    expect(find.byKey(const Key('player-lyrics-preview-area')), findsNothing);
    expect(find.byKey(const Key('player-lyrics-preview')), findsNothing);
    expect(find.byKey(const Key('player-lyrics-empty')), findsNothing);
    expect(find.textContaining('生成 ASR'), findsNothing);
    expect(find.text('暂无歌词'), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
    // 无歌词时标题行（曲目名 / 作品名 / 路径）仍在。
    expect(find.byKey(const Key('player-track-title')), findsOneWidget);
    expect(find.byKey(const Key('player-work-title')), findsOneWidget);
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

  testWidgets('歌词模式默认跟随（不显示每行结束时间）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await enterLyricsMode(tester);

    // 恢复跟随按钮已删除；跟随时不显示行末结束时间。
    expect(find.byKey(const Key('lyrics-follow-button')), findsNothing);
    expect(find.byKey(const ValueKey('lyrics-cue-time-0')), findsNothing);
    expect(find.byKey(const ValueKey('lyrics-line-0')), findsOneWidget);
  });

  testWidgets('睡眠模式面板可打开并选择播完当前', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-sleep')));
    await pumpFrames(tester, count: 6);
    expect(find.text('睡眠模式'), findsWidgets);
    expect(find.text('播完当前曲目'), findsWidgets);

    await tester.tap(find.text('播完当前曲目').last);
    await tester.pump();
    expect(harness.playback.calls.any((c) => c.contains('endOfTrack')), isTrue);
  });

  testWidgets('沉浸式播放列表显示队列曲目并可关闭', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-queue')));
    // 队列页与播放主体之间使用 AnimatedSwitcher（淡入 + 轻微滑入）过渡，
    // 动画结束后旧播放界面移除。
    await tester.pump();
    expect(find.byType(AnimatedSwitcher), findsWidgets);
    expect(find.byKey(const Key('player-queue-list')), findsOneWidget);
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const Key('player-sleep')), findsNothing);
    expect(find.byKey(const Key('player-queue-list')), findsOneWidget);
    expect(find.text('播放列表'), findsWidgets);
    expect(find.textContaining('当前播放队列 · 3 首'), findsOneWidget);
    // 第 19 轮：删除「长按拖动排序」提示文案（长按拖动功能本身保留，
    // 由下方「队列长按拖动」用例覆盖）；标题「当前播放队列 · N 首」保留。
    expect(find.text('长按拖动排序'), findsNothing);
    expect(find.textContaining('长按拖动排序'), findsNothing);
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

  testWidgets('队列长按拖动：向上拖动调整播放顺序，当前播放项与进度不变', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    final originalCurrent = harness.playback.current!;
    final originalPosition = harness.playback.position;
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);

    // 把第 3 首拖到列表最上方：向上拖动时 newIndex 即最终位置 0。
    final dropAt = tester.getCenter(
      find.byKey(const Key('player-queue-item-0')),
    );
    await longPressDragQueueItem(tester, 2, dropAt);

    expect(harness.playback.calls, contains('move:2->0'));
    expect(harness.playback.queue.map((track) => track.trackTitle).toList(), [
      'Track3 第3轨',
      'Track1 第1轨',
      'Track2 第2轨',
    ]);
    // 正在播放的曲目不变，仅当前索引跟随队列位置移动。
    expect(harness.playback.current?.trackKey, originalCurrent.trackKey);
    expect(harness.playback.currentIndex, 1);
    expect(harness.playback.position, originalPosition);
    expect(find.byKey(const Key('player-queue-list')), findsOneWidget);
  });

  testWidgets('队列长按拖动：拖到队尾时 newIndex = 队列长度，真实 move 减 1', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    final originalCurrent = harness.playback.current!;
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);

    // 把第 1 首拖到列表靠下位置：ReorderableListView 松手给出的 newIndex
    // 等于队列长度（3），由 PlaybackController.move 内部减 1 落到末尾。
    final dropAt = tester.getCenter(find.byKey(const Key('player-queue-list')));
    await longPressDragQueueItem(tester, 0, dropAt);

    expect(harness.playback.calls, contains('move:0->3'));
    expect(harness.playback.queue.map((track) => track.trackTitle).toList(), [
      'Track2 第2轨',
      'Track3 第3轨',
      'Track1 第1轨',
    ]);
    expect(harness.playback.current?.trackKey, originalCurrent.trackKey);
    expect(harness.playback.currentIndex, 2);

    // 拖动后曲目行点击播放等原有行为不受影响。
    harness.playback.calls.clear();
    await tester.tap(find.byKey(const Key('player-queue-item-0')));
    await tester.pump();
    expect(harness.playback.calls, contains('playAt:0'));
  });

  testWidgets('队列页不再有「清空」入口；clearQueue API 保留且空态布局不变', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);

    // 列表标题右侧按钮 / 菜单项 / 确认弹窗均已移除。
    expect(find.byKey(const Key('player-queue-clear')), findsNothing);
    expect(find.byKey(const Key('player-queue-clear-confirm')), findsNothing);
    expect(find.text('清空'), findsNothing);
    expect(find.text('清空播放队列'), findsNothing);

    // controller.clearQueue 仍保留（供其它逻辑使用）：清空后队列页空态照常，
    // 且空态下依然没有清空入口。
    await harness.playback.clearQueue();
    await pumpFrames(tester, count: 4);
    expect(harness.playback.queue, isEmpty);
    expect(find.textContaining('队列是空的'), findsOneWidget);
    expect(find.byKey(const Key('player-queue-clear')), findsNothing);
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

  testWidgets('播放列表名显示在歌词页顶部第一行标题（封面页顶栏不再显示标题）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // 封面页顶栏已去掉标题；标题只属于歌词页。
    expect(find.byKey(const Key('player-work-title-bar')), findsNothing);
    expect(find.byKey(const Key('player-playlist-title')), findsNothing);

    await enterLyricsMode(tester);
    expect(find.byKey(const Key('player-work-title-bar')), findsOneWidget);
    expect(find.byKey(const Key('player-playlist-title')), findsNothing);

    harness.playbackSource.setPlaylistName('我的播放列表');
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const Key('player-playlist-title')), findsOneWidget);
    expect(find.text('我的播放列表'), findsWidgets);
    expect(find.byKey(const Key('player-work-title-bar')), findsNothing);
    // 列表名同样不再跑马灯：普通可换行 Text。
    final playlistText = tester.widget<Text>(
      find.byKey(const Key('player-playlist-title')),
    );
    expect(playlistText.softWrap, isTrue);
    expect(playlistText.maxLines, isNull);
    expect(
      find.descendant(
        of: find.byKey(const Key('player-playlist-title')),
        matching: find.byType(MarqueeText),
      ),
      findsNothing,
    );

    // 长列表名完整换行（不截断、不横向滚动），标题区高度自适应。
    const longPlaylistName = '一个非常非常长的播放列表名称用来验证歌词页第一行可以完整换行显示';
    harness.playbackSource.setPlaylistName(longPlaylistName);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(
      tester.getRect(find.byKey(const Key('player-playlist-title'))).height,
      greaterThan(20),
    );
    expect(tester.takeException(), isNull);

    harness.playbackSource.clear();
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.byKey(const Key('player-work-title-bar')), findsOneWidget);
  });
  testWidgets('收藏按钮：点击自动标记进度「在听」', (tester) async {
    harness.playback.seedPlayingTrack();
    await tester.runAsync(() => harness.auth.login('u', 'p'));
    await tester.pump();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-favorite')));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await flushTimers(tester);

    final work = harness.playback.currentWork!;
    expect(harness.api.putReviewCalls, isNotEmpty);
    expect(harness.api.putReviewCalls.last.progress, 'listening');
    expect(harness.userReviews.snapshotForWork(work).progress, 'listening');
  });

  testWidgets('播放错误显示提示', (tester) async {
    harness.playback.seedPlayingTrack();
    harness.playback.fail('网络连接失败');
    await pumpPlayer(tester);

    expect(find.textContaining('网络连接失败'), findsWidgets);
  });

  testWidgets('封面宽度有/无歌词一致（取较大的无歌词宽度），标题行间距符合预期', (tester) async {
    for (final size in [
      const Size(390, 844),
      const Size(360, 640),
      const Size(375, 667),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      harness.playback.seedPlayingTrack();
      await tester.pumpWidget(
        harness.app(PlayerPage(key: ValueKey<String>('lyric-${size.width}'))),
      );
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 40);
      await pumpFrames(tester, count: 4);
      await drainImageCacheTimers(tester);
      final withLyric = tester.getSize(
        find.byKey(const Key('player-cover-box')),
      );
      final lyricCoverBottom = tester
          .getRect(find.byKey(const Key('player-cover-box')))
          .bottom;
      final lyricTitleTop = tester
          .getRect(find.byKey(const Key('player-track-title')))
          .top;
      // 有歌词：封面与标题行之间应有固定间距（非紧贴）。
      expect(
        lyricTitleTop - lyricCoverBottom,
        inInclusiveRange(6, 18),
        reason: '$size 有歌词时封面与标题行之间应有 padding',
      );

      harness.playback.seedPlayingTrack(withLyric: false);
      await tester.pumpWidget(
        harness.app(PlayerPage(key: ValueKey<String>('no-${size.width}'))),
      );
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 40);
      await pumpFrames(tester, count: 4);
      await drainImageCacheTimers(tester);
      final withoutLyric = tester.getSize(
        find.byKey(const Key('player-cover-box')),
      );

      expect(
        withLyric.width,
        closeTo(withoutLyric.width, 0.5),
        reason: '$size 有/无歌词封面宽度应一致',
      );
      expect(withLyric.height, closeTo(withoutLyric.height, 0.5));
      // 取「无歌词时较大的宽度」：左右各 18 的页面 padding 之后占满。
      expect(withoutLyric.width, closeTo(size.width - 36, 0.5));

      // 无歌词：标题行上下留出接近的 padding。
      final coverBottom = tester
          .getRect(find.byKey(const Key('player-cover-box')))
          .bottom;
      final titleTop = tester
          .getRect(find.byKey(const Key('player-track-title')))
          .top;
      final pathBottom = tester
          .getRect(find.byKey(const Key('player-path')))
          .bottom;
      final controlsTop = tester
          .getRect(find.byKey(const Key('player-bottom-controls')))
          .top;
      final gapAbove = titleTop - coverBottom;
      final gapBelow = controlsTop - pathBottom;
      expect(
        (gapBelow - gapAbove).abs(),
        lessThan(6),
        reason: '$size 无歌词时标题行上下 padding 应接近（$gapAbove vs $gapBelow）',
      );
      expect(tester.takeException(), isNull, reason: '$size 布局异常');
    }
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('方形封面（1:1）有/无歌词封面宽度仍一致', (tester) async {
    final coverUrl = TestData.playbackTrack().coverUrl!;
    WorkCover.debugSetAspectRatio(coverUrl, 1.0);
    addTearDown(WorkCover.debugClearAspectCache);
    for (final size in [
      const Size(390, 844),
      const Size(360, 640),
      const Size(375, 667),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      harness.playback.seedPlayingTrack();
      await tester.pumpWidget(
        harness.app(
          PlayerPage(key: ValueKey<String>('sq-lyric-${size.width}')),
        ),
      );
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 40);
      await pumpFrames(tester, count: 4);
      await drainImageCacheTimers(tester);
      final withLyric = tester.getSize(
        find.byKey(const Key('player-cover-box')),
      );
      expect(withLyric.aspectRatio, closeTo(1.0, 0.01));

      harness.playback.seedPlayingTrack(withLyric: false);
      await tester.pumpWidget(
        harness.app(PlayerPage(key: ValueKey<String>('sq-no-${size.width}'))),
      );
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 40);
      await pumpFrames(tester, count: 4);
      await drainImageCacheTimers(tester);
      final withoutLyric = tester.getSize(
        find.byKey(const Key('player-cover-box')),
      );

      expect(
        withLyric.width,
        closeTo(withoutLyric.width, 0.5),
        reason: '$size 方形封面有/无歌词宽度应一致',
      );
      expect(withoutLyric.width, closeTo(size.width - 36, 0.5));
      expect(tester.takeException(), isNull, reason: '$size 布局异常');
    }
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('封面页顶栏无标题；歌词页顶部两行标题（作品名在文件名上方）随歌词层移动', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // 封面页顶栏只有返回/更多，不再显示标题；封面页也不受影响。
    expect(find.byKey(const Key('player-back')), findsOneWidget);
    expect(find.byKey(const Key('player-more')), findsOneWidget);
    expect(find.byKey(const Key('player-work-title-bar')), findsNothing);
    expect(find.byKey(const Key('lyrics-track-title')), findsNothing);
    expect(find.byType(PlayerCoverThumb), findsNothing);
    expect(find.byKey(const Key('lyrics-heading-cover')), findsNothing);

    await enterLyricsMode(tester);
    // 歌词页标题区不再有封面缩略图。
    expect(find.byType(PlayerCoverThumb), findsNothing);
    expect(find.byKey(const Key('lyrics-heading-cover')), findsNothing);
    final workFinder = find.byKey(const Key('player-work-title-bar'));
    final fileFinder = find.byKey(const Key('lyrics-track-title'));
    expect(workFinder, findsOneWidget);
    expect(fileFinder, findsOneWidget);
    // 作品名行不再跑马灯（可换行普通文本）。
    expect(
      find.descendant(of: workFinder, matching: find.byType(MarqueeText)),
      findsNothing,
    );
    // 作品名在文件名上方。
    final workRect = tester.getRect(workFinder);
    final fileRect = tester.getRect(fileFinder);
    expect(workRect.top, lessThan(fileRect.top));

    // 右滑返回封面：标题行属于歌词层，跟手一起移动。
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('lyrics-fullscreen'))),
    );
    await tester.pump();
    // 首个 move 只触发 drag start，后续 move 才产生跟手位移。
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    final movedRect = tester.getRect(fileFinder);
    expect(movedRect.left, greaterThan(fileRect.left + 60));
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('歌词页文件名：字号加大、完整换行不跑马灯；长名多行时歌词区下移且不溢出', (tester) async {
    // 长文件名（测试字体每个字符宽度 = 字号，43 字在手机宽度下必然换行）。
    const longName = '【简体中文版】雨夜咖啡馆～温柔的耳语与低语～第三轨完整版特别收录.mp3（追加特别篇）';
    harness.playback.seedPlayingTrack(
      track: TestData.playbackTrack(title: longName),
    );
    await pumpPlayer(tester);
    await enterLyricsMode(tester);

    final fileFinder = find.byKey(const Key('lyrics-track-title'));
    expect(fileFinder, findsOneWidget);
    // 第一行作品名第 20 轮起不再跑马灯：可换行普通文本（不截断、不横向滚动）。
    final workFinder = find.byKey(const Key('player-work-title-bar'));
    expect(
      find.descendant(of: workFinder, matching: find.byType(MarqueeText)),
      findsNothing,
    );
    final workText = tester.widget<Text>(
      find.descendant(of: workFinder, matching: find.byType(Text)).first,
    );
    expect(workText.softWrap, isTrue);
    expect(workText.maxLines, isNull);
    expect(workText.overflow, isNot(TextOverflow.ellipsis));
    // 作品名行仍在文件名上方（标题区不含封面）。
    expect(
      tester.getRect(workFinder).top,
      lessThan(tester.getRect(fileFinder).top),
    );
    expect(find.byType(PlayerCoverThumb), findsNothing);

    // 第二行文件名不再走跑马灯（无横向滚动动画），改为可换行文本。
    expect(
      find.descendant(of: fileFinder, matching: find.byType(MarqueeText)),
      findsNothing,
    );
    final fileText = tester.widget<Text>(
      find.descendant(of: fileFinder, matching: find.byType(Text)).first,
    );
    expect(fileText.data, longName);
    expect(fileText.softWrap, isTrue);
    expect(fileText.maxLines, isNull);
    expect(fileText.overflow, isNot(TextOverflow.ellipsis));
    // 字号大于原 titleSmall 的 14sp（本轮 16 / 17sp），且保持 w600。
    expect(fileText.style?.fontSize, greaterThanOrEqualTo(16));
    expect(fileText.style?.fontWeight, FontWeight.w600);

    final longRect = tester.getRect(fileFinder);
    final longLyricsRect = tester.getRect(
      find.byKey(const Key('lyrics-fullscreen')),
    );
    // 长文件名完整换行为多行：标题高度明显超过单行。
    expect(longRect.height, greaterThan(30));
    // 歌词区整体位于标题下方，不重叠、不遮挡。
    expect(longLyricsRect.top, greaterThanOrEqualTo(longRect.bottom));

    // 换回短文件名：标题区高度自适应收窄，歌词区相应上移。
    harness.playback.seedPlayingTrack(track: TestData.playbackTrack());
    await pumpFrames(tester, count: 6);
    final shortRect = tester.getRect(fileFinder);
    final shortLyricsRect = tester.getRect(
      find.byKey(const Key('lyrics-fullscreen')),
    );
    expect(shortRect.height, lessThan(longRect.height));
    expect(shortLyricsRect.top, lessThan(longLyricsRect.top));
    expect(tester.takeException(), isNull);

    // 小屏（360x640）+ 长文件名：多行标题不溢出，歌词区仍完整位于其下方。
    harness.playback.seedPlayingTrack(
      track: TestData.playbackTrack(title: longName),
    );
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(
      harness.app(
        const PlayerPage(key: ValueKey<String>('lyrics-heading-small')),
      ),
    );
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
    await enterLyricsMode(tester);
    expect(tester.takeException(), isNull);
    final smallRect = tester.getRect(fileFinder);
    final smallLyricsRect = tester.getRect(
      find.byKey(const Key('lyrics-fullscreen')),
    );
    expect(smallRect.height, greaterThan(30));
    expect(smallLyricsRect.top, greaterThanOrEqualTo(smallRect.bottom));
  });

  testWidgets('歌词页标题区：可换行作品名（无跑马灯、无封面、长名不溢出）', (tester) async {
    // 长作品名（清洗掉【】后仍足够长，在手机宽度下必然换行）。
    const longWorkTitle = '【简体中文版】雨夜咖啡馆～温柔的耳语与低语～第三轨完整版特别收录追加特别篇（含夜间限定特典）';
    harness.playback.seedPlayingTrack();
    harness.playback.seed(currentWork: TestData.work(0, title: longWorkTitle));
    await pumpPlayer(tester);
    // 封面页不渲染歌词页标题区（封面页逻辑不受影响）。
    expect(find.byType(PlayerCoverThumb), findsNothing);
    expect(find.byKey(const Key('lyrics-heading-cover')), findsNothing);

    await enterLyricsMode(tester);
    // 歌词页标题区不再有封面缩略图。
    expect(find.byType(PlayerCoverThumb), findsNothing);
    expect(find.byKey(const Key('lyrics-heading-cover')), findsNothing);

    final workFinder = find.byKey(const Key('player-work-title-bar'));
    final fileFinder = find.byKey(const Key('lyrics-track-title'));
    expect(workFinder, findsOneWidget);
    expect(fileFinder, findsOneWidget);
    // 作品名行：不再跑马灯，普通可换行文本（softWrap、不限行、不截断）。
    expect(find.byType(MarqueeText), findsNothing);
    final workText = tester.widget<Text>(
      find.descendant(of: workFinder, matching: find.byType(Text)).first,
    );
    expect(workText.data, contains('雨夜咖啡馆'));
    expect(workText.data, isNot(contains('【')));
    expect(workText.softWrap, isTrue);
    expect(workText.maxLines, isNull);
    expect(workText.overflow, isNot(TextOverflow.ellipsis));
    // 长作品名完整换行为多行（labelSmall 11sp * 1.3 ≈ 14.3 单行）。
    final workRect = tester.getRect(workFinder);
    expect(workRect.height, greaterThan(20));
    // 作品名在文件名上方；歌词区完整位于标题区下方。
    final fileRect = tester.getRect(fileFinder);
    expect(workRect.top, lessThan(fileRect.top));
    expect(
      tester.getRect(find.byKey(const Key('lyrics-fullscreen'))).top,
      greaterThanOrEqualTo(fileRect.bottom),
    );
    expect(tester.takeException(), isNull);

    // 小屏（360x640，compact）：长作品名多行仍不溢出、歌词区不被遮挡。
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(
      harness.app(
        const PlayerPage(key: ValueKey<String>('long-work-title-small')),
      ),
    );
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
    await enterLyricsMode(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(PlayerCoverThumb), findsNothing);
    final smallWorkRect = tester.getRect(workFinder);
    expect(smallWorkRect.height, greaterThan(20));
    expect(
      tester.getRect(find.byKey(const Key('lyrics-fullscreen'))).top,
      greaterThanOrEqualTo(tester.getRect(fileFinder).bottom),
    );
    expect(find.byType(MarqueeText), findsNothing);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('更多菜单：无全屏遮罩，菜单自身毛玻璃（降级回落不透明），小图标左对齐文字居中', (tester) async {
    AppEffects.glassEnabled = true;
    addTearDown(() => AppEffects.glassEnabled = true);

    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-more')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    final menu = find.byKey(const Key('player-more-menu'));
    expect(menu, findsOneWidget);

    // 无半透明全屏遮罩：仅菜单自身包含 BackdropFilter，无全屏 BackdropFilter。
    expect(
      find.descendant(of: menu, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: menu, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    final barriers = tester
        .widgetList<ModalBarrier>(find.byType(ModalBarrier))
        .where((b) => b.color != null && b.color!.a > 0)
        .toList();
    expect(barriers, isEmpty);

    // 前置小图标左对齐、文字在图标右侧区域内居中对齐且无多余右侧大空白。
    final menuRect = tester.getRect(menu);
    final sleepIconRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('player-more-sleep')),
        matching: find.byType(Icon),
      ),
    );
    final volumeIconRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('player-more-volume')),
        matching: find.byType(Icon),
      ),
    );
    expect(sleepIconRect.left, closeTo(volumeIconRect.left, 0.5));

    final sleepTextRect = tester.getRect(find.text('睡眠模式'));
    final volumeTextRect = tester.getRect(find.text('音量'));
    final qualityTextRect = tester.getRect(find.text('音质与缓存'));
    expect(sleepTextRect.center.dx, closeTo(qualityTextRect.center.dx, 1.0));
    expect(volumeTextRect.center.dx, closeTo(qualityTextRect.center.dx, 1.0));
    expect(menuRect.right - qualityTextRect.right, lessThanOrEqualTo(18.0));

    // 降级关闭毛玻璃：菜单移除 BackdropFilter，背景回落不透明。
    AppEffects.glassEnabled = false;
    await tester.pump();
    expect(
      find.descendant(of: menu, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    final decorated = tester.widget<DecoratedBox>(
      find.descendant(of: menu, matching: find.byType(DecoratedBox)).first,
    );
    final boxColor = (decorated.decoration as BoxDecoration).color!;
    expect(boxColor.a, equals(1.0));

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('队列全部来自同一作品时不重复显示作品名；混合作品时保留', (tester) async {
    // 默认队列 3 首均来自 workId=1707990。
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);

    final queueList = find.byKey(const Key('player-queue-list'));
    for (var i = 0; i < 3; i++) {
      expect(
        find.byKey(Key('player-queue-work-title-$i')),
        findsNothing,
        reason: '同作品队列不应逐行重复作品名',
      );
      final tile = tester.widget<ListTile>(
        find.byKey(Key('player-queue-item-$i')),
      );
      expect(tile.subtitle, isNull);
    }
    await tester.tap(find.byKey(const Key('player-queue-close')));
    await pumpFrames(tester, count: 6);

    // 混合作品：保留每条作品名。
    final otherWorkTrack = PlaybackTrack(
      workId: 1800000,
      workTitle: '另一部作品',
      workNo: 'RJ01800000',
      trackKey: '1800000/2001',
      trackTitle: '另一作品的曲目',
      url: 'https://example.com/other.mp3',
      duration: const Duration(minutes: 3),
      index: 0,
      trackCount: 1,
    );
    harness.playback.seed(
      queue: [TestData.playbackTrack(), otherWorkTrack],
      currentIndex: 0,
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);
    expect(
      find.descendant(
        of: queueList,
        matching: find.byKey(const Key('player-queue-work-title-0')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: queueList,
        matching: find.byKey(const Key('player-queue-work-title-1')),
      ),
      findsOneWidget,
    );
    expect(find.text('另一部作品'), findsWidgets);
  });

  testWidgets('歌词自由滚动后 4 秒无操作自动恢复跟随（恢复按钮已删除）', (tester) async {
    harness.playback.seedPlayingTrack(lyric: TestData.longLyric());
    await pumpPlayer(tester);
    await enterLyricsMode(tester);

    expect(find.byKey(const Key('lyrics-follow-button')), findsNothing);
    // 跟随时不显示每行末尾的结束时间（非跟随状态才会出现，作为跟随状态探针）。
    final cueTimes = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'lyrics-cue-time-',
          ),
    );
    expect(cueTimes, findsNothing);

    // 自由滚动 → 停止跟随（行末时间出现）。
    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, -600),
      1200,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const Key('lyrics-follow-button')), findsNothing);
    expect(cueTimes, findsWidgets);

    // 3.5 秒未到 4 秒：仍不跟随。
    await tester.pump(const Duration(milliseconds: 3500));
    expect(cueTimes, findsWidgets);

    // 超过 4 秒无操作：自动恢复跟随。
    await tester.pump(const Duration(milliseconds: 900));
    await pumpFrames(tester, count: 10);
    expect(cueTimes, findsNothing);
    // 等待恢复跟随的滚动动画结束。
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('歌词滚动后继续操作会重置 4 秒自动恢复计时', (tester) async {
    harness.playback.seedPlayingTrack(lyric: TestData.longLyric());
    await pumpPlayer(tester);
    await enterLyricsMode(tester);

    final cueTimes = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'lyrics-cue-time-',
          ),
    );
    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, -600),
      1200,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 6);
    expect(cueTimes, findsWidgets);

    // 3 秒后再次拖动歌词：计时重置。
    await tester.pump(const Duration(seconds: 3));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('lyrics-fullscreen'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    // 距上一次操作 3.5 秒：仍不跟随。
    await tester.pump(const Duration(milliseconds: 3500));
    expect(cueTimes, findsWidgets);
    // 超过 4 秒：恢复跟随。
    await tester.pump(const Duration(milliseconds: 900));
    await pumpFrames(tester, count: 10);
    expect(cueTimes, findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('下滑手势只更新位移通知器，不重建整页与 PlayerBackground', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await drainImageCacheTimers(tester);

    final bgBefore = tester.widget<PlayerBackground>(
      find.byType(PlayerBackground),
    );
    expect(
      find.ancestor(
        of: find.byType(PlayerBackground),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );

    final slideBefore = tester.widget<AnimatedSlide>(
      find.byType(AnimatedSlide),
    );
    expect(slideBefore.offset, Offset.zero);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('player-cover'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump();

    final slideDuring = tester.widget<AnimatedSlide>(
      find.byType(AnimatedSlide),
    );
    expect(slideDuring.offset.dy, greaterThan(0));
    final bgDuring = tester.widget<PlayerBackground>(
      find.byType(PlayerBackground),
    );
    expect(identical(bgBefore, bgDuring), isTrue);

    await gesture.up();
    await pumpFrames(tester, count: 6);
    await drainImageCacheTimers(tester);
  });

  testWidgets('1.8x 字体缩放下播放页进度时间行不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    harness.playback.seedPlayingTrack();
    await tester.pumpWidget(
      harness.app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: const PlayerPage(),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('player-seek')), findsOneWidget);
  });

  testWidgets('合并声道：右上角三点菜单开启后才出现在次级行，点击直接关闭且无徽标与SnackBar', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    final secondaryButton = find.byKey(const Key('player-mono-channel'));
    expect(harness.playback.monoChannelEnabled, isFalse);
    expect(secondaryButton, findsNothing);

    await tester.tap(find.byKey(const Key('player-more')));
    await pumpFrames(tester, count: 6);
    final menuItem = find.byKey(const Key('player-more-mono'));
    expect(menuItem, findsOneWidget);
    expect(find.text('合并声道'), findsOneWidget);

    await tester.tap(menuItem);
    await pumpFrames(tester, count: 6);
    expect(harness.playback.monoChannelEnabled, isTrue);
    expect(harness.playback.calls, contains('setMonoChannelEnabled:true'));
    expect(secondaryButton, findsOneWidget);
    expect(find.text('单'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(secondaryButton);
    await pumpFrames(tester, count: 4);
    expect(harness.playback.monoChannelEnabled, isFalse);
    expect(harness.playback.calls, contains('setMonoChannelEnabled:false'));
    expect(secondaryButton, findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('窄屏（320px）下包含合并声道按钮的次级控件行不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    harness.playback.seedPlayingTrack();
    await harness.playback.setMonoChannelEnabled(true);
    await pumpPlayer(tester);

    expect(find.byKey(const Key('player-mono-channel')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 400));
  });
}
