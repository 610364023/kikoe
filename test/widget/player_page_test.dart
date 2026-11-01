import 'package:flutter/material.dart'
    show AspectRatio, Key, ListTile, ListView, Scrollable, Size, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/state/playback/playback_controller.dart' show LyricSource;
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
    final preview = find.byKey(const Key('player-lyrics-preview-area'));
    final empty = find.byKey(const Key('player-lyrics-empty'));
    if (preview.evaluate().isNotEmpty) {
      await tester.tap(preview);
    } else {
      await tester.tap(empty);
    }
    await pumpFrames(tester, count: 8);
  }

  Future<void> openLyricSourceSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('player-more')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('选择字幕'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> settleDialog(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  testWidgets('无播放内容时显示空状态', (tester) async {
    await pumpPlayer(tester);

    expect(find.text('正在播放'), findsWidgets);
    expect(find.text('暂无播放内容'), findsOneWidget);
    expect(find.text('去作品详情页选择曲目开始播放'), findsOneWidget);
  });

  testWidgets('封面模式：单屏固定布局 / 真实比例封面 / 歌词预览', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // 顶栏与曲目信息。
    expect(find.textContaining('雨夜咖啡馆'), findsWidgets);
    expect(find.text('Track1 第1轨'), findsWidgets);
    expect(find.textContaining('CV：'), findsWidgets);
    // 关键区域 Key。
    for (final key in [
      'player-back',
      'player-share',
      'player-more',
      'player-cover',
      'player-cover-box',
      'player-lyrics-preview-area',
      'player-bottom-controls',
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
    // 无网络图片时按 4:3 兜底，且不产生白边（AspectRatio 容器）。
    final coverBox = tester.widget<AspectRatio>(
      find.byKey(const Key('player-cover-box')),
    );
    expect(coverBox.aspectRatio, closeTo(4 / 3, 0.02));
    // 歌词预览区有当前行附近文字。
    expect(find.textContaining('夜里下起了小雨'), findsWidgets);
    // 播放页禁止滚动；歌词模式才出现 ListView。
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

  testWidgets('进度条拖动 seek 与封面左右滑动微调（标准 / 精细 / 取消）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // 进度条拖动。
    await tester.drag(
      find.byKey(const Key('player-seek')),
      const Offset(80, 0),
    );
    await tester.pump();
    expect(
      harness.playback.calls.any((c) => c.startsWith('seek:')),
      isTrue,
    );

    // 封面中部左右滑动 = 标准 5 秒/格：拖动 70px ≈ 5 格 = +25s。
    await harness.playback.seek(const Duration(seconds: 2));
    harness.playback.calls.clear();
    final coverCenter = tester.getCenter(find.byKey(const Key('player-cover')));
    final gesture = await tester.startGesture(coverCenter);
    await gesture.moveBy(const Offset(70, 0));
    await tester.pump();
    expect(find.byKey(const Key('player-scrub-overlay')), findsOneWidget);
    expect(find.text('标准 · 5 秒/格'), findsOneWidget);
    expect(find.text('+00:25'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(find.byKey(const Key('player-scrub-overlay')), findsNothing);
    expect(harness.playback.calls, contains('seek:27000'));

    // 封面顶部区域 = 精细 1 秒/格：拖动 70px = +5s。
    await harness.playback.seek(const Duration(seconds: 2));
    harness.playback.calls.clear();
    final coverTop = tester.getTopLeft(find.byKey(const Key('player-cover')));
    final fine = await tester.startGesture(coverTop + const Offset(120, 12));
    await fine.moveBy(const Offset(70, 0));
    await tester.pump();
    expect(find.text('精细 · 1 秒/格'), findsOneWidget);
    expect(find.text('+00:05'), findsOneWidget);
    await fine.up();
    await tester.pump();
    expect(harness.playback.calls, contains('seek:7000'));

    // 松手落在底部控制栏 → 取消并恢复原进度（seed position=2s）。
    await harness.playback.seek(const Duration(seconds: 2));
    harness.playback.calls.clear();
    final cancel = await tester.startGesture(coverCenter);
    await cancel.moveBy(const Offset(70, 0));
    await tester.pump();
    await cancel.moveTo(
      tester.getCenter(find.byKey(const Key('player-bottom-controls'))),
    );
    await tester.pump();
    await cancel.up();
    await tester.pump();
    expect(harness.playback.calls, contains('seek:2000'));
    // 冲掉滑动预览的 320ms 延迟定时器。
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('「更多」菜单：定时 / 倍速 / 音量 / 随机 / 音质（A-B 在次级行）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-more')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('定时关闭'), findsWidgets);
    expect(find.text('播放速度'), findsWidgets);
    expect(find.text('音量'), findsWidgets);
    expect(find.text('随机播放'), findsWidgets);
    expect(find.text('选择字幕'), findsWidgets);
    expect(find.text('音质与缓存'), findsWidgets);
    expect(find.text('A-B 循环'), findsNothing);

    await tester.tap(find.text('随机播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(harness.playback.calls, contains('toggleShuffle'));
  });

  testWidgets('选择字幕面板：来源列表 / 当前选中 / 切换关闭歌词', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await openLyricSourceSheet(tester);

    expect(find.text('选择字幕'), findsWidgets);
    expect(find.byKey(const Key('lyric-source-subtitle')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-asr')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-none')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-generate')), findsOneWidget);
    expect(find.byKey(const Key('lyric-source-close')), findsOneWidget);
    // 当前来源（内嵌字幕）高亮。
    final subtitleTile = tester.widget<ListTile>(
      find.byKey(const Key('lyric-source-subtitle')),
    );
    expect(subtitleTile.selected, isTrue);

    // 切换为「关闭歌词」：面板关闭，来源更新，封面模式出现紧凑生成按钮。
    await tester.tap(find.byKey(const Key('lyric-source-none')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(harness.playback.calls, contains('selectLyricSource:none'));
    expect(harness.playback.lyricSource, LyricSource.none);
    expect(find.byKey(const Key('lyric-source-none')), findsNothing);
    expect(find.byKey(const Key('player-lyrics-empty')), findsOneWidget);
    expect(find.byKey(const Key('player-lyrics-preview-area')), findsNothing);

    // 重新打开后可用关闭按钮收起面板。
    await openLyricSourceSheet(tester);
    await tester.tap(find.byKey(const Key('lyric-source-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('选择字幕'), findsNothing);
  });

  testWidgets('选择字幕→生成 ASR 歌词 打开 ASR 面板', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await openLyricSourceSheet(tester);

    await tester.tap(find.byKey(const Key('lyric-source-generate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.textContaining('ASR 歌词生成'), findsWidgets);
    expect(find.text('ASR 服务未配置'), findsOneWidget);

    // 关闭 ASR 面板并冲掉可能的 SnackBar 定时器。
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('A-B 按钮单击状态循环：A → B+循环 → 清除', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    expect(harness.playback.abLoop.a, const Duration(seconds: 2));
    expect(harness.playback.abLoop.b, isNull);

    await harness.playback.seek(const Duration(seconds: 10));
    await tester.pump();
    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    expect(harness.playback.abLoop.b, const Duration(seconds: 10));
    expect(harness.playback.abLoop.enabled, isTrue);

    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    expect(harness.playback.abLoop.a, isNull);
    expect(harness.playback.abLoop.b, isNull);
  });

  testWidgets('长按 A-B：标记管理面板 / 保存标记点 / 进度条标记', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    // 初始状态长按 → 打开「播放标记」管理面板。
    await tester.longPress(find.byKey(const Key('player-ab-loop')));
    await settleDialog(tester);
    expect(find.text('播放标记'), findsOneWidget);
    expect(find.text('暂无播放标记'), findsOneWidget);
    await tester.tap(find.byKey(const Key('marker-manager-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('播放标记'), findsNothing);

    // 标记 A 点后长按 → 保存标记点。
    await tester.tap(find.byKey(const Key('player-ab-loop')));
    await tester.pump();
    await tester.longPress(find.byKey(const Key('player-ab-loop')));
    await settleDialog(tester);
    expect(find.text('保存标记点'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await settleDialog(tester);

    expect(harness.playback.markerStore.all.length, 1);
    expect(
      harness.playback.markerStore.all.single.kind,
      MarkerKind.point,
    );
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

  testWidgets('歌词预览进入歌词模式：底部控件保留 / 点行 seek / 收起退出', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);

    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    await enterLyricsMode(tester);

    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-source')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-close')), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);
    expect(find.byKey(const ValueKey('lyrics-line-0')), findsOneWidget);
    // 歌词模式没有大封面与分享，但底部播放控件仍可用。
    expect(find.byKey(const Key('player-cover')), findsNothing);
    expect(find.byKey(const Key('player-share')), findsNothing);
    expect(find.byKey(const Key('player-play-pause')), findsOneWidget);
    expect(find.byKey(const Key('player-seek')), findsOneWidget);

    // 点击歌词行 seek 到该行时间。
    harness.playback.calls.clear();
    await tester.tap(find.byKey(const ValueKey('lyrics-line-1')));
    await tester.pump();
    expect(
      harness.playback.calls.any((c) => c.startsWith('seek:')),
      isTrue,
    );

    // 收起按钮退出歌词模式。
    await tester.tap(find.byKey(const Key('lyrics-close')));
    await pumpFrames(tester, count: 8);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
  });

  testWidgets('歌词模式默认自动跟随（跟随时不显示恢复按钮）', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await enterLyricsMode(tester);

    expect(find.byKey(const Key('lyrics-follow-button')), findsNothing);
    expect(find.text('自动跟随歌词滚动'), findsOneWidget);
  });

  testWidgets('歌词模式：系统返回键先退出歌词模式', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await enterLyricsMode(tester);

    await tester.binding.handlePopRoute();
    await pumpFrames(tester, count: 6);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.byKey(const Key('player-cover')), findsOneWidget);
  });

  testWidgets('无歌词封面模式：仅紧凑生成按钮，点击打开 ASR 面板', (tester) async {
    harness.playback.seedPlayingTrack(withLyric: false);
    await pumpPlayer(tester);

    expect(find.byKey(const Key('player-lyrics-empty')), findsOneWidget);
    expect(find.byKey(const Key('player-lyrics-preview-area')), findsNothing);
    // 封面模式不再有旧文案。
    expect(find.text('暂无歌词'), findsNothing);
    expect(find.textContaining('轻触'), findsNothing);
    expect(find.textContaining('可以基于音频生成'), findsNothing);

    // 点击紧凑按钮直接打开 ASR 面板，而不是进入歌词模式。
    await tester.tap(find.byKey(const Key('player-lyrics-empty')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byKey(const Key('lyrics-fullscreen')), findsNothing);
    expect(find.text('ASR 服务未配置'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('歌词模式空态：关闭歌词后显示暂无歌词与生成按钮', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpPlayer(tester);
    await enterLyricsMode(tester);
    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);

    // 歌词模式下通过「选择字幕 → 关闭歌词」制造空态。
    await openLyricSourceSheet(tester);
    await tester.tap(find.byKey(const Key('lyric-source-none')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.byKey(const Key('lyrics-fullscreen')), findsOneWidget);
    expect(find.text('暂无歌词'), findsOneWidget);
    expect(find.byKey(const Key('lyrics-empty-asr')), findsOneWidget);
    expect(find.byKey(const Key('lyrics-generate-asr')), findsOneWidget);
    expect(find.textContaining('轻触'), findsNothing);
    expect(find.textContaining('可以基于音频生成'), findsNothing);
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
