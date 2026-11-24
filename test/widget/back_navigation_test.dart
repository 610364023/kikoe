// 返回键层级回归测试：
// 1. 临时禁用 Android 预测式（渐进式）返回动画的配置守卫；
// 2. 系统返回 / 预测式返回手势只作用于「当前最上层页面」：
//    播放页、全屏图片预览等根 Navigator 覆盖层先关闭，压在下面的 AppShell
//    页面不会被抢先弹出；AppShell 内部页面逐级返回，标签页回首页，首页退出。
import 'dart:io';

import 'package:flutter/material.dart'
    show
        Key,
        NavigationBar,
        PredictiveBackPageTransitionsBuilder,
        TargetPlatform,
        ValueKey,
        ZoomPageTransitionsBuilder;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/ui/player/player_page.dart';
import 'package:kikoe/ui/shell/app_shell.dart';
import 'package:kikoe/ui/work/work_detail_page.dart';
import 'package:kikoe/ui/work/work_image_rail.dart' show showWorkImageGallery;

import '../helpers/fake_downloads_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';
import '../helpers/test_data.dart';

/// 模拟引擎向框架派发的预测式返回手势事件。
Future<void> _sendBackGesture(
  WidgetTester tester,
  String method,
  Map<String, Object?> arguments,
) async {
  final data = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, arguments),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    data,
    (_) {},
  );
}

Map<String, Object?> _gestureArgs(double progress) => <String, Object?>{
  'touchOffset': <double>[10, 400],
  'progress': progress,
  'swipeEdge': 0,
};

