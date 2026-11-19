import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/services/asr/asr_provider.dart';
import 'package:kikoe/ui/asr/asr_settings_section.dart';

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

  Future<void> pumpSection(WidgetTester tester) async {
    await setPhoneSurface(tester);
    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: ListView(children: const <Widget>[AsrSettingsSection()]),
        ),
      ),
    );
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 120);
  }

  testWidgets('百炼：紧凑展示提供方 / 模型 / 语言 / 自动保存', (tester) async {
    harness.asr.setProvider(AsrProvider.dashscope);
    await pumpSection(tester);

    expect(find.text('ASR 服务提供方'), findsOneWidget);
    final providerDropdown = tester.widget<DropdownButton<AsrProvider>>(
      find.byType(DropdownButton<AsrProvider>),
    );
    expect(providerDropdown.value, AsrProvider.dashscope);
    // 已配置状态只体现在行首图标，不再显示整段灰色说明。
    expect(find.textContaining('非实时文件转写'), findsNothing);

    expect(find.text('识别模型'), findsOneWidget);
    // 当前模型名放在行尾；长摘要只在选择弹层中出现。
    expect(find.textContaining('Qwen-Audio-ASR 3.1'), findsOneWidget);
    expect(find.text('识别语言'), findsOneWidget);
    for (final label in ['日语', '中文', '英语', '韩语', '自动']) {
      expect(find.text(label), findsOneWidget, reason: '缺少语言选项 $label');
    }
    // 敏感词开关已删除：设置页不再出现，程序内固定关闭。
    expect(find.text('使用百炼内置敏感词表'), findsNothing);
    expect(find.textContaining('敏感词'), findsNothing);
    expect(find.text('自动保存生成结果'), findsOneWidget);
    expect(find.text('长句自动拆分'), findsOneWidget);
    // 移除的旧说明段落不再出现。
    expect(find.textContaining('12 小时 / 2GB'), findsNothing);
    expect(find.textContaining('档案 → ASR 任务'), findsNothing);
    expect(find.textContaining('手动翻译'), findsNothing);
    // 百炼隐藏旧的分段时长 / 并发转写数滑杆。
    expect(find.text('分段时长'), findsNothing);
    expect(find.text('并发转写数'), findsNothing);
    // 已移除自动双语字幕开关。
    expect(find.byKey(const Key('asr-bilingual-switch')), findsNothing);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });

  testWidgets('旧存储中的敏感词开关键被忽略，不报错也不显示', (tester) async {
    harness.settings.setExtra('asrUseSystemSensitiveWordFilter', true);
    harness.asr.setProvider(AsrProvider.dashscope);
    await pumpSection(tester);

    expect(find.text('使用百炼内置敏感词表'), findsNothing);
    expect(find.textContaining('敏感词'), findsNothing);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });

  testWidgets('语言 ChoiceChip 切换并持久化', (tester) async {
    harness.asr.setProvider(AsrProvider.dashscope);
    await pumpSection(tester);

    expect(harness.asr.languageHint, 'ja');
    await tester.tap(find.text('中文'));
    await tester.pump();
    await pumpFrames(tester, count: 6);
    await settleRealAsync(tester, ms: 80);

    expect(harness.asr.languageHint, 'zh');
    await flushTimers(tester);
  });

  testWidgets('模型选择弹层：显示 name + summary + id，可选择其他模型', (tester) async {
    harness.asr.setProvider(AsrProvider.dashscope);
    await pumpSection(tester);

    await tester.tap(find.text('识别模型'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 120);

    expect(find.text('选择识别模型'), findsOneWidget);
    expect(find.text('Fun-ASR'), findsOneWidget);
    expect(
      find.textContaining('qwen-audio-3.1-asr-flash-filetrans'),
      findsOneWidget,
    );

    await tester.tap(find.text('Fun-ASR'));
    await pumpFrames(tester, count: 8);
    await settleRealAsync(tester, ms: 120);

    expect(harness.asr.filetransModel, 'fun-asr');
    expect(find.text('选择识别模型'), findsNothing);
    await flushTimers(tester);
  });

  testWidgets('长句拆分 / 单行最大长度 / WAV 压缩开关可切换并持久化', (tester) async {
    harness.asr.setProvider(AsrProvider.dashscope);
    await pumpSection(tester);

    final splitSwitch = find.byKey(
      const ValueKey<String>('asr-setting-split'),
    );
    await tester.scrollUntilVisible(
      splitSwitch,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(splitSwitch, findsOneWidget);
    expect(find.text('长句自动拆分'), findsOneWidget);
    expect(harness.asr.splitLongLines, isTrue);

    await tester.tap(splitSwitch);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(harness.asr.splitLongLines, isFalse);

    // 关闭后不显示单行最大长度项。
    expect(
      find.byKey(const ValueKey<String>('asr-setting-max-line')),
      findsNothing,
    );
    await tester.tap(splitSwitch);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(harness.asr.splitLongLines, isTrue);
    final maxLine = find.byKey(
      const ValueKey<String>('asr-setting-max-line'),
    );
    await tester.scrollUntilVisible(
      maxLine,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(maxLine, findsOneWidget);
    // 当前值收在行尾（例如「24 个单位」）。
    expect(find.textContaining('个单位'), findsWidgets);

    await tester.tap(maxLine);
    await pumpFrames(tester, count: 8);
    expect(find.text('单行最大长度'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('asr-max-line-28')));
    await pumpFrames(tester, count: 8);
    expect(harness.asr.maxLineChars, 28);

    final compress = find.byKey(
      const ValueKey<String>('asr-setting-compress'),
    );
    await tester.scrollUntilVisible(
      compress,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('WAV 上传前压缩为 MP3'), findsOneWidget);
    expect(harness.asr.compressWavToMp3, isTrue);
    await tester.tap(compress);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(harness.asr.compressWavToMp3, isFalse);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });

  testWidgets('OpenAI 兼容：显示旧配置滑杆，不再有长段说明', (tester) async {
    harness.asr.setProvider(AsrProvider.openai);
    await pumpSection(tester);

    expect(find.text('旧配置'), findsOneWidget);
    final providerDropdown = tester.widget<DropdownButton<AsrProvider>>(
      find.byType(DropdownButton<AsrProvider>),
    );
    expect(providerDropdown.value, AsrProvider.openai);
    expect(find.text('分段时长'), findsOneWidget);
    expect(find.text('并发转写数'), findsOneWidget);
    expect(find.text('使用百炼内置敏感词表'), findsNothing);
    expect(find.text('自动保存生成结果'), findsOneWidget);
    expect(find.textContaining('建议改用上面的百炼流程'), findsNothing);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });

  testWidgets('窄屏 360dp 下百炼 / OpenAI 布局均无溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    harness.asr.setProvider(AsrProvider.dashscope);
    await tester.pumpWidget(
      harness.app(
        Scaffold(
          body: ListView(children: const <Widget>[AsrSettingsSection()]),
        ),
      ),
    );
    await pumpFrames(tester, count: 10);
    await settleRealAsync(tester, ms: 120);
    expect(tester.takeException(), isNull);

    harness.asr.setProvider(AsrProvider.openai);
    await tester.pump();
    await pumpFrames(tester, count: 6);
    expect(tester.takeException(), isNull);
    await flushTimers(tester);
  });
}
