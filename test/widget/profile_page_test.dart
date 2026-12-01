import 'dart:ui' show Size;

import 'package:flutter/material.dart'
    show
        Builder,
        CircularProgressIndicator,
        FittedBox,
        Icons,
        Key,
        MediaQuery,
        TextField,
        TextScaler;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/ui/asr/asr_tasks_page.dart';
import 'package:kikoe/ui/profile/profile_page.dart';
import 'package:kikoe/ui/settings/settings_page.dart';

import '../helpers/fake_downloads_state.dart';
import '../helpers/fake_tag_catalog.dart';
import '../helpers/settle.dart';
import '../helpers/test_app.dart';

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

  Future<void> scrollTo(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(find.text(text), 300, maxScrolls: 20);
    await tester.pump();
    await pumpFrames(tester, count: 3);
  }

  Future<void> pumpProfile(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(harness.app(const ProfilePage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    await pumpFrames(tester, count: 4);
    await drainImageCacheTimers(tester);
  }

  testWidgets('档案页：紧凑账号卡 / 四项统计 / 我的内容 / 数据 / 详细设置', (tester) async {
    await pumpProfile(tester);

    expect(find.text('档案'), findsWidgets);
    // 账号卡（未登录态）：头像 + 名称 / 单行状态 + 登录按钮。
    expect(find.text('未登录'), findsOneWidget);
    expect(find.text(harness.auth.serverUrl), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    // AppBar 保留云端同步状态图标与设置齿轮（云端独立区块已移除）。
    expect(find.byKey(const Key('cloud-sync-offline')), findsNothing);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(find.text('云端'), findsNothing);
    expect(find.text('立即同步'), findsNothing);
    expect(find.text('云端收藏同步'), findsNothing);

    // 统计：一行四项紧凑数据条。
    expect(find.text('统计'), findsOneWidget);
    for (final label in ['收听时长', '播放次数', '收藏', '已下载作品']) {
      expect(find.text(label), findsOneWidget, reason: '缺少统计项 $label');
    }

    // 旧版冗长的灰色说明文字全部移除。
    for (final legacy in [
      '基于本地播放与收藏记录',
      '登录后自动同步；离线时右上角显示提示',
      '存储占用、缓存与备份',
      '外观 · 播放 · 歌词 · 翻译 · 下载 · ASR · 存储 · 关于',
    ]) {
      expect(find.text(legacy), findsNothing, reason: '应移除灰色说明「$legacy」');
    }

    // 我的内容：紧凑入口行。
    await scrollTo(tester, '我的内容');
    for (final label in ['下载管理', 'ASR 任务', '本地内容', '导出数据', '导入数据']) {
      await scrollTo(tester, label);
      expect(find.text(label), findsWidgets, reason: '缺少档案页入口 $label');
    }

    // 数据区：存储占用 + 清理缓存。
    await scrollTo(tester, '数据');
    expect(find.text('存储占用'), findsOneWidget);
    await scrollTo(tester, '清理缓存');
    expect(find.text('清理缓存'), findsOneWidget);

    // 详细设置入口仍保留（齿轮之外的可发现入口）。
    await scrollTo(tester, '详细设置');
    expect(find.text('详细设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已登录 / 游客账号状态展示', (tester) async {
    await tester.runAsync(() => harness.auth.login('alice', 'pw'));
    await pumpProfile(tester);
    expect(find.text('alice'), findsWidgets);
    expect(find.text(harness.auth.serverUrl), findsOneWidget);
    // 已登录时账号卡右侧按钮文案为「退出」。
    await tester.tap(find.text('退出'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('确定要退出当前账号'), findsOneWidget);
    await tester.tap(find.text('取消').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('确定要退出当前账号'), findsNothing);
  });

  testWidgets('详细设置入口打开二级设置页', (tester) async {
    await pumpProfile(tester);
    await scrollTo(tester, '详细设置');
    await tester.tap(find.text('详细设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 80);
    expect(find.byType(SettingsPage), findsOneWidget);
  });

  testWidgets('导出 / 导入数据弹窗可打开', (tester) async {
    await pumpProfile(tester);

    await scrollTo(tester, '导出数据');
    await tester.tap(find.text('导出数据'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('复制到剪贴板'), findsOneWidget);
    expect(find.text('保存为文件'), findsOneWidget);
    // SimpleDialog 无取消按钮，点击遮罩关闭。
    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await scrollTo(tester, '导入数据');
    await tester.tap(find.text('导入数据'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('导入'), findsWidgets);
    await tester.tap(find.text('取消').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('清理缓存弹窗展示确认并可取消', (tester) async {
    await pumpProfile(tester);
    await scrollTo(tester, '清理缓存');
    await tester.ensureVisible(find.text('清理缓存'));
    await pumpFrames(tester, count: 4);
    // 该行右侧操作是「清理」按钮。
    await tester.tap(find.text('清理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('清理缓存'), findsNWidgets(2));
    expect(find.textContaining('将清理音频播放缓存与歌词缓存'), findsWidgets);
    await tester.tap(find.text('取消').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('将清理音频播放缓存与歌词缓存'), findsNothing);
  });

  testWidgets('我的内容 ASR 任务入口可进入任务页', (tester) async {
    await pumpProfile(tester);
    await scrollTo(tester, 'ASR 任务');
    expect(find.text('ASR 任务'), findsOneWidget);
    expect(find.text('查看识别进度与历史'), findsOneWidget);

    await tester.tap(find.text('ASR 任务'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 60);
    expect(find.byType(AsrTasksPage), findsOneWidget);
    expect(find.text('ASR 任务'), findsWidgets);
  });

  testWidgets('小屏 360x640 渲染无 overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(harness.app(const ProfilePage()));
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    expect(tester.takeException(), isNull);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('小屏 360x640 与 1.8x 字体缩放下无 overflow 且副标题不用 FittedBox', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      harness.app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: const ProfilePage(),
          ),
        ),
      ),
    );
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 80);
    expect(tester.takeException(), isNull);

    expect(
      find.ancestor(
        of: find.textContaining('下载'),
        matching: find.byType(FittedBox),
      ),
      findsNothing,
    );
  });
}
