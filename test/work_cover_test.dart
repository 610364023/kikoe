import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/ui/common/work_cover.dart';

import 'helpers/settle.dart';
import 'helpers/test_app.dart';
import 'helpers/test_data.dart';

void main() {
  late TestHarness harness;

  setUp(() async {
    WorkCover.debugClearAspectCache();
    harness = await TestHarness.create();
  });

  tearDown(() {
    WorkCover.debugClearAspectCache();
  });

  tearDown(() {
    harness.dispose();
  });

  Future<void> pumpCover(WidgetTester tester, Widget cover) async {
    await setPhoneSurface(tester);

    await tester.pumpWidget(
      harness.app(Center(child: SingleChildScrollView(child: cover))),
    );
    await pumpFrames(tester, count: 4);
    await settleRealAsync(tester, ms: 60);
    await pumpFrames(tester, count: 4);
    // AppSettings setter 的 300ms 合并写盘定时器。
    await flushTimers(tester);
    await settleRealAsync(tester, ms: 30);
    await pumpFrames(tester, count: 2);
    await drainImageCacheTimers(tester);
  }

  AspectRatio aspectOf(WidgetTester tester) => tester.widget<AspectRatio>(
        find
            .descendant(
              of: find.byType(WorkCover),
              matching: find.byType(AspectRatio),
            )
            .first,
      );

  group('WorkCover 比例与兜底', () {
    testWidgets('封面提供图片语义标签', (tester) async {
      final handle = tester.ensureSemantics();
      final work = TestData.work(0);
      await pumpCover(tester, WorkCover(work: work, width: 200));
      final semantics = tester.getSemantics(find.byType(WorkCover));
      expect(semantics.label, contains('${work.title} 封面'));
      handle.dispose();
    });

    testWidgets('无网络/加载失败时回退 4:3 且不抛异常', (tester) async {
      final work = TestData.work(0);
      await pumpCover(tester, WorkCover(work: work, width: 200));

      expect(aspectOf(tester).aspectRatio, closeTo(4 / 3, 0.0001));
      expect(tester.getSize(find.byType(WorkCover)).width, 200);
      expect(tester.takeException(), isNull);
    });

    testWidgets('支持自定义 fallbackAspectRatio', (tester) async {
      final work = TestData.work(0);
      await pumpCover(
        tester,
        WorkCover(work: work, width: 180, fallbackAspectRatio: 1.5),
      );

      expect(aspectOf(tester).aspectRatio, closeTo(1.5, 0.0001));
      final size = tester.getSize(find.byType(WorkCover));
      expect(size.width, 180);
      expect(size.height, closeTo(120, 0.5));
    });

    testWidgets('注入真实比例后按图片比例布局（16:9）', (tester) async {
      final work = TestData.work(0);
      final url = harness.api.coverUrl(work, size: CoverSize.main);
      WorkCover.debugSetAspectRatio(url, 16 / 9);
      await pumpCover(tester, WorkCover(work: work, width: 200));

      expect(aspectOf(tester).aspectRatio, closeTo(16 / 9, 0.0001));
      final size = tester.getSize(find.byType(WorkCover));
      expect(size.width, 200);
      expect(size.height, closeTo(200 / (16 / 9), 0.5));
      expect(WorkCover.cachedAspect(url), closeTo(16 / 9, 0.0001));
    });

    testWidgets('未命中的 URL 仍使用兜底比例，缓存可清理', (tester) async {
      final work = TestData.work(0);
      final url = harness.api.coverUrl(work, size: CoverSize.main);
      WorkCover.debugSetAspectRatio('https://api.asmr.one/other.jpg', 1.0);
      await pumpCover(tester, WorkCover(work: work, width: 200));
      expect(aspectOf(tester).aspectRatio, closeTo(4 / 3, 0.0001));
      expect(WorkCover.cachedAspect(url), 0);

      WorkCover.debugClearAspectCache();
      expect(WorkCover.cachedAspect('https://api.asmr.one/other.jpg'), 0);
    });

    testWidgets('不限制宽度时随父布局自适应', (tester) async {
      final work = TestData.work(0);
      await pumpCover(tester, WorkCover(work: work));

      expect(aspectOf(tester).aspectRatio, closeTo(4 / 3, 0.0001));
      expect(tester.takeException(), isNull);
    });
  });

  group('WorkCover 徽章', () {
    testWidgets('默认显示 RJ 编号 / 发售日期 / 字幕徽章', (tester) async {
      final work = TestData.work(
        0,
        hasSubtitle: true,
        id: 1707990,
      );
      await pumpCover(tester, WorkCover(work: work, width: 200));

      expect(find.text(work.workNo), findsOneWidget);
      expect(find.text('2026-10-01'), findsWidgets);
      expect(find.text('字幕'), findsOneWidget);
    });

    testWidgets('可分别关闭三类徽章', (tester) async {
      final work = TestData.work(0, hasSubtitle: true);
      await pumpCover(
        tester,
        WorkCover(
          work: work,
          width: 200,
          showRjBadge: false,
          showDateBadge: false,
          showSubtitleBadge: false,
        ),
      );

      expect(find.text(work.workNo), findsNothing);
      expect(find.text('字幕'), findsNothing);
      expect(find.text('2026-10-01'), findsNothing);
    });

    testWidgets('无发售日期时不显示日期徽章', (tester) async {
      final work = Work(
        id: 1,
        title: '无日期作品',
        hasSubtitle: true,
      );
      await pumpCover(tester, WorkCover(work: work, width: 200));
      expect(find.text('字幕'), findsOneWidget);
    });
  });

  group('WorkCover 封面地址与隐私', () {
    testWidgets('主封面地址来自 KikoeruApi.coverUrl', (tester) async {
      final work = TestData.work(0);
      await pumpCover(tester, WorkCover(work: work, width: 200));

      final image = tester.widget<CachedNetworkImage>(
        find.descendant(
          of: find.byType(WorkCover),
          matching: find.byType(CachedNetworkImage),
        ),
      );
      expect(image.imageUrl, harness.api.coverUrl(work, size: CoverSize.main));
      expect(image.imageUrl, work.mainCoverUrl);
    });

    testWidgets('指定 CoverSize.sam 时使用 sam 封面', (tester) async {
      final work = TestData.work(0);
      await pumpCover(
        tester,
        WorkCover(work: work, size: CoverSize.sam, width: 200),
      );
      final image = tester.widget<CachedNetworkImage>(
        find.descendant(
          of: find.byType(WorkCover),
          matching: find.byType(CachedNetworkImage),
        ),
      );
      expect(image.imageUrl, work.samCoverUrl);
    });

    testWidgets('NSFW 模糊遵循设置，可被 blurWhenNsFW 关闭', (tester) async {
      harness.settings.blurNsfwCovers = true;
      final nsfw = TestData.work(0, nsfw: true);
      await pumpCover(tester, WorkCover(work: nsfw, width: 200));
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

      await pumpCover(
        tester,
        WorkCover(work: nsfw, width: 200, blurWhenNsFW: false),
      );
      expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    });

    testWidgets('非 NSFW 作品不模糊', (tester) async {
      harness.settings.blurNsfwCovers = true;
      final safe = TestData.work(0, nsfw: false);
      await pumpCover(tester, WorkCover(work: safe, width: 200));
      expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    });
  });
}
