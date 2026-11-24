import 'package:flutter/material.dart'
    show
        Border,
        BorderRadius,
        BoxDecoration,
        Brightness,
        Center,
        Container,
        Icons,
        Scaffold,
        SingleChildScrollView,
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
    await drainImageCacheTimers(tester);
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
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 40);
    await pumpFrames(tester, count: 2);
    await drainImageCacheTimers(tester);
  }

  Finder cardFinder() => find.byType(WorkCard);

  testWidgets('卡片：无阴影、淡描边、圆角 12，封面不叠加编号/日期徽章', (tester) async {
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
      reason: '第十五轮起卡片不再使用阴影',
    );
    final cardDecoration = decorations.firstWhere(
      (decoration) =>
          decoration.border != null &&
          decoration.borderRadius == BorderRadius.circular(AppRadius.md),
    );
    expect(cardDecoration.border!.top.width, 1);
    expect(
      cardDecoration.border!.top.color.a,
      closeTo(0.55, 0.01),
      reason: '淡描边使用 outlineVariant 约 0.55 alpha',
    );

    // 封面徽章关闭，编号/日期已移到信息区；封面本身不包含任何文字。
    final cover = tester.widget<WorkCover>(find.byType(WorkCover));
    expect(cover.showRjBadge, isFalse);
    expect(cover.showDateBadge, isFalse);
    expect(cover.borderRadius, 0);
    expect(
      find.descendant(of: find.byType(WorkCover), matching: find.byType(Text)),
      findsNothing,
    );
  });

  testWidgets('卡片：编号与日期同行（左右对齐），社团灰字在标题下方带小图标', (tester) async {
    final work = TestData.work(0);
    await pumpCard(tester, work);

    final titleFinder = find.text(work.title);
    final workNoFinder = find.byKey(ValueKey('work-card-workno-${work.id}'));
    final dateFinder = find.byKey(ValueKey('work-card-date-${work.id}'));
    final circleFinder = find.byKey(ValueKey('work-card-circle-${work.id}'));
    expect(titleFinder, findsOneWidget);
    expect(workNoFinder, findsOneWidget);
    expect(dateFinder, findsOneWidget);
    expect(circleFinder, findsOneWidget);

    final scheme = Theme.of(tester.element(cardFinder())).colorScheme;
    final cardRect = tester.getRect(cardFinder());
    final titleRect = tester.getRect(titleFinder);
    final workNoRect = tester.getRect(workNoFinder);
    final dateRect = tester.getRect(dateFinder);
    final circleRect = tester.getRect(circleFinder);

    // 编号与日期同一行（垂直中心一致），均在标题上方。
    expect((workNoRect.center.dy - dateRect.center.dy).abs(), lessThan(2));
    expect(workNoRect.bottom, lessThanOrEqualTo(titleRect.top + 0.5));
    expect(dateRect.bottom, lessThanOrEqualTo(titleRect.top + 0.5));
    // 编号左对齐、日期右对齐（贴卡片内容区左右边缘）。
    expect(
      (workNoRect.left - cardRect.left).abs(),
      lessThanOrEqualTo(12),
      reason: '编号应左对齐（卡片内边距 8）',
    );
    expect(
      (cardRect.right - dateRect.right).abs(),
      lessThanOrEqualTo(12),
      reason: '日期应右对齐（卡片内边距 8）',
    );
    expect(dateRect.left, greaterThanOrEqualTo(workNoRect.left));
    expect(
      tester.widget<Text>(workNoFinder).textAlign,
      TextAlign.left,
      reason: '编号左对齐',
    );
    expect(
      tester.widget<Text>(dateFinder).textAlign,
      TextAlign.right,
      reason: '日期右对齐',
    );
    // 社团灰字在标题下方，且前面有小图标。
    expect(circleRect.top, greaterThanOrEqualTo(titleRect.bottom - 0.5));
    expect(
      find.descendant(
        of: cardFinder(),
        matching: find.byIcon(Icons.groups_rounded),
      ),
      findsOneWidget,
      reason: '社团名前的组/社团小图标',
    );

    // 编号 / 日期 / 社团统一为浅灰小字；编号与日期必须使用**同一个最终字号**，
    // 不再出现「日期比编号小」或反过来。
    final workNoText = tester.widget<Text>(workNoFinder);
    final dateText = tester.widget<Text>(dateFinder);
    final circleText = tester.widget<Text>(circleFinder);
    expect(workNoText.style?.color, scheme.onSurfaceVariant);
    expect(dateText.style?.color, scheme.onSurfaceVariant);
    expect(workNoText.style?.fontSize, isNotNull);
    expect(dateText.style?.fontSize, workNoText.style?.fontSize);
    expect(dateText.style?.height, workNoText.style?.height);
    expect(workNoText.style!.fontSize!, greaterThan(0));
    // 基础辅助字号 11sp，只会因可用宽度不足而整体缩小。
    expect(workNoText.style!.fontSize!, lessThanOrEqualTo(11.0));
    expect(circleText.style?.fontSize, 11);
    expect(circleText.style?.color, scheme.onSurfaceVariant);

    expect(find.text(work.workNo), findsOneWidget);
    expect(find.text('2026-10-01'), findsOneWidget);
    expect(find.text(work.displayCircle), findsOneWidget);

    // 标题字号缩小（bodyMedium 14 → 13）。
    final titleText = tester.widget<Text>(titleFinder);
    expect(titleText.style?.fontSize, 13);
  });

  testWidgets('卡片：不再展示评分与销量，社团不再作为 pill', (tester) async {
    final work = TestData.work(0);
    await pumpCard(tester, work);

    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(find.textContaining('销量'), findsNothing);
    expect(find.text('4.62'), findsNothing);

    // 社团为标题下方灰字，而不是 WorkMetaPills 里的 pill。
    expect(find.text(work.displayCircle), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(WorkMetaPills),
        matching: find.text(work.displayCircle),
      ),
      findsNothing,
    );
    // 其它 pill 保持不变：年龄分级与中文字幕仍在。
    expect(
      find.descendant(
        of: find.byType(WorkMetaPills),
        matching: find.text('全年龄'),
      ),
      findsOneWidget,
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
    expect(find.text('无糖可乐'), findsOneWidget);
  });

  testWidgets('卡片硬约束：系统超大字号下编号与日期不重叠、不截断', (tester) async {
    final work = TestData.work(0);
    await pumpCard(tester, work, textScale: 2.5);
    expect(tester.takeException(), isNull, reason: '不得出现 Row overflow');

    final workNoFinder = find.byKey(ValueKey('work-card-workno-${work.id}'));
    final dateFinder = find.byKey(ValueKey('work-card-date-${work.id}'));
    expect(workNoFinder, findsOneWidget);
    expect(dateFinder, findsOneWidget);

    final cardRect = tester.getRect(cardFinder());
    final workNoRect = tester.getRect(workNoFinder);
    final dateRect = tester.getRect(dateFinder);
    // 编号在左、日期在右，二者绝不重叠；且都收在卡片内容区内。
    expect(
      workNoRect.right,
      lessThanOrEqualTo(dateRect.left + 0.5),
      reason: '编号与日期不得相撞',
    );
    expect(workNoRect.left, greaterThanOrEqualTo(cardRect.left));
    expect(dateRect.right, lessThanOrEqualTo(cardRect.right));
    // 不截断：单行文本没有触发 maxLines 截断。
    expect(
      tester.renderObject<RenderParagraph>(workNoFinder).didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.renderObject<RenderParagraph>(dateFinder).didExceedMaxLines,
      isFalse,
    );

    // 编号 / 日期实际渲染字号一致，且基础 11sp 的放大幅度封顶 1.2×。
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
    expect(workNoSize!, greaterThan(0));
    expect(
      workNoSize,
      lessThanOrEqualTo(11 * 1.2 + 0.01),
      reason: '编号 / 日期属于辅助小字，最大只允许放大到 1.2 倍',
    );
  });

  testWidgets('卡片硬约束：窄卡片 + 超大字号时等比缩小而不越界', (tester) async {
    final work = TestData.work(0);
    await pumpCard(tester, work, textScale: 3.0, width: 120);
    expect(tester.takeException(), isNull);

    final workNoFinder = find.byKey(ValueKey('work-card-workno-${work.id}'));
    final dateFinder = find.byKey(ValueKey('work-card-date-${work.id}'));
    final cardRect = tester.getRect(cardFinder());
    final workNoRect = tester.getRect(workNoFinder);
    final dateRect = tester.getRect(dateFinder);
    expect(workNoRect.right, lessThanOrEqualTo(dateRect.left + 0.5));
    expect(workNoRect.left, greaterThanOrEqualTo(cardRect.left));
    expect(dateRect.right, lessThanOrEqualTo(cardRect.right));
    expect(find.text(work.workNo), findsOneWidget);
    expect(find.text('2026-10-01'), findsOneWidget);
    // 窄卡片 + 超大字号下两侧仍共用同一个最终字号（一起缩小，不出现一大一小）。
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
    expect(workNoSize, dateSize);
    expect(workNoSize, greaterThan(0));
  });

  testWidgets('卡片：任意宽度 / 系统字号下编号与日期字号样式完全一致', (tester) async {
    final work = TestData.work(0);
    final cases = <({double width, double textScale})>[
      (width: 177, textScale: 1.0),
      (width: 177, textScale: 1.5),
      (width: 150, textScale: 2.5),
      (width: 120, textScale: 2.5),
      (width: 100, textScale: 3.0),
    ];
    for (final item in cases) {
      await pumpCard(
        tester,
        work,
        textScale: item.textScale,
        width: item.width,
      );
      final scheme = Theme.of(tester.element(cardFinder())).colorScheme;
      final workNoFinder = find.byKey(ValueKey('work-card-workno-${work.id}'));
      final dateFinder = find.byKey(ValueKey('work-card-date-${work.id}'));
      expect(workNoFinder, findsOneWidget);
      expect(dateFinder, findsOneWidget);

      final workNoText = tester.widget<Text>(workNoFinder);
      final dateText = tester.widget<Text>(dateFinder);
      expect(
        dateText.style?.fontSize,
        workNoText.style?.fontSize,
        reason: '宽度 ${item.width} / 字号 ${item.textScale} 下编号与日期字号必须一致',
      );
      expect(dateText.style?.height, workNoText.style?.height);
      expect(workNoText.style?.color, scheme.onSurfaceVariant);
      expect(dateText.style?.color, scheme.onSurfaceVariant);
      expect(workNoText.style!.fontSize!, greaterThan(0));
      expect(workNoText.style!.fontSize!, lessThanOrEqualTo(11 * 1.2 + 0.01));
      expect(tester.takeException(), isNull);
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
}