void main() {
  late TestHarness harness;

  setUp(() async {
    harness = await TestHarness.create(
      tagCatalogBuilder: (api) => FakeTagCatalog(api: api),
      downloadsBuilder: (services) => FakeDownloadsState(services),
    );
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpShell(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await drainImageCacheTimers(tester);
    await tester.pumpWidget(harness.app(const AppShell()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
  }

  Finder navLabel(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  Future<void> openWorkDetail(WidgetTester tester) async {
    await tester.tap(find.byKey(ValueKey('work-card-${TestData.work(0).id}')));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    // 测试环境网络封面必然 400：图片错误由页面 errorWidget 兜底，忽略通知。
    tester.takeException();
    expect(find.byType(WorkDetailPage), findsOneWidget);
  }

  Future<void> openPlayerFromMini(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('mini-player')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    expect(find.byType(PlayerPage), findsOneWidget);
  }

  Future<void> pumpAfterBack(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    tester.takeException();
  }

  group('预测式返回动画临时禁用', () {
    test('AndroidManifest 显式关闭 enableOnBackInvokedCallback', () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        manifest,
        contains('android:enableOnBackInvokedCallback="false"'),
        reason:
            'Android 16 + targetSdk 36 默认启用预测式返回，'
            '必须显式关闭，否则嵌套 Navigator 会抢手势',
      );
    });

    test('Android 页面过渡不再使用预测式返回构建器', () {
      final builders = AppTheme.light().pageTransitionsTheme.builders;
      expect(
        builders[TargetPlatform.android],
        isA<ZoomPageTransitionsBuilder>(),
        reason: '临时禁用渐进式返回动画期间应使用标准 Zoom 过渡',
      );
      expect(
        builders.values.whereType<PredictiveBackPageTransitionsBuilder>(),
        isEmpty,
        reason: '嵌套 Navigator 未接入路由级手势分发前不得启用预测式返回',
      );
    });
  });

  group('系统返回只作用于最上层页面', () {
    testWidgets('播放页压在详情页上：返回关闭播放页，不弹出下方详情页', (tester) async {
      harness.playback.seedPlayingTrack();
      await pumpShell(tester);
      await openWorkDetail(tester);
      await openPlayerFromMini(tester);

      await tester.binding.handlePopRoute();
      await pumpAfterBack(tester);

      expect(find.byType(PlayerPage), findsNothing, reason: '返回应关闭播放页');
      expect(
        find.byType(WorkDetailPage),
        findsOneWidget,
        reason: '播放页下的详情页不应被返回键弹出',
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      await drainImageCacheTimers(tester);
    });

    testWidgets('播放页内部：返回先收起队列页，再关闭播放页', (tester) async {
      harness.playback.seedPlayingTrack();
      await pumpShell(tester);
      await openPlayerFromMini(tester);

      await tester.tap(find.byKey(const Key('player-queue')));
      await pumpFrames(tester, count: 8);
      expect(find.byKey(const Key('player-queue-close')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await pumpAfterBack(tester);
      expect(find.byType(PlayerPage), findsOneWidget, reason: '第一次返回只收起队列页');
      expect(find.byKey(const Key('player-queue-close')), findsNothing);

      await tester.binding.handlePopRoute();
      await pumpAfterBack(tester);
      expect(find.byType(PlayerPage), findsNothing, reason: '第二次返回关闭播放页');
      await drainImageCacheTimers(tester);
    });

    testWidgets('播放页顶栏返回按钮关闭播放页本身', (tester) async {
      harness.playback.seedPlayingTrack();
      await pumpShell(tester);
      await openWorkDetail(tester);
      await openPlayerFromMini(tester);

      await tester.tap(find.byKey(const Key('player-back')));
      await pumpAfterBack(tester);

      expect(find.byType(PlayerPage), findsNothing);
      expect(find.byType(WorkDetailPage), findsOneWidget);
      await drainImageCacheTimers(tester);
    });

    testWidgets('图片预览压在详情页上：返回关闭图集，不弹出下方详情页', (tester) async {
      await pumpShell(tester);
      await openWorkDetail(tester);

      final context = tester.element(find.byType(WorkDetailPage));
      showWorkImageGallery(
        context,
        images: <TrackNode>[
          for (var i = 0; i < 2; i++)
            TrackNode(
              type: 'image',
              title: 'img$i.png',
              mediaStreamUrl: 'https://api.asmr.one/api/media/img$i.png',
            ),
        ],
      );
      await pumpFrames(tester, count: 8);
      tester.takeException(); // 测试环境网络图片加载失败由 errorWidget 兜底。
      expect(find.byKey(const Key('image-gallery-translate')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await pumpAfterBack(tester);

      expect(
        find.byKey(const Key('image-gallery-translate')),
        findsNothing,
        reason: '返回应关闭图片预览',
      );
      expect(
        find.byType(WorkDetailPage),
        findsOneWidget,
        reason: '图片预览下的详情页不应被返回键弹出',
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      tester.takeException();
      await drainImageCacheTimers(tester);
    });

    testWidgets('即使收到预测式返回手势事件，也只关闭根 Navigator 顶层页面', (tester) async {
      harness.playback.seedPlayingTrack();
      await pumpShell(tester);
      await openWorkDetail(tester);
      await openPlayerFromMini(tester);

      await _sendBackGesture(tester, 'startBackGesture', _gestureArgs(0.1));
      await tester.pump();
      await _sendBackGesture(
        tester,
        'updateBackGestureProgress',
        _gestureArgs(0.9),
      );
      await tester.pump();
      await _sendBackGesture(tester, 'commitBackGesture', const {});
      await pumpAfterBack(tester);

      expect(find.byType(PlayerPage), findsNothing, reason: '手势提交应关闭播放页');
      expect(
        find.byType(WorkDetailPage),
        findsOneWidget,
        reason: '播放页下的详情页不应被手势抢先弹出',
      );
      await drainImageCacheTimers(tester);
    });
  });

  group('AppShell 内部返回层级', () {
    testWidgets('详情页：返回关闭详情页回到首页', (tester) async {
      await pumpShell(tester);
      await openWorkDetail(tester);

      await tester.binding.handlePopRoute();
      await pumpAfterBack(tester);

      expect(find.byType(WorkDetailPage), findsNothing);
      expect(find.byKey(const ValueKey('home-search-field')), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('非首页标签：返回切回首页而不是退出', (tester) async {
      await pumpShell(tester);
      await tester.tap(navLabel('资料库'));
      await pumpFrames(tester, count: 8);
      await settleRealAsync(tester, ms: 80);
      expect(find.byKey(const ValueKey('home-search-field')), findsNothing);

      await tester.binding.handlePopRoute();
      await pumpAfterBack(tester);

      expect(find.byKey(const ValueKey('home-search-field')), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('首页根页面：返回请求退出应用', (tester) async {
      await pumpShell(tester);
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.binding.handlePopRoute();
      await tester.pump();
      await pumpFrames(tester, count: 4);

      expect(
        calls.where((call) => call.method == 'SystemNavigator.pop'),
        hasLength(1),
        reason: '首页根页面的返回应退出应用',
      );
    });
  });
}
