import 'package:flutter/material.dart';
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

  testWidgets('无播放内容时显示空状态', (tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester);

    expect(find.text('暂无播放内容'), findsOneWidget);
    expect(find.text('去作品详情页选择曲目开始播放'), findsOneWidget);
  });

  testWidgets('播放页渲染曲目、歌词与播放控制', (tester) async {
    await setPhoneSurface(tester);
    harness.playback.seedPlayingTrack();
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    expect(find.text('正在播放'), findsWidgets);
    expect(find.text('Track1 第1轨'), findsWidgets);
    expect(find.textContaining('雨夜咖啡馆'), findsWidgets);
    // 歌词区显示当前时间的歌词行。
    expect(find.textContaining('夜里下起了小雨'), findsWidgets);
    // 控制栏。
    expect(find.byTooltip('播放队列'), findsOneWidget);
    expect(find.byTooltip('更多'), findsOneWidget);
    expect(find.byTooltip('上一首'), findsOneWidget);
    expect(find.byTooltip('下一首'), findsOneWidget);
    expect(find.byTooltip('随机播放'), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsWidgets);
  });

  testWidgets('播放/暂停、上一首、下一首交互', (tester) async {
    await setPhoneSurface(tester);
    harness.playback.seedPlayingTrack();
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    await tester.tap(find.byIcon(Icons.pause_rounded).first);
    await tester.pump();
    expect(harness.playback.calls, contains('togglePlay'));

    await tester.tap(find.byTooltip('下一首'));
    await tester.pump();
    expect(harness.playback.calls, contains('next'));

    await tester.tap(find.byTooltip('上一首'));
    await tester.pump();
    expect(harness.playback.calls, contains('previous'));
  });

  testWidgets('打开播放队列面板并显示曲目', (tester) async {
    await setPhoneSurface(tester);
    harness.playback.seedPlayingTrack();
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    await tester.tap(find.byTooltip('播放队列'));
    await tester.pump();
    await pumpFrames(tester, count: 8);

    expect(find.text('播放队列'), findsWidgets);
    expect(find.text('Track2 第2轨'), findsWidgets);
    expect(find.text('Track3 第3轨'), findsWidgets);
  });

  testWidgets('定时关闭与 A-B 循环面板可打开', (tester) async {
    await setPhoneSurface(tester);
    harness.playback.seedPlayingTrack();
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('定时关闭'), findsWidgets);
    await tester.tap(find.text('定时关闭').last);
    await tester.pump();
    await pumpFrames(tester, count: 8);
    expect(find.textContaining('分钟'), findsWidgets);
  });

  testWidgets('播放错误显示错误横幅', (tester) async {
    await setPhoneSurface(tester);
    harness.playback.seedPlayingTrack();
    harness.playback.fail('网络连接失败');
    await tester.pumpWidget(harness.app(const PlayerPage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester);

    expect(find.textContaining('网络连接失败'), findsWidgets);
  });
}
