import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/state/playback/playback_controller.dart';
import 'package:kikoe/ui/player/marker_menu.dart';
import 'package:kikoe/ui/player/sleep_timer_sheet.dart';

import '../helpers/test_app.dart';

/// 播放页弹层测试宿主：只提供触发按钮，不依赖 PlayerPage。
class _SheetHost extends StatelessWidget {
  const _SheetHost({required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                key: const Key('open-sleep-sheet'),
                onPressed: () => showSleepTimerSheet(context),
                child: const Text('打开睡眠模式'),
              ),
              FilledButton(
                key: const Key('open-marker-sheet'),
                onPressed: () => showMarkerManagerSheet(context, playback),
                child: const Text('打开播放标记'),
              ),
              const Text('宿主页面'),
            ],
          ),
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

  Future<void> pumpHost(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(_SheetHost(playback: harness.playback)),
    );
    await tester.pump();
  }

  Future<void> openSheet(WidgetTester tester, Key trigger) async {
    await tester.tap(find.byKey(trigger));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  Future<void> openSleepSheet(WidgetTester tester) =>
      openSheet(tester, const Key('open-sleep-sheet'));

  Future<void> openMarkerSheet(WidgetTester tester) =>
      openSheet(tester, const Key('open-marker-sheet'));

  Future<void> closeSheet(WidgetTester tester, Key closeKey) async {
    await tester.tap(find.byKey(closeKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  /// 断言暗色玻璃结构：暗色主题 + 顶部 22 圆角 + 24 模糊 + 78% 黑遮罩。
  void expectDarkGlass(WidgetTester tester, Key contentKey) {
    final content = find.byKey(contentKey);
    expect(content, findsOneWidget);
    expect(
      Theme.of(tester.element(content)).brightness,
      Brightness.dark,
      reason: '弹层内容应套用暗色主题',
    );

    final blurFinder = find.ancestor(
      of: content,
      matching: find.byType(BackdropFilter),
    );
    expect(blurFinder, findsOneWidget, reason: '缺少背景模糊 BackdropFilter');
    final blur = tester.widget<BackdropFilter>(blurFinder);
    expect(blur.filter, isA<ImageFilter>());

    final clipFinder = find.ancestor(
      of: content,
      matching: find.byType(ClipRRect),
    );
    expect(clipFinder, findsOneWidget, reason: '缺少顶部圆角裁剪 ClipRRect');
    final clip = tester.widget<ClipRRect>(clipFinder);
    final radius = clip.borderRadius as BorderRadius;
    expect(radius.topLeft.x, 22);
    expect(radius.topRight.x, 22);

    final boxFinder = find.ancestor(
      of: content,
      matching: find.byType(ColoredBox),
    );
    expect(boxFinder, findsOneWidget, reason: '缺少半透明黑色底 ColoredBox');
    final box = tester.widget<ColoredBox>(boxFinder);
    expect(box.color, Colors.black.withValues(alpha: 0.78));
    expect(box.color.a, closeTo(0.78, 0.01));
  }

  PlaybackMarker markerFor(
    PlaybackTrack track, {
    required String id,
    required MarkerKind kind,
    required String name,
    required Duration start,
    Duration? end,
  }) {
    return PlaybackMarker(
      id: id,
      workId: track.workId,
      workTitle: track.workTitle,
      trackKey: track.trackKey,
      trackTitle: track.trackTitle,
      kind: kind,
      name: name,
      start: start,
      end: end,
      createdAt: DateTime(2026, 1, 1, 12),
    );
  }

  // ---------------------------------------------------------------------------
  // 睡眠模式
  // ---------------------------------------------------------------------------

  testWidgets('睡眠模式面板：暗色玻璃结构、标题、预设、操作与淡出开关', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpHost(tester);
    await openSleepSheet(tester);

    // 弹层内容（暗色玻璃）存在，且宿主页面没有被替换。
    expect(find.byKey(const Key('sleep-timer-sheet')), findsOneWidget);
    expectDarkGlass(tester, const Key('sleep-timer-sheet'));
    expect(find.byKey(const Key('open-sleep-sheet')), findsOneWidget);
    expect(find.text('宿主页面'), findsOneWidget);

    // 标题与关闭按钮。
    expect(find.text('睡眠模式'), findsOneWidget);
    final title = tester.widget<Text>(find.text('睡眠模式'));
    expect(title.style?.color, Colors.white);
    expect(find.byKey(const Key('sleep-timer-close')), findsOneWidget);

    // 预设与操作。
    for (final minutes in SleepTimerSheet.presets) {
      expect(
        find.byKey(Key('sleep-timer-preset-$minutes')),
        findsOneWidget,
        reason: '缺少 $minutes 分钟预设',
      );
    }
    expect(find.text('播完当前曲目'), findsWidgets);
    expect(find.text('关闭睡眠'), findsOneWidget);
    expect(
      find.byKey(const Key('sleep-timer-end-of-track')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('sleep-timer-off')), findsOneWidget);

    // 淡出开关保持 AppSettings.sleepFadeOut 行为。
    final fade = tester.widget<SwitchListTile>(
      find.byKey(const Key('sleep-timer-fade')),
    );
    expect(fade.value, harness.settings.sleepFadeOut);

    await closeSheet(tester, const Key('sleep-timer-close'));
    expect(find.byKey(const Key('sleep-timer-sheet')), findsNothing);
  });

  testWidgets('睡眠模式：选择预设应用到控制器并关闭面板', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpHost(tester);
    await openSleepSheet(tester);

    await tester.tap(find.byKey(const Key('sleep-timer-preset-15')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(harness.playback.calls, contains('setSleepTimer:duration'));
    expect(harness.playback.sleepTimer.mode, SleepTimerMode.duration);
    expect(harness.playback.sleepTimer.remaining, const Duration(minutes: 15));
    expect(harness.playback.sleepTimer.fadeOut, harness.settings.sleepFadeOut);
    expect(find.byKey(const Key('sleep-timer-sheet')), findsNothing);
  });

  testWidgets('睡眠模式：播完当前曲目与关闭睡眠均应用并关闭面板', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpHost(tester);

    await openSleepSheet(tester);
    await tester.tap(find.byKey(const Key('sleep-timer-end-of-track')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(harness.playback.calls, contains('setSleepTimer:endOfTrack'));
    expect(harness.playback.sleepTimer.mode, SleepTimerMode.endOfTrack);
    expect(find.byKey(const Key('sleep-timer-sheet')), findsNothing);

    await openSleepSheet(tester);
    await tester.tap(find.byKey(const Key('sleep-timer-off')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(harness.playback.calls, contains('cancelSleepTimer'));
    expect(harness.playback.sleepTimer.isActive, isFalse);
    expect(find.byKey(const Key('sleep-timer-sheet')), findsNothing);
  });

  testWidgets('睡眠模式：激活状态显示剩余时间，淡出开关写入设置并同步定时', (tester) async {
    harness.playback.seedPlayingTrack();
    harness.playback.seed(
      sleepTimer: SleepTimerState(
        mode: SleepTimerMode.duration,
        remaining: const Duration(minutes: 5),
        endsAt: DateTime(2026, 11, 19, 23, 30),
        fadeOut: true,
      ),
    );
    await pumpHost(tester);
    await openSleepSheet(tester);

    expect(find.byKey(const Key('sleep-timer-status')), findsOneWidget);
    expect(find.textContaining('剩余'), findsOneWidget);
    expect(find.textContaining('将于'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sleep-timer-fade')));
    await tester.pump();
    expect(harness.settings.sleepFadeOut, isFalse);
    expect(harness.playback.sleepTimer.fadeOut, isFalse);
    expect(harness.playback.calls, contains('setSleepTimer:duration'));
    // 推进 AppSettings 合并写入定时器，避免用例结束时悬挂。
    await flushTimers(tester);

    // 激活状态为「播完当前曲目」时，状态行提示同步变化。
    harness.playback.seed(
      sleepTimer: const SleepTimerState(mode: SleepTimerMode.endOfTrack),
    );
    await tester.pump();
    expect(find.textContaining('当前曲目结束后暂停'), findsOneWidget);

    await closeSheet(tester, const Key('sleep-timer-close'));
    expect(find.byKey(const Key('sleep-timer-sheet')), findsNothing);
  });

  // ---------------------------------------------------------------------------
  // 播放标记
  // ---------------------------------------------------------------------------

  testWidgets('播放标记面板：空态文案 / 关闭 / 不替换整个页面', (tester) async {
    harness.playback.seedPlayingTrack();
    await pumpHost(tester);
    await openMarkerSheet(tester);

    expect(find.byKey(const Key('marker-panel')), findsOneWidget);
    expect(find.text('播放标记'), findsOneWidget);
    expect(find.text('暂无播放标记'), findsOneWidget);
    expect(find.byKey(const Key('marker-panel-close')), findsOneWidget);
    expect(find.byKey(const Key('marker-panel-list')), findsNothing);
    // 空态没有可清除的曲目标记，导出按钮存在但禁用。
    expect(find.byKey(const Key('marker-panel-clear')), findsNothing);
    final exportButton = tester.widget<IconButton>(
      find.byKey(const Key('marker-panel-export')),
    );
    expect(exportButton.onPressed, isNull);

    expectDarkGlass(tester, const Key('marker-panel'));

    // 弹层而非全屏替换：宿主 Scaffold / 按钮仍在。
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('宿主页面'), findsOneWidget);

    // 高度受限：最大 72% 屏高、最小 320，不会占满全屏。
    final sheetSize = tester.getSize(
      find.byKey(const Key('marker-panel-sheet')),
    );
    expect(sheetSize.height, lessThanOrEqualTo(844 * 0.72 + 0.5));
    expect(sheetSize.height, greaterThanOrEqualTo(320));
    expect(sheetSize.height, lessThan(844));

    await closeSheet(tester, const Key('marker-panel-close'));
    expect(find.byKey(const Key('marker-panel')), findsNothing);
  });

  testWidgets('播放标记面板：有标记时显示列表 / 导出 / 清除与重命名', (tester) async {
    harness.playback.seedPlayingTrack();
    final track = harness.playback.current!;
    await harness.markerStore.add(
      markerFor(
        track,
        id: 'marker-a',
        kind: MarkerKind.point,
        name: '标记点 A',
        start: const Duration(seconds: 12),
      ),
    );
    await harness.markerStore.add(
      markerFor(
        track,
        id: 'marker-b',
        kind: MarkerKind.segment,
        name: '片段 B',
        start: const Duration(seconds: 20),
        end: const Duration(seconds: 30),
      ),
    );

    await pumpHost(tester);
    await openMarkerSheet(tester);

    expect(find.byKey(const Key('marker-panel-list')), findsOneWidget);
    expect(find.byKey(const Key('marker-panel-export')), findsOneWidget);
    expect(find.byKey(const Key('marker-panel-clear')), findsOneWidget);
    expect(find.text('2 个标记'), findsOneWidget);
    expect(find.text('标记点 A'), findsOneWidget);
    expect(find.text('片段 B'), findsOneWidget);

    // 点击标记行跳转 / 应用循环。
    await tester.tap(find.byKey(const Key('marker-item-marker-a')));
    await tester.pump();
    expect(harness.playback.calls, contains('applyMarkerLoop:marker-a'));

    // 导出按钮可用，点击调用控制器导出。
    await tester.tap(find.byKey(const Key('marker-panel-export')));
    await tester.pump();
    expect(harness.playback.calls, contains('exportMarkers'));

    // 行内重命名按钮打开命名弹窗并保存。
    await tester.tap(find.byKey(const Key('marker-item-rename-marker-a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('重命名标记'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '新名字');
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(harness.markerStore.byId('marker-a')?.name, '新名字');

    // 清除本曲标记后回到空态。
    await tester.tap(find.byKey(const Key('marker-panel-clear')));
    await tester.pump();
    await tester.pump();
    expect(harness.markerStore.all, isEmpty);
    expect(find.text('暂无播放标记'), findsOneWidget);
    expect(find.byKey(const Key('marker-panel-clear')), findsNothing);
    expect(harness.playback.calls.where((c) => c.startsWith('deleteMarker:')), [
      'deleteMarker:marker-a',
      'deleteMarker:marker-b',
    ]);

    await closeSheet(tester, const Key('marker-panel-close'));
    expect(find.byKey(const Key('marker-panel')), findsNothing);
  });

  testWidgets('播放标记面板：长按标记行弹出重命名 / 删除操作', (tester) async {
    harness.playback.seedPlayingTrack();
    final track = harness.playback.current!;
    await harness.markerStore.add(
      markerFor(
        track,
        id: 'marker-a',
        kind: MarkerKind.point,
        name: '标记点 A',
        start: const Duration(seconds: 12),
      ),
    );

    await pumpHost(tester);
    await openMarkerSheet(tester);

    await tester.longPress(find.byKey(const Key('marker-item-marker-a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const Key('marker-item-action-rename-marker-a')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('marker-item-action-delete-marker-a')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const Key('marker-item-action-delete-marker-a')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(harness.markerStore.all, isEmpty);
    expect(harness.playback.calls, contains('deleteMarker:marker-a'));
    // 标记弹层仍在，空态出现。
    expect(find.byKey(const Key('marker-panel')), findsOneWidget);
    expect(find.text('暂无播放标记'), findsOneWidget);

    await closeSheet(tester, const Key('marker-panel-close'));
    expect(find.byKey(const Key('marker-panel')), findsNothing);
  });
}
