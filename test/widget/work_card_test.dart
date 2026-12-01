import 'package:flutter/material.dart'
    show
        Border,
        BorderRadius,
        BoxDecoration,
        Brightness,
        Center,
        Container,
        CustomScrollView,
        Icons,
        Scaffold,
        SingleChildScrollView,
        Size,
        SizedBox,
        Text,
        TextAlign,
        Theme,
        ThemeMode,
        ValueKey;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/theme/app_theme.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/ui/common/work_card.dart';
import 'package:kikoe/ui/common/work_cover.dart';
import 'package:kikoe/ui/common/work_grid.dart';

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

  /// 以手机网格列宽（约 177）渲染单张卡片，避免桌面宽度下的布局差异。
  ///
  /// [textScale] 用于模拟用户把系统字号调大；[width] 用于模拟窄卡片。
  Future<void> pumpCard(
    WidgetTester tester,
    Work work, {
    double textScale = 1.0,
    double width = 177,
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: width,
                child: WorkCard(work: work),
              ),
            ),
          ),
        ),
        themeMode: themeMode,
      ),
    );
    await pumpFrames(tester, count: 6);
    await settleRealAsync(tester);
    await drainImageCacheTimers(tester);
  }

  Finder cardFinder() => find.byType(WorkCard);

  testWidgets('卡片默认态：无阴影淡描边圆角 12、编号与日期同行、社团灰字、不展示评分销量', (tester) async {
    final work = TestData.work(0);
    await pumpCard(tester, work);

    final card = cardFinder();
    expect(card, findsOneWidget);

    final decorations = tester
        .widgetList<Container>(
          find.descendant(of: card, matching: find.byType(Container)),
        )
        .map((container) => container.decoration)
        .whereType<BoxDecoration>()
        .toList();
    expect(
      decorations.any(
        (decoration) => decoration.boxShadow?.isNotEmpty ?? false,
      ),
      isFalse,
    );
    final cardDecoration = decorations.firstWhere(
      (decoration) =>
          decoration.border != null &&
          decoration.borderRadius == BorderRadius.circular(AppRadius.md),
    );
    expect(cardDecoration.border!.top.width, 1);
    expect(cardDecoration.border!.top.color.a, closeTo(0.55, 0.01));

    final cover = tester.widget<WorkCover>(find.byType(WorkCover));
    expect(cover.showRjBadge, isFalse);
    expect(cover.showDateBadge, isFalse);
    expect(
      find.descendant(of: find.byType(WorkCover), matching: find.byType(Text)),
      findsNothing,
    );

    final titleFinder = find.text(work.title);
    final workNoFinder = find.byKey(ValueKey('work-card-workno-${work.id}'));
    final dateFinder = find.byKey(ValueKey('work-card-date-${work.id}'));
    final circleFinder = find.byKey(ValueKey('work-card-circle-${work.id}'));
    final scheme = Theme.of(tester.element(card)).colorScheme;
    final cardRect = tester.getRect(card);
    final titleRect = tester.getRect(titleFinder);
    final workNoRect = tester.getRect(workNoFinder);
    final dateRect = tester.getRect(dateFinder);
    final circleRect = tester.getRect(circleFinder);

    expect((workNoRect.center.dy - dateRect.center.dy).abs(), lessThan(2));
    expect(workNoRect.bottom, lessThanOrEqualTo(titleRect.top + 0.5));
    expect((workNoRect.left - cardRect.left).abs(), lessThanOrEqualTo(12));
    expect((cardRect.right - dateRect.right).abs(), lessThanOrEqualTo(12));
    expect(tester.widget<Text>(workNoFinder).textAlign, TextAlign.left);
    expect(tester.widget<Text>(dateFinder).textAlign, TextAlign.right);
    expect(circleRect.top, greaterThanOrEqualTo(titleRect.bottom - 0.5));
    expect(
      find.descendant(of: card, matching: find.byIcon(Icons.groups_rounded)),
      findsOneWidget,
    );

    final workNoText = tester.widget<Text>(workNoFinder);
    final dateText = tester.widget<Text>(dateFinder);
    expect(dateText.style?.fontSize, workNoText.style?.fontSize);
    expect(workNoText.style?.color, scheme.onSurfaceVariant);

    // 不再展示评分与销量，社团不在 pill 中。
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(find.textContaining('销量'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(WorkMetaPills),
        matching: find.text(work.displayCircle),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(WorkMetaPills),
        matching: find.text('中文字幕'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('卡片：发布日期缺失时不显示日期灰字', (tester) async {
    const work = Work(
      id: 424242,
      title: '无日期作品',
      circleName: '无糖可乐',
      nsfw: false,
      sourceId: 'RJ0999999',
    );
    await pumpCard(tester, work);

    expect(find.byKey(const ValueKey('work-card-date-424242')), findsNothing);
    expect(find.text('无日期作品'), findsOneWidget);
    expect(find.text('RJ0999999'), findsOneWidget);
  });

  testWidgets('卡片硬约束：窄卡片与超大字号下编号与日期同字号、不重叠、不截断且封顶 1.2x', (tester) async {
    final work = TestData.work(0);
    for (final item in const <({double width, double textScale})>[
      (width: 177, textScale: 2.5),
      (width: 120, textScale: 3.0),
    ]) {
      await pumpCard(
        tester,
        work,
        textScale: item.textScale,
        width: item.width,
      );
      expect(tester.takeException(), isNull);

      final workNoFinder = find.byKey(ValueKey('work-card-workno-${work.id}'));
      final dateFinder = find.byKey(ValueKey('work-card-date-${work.id}'));
      final cardRect = tester.getRect(cardFinder());
      final workNoRect = tester.getRect(workNoFinder);
      final dateRect = tester.getRect(dateFinder);

      expect(workNoRect.right, lessThanOrEqualTo(dateRect.left + 0.5));
      expect(workNoRect.left, greaterThanOrEqualTo(cardRect.left));
      expect(dateRect.right, lessThanOrEqualTo(cardRect.right));
      expect(
        tester.renderObject<RenderParagraph>(workNoFinder).didExceedMaxLines,
        isFalse,
      );
      expect(
        tester.renderObject<RenderParagraph>(dateFinder).didExceedMaxLines,
        isFalse,
      );

      final workNoSize = tester
          .renderObject<RenderParagraph>(workNoFinder)
          .text
          .style
          ?.fontSize;
      final dateSize = tester
          .renderObject<RenderParagraph>(dateFinder)
          .text
          .style
          ?.fontSize;
      expect(workNoSize, isNotNull);
      expect(dateSize, workNoSize);
      expect(workNoSize!, lessThanOrEqualTo(11 * 1.2 + 0.01));
    }
  });

  testWidgets('卡片暗色模式：标签底色提亮并有细描边，不与卡片背景融合', (tester) async {
    final work = TestData.work(0);
    await pumpCard(tester, work, themeMode: ThemeMode.dark);
    expect(tester.takeException(), isNull);

    final scheme = Theme.of(tester.element(cardFinder())).colorScheme;
    expect(scheme.brightness, Brightness.dark);
    final tagText = find.descendant(
      of: cardFinder(),
      matching: find.text('全年龄'),
    );
    expect(tagText, findsOneWidget);
    final pillContainer = tester.widget<Container>(
      find.ancestor(of: tagText, matching: find.byType(Container)).first,
    );
    final decoration = pillContainer.decoration! as BoxDecoration;
    // 暗色下必须补细描边，且底色比卡片底色更亮（否则「融进」背景）。
    expect(decoration.border, isNotNull);
    expect((decoration.border! as Border).top.width, 0.8);
    final cardColor = AppSurfaces.cardElevated(scheme);
    expect(decoration.color, isNot(cardColor));
    expect(
      decoration.color!.computeLuminance(),
      greaterThan(cardColor.computeLuminance()),
      reason: '标签底色应比卡片更亮一档',
    );
  });

  testWidgets('WorkGrid 与 WorkSliverGrid 宽屏窄容器下按父约束宽度分列', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final works = TestData.works(count: 6);

    for (final child in [
      WorkGrid(works: works, onTapWork: (_) {}),
      CustomScrollView(
        slivers: [WorkSliverGrid(works: works, onTapWork: (_) {})],
      ),
    ]) {
      await tester.pumpWidget(
        harness.app(
          Scaffold(
            body: Center(
              child: SizedBox(width: 400, height: 640, child: child),
            ),
          ),
        ),
      );
      await pumpFrames(tester, count: 6);
      await settleRealAsync(tester);
      await drainImageCacheTimers(tester);

      final r0 = tester.getRect(
        find.byKey(ValueKey('work-card-${works[0].id}')),
      );
      final r1 = tester.getRect(
        find.byKey(ValueKey('work-card-${works[1].id}')),
      );
      final r2 = tester.getRect(
        find.byKey(ValueKey('work-card-${works[2].id}')),
      );
      expect(r1.top, closeTo(r0.top, 1.0));
      expect(r1.left, greaterThan(r0.right));
      expect(r2.top, greaterThan(r0.bottom));
      expect(r2.left, closeTo(r0.left, 1.0));
    }
  });
}
