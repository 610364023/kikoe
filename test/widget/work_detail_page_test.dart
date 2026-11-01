import 'package:flutter/material.dart'
    show BackdropFilter, CustomScrollView, Icons, ValueKey;
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/ui/common/work_cover.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';

import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create();
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpDetail(WidgetTester tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.seedWorkDetail(work);
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);
  }

  testWidgets('作品详情渲染头部信息与曲目列表', (tester) async {
    await pumpDetail(tester);

    expect(find.text(TestData.work(0).title), findsWidgets);
    expect(find.textContaining('无糖可乐'), findsWidgets);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('下载全部'), findsOneWidget);

    // 曲目区在头部下方，滚动后可见。
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.text('曲目'), findsWidgets);
    expect(find.text('Track1 第1轨'), findsWidgets);
  });

  testWidgets('点击「播放全部」把曲目交给播放器', (tester) async {
    await pumpDetail(tester);

    await tester.tap(find.text('播放全部'));
    await tester.pump();
    await pumpFrames(tester, count: 6);

    expect(harness.playback.calls, contains('playWork'));
    expect(harness.playback.lastTracks.length, 3);
    expect(harness.playback.lastWork?.id, TestData.work(0).id);
    expect(harness.playback.current, isNotNull);
  });

  testWidgets('收藏按钮切换收藏状态', (tester) async {
    await pumpDetail(tester);
    expect(find.byIcon(Icons.favorite_border_rounded), findsWidgets);
    await tester.tap(find.byTooltip('收藏').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    await flushTimers(tester);

    expect(harness.collection.isFavorite(TestData.work(0).id), isTrue);
  });

  testWidgets('第四轮头部：无模糊背景、封面+完整标题、标签无 #/DLsite、社团+声优合并', (tester) async {
    await pumpDetail(tester);
    final work = TestData.work(0);

    // 顶部仅封面 + 完整标题，没有旧的模糊背景。
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text(work.title), findsWidgets);
    // 标签无 # 前缀、无 DLsite 字样。
    expect(find.textContaining('#'), findsNothing);
    expect(find.textContaining('DLsite'), findsNothing);
    expect(find.textContaining('DLsite'), findsNothing);
    // 社团 + 声优无前缀合并一行。
    expect(find.text('无糖可乐'), findsOneWidget);
    expect(find.textContaining('恋鈴桃歌'), findsWidgets);
    // 操作区仍在首屏。
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('下载全部'), findsOneWidget);
  });

  testWidgets('第四轮标题：封面与标题并列、detail-title-toggle 可点击', (tester) async {
    await pumpDetail(tester);
    final work = TestData.work(0);

    expect(find.byKey(const ValueKey('detail-title-toggle')), findsOneWidget);
    expect(find.text(work.title), findsWidgets);
    // 标题旁有封面（124 宽）。
    final coverSize = tester.getSize(find.byType(WorkCover).first);
    expect(coverSize.width, closeTo(124, 1));
    // 无翻译控制器时点击标题安全（不崩溃、仍显示标题）。
    await tester.tap(find.byKey(const ValueKey('detail-title-toggle')));
    await tester.pump();
    expect(find.text(work.title), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('目录树：文件夹折叠 / 字幕文件不显示 / txt 文档行', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    final nodes = [
      TrackNode(
        type: 'folder',
        title: '音频',
        children: [
          TrackNode(
            type: 'audio',
            hash: '1707990/1001',
            title: '01 第一轨.mp3',
            workId: work.id,
            workNo: work.workNo,
            workTitle: work.title,
            mediaStreamUrl: 'https://example.test/1.mp3',
            mediaDownloadUrl: 'https://example.test/1.mp3',
            durationSeconds: 120,
          ),
          TrackNode(
            type: 'text',
            hash: '1707990/2001',
            title: '01 第一轨.mp3.vtt',
            workId: work.id,
            workNo: work.workNo,
            workTitle: work.title,
            mediaStreamUrl: 'https://example.test/1.vtt',
          ),
          TrackNode(
            type: 'text',
            hash: '1707990/2002',
            title: '台本.txt',
            workId: work.id,
            workNo: work.workNo,
            workTitle: work.title,
            mediaStreamUrl: 'https://example.test/script.txt',
          ),
        ],
      ),
    ];
    harness.seedWorkDetail(work, nodes: nodes);
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pump();
    await pumpFrames(tester, count: 6);

    expect(find.text('曲目'), findsWidgets);
    expect(find.textContaining('第一轨'), findsWidgets);
    // 专辑模式下字幕文件不出现在目录树；txt 文档行显示在「其他内容」。
    expect(find.textContaining('.vtt'), findsNothing);
    expect(find.text('台本.txt'), findsOneWidget);
    expect(find.textContaining('台本 / 文本文档'), findsOneWidget);

    // 回到顶部切换「原始」模式（模式切换控件随列表滚动，不能先滚走）。
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await tester.tap(find.text('原始'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(find.textContaining('音频'), findsWidgets);
    await tester.tap(find.textContaining('音频').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.textContaining('第一轨'), findsNothing);
    expect(find.text('台本.txt'), findsNothing);
    await tester.tap(find.textContaining('音频').first);
    await tester.pump();
    await pumpFrames(tester, count: 4);
    expect(find.textContaining('第一轨'), findsWidgets);
  });

  testWidgets('加载失败显示错误重试', (tester) async {
    await setPhoneSurface(tester);
    final work = TestData.work(0);
    harness.api.failWith = Exception('boom');
    await tester.pumpWidget(harness.app(WorkDetailPage(work: work)));
    await pumpFrames(tester, count: 12);
    await settleRealAsync(tester);

    expect(find.textContaining('重试'), findsWidgets);
  });
}
