import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/asr/asr_provider.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';

/// ASR 歌词设置区块。
///
/// 由设置页以“裸 tile 片段”的形式嵌入卡片容器中，因此不套 Card / Scaffold。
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

  static const List<String> _dashscopeModelOptions = [
    AsrProviderDefaults.dashscopeModel,
    'qwen-audio-asr',
    'qwen-audio-turbo-latest',
  ];

  static const List<({String value, String label})> _languageOptions = [
    (value: 'ja', label: '日语'),
    (value: 'zh', label: '中文'),
    (value: 'en', label: '英语'),
    (value: 'auto', label: '自动'),
  ];

  @override
  Widget build(BuildContext context) {
    final asr = context.watch<AsrState>();
    final theme = Theme.of(context);
    final isDashscope = asr.isDashscope;
    final baseOptions = isDashscope
        ? _dashscopeModelOptions
        : _openaiModelOptions;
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
                ? '阿里云百炼 · ${AsrProviderDefaults.dashscopeModel}'
                : 'OpenAI 兼容（whisper / faster-whisper-server 等）',
          ),
          trailing: SizedBox(
            width: 150,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<AsrProvider>(
                isExpanded: true,
                value: asr.provider,
                borderRadius: BorderRadius.circular(12),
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
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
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
        ListTile(
          leading: const Icon(Icons.memory_rounded),
          title: const Text('识别模型'),
          subtitle: Text(
            isDashscope
                ? '百炼语音识别模型，默认 ${AsrProviderDefaults.dashscopeModel}'
                : '需与所配服务支持的模型名一致',
          ),
          trailing: SizedBox(
            width: 165,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: asr.model,
                borderRadius: BorderRadius.circular(12),
                items: [
                  for (final model in models)
                    DropdownMenuItem(
                      value: model,
                      child: Text(
                        model,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
        if (!isDashscope) ...[
          ListTile(
            leading: const Icon(Icons.translate_rounded),
            title: const Text('识别语言'),
            subtitle: const Text('指定语言通常比自动检测更准确'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final option in _languageOptions)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: asr.language == option.value,
                    onSelected: (_) => asr.setLanguage(option.value),
                  ),
              ],
            ),
          ),
        ] else
          const ListTile(
            leading: Icon(Icons.translate_rounded),
            title: Text('识别语言'),
            subtitle: Text('百炼按音频自动识别语言，无需选择'),
          ),
        _SliderSetting(
          icon: Icons.timer_outlined,
          title: '分段时长',
          subtitle: isDashscope
              ? '百炼为整段识别，该设置仅对 OpenAI 兼容服务生效'
              : '长音频会按该时长切分后并发转写；服务端限制较严时可调小',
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
          subtitle: isDashscope
              ? '百炼为单次整段识别，该设置仅对 OpenAI 兼容服务生效'
              : '同时上传的分段数量，过高可能触发服务端限流',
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
          subtitle: const Text('生成完成后写入本地歌词缓存，可在播放器中显示'),
          value: asr.autoSave,
          onChanged: asr.setAutoSave,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Text(
            isDashscope
                ? '阿里云百炼（DashScope）qwen-audio 语音识别：在阿里云百炼控制台'
                      '开通模型并获取 API Key 后填入上方。音频会以 base64 整段发送'
                      '（单次 ≤10MB），识别文本与时间轴会自动合并为 LRC。'
                      '调试构建可用 --dart-define=DASHSCOPE_API_KEY 兜底，'
                      '该 Key 不会写入仓库或磁盘。'
                : '需要自备 OpenAI 兼容的语音识别服务（如 OpenAI Whisper API、'
                      'faster-whisper-server、各类兼容网关）。API Key 仅保存在本机'
                      '安全存储中，不会上传到其他地方；音频会分段发送到所配置的服务'
                      '进行识别。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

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



