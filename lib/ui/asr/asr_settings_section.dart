import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../services/asr/asr_filetrans_models.dart';
import '../../services/asr/asr_provider.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';

/// ASR 歌词设置区块。
///
/// 由设置页以「裸 tile 片段」的形式嵌入卡片容器，因此不套 Card / Scaffold。
///
/// 两种服务提供方：
/// - 阿里云百炼（默认）：非实时文件转写，支持模型选择与识别语言；
/// - OpenAI 兼容：保留旧配置（分段时长 / 并发转写数），标注为旧配置。
class AsrSettingsSection extends StatelessWidget {
  const AsrSettingsSection({super.key});

  static const List<String> _openaiModelOptions = [
    'whisper-1',
    'whisper-large-v3',
    'whisper-large-v3-turbo',
    'gpt-4o-transcribe',
    'gpt-4o-mini-transcribe',
    'Systran/faster-whisper-large-v3',
  ];

  @override
  Widget build(BuildContext context) {
    final asr = context.watch<AsrState>();
    final theme = Theme.of(context);
    final isDashscope = asr.isDashscope;
    final baseOptions = _openaiModelOptions;
    final models = <String>[
      ...baseOptions,
      if (!baseOptions.contains(asr.model)) asr.model,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('ASR 服务提供方'),
          subtitle: Text(
            isDashscope
                ? '阿里云百炼 · 非实时文件转写'
                : 'OpenAI 兼容（whisper / faster-whisper-server 等）',
          ),
          trailing: SizedBox(
            width: 150,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<AsrProvider>(
                isExpanded: true,
                value: asr.provider,
                borderRadius: AppRadius.radiusMd,
                items: [
                  for (final provider in AsrProvider.values)
                    DropdownMenuItem(
                      value: provider,
                      child: Text(provider.label),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  asr.setProvider(value);
                },
              ),
            ),
          ),
        ),
        ListTile(
          leading: Icon(
            asr.configured
                ? Icons.verified_rounded
                : Icons.error_outline_rounded,
            color: asr.configured
                ? theme.colorScheme.primary
                : theme.colorScheme.error,
          ),
          title: Text(
            asr.configured
                ? '${asr.provider.label}已配置'
                : '${asr.provider.label}未配置',
          ),
          subtitle: Text(
            asr.configured
                ? '生成能力可用，可在作品/播放器页触发 ASR 歌词'
                : '填写服务地址与 API Key 后即可生成歌词',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.link_rounded),
          title: const Text('服务地址'),
          subtitle: Text(
            asr.baseUrl.isEmpty
                ? (isDashscope
                      ? AsrProviderDefaults.dashscopeBaseUrl
                      : '未设置（OpenAI 兼容 /v1 基址）')
                : asr.baseUrl,
          ),
          trailing: TextButton(
            onPressed: () => _editBaseUrl(context, asr),
            child: const Text('编辑'),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.key_rounded),
          title: Text('${asr.provider.label} API Key'),
          subtitle: Text(
            asr.usingDebugApiKey
                ? '${asr.maskedApiKey}（来自 --dart-define 调试兜底）'
                : asr.maskedApiKey,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () => _editApiKey(context, asr),
                child: const Text('设置'),
              ),
              if (asr.apiKey != null && asr.apiKey!.isNotEmpty)
                IconButton(
                  tooltip: '清除 API Key',
                  onPressed: () => _clearApiKey(context, asr),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                ),
            ],
          ),
        ),
        if (isDashscope)
          ..._buildDashscopeOptions(context, asr)
        else
          ..._buildLegacyOpenAiOptions(context, asr, models),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 百炼（非实时文件转写）
  // ---------------------------------------------------------------------------

  List<Widget> _buildDashscopeOptions(BuildContext context, AsrState asr) {
    final theme = Theme.of(context);
    final model = AsrFiletransModel.byId(asr.filetransModel);
    return [
      ListTile(
        leading: const Icon(Icons.memory_rounded),
        title: const Text('识别模型'),
        subtitle: Text(
          '${model.name}\n${model.summary}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _pickFiletransModel(context, asr),
      ),
      ListTile(
        leading: const Icon(Icons.translate_rounded),
        title: const Text('识别语言'),
        subtitle: const Text('ASMR 场景建议日语，自动检测可能降低准确率'),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in AsrLanguageOptions.all)
              ChoiceChip(
                label: Text(option.label),
                selected: asr.languageHint == option.code,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => asr.setLanguageHint(option.code),
              ),
          ],
        ),
      ),
      SwitchListTile(
        secondary: const Icon(Icons.save_outlined),
        title: const Text('自动保存生成结果'),
        subtitle: const Text('写入本地歌词缓存（LRC + SRT）'),
        value: asr.autoSave,
        onChanged: asr.setAutoSave,
      ),
      SwitchListTile(
        key: const ValueKey<String>('asr-setting-split'),
        secondary: const Icon(Icons.wrap_text_rounded),
        title: const Text('长句自动拆分'),
        subtitle: const Text('按标点、字级时间戳、词间间隔与最大行长拆成多行，避免整段挤成一行'),
        value: asr.splitLongLines,
        onChanged: asr.setSplitLongLines,
      ),
      if (asr.splitLongLines)
        ListTile(
          key: const ValueKey<String>('asr-setting-max-line'),
          leading: const Icon(Icons.straighten_rounded),
          title: const Text('单行最大长度'),
          subtitle: const Text('中日文按 1 字 = 1 计，拉丁字母按 0.5 计'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${asr.maxLineChars} 个单位',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
          onTap: () => _pickMaxLineChars(context, asr),
        ),
      SwitchListTile(
        key: const ValueKey<String>('asr-setting-compress'),
        secondary: const Icon(Icons.compress_rounded),
        title: const Text('WAV 上传前压缩为 MP3'),
        subtitle: const Text('本地压缩后再上传，显著减少上传时间与流量（仅 wav 音频；失败时自动直接上传原文件）'),
        value: asr.compressWavToMp3,
        onChanged: asr.setCompressWavToMp3,
      ),

      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
        child: Text(
          '音频先上传到阿里云临时存储再异步识别，最长 12 小时 / 2GB；'
          '生成后可在播放页手动翻译单份歌词，进度见「档案 → ASR 任务」。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ];
  }

  Future<void> _pickMaxLineChars(BuildContext context, AsrState asr) async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final current = asr.maxLineChars;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('单行最大长度', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      '数值越大一行越长；ASMR 歌词建议 20–28。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              for (final value in const <int>[16, 20, 24, 28, 32, 40])
                ListTile(
                  key: ValueKey<String>('asr-max-line-$value'),
                  leading: Icon(
                    value == current
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: value == current
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(
                    '$value 个单位',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: () => Navigator.of(sheetContext).pop(value),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (selected == null) return;
    asr.setMaxLineChars(selected);
  }

  Future<void> _pickFiletransModel(BuildContext context, AsrState asr) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final current = asr.filetransModel;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 20),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('选择识别模型', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      '百炼非实时文件转写模型，均支持 12 小时 / 2GB 与句级时间戳',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              for (final option in AsrFiletransModel.all)
                ListTile(
                  leading: Icon(
                    option.id == current
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: option.id == current
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(
                    option.name,
                    maxLines: null,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('${option.summary}\n${option.id}'),
                  isThreeLine: true,
                  onTap: () => Navigator.of(sheetContext).pop(option.id),
                ),
            ],
          ),
        );
      },
    );
    if (selected == null || selected.isEmpty) return;
    asr.setFiletransModel(selected);
    if (!context.mounted) return;
    showSnack(context, '已切换识别模型：${AsrFiletransModel.byId(selected).name}');
  }

  // ---------------------------------------------------------------------------
  // OpenAI 兼容（旧配置）
  // ---------------------------------------------------------------------------

  List<Widget> _buildLegacyOpenAiOptions(
    BuildContext context,
    AsrState asr,
    List<String> models,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        child: Row(
          children: [
            Icon(
              Icons.history_rounded,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              '旧配置：仅适用于 OpenAI 兼容语音识别服务',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      ListTile(
        leading: const Icon(Icons.memory_rounded),
        title: const Text('识别模型'),
        subtitle: const Text('需与所配服务支持的模型名一致'),
        trailing: SizedBox(
          width: 165,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: asr.model,
              borderRadius: AppRadius.radiusMd,
              items: [
                for (final model in models)
                  DropdownMenuItem(
                    value: model,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(model),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                asr.setModel(value);
              },
            ),
          ),
        ),
      ),
      const ListTile(
        leading: Icon(Icons.translate_rounded),
        title: Text('识别语言'),
        subtitle: Text('指定语言通常比自动检测更准确'),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in AsrLanguageOptions.all)
              ChoiceChip(
                label: Text(option.label),
                selected: asr.language == option.code,
                onSelected: (_) => asr.setLanguage(option.code),
              ),
          ],
        ),
      ),
      _SliderSetting(
        icon: Icons.timer_outlined,
        title: '分段时长',
        subtitle: '长音频按该时长切分后并发转写',
        valueLabel: '${asr.chunkSeconds} 秒',
        value: asr.chunkSeconds.toDouble(),
        min: 60,
        max: 1800,
        divisions: 29,
        onChanged: (value) =>
            asr.setChunkSeconds(((value / 60).round() * 60).clamp(60, 1800)),
      ),
      _SliderSetting(
        icon: Icons.speed_rounded,
        title: '并发转写数',
        subtitle: '同时上传的分段数，过高可能限流',
        valueLabel: '${asr.concurrency} 个',
        value: asr.concurrency.toDouble(),
        min: 1,
        max: 4,
        divisions: 3,
        onChanged: (value) => asr.setConcurrency(value.round()),
      ),
      SwitchListTile(
        secondary: const Icon(Icons.save_outlined),
        title: const Text('自动保存生成结果'),
        subtitle: const Text('写入本地歌词缓存'),
        value: asr.autoSave,
        onChanged: asr.setAutoSave,
      ),

      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
        child: Text(
          '旧配置：需自备 OpenAI 兼容语音识别服务（Whisper API、'
          'faster-whisper-server 等）；建议改用上面的百炼流程。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // 编辑服务地址 / API Key / 清除
  // ---------------------------------------------------------------------------

  Future<void> _editBaseUrl(BuildContext context, AsrState asr) async {
    final isDashscope = asr.isDashscope;
    final value = await _promptText(
      context,
      title: isDashscope ? '百炼服务地址' : 'ASR 服务地址',
      initial: asr.baseUrl,
      hint: isDashscope
          ? AsrProviderDefaults.dashscopeBaseUrl
          : 'https://api.openai.com/v1',
    );
    if (value == null || !context.mounted) return;
    if (value.isEmpty) {
      showSnack(context, '服务地址不能为空', error: true);
      return;
    }
    asr.setBaseUrl(value);
    showSnack(context, '已保存服务地址');
  }

  Future<void> _editApiKey(BuildContext context, AsrState asr) async {
    final isDashscope = asr.isDashscope;
    final value = await _promptText(
      context,
      title: isDashscope ? '百炼 API Key' : 'ASR API Key',
      initial: '',
      hint: isDashscope ? 'sk-...（阿里云百炼控制台 API-KEY）' : 'sk-...',
      obscure: true,
    );
    if (value == null || !context.mounted) return;
    if (value.isEmpty) {
      showSnack(context, 'API Key 不能为空', error: true);
      return;
    }
    await asr.setAsrApiKey(value);
    if (!context.mounted) return;
    showSnack(context, 'API Key 已保存到安全存储');
  }

  Future<void> _clearApiKey(BuildContext context, AsrState asr) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除 API Key'),
        content: Text(
          '清除 ${asr.provider.label} 的 API Key 后，需要重新填写才能继续生成歌词，确定继续吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await asr.clearAsrApiKey();
    if (!context.mounted) return;
    showSnack(context, '已清除 API Key');
  }

  Future<String?> _promptText(
    BuildContext context, {
    required String title,
    required String initial,
    String? hint,
    bool obscure = false,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }
}

class _SliderSetting extends StatelessWidget {
  const _SliderSetting({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: Text(valueLabel),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
