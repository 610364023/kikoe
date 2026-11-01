import 'package:flutter/material.dart' show Key, ListView, Scrollable, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/player/player_page.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';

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

  Future<void> enterLyricsMode(WidgetTester tester) async {
    final preview = find.byKey(const Key('player-lyrics-preview'));
    final empty = find.byKey(const Key('player-lyrics-empty'));
    if (preview.evaluate().isNotEmpty) {
      await tester.tap(preview);
    } else {
      await tester.tap(empty);
    }
    await pumpFrames(tester, count: 8);
  }

  testWidgets('无播放内容时显示空状态', (tester) async {
    await pumpPlayer(tester);

    expect(find.text('正在播放'), findsWidgets);
    expect(find.text('暂无播放内容'), findsOneWidget);
    expect(find.text('去作品详情页选择曲目开始播放'), findsOneWidget);
  });

  testWidgets('封面模式：单屏固定布局与歌词预览', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // 顶栏与曲目信息。
    expect(find.textContaining('雨夜咖啡馆'), findsWidgets);
    expect(find.text('Track1 第1轨'), findsWidgets);
    expect(find.textContaining('CV：'), findsWidgets);
    // 封面模式关键区域 Key。
    for (final key in [
      'player-back',
      'player-share',
      'player-more',
      'player-cover',
      'player-lyrics-preview',
      'player-sleep',
      'player-ab-loop',
      'player-favorite',
      'player-seek',
      'player-queue',
      'player-previous',
      'player-next',
      'player-repeat',
      'player-play-pause',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: '缺少 Key: $key');
    }
    // 歌词预览区显示当前行附近歌词。
    expect(find.textContaining('夜里下起了小雨'), findsWidgets);
    // 任务要求：播放页禁止滚动；歌词模式才有 ListView。
    expect(find.byType(Scrollable), findsNothing);
    expect(find.byType(ListView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360x640 / 393x852 / 800x1280 封面与歌词模式均无 overflow', (tester) async {
    harness.playback.seedPlayingTrack();
    for (final size in [
      const Size(360, 640),
      const Size(393, 852),
      const Size(800, 1280),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(harness.app(const PlayerPage()));
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 40);
      await pumpFrames(tester, count: 4);
      await drainImageCacheTimers(tester);
      expect(tester.takeException(), isNull, reason: '封面模式 $size 异常');
      expect(find.byKey(const Key('player-cover')), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);

      // 进入歌词模式，同样不能 overflow。
      await enterLyricsMode(tester);
      expect(tester.takeException(), isNull, reason: '歌词模式 $size 异常');
      expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
      expect(find.byType(ListView), findsOneWidget);
      expect(find.byKey(const Key('player-cover')), findsNothing);
      await tester.tap(find.byKey(const Key('lyrics-close')));
      await pumpFrames(tester, count: 6);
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

  testWidgets('进度条可拖动 seek，±10s 按钮可用', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.drag(
      find.byKey(const Key('player-seek')),
      const Offset(80, 0),
    );
    await tester.pump();
    expect(
      harness.playback.calls.any((c) => c.startsWith('seek:')),
      isTrue,
    );

    harness.playback.calls.clear();
    await tester.tap(find.byTooltip('后退 10 秒'));
    await tester.pump();
    expect(
      harness.playback.calls.any((c) => c.startsWith('seek:')),
      isTrue,
    );
    harness.playback.calls.clear();
    await tester.tap(find.byTooltip('前进 10 秒'));
    await tester.pump();
    expect(
      harness.playback.calls.any((c) => c.startsWith('seek:')),
      isTrue,
    );
  });

  testWidgets('「更多」菜单包含随机播放 / 定时 / A-B / 倍速 / 音量', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-more')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('随机播放'), findsWidgets);
    expect(find.text('定时关闭'), findsWidgets);
    expect(find.text('A-B 循环'), findsWidgets);
    expect(find.text('播放速度'), findsWidgets);
    expect(find.text('音量'), findsWidgets);

    await tester.tap(find.text('随机播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(harness.playback.calls, contains('toggleShuffle'));
  });

  testWidgets('歌词预览点击进入歌词模式，点击歌词区退出', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    await enterLyricsMode(tester);

    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-source')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-close')), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);
    expect(find.textContaining('夜里下起了小雨'), findsWidgets);
    // 歌词模式不再有封面 / 分享。
    expect(find.byKey(const Key('player-cover')), findsNothing);
    expect(find.byKey(const Key('player-share')), findsNothing);
    // 底部播放控件仍可用。
    expect(find.byKey(const Key('player-play-pause')), findsOneWidget);
    expect(find.byKey(const Key('player-seek')), findsOneWidget);

    // 点击歌词区任意位置退出歌词模式。
    await tester.tap(find.byKey(const Key('lyrics-fullscreen')));
    await pumpFrames(tester, count: 8);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
  });

  testWidgets('歌词模式顶部收起按钮 / 系统返回键先退歌词模式', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await enterLyricsMode(tester);
    await tester.tap(find.byKey(const Key('lyrics-close')));
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);

    // 系统返回键：歌词模式下只收起歌词，不退出播放页。
    await enterLyricsMode(tester);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester, count: 6);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
  });

  testWidgets('无歌词时显示紧凑提示，进入歌词模式显示 ASR 引导', (tester) async {
    harness.playback.seedPlayingTrack(withLyric: false);
    await pumpPlayer(tester);

    expect(find.byKey(const Key('player-lyrics-empty')), findsOneWidget);
    expect(find.byKey(const Key('player-lyrics-preview')), findsNothing);

    await enterLyricsMode(tester);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.text('本曲暂无歌词'), findsOneWidget);
    expect(find.byKey(const Key('lyrics-empty-asr')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-generate-asr')), findsOneWidget);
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
    expect(
      harness.playback.calls.any((c) => c.contains('endOfTrack')),
      isTrue,
    );
  });

  testWidgets('播放队列面板显示队列曲目', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-queue')));
    await pumpFrames(tester, count: 6);
    expect(find.text('播放队列'), findsWidgets);
    expect(find.text('Track2 第2轨'), findsWidgets);
    expect(find.text('Track3 第3轨'), findsWidgets);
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
