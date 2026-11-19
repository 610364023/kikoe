import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../services/asr/asr_filetrans_models.dart';
import '../../services/asr/asr_provider.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';

/// ASR 歌词设置区块（紧凑版）。
///
/// 由设置页以「裸 tile 片段」的形式嵌入卡片容器，因此不套 Card / Scaffold。
///
/// 两种服务提供方：
/// - 阿里云百炼（默认）：非实时文件转写，支持模型选择与识别语言；
/// - OpenAI 兼容：保留旧配置（分段时长 / 并发转写数），以「旧配置」短标签区分。
///
/// 视觉约定：不显示灰色说明段落；模型名 / 地址 / Key 掩码 / 当前行长等
/// 数据统一收进行尾，控件本身保持不变（含 `asr-setting-*` 测试键）。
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
          leading: Icon(
            asr.configured
                ? Icons.verified_rounded
                : Icons.error_outline_rounded,
            color: asr.configured
                ? theme.colorScheme.primary
                : theme.colorScheme.error,
          ),
          title: const Text('ASR 服务提供方'),
          trailing: SizedBox(
            width: 150,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<AsrProvider>(
                isExpanded: true,
                value: asr.provider,
                borderRadius: AppRadius.radiusMd,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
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
        const Divider(),
        ListTile(
          leading: const Icon(Icons.link_rounded),
          title: const Text('服务地址'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  _hostLabel(asr.baseUrl),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: asr.baseUrl.trim().isEmpty
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _editBaseUrl(context, asr),
                style: _compactTextButtonStyle,
                child: const Text('编辑'),
              ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.key_rounded),
          title: Text('${asr.provider.label} API Key'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Text(
                  asr.maskedApiKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color:
                        asr.apiKey == null || asr.apiKey!.trim().isEmpty
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _editApiKey(context, asr),
                style: _compactTextButtonStyle,
                child: const Text('设置'),
              ),
              if (asr.apiKey != null && asr.apiKey!.isNotEmpty)
                IconButton(
                  tooltip: '清除 API Key',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _clearApiKey(context, asr),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                ),
            ],
          ),
        ),
        const Divider(),
        if (isDashscope)
          ..._buildDashscopeOptions(context, asr)
        else
          ..._buildLegacyOpenAiOptions(context, asr, models),
      ],
    );
  }

  /// 完整地址太宽，行尾只展示主机名（完整值在编辑弹窗中）。
  static String _hostLabel(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '未设置';
    final uri = Uri.tryParse(value);
    return (uri?.host.isNotEmpty ?? false) ? uri!.host : value;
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
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                model.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        onTap: () => _pickFiletransModel(context, asr),
      ),
      const Divider(),
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.translate_rounded),
            title: const Text('识别语言'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final option in AsrLanguageOptions.all)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: asr.languageHint == option.code,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) => asr.setLanguageHint(option.code),
                  ),
              ],
            ),
          ),
        ],
      ),
      const Divider(),
      SwitchListTile(
        secondary: const Icon(Icons.save_outlined),
        title: const Text('自动保存生成结果'),
        value: asr.autoSave,
        onChanged: asr.setAutoSave,
      ),
      const Divider(),
      SwitchListTile(
        key: const ValueKey<String>('asr-setting-split'),
        secondary: const Icon(Icons.wrap_text_rounded),
        title: const Text('长句自动拆分'),
        value: asr.splitLongLines,
        onChanged: asr.setSplitLongLines,
      ),
      if (asr.splitLongLines) ...[
        const Divider(),
        ListTile(
          key: const ValueKey<String>('asr-setting-max-line'),
          leading: const Icon(Icons.straighten_rounded),
          title: const Text('单行最大长度'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${asr.maxLineChars} 个单位',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          onTap: () => _pickMaxLineChars(context, asr),
        ),
      ],
      const Divider(),
      SwitchListTile(
        key: const ValueKey<String>('asr-setting-compress'),
        secondary: const Icon(Icons.compress_rounded),
        title: const Text('WAV 上传前压缩为 MP3'),
        value: asr.compressWavToMp3,
        onChanged: asr.setCompressWavToMp3,
      ),
      const SizedBox(height: 2),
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
                      '数值越大一行越长；ASMR 歌词建议 40–56。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              for (final value in const <int>[32, 40, 48, 56, 64, 72])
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
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Row(
          children: [
            Icon(
              Icons.history_rounded,
              size: 15,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              '旧配置',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
      ListTile(
        leading: const Icon(Icons.memory_rounded),
        title: const Text('识别模型'),
        trailing: SizedBox(
          width: 165,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: asr.model,
              borderRadius: AppRadius.radiusMd,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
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
      const Divider(),
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.translate_rounded),
            title: const Text('识别语言'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final option in AsrLanguageOptions.all)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: asr.language == option.code,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) => asr.setLanguage(option.code),
                  ),
              ],
            ),
          ),
        ],
      ),
      const Divider(),
      _SliderSetting(
        icon: Icons.timer_outlined,
        title: '分段时长',
        valueLabel: '${asr.chunkSeconds} 秒',
        value: asr.chunkSeconds.toDouble(),
        min: 60,
        max: 1800,
        divisions: 29,
        onChanged: (value) =>
            asr.setChunkSeconds(((value / 60).round() * 60).clamp(60, 1800)),
      ),
      const Divider(),
      _SliderSetting(
        icon: Icons.speed_rounded,
        title: '并发转写数',
        valueLabel: '${asr.concurrency} 个',
        value: asr.concurrency.toDouble(),
        min: 1,
        max: 4,
        divisions: 3,
        onChanged: (value) => asr.setConcurrency(value.round()),
      ),
      const Divider(),
      SwitchListTile(
        secondary: const Icon(Icons.save_outlined),
        title: const Text('自动保存生成结果'),
        value: asr.autoSave,
        onChanged: asr.setAutoSave,
      ),
      const SizedBox(height: 2),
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

/// 紧凑文字按钮（行尾「编辑 / 设置」）。
final ButtonStyle _compactTextButtonStyle = TextButton.styleFrom(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  minimumSize: const Size(0, 32),
  padding: const EdgeInsets.symmetric(horizontal: 8),
);

/// 滑杆设置行：标题 + 行尾当前值 + 紧凑滑块（无灰色说明）。
class _SliderSetting extends StatelessWidget {
  const _SliderSetting({
    required this.icon,
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final IconData icon;
  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          trailing: Text(
            valueLabel,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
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
