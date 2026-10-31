import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/player/mini_player.dart';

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

  testWidgets('MiniPlayer 无播放内容时不占空间', (tester) async {
    await tester.pumpWidget(harness.app(const Scaffold(body: MiniPlayer())));
    await pumpFrames(tester);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.text(TestData.playbackTrack().trackTitle), findsNothing);
  });

  testWidgets('MiniPlayer 显示曲目信息并响应播放控制', (tester) async {
    harness.playback.seedPlayingTrack();
    await tester.pumpWidget(harness.app(const Scaffold(body: MiniPlayer())));
    await pumpFrames(tester);

    expect(find.text('Track1 第1轨'), findsOneWidget);
    // 显示当前歌词行（而不是副标题）。
    expect(find.textContaining('夜里下起了小雨'), findsOneWidget);
    expect(find.byTooltip('暂停'), findsOneWidget);

    await tester.tap(find.byTooltip('暂停'));
    await tester.pump();
    expect(harness.playback.calls, contains('togglePlay'));

    await tester.tap(find.byTooltip('下一首'));
    await tester.pump();
    expect(harness.playback.calls, contains('next'));
  });

  testWidgets('MiniPlayer 无歌词时回退显示作品名', (tester) async {
    harness.playback.seedPlayingTrack(withLyric: false);
    await tester.pumpWidget(harness.app(const Scaffold(body: MiniPlayer())));
    await pumpFrames(tester);
    expect(find.textContaining('雨夜咖啡馆'), findsOneWidget);
  });
}
