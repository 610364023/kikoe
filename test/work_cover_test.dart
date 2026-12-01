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
    harness.dispose();
  });

  Future<void> pumpCover(WidgetTester tester, Widget cover) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(Center(child: SingleChildScrollView(child: cover))),
    );
    await pumpFrames(tester, count: 4);
    await settleRealAsync(tester);
    await flushTimers(tester);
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

  testWidgets('封面语义标签、默认 4:3 兜底与自定义 fallbackAspectRatio', (tester) async {
    final handle = tester.ensureSemantics();
    final work = TestData.work(0);

    await pumpCover(tester, WorkCover(work: work, width: 200));
    expect(
      tester.getSemantics(find.byType(WorkCover)).label,
      contains('${work.title} 封面'),
    );
    expect(aspectOf(tester).aspectRatio, closeTo(4 / 3, 0.0001));
    expect(tester.getSize(find.byType(WorkCover)).width, 200);
    handle.dispose();

    await pumpCover(
      tester,
      WorkCover(work: work, width: 180, fallbackAspectRatio: 1.5),
    );
    expect(aspectOf(tester).aspectRatio, closeTo(1.5, 0.0001));
    expect(tester.getSize(find.byType(WorkCover)).height, closeTo(120, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('注入真实比例后按图片比例布局并支持清理缓存', (tester) async {
    final work = TestData.work(0);
    final url = harness.api.coverUrl(work, size: CoverSize.main);
    WorkCover.debugSetAspectRatio(url, 16 / 9);
    await pumpCover(tester, WorkCover(work: work, width: 200));

    expect(aspectOf(tester).aspectRatio, closeTo(16 / 9, 0.0001));
    expect(WorkCover.cachedAspect(url), closeTo(16 / 9, 0.0001));

    WorkCover.debugClearAspectCache();
    expect(WorkCover.cachedAspect(url), 0);
  });

  testWidgets('徽章展示、开关控制与无发售日期容错', (tester) async {
    final work = TestData.work(0, hasSubtitle: true, id: 1707990);
    await pumpCover(tester, WorkCover(work: work, width: 200));
    expect(find.text(work.workNo), findsOneWidget);
    expect(find.text('2026-10-01'), findsWidgets);
    expect(find.text('字幕'), findsNothing);

    await pumpCover(
      tester,
      WorkCover(
        work: work,
        width: 200,
        showRjBadge: false,
        showDateBadge: false,
      ),
    );
    expect(find.text(work.workNo), findsNothing);
    expect(find.text('2026-10-01'), findsNothing);

    final noDate = Work(id: 1, title: '无日期作品', hasSubtitle: true);
    await pumpCover(tester, WorkCover(work: noDate, width: 200));
    expect(find.text('2026-10-01'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('封面地址遵循 CoverSize 与 KikoeruApi.coverUrl', (tester) async {
    final work = TestData.work(0);
    await pumpCover(tester, WorkCover(work: work, width: 200));
    expect(
      tester
          .widget<CachedNetworkImage>(
            find.descendant(
              of: find.byType(WorkCover),
              matching: find.byType(CachedNetworkImage),
            ),
          )
          .imageUrl,
      work.mainCoverUrl,
    );

    await pumpCover(
      tester,
      WorkCover(work: work, size: CoverSize.sam, width: 200),
    );
    expect(
      tester
          .widget<CachedNetworkImage>(
            find.descendant(
              of: find.byType(WorkCover),
              matching: find.byType(CachedNetworkImage),
            ),
          )
          .imageUrl,
      work.samCoverUrl,
    );
  });

  testWidgets('NSFW 模糊遵循设置与 blurWhenNsFW，非 NSFW 不模糊', (tester) async {
    harness.settings.blurNsfwCovers = true;
    final nsfw = TestData.work(0, nsfw: true);
    await pumpCover(tester, WorkCover(work: nsfw, width: 200));
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

    await pumpCover(
      tester,
      WorkCover(work: nsfw, width: 200, blurWhenNsFW: false),
    );
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);

    final safe = TestData.work(0, nsfw: false);
    await pumpCover(tester, WorkCover(work: safe, width: 200));
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
  });
}
