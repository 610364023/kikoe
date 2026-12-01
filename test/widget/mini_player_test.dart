import 'package:flutter/material.dart'
    show
        AnimatedBuilder,
        Builder,
        IntrinsicHeight,
        Key,
        LinearProgressIndicator,
        MediaQuery,
        RepaintBoundary,
        Scaffold,
        ShaderMask,
        Size,
        Text,
        TextScaler;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/common/marquee_text.dart';
import 'package:kikoe/ui/player/mini_player.dart';
import 'package:kikoe/ui/player/player_page.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  // 在 setUp（真实异步环境）里构建依赖，避免在 testWidgets 的 FakeAsync
  // 区域里做文件系统初始化。
  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpMini(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(harness.app(const Scaffold(body: MiniPlayer())));
    await pumpFrames(tester, count: 4);
  }

  testWidgets('MiniPlayer 无播放内容时不占空间', (tester) async {
    await pumpMini(tester);

    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.byKey(const Key('mini-player')), findsNothing);
    expect(find.text(TestData.playbackTrack().trackTitle), findsNothing);
  });

  testWidgets('MiniPlayer 显示曲目/歌词，播放键与播放列表键可用', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpMini(tester);

    expect(find.byKey(const Key('mini-player')), findsOneWidget);
    expect(find.text('Track1 第1轨'), findsOneWidget);
    expect(find.byKey(const Key('mini-track-title')), findsOneWidget);
    // 第六轮：灰字行改为作品标题（可横向滚动），不再显示歌词。
    expect(find.byKey(const Key('mini-work-title')), findsOneWidget);
    expect(find.textContaining('雨夜咖啡馆'), findsOneWidget);
    expect(find.byKey(const Key('mini-play-pause')), findsOneWidget);
    expect(find.byKey(const Key('mini-queue')), findsOneWidget);
    // 本轮不再有「下一首」按钮。
    expect(find.byTooltip('下一首'), findsNothing);

    await tester.tap(find.byKey(const Key('mini-play-pause')));
    await tester.pump();
    expect(harness.playback.calls, contains('togglePlay'));
  });

  testWidgets('MiniPlayer 第一行曲目名强制单行滚动（长标题不换行、不撑高）', (tester) async {
    final longTitle = '这是一个非常长的曲目标题用来验证迷你播放器第一行强制单行滚动显示' * 2;
    harness.playback.seedPlayingTrack(
      track: TestData.playbackTrack(title: longTitle),
    );
    await pumpMini(tester);

    final titleFinder = find.byKey(const Key('mini-track-title'));
    expect(titleFinder, findsOneWidget);
    // 单行：softWrap=false / maxLines=1，长标题不会把播放器撑高。
    final titleText = tester.widget<Text>(
      find.descendant(of: titleFinder, matching: find.byType(Text)).first,
    );
    expect(titleText.maxLines, 1);
    expect(titleText.softWrap, isFalse);
    // 长标题超宽 → 启用横向滚动动画 + 左右边缘淡出淡入。
    expect(
      find.descendant(of: titleFinder, matching: find.byType(AnimatedBuilder)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: titleFinder, matching: find.byType(ShaderMask)),
      findsOneWidget,
    );
    // 播放器高度保持固定（封面 62 + 进度条 2），不再随长标题自适应变高。
    final size = tester.getSize(find.byKey(const Key('mini-player')));
    expect(size.height, closeTo(64, 0.5));
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });

  testWidgets('MiniPlayer 播放来源列表名优先，长标题单行滚动且高度固定', (tester) async {
    harness.playbackSource.setPlaylistName('我的播放列表');
    harness.playback.seedPlayingTrack(
      track: TestData.playbackTrack(title: '这是一个非常长的曲目标题，用来验证迷你播放器不会截断'),
    );
    await pumpMini(tester);

    expect(find.byKey(const Key('mini-work-title')), findsOneWidget);
    expect(find.text('我的播放列表'), findsOneWidget);
    final size = tester.getSize(find.byKey(const Key('mini-player')));
    expect(size.height, closeTo(64, 0.5));
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });
  testWidgets('MiniPlayer 左右滑动切换上一首 / 下一首', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpMini(tester);

    await tester.fling(
      find.byKey(const Key('mini-player')),
      const Offset(-220, 0),
      900,
    );
    await tester.pump();
    expect(harness.playback.calls, contains('next'));

    harness.playback.calls.clear();
    await tester.fling(
      find.byKey(const Key('mini-player')),
      const Offset(220, 0),
      900,
    );
    await tester.pump();
    expect(harness.playback.calls, contains('previous'));
  });

  testWidgets('MiniPlayer 播放列表键打开播放队列', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpMini(tester);

    await tester.tap(find.byKey(const Key('mini-queue')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await drainImageCacheTimers(tester);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byKey(const Key('player-queue-list')), findsOneWidget);
    expect(find.textContaining('当前播放队列 · 3 首'), findsOneWidget);
  });

  testWidgets('点击 MiniPlayer 打开全屏播放页', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpMini(tester);

    await tester.tap(find.byKey(const Key('mini-player')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    await drainImageCacheTimers(tester);

    expect(find.byType(PlayerPage), findsOneWidget);
  });

  testWidgets('MiniPlayer 无歌词时回退显示作品名', (tester) async {
    harness.playback.seedPlayingTrack(withLyric: false);
    await pumpMini(tester);

    expect(find.textContaining('雨夜咖啡馆'), findsOneWidget);
  });

  testWidgets('MiniPlayer 固定高度无 IntrinsicHeight、独立进度监听且 1.8x 不溢出', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    harness.playback.seedPlayingTrack();
    harness.playback.seed(duration: const Duration(seconds: 100));
    await tester.pumpWidget(
      harness.app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: const Scaffold(body: MiniPlayer()),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 4);

    expect(tester.takeException(), isNull);
    final miniFinder = find.byType(MiniPlayer);
    expect(
      find.descendant(of: miniFinder, matching: find.byType(IntrinsicHeight)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(MarqueeText),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );
    expect(tester.getSize(miniFinder).height, inInclusiveRange(62.0, 66.0));

    await harness.playback.seek(const Duration(seconds: 50));
    await tester.pump();

    final progress = tester.widget<LinearProgressIndicator>(
      find.descendant(
        of: miniFinder,
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(progress.value, closeTo(0.5, 0.01));
    expect(tester.takeException(), isNull);
  });
}
