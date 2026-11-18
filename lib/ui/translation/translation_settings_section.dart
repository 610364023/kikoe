import 'package:flutter/material.dart';

import '../../core/utils/format_utils.dart';
import '../../services/translation/translation_client.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_models.dart';
import '../../services/translation/translation_settings.dart';
import '../common/states.dart';
import 'translation_scope.dart';

/// 「翻译」设置区块。
///
/// 由设置页以「裸 tile 片段」的形式嵌入卡片容器中，因此不套 Card / Scaffold。
/// 包含：总开关、各场景「启用开关 + 渠道下拉」、目标语言、思考等级（文本框）、
/// LLM Endpoint / 模型 / API Key、Bing / 哔哩哔哩免费通道（含模型尺寸）、
/// 测试连接、缓存统计与清空。
///
/// 文案保持精简：渠道名统一显示「LLM」（内部持久化值仍是 `deepseek`，
/// 旧配置不受影响），Endpoint / Key / 缓存等细节放在弹窗与状态行里。
class TranslationSettingsSection extends StatelessWidget {
  const TranslationSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = maybeTranslationController(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (controller == null) {
      return const ListTile(
        leading: Icon(Icons.translate_rounded),
        title: Text('翻译服务'),
        subtitle: Text('尚未初始化（应用未注入 TranslationController）'),
      );
    }

    final modelOptions = <String>{
      ...TranslationSettings.presetModels,
      controller.model,
    }.toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(
            controller.hasAvailableChannel
                ? Icons.verified_rounded
                : Icons.error_outline_rounded,
            color: controller.hasAvailableChannel
                ? scheme.primary
                : scheme.error,
          ),
          title: Text(_statusTitle(controller)),
          subtitle: Text(_statusSubtitle(controller)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.translate_rounded),
          title: const Text('启用 AI 翻译'),
          subtitle: const Text('已是目标语言的文本自动跳过'),
          value: controller.enabled,
          onChanged: controller.setEnabled,
        ),
        // 各场景：一行「开关 + 渠道下拉」（默认 LLM，可单独切到 Bing 免费）。
        for (final scene in TranslationScene.values)
          _SceneProviderTile(scene: scene, controller: controller),
        const SizedBox(height: 4),
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: const Text('目标语言'),
          subtitle: Text(controller.targetLanguage.label),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final language in TranslationLanguage.values)
                ChoiceChip(
                  label: Text(language.label),
                  selected: controller.targetLanguage == language,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => controller.setTargetLanguage(language),
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.psychology_alt_outlined),
          title: const Text('思考等级'),
          subtitle: const Text('仅 LLM 渠道，映射 reasoning_effort'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _ThinkingField(controller: controller),
        ),
        const SizedBox(height: 4),
        ListTile(
          leading: const Icon(Icons.link_rounded),
          title: const Text('LLM Endpoint'),
          subtitle: Text(
            TranslationClient.chatEndpoint(controller.baseUrl),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          trailing: TextButton(
            onPressed: () => _editEndpoint(context, controller),
            child: const Text('编辑'),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.memory_rounded),
          title: const Text('模型'),
          trailing: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: modelOptions.contains(controller.model)
                  ? controller.model
                  : TranslationSettings.defaultModel,
              isDense: true,
              borderRadius: BorderRadius.circular(12),
              items: [
                for (final model in modelOptions)
                  DropdownMenuItem(value: model, child: Text(model)),
              ],
              onChanged: (value) {
                if (value == null) return;
                controller.setModel(value);
              },
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.key_rounded),
          title: const Text('LLM API Key'),
          subtitle: Text(
            controller.configured ? controller.maskedApiKey : '未设置（LLM 渠道需要）',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () => _editApiKey(context, controller),
                child: const Text('设置'),
              ),
              if (controller.configured)
                IconButton(
                  tooltip: '清除 API Key',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _clearApiKey(context, controller),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('Bing 免费通道'),
          subtitle: const Text('无需 Key，可在上方把任意场景切为 Bing'),
        ),
        ListTile(
          leading: const Icon(Icons.live_tv_rounded),
          title: const Text('哔哩哔哩免费通道'),
          subtitle: const Text('B站 Index-Translate · 无需 Key · 支持文本与图片翻译'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '模型尺寸',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final size in BilibiliModelSize.values)
                    ChoiceChip(
                      key: Key('translation-bilibili-model-${size.name}'),
                      label: Text('${size.label} · ${size.tag}'),
                      selected: controller.bilibiliModel == size,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => controller.setBilibiliModel(size),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${controller.bilibiliModel.description}；'
                '任一场景渠道切到「B站」后生效，图片翻译默认使用该通道。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.wifi_tethering_rounded),
          title: const Text('测试连接'),
          subtitle: Text(
            controller.testMessage ?? '探测 LLM（已配置时）、Bing 与哔哩哔哩免费通道',
          ),
          trailing: controller.testing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : TextButton(
                  onPressed: () => _testConnection(context, controller),
                  child: const Text('测试'),
                ),
        ),
        ListTile(
          leading: const Icon(Icons.cached_rounded),
          title: const Text('翻译缓存'),
          subtitle: Text(
            '${controller.cacheCount} 条 · ${FormatUtils.bytes(controller.cacheBytes)}',
          ),
          trailing: TextButton(
            onPressed: controller.cacheCount == 0
                ? null
                : () => _clearCache(context, controller),
            child: const Text('清空'),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 文案
  // ---------------------------------------------------------------------------

  String _statusTitle(TranslationController controller) {
    if (!controller.ready) return '正在初始化…';
    if (!controller.enabled) return 'AI 翻译已关闭';
    return controller.hasAvailableChannel ? 'AI 翻译已就绪' : '翻译渠道未就绪';
  }

  String _statusSubtitle(TranslationController controller) {
    if (!controller.ready) return '正在读取翻译设置与缓存';
    if (!controller.enabled) return '所有位置显示原文';
    final llm = controller.configured ? 'LLM 已配置' : 'LLM 未配置 Key';
    int sceneCount(TranslationProvider provider) => TranslationScene.values
        .where(
          (scene) =>
              controller.isSceneEnabled(scene) &&
              controller.providerFor(scene) == provider,
        )
        .length;
    final bing = sceneCount(TranslationProvider.bing);
    final bilibili = sceneCount(TranslationProvider.bilibili);
    return '$llm · Bing 可用（$bing 个场景）· B站 可用（$bilibili 个场景）';
  }

  // ---------------------------------------------------------------------------
  // 操作
  // ---------------------------------------------------------------------------

  Future<void> _testConnection(
    BuildContext context,
    TranslationController controller,
  ) async {
    final ok = await controller.testConnection();
    if (!context.mounted) return;
    showSnack(context, ok ? '所有渠道连接正常' : '部分渠道连接失败', error: !ok);
  }

  Future<void> _editEndpoint(
    BuildContext context,
    TranslationController controller,
  ) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _EndpointDialog(initial: controller.baseUrl),
    );
    if (value == null || !context.mounted) return;
    controller.setBaseUrl(value);
    showSnack(context, '已保存 LLM Endpoint');
  }

  Future<void> _editApiKey(
    BuildContext context,
    TranslationController controller,
  ) async {
    final value = await _promptSecret(
      context,
      title: 'LLM API Key',
      hint: 'sk-...',
      helper: '仅保存在本机安全存储，不会上传到服务器',
    );
    if (value == null || !context.mounted) return;
    if (value.trim().isEmpty) {
      showSnack(context, 'API Key 不能为空', error: true);
      return;
    }
    await controller.setApiKey(value);
    if (!context.mounted) return;
    showSnack(context, 'API Key 已保存到安全存储');
  }

  Future<void> _clearApiKey(
    BuildContext context,
    TranslationController controller,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除 API Key'),
        content: const Text('清除后使用 LLM 渠道的场景会回退为原文，需要重新填写才能继续使用。'),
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
    await controller.clearApiKey();
    if (!context.mounted) return;
    showSnack(context, '已清除 API Key');
  }

  Future<void> _clearCache(
    BuildContext context,
    TranslationController controller,
  ) async {
    final count = controller.cacheCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空翻译缓存'),
        content: Text('将删除本机保存的 $count 条译文缓存，之后再次打开会重新请求翻译。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await controller.clearCache();
    if (!context.mounted) return;
    showSnack(context, '翻译缓存已清空');
  }

  Future<String?> _promptSecret(
    BuildContext context, {
    required String title,
    required String hint,
    String? helper,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(hintText: hint, helperText: helper),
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

/// 单个场景的一行设置：开关 + 渠道下拉。
class _SceneProviderTile extends StatelessWidget {
  const _SceneProviderTile({required this.scene, required this.controller});

  final TranslationScene scene;
  final TranslationController controller;

  @override
  Widget build(BuildContext context) {
    var provider = controller.providerFor(scene);
    // 图片翻译只有哔哩哔哩（视觉）渠道支持；异常旧配置回退展示为哔哩哔哩。
    if (scene == TranslationScene.image && !provider.supportsImage) {
      provider = TranslationProvider.bilibili;
    }
    final options = scene == TranslationScene.image
        ? const <TranslationProvider>[TranslationProvider.bilibili]
        : TranslationProvider.values;
    return ListTile(
      leading: Icon(_icon),
      title: Text(scene.label),
      subtitle: Text(scene.description),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonHideUnderline(
            child: DropdownButton<TranslationProvider>(
              value: provider,
              isDense: true,
              borderRadius: BorderRadius.circular(12),
              items: [
                for (final item in options)
                  DropdownMenuItem(
                    value: item,
                    child: Text(_providerLabel(item)),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                controller.setSceneProvider(scene, value);
              },
            ),
          ),
          const SizedBox(width: 4),
          Switch(
            value: controller.isSceneEnabled(scene),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (value) => controller.setSceneEnabled(scene, value),
          ),
        ],
      ),
    );
  }

  static String _providerLabel(TranslationProvider provider) =>
      switch (provider) {
        TranslationProvider.deepseek => 'LLM',
        TranslationProvider.bing => 'Bing',
        TranslationProvider.bilibili => 'B站',
      };

  IconData get _icon => switch (scene) {
    TranslationScene.title => Icons.title_rounded,
    TranslationScene.fileName => Icons.audio_file_outlined,
    TranslationScene.playlistTrack => Icons.queue_music_rounded,
    TranslationScene.document => Icons.article_outlined,
    TranslationScene.lyrics => Icons.music_note_rounded,
    TranslationScene.image => Icons.image_outlined,
  };
}

/// 思考等级自由文本框：失焦 / 回车时保存，非法字符给出内联错误提示。
class _ThinkingField extends StatefulWidget {
  const _ThinkingField({required this.controller});

  final TranslationController controller;

  @override
  State<_ThinkingField> createState() => _ThinkingFieldState();
}

class _ThinkingFieldState extends State<_ThinkingField> {
  /// 与服务端 `reasoning_effort` 兼容的简单 token：字母 / 数字 / - _ .
  static final RegExp _allowed = RegExp(r'^[A-Za-z0-9_.-]{1,40}$');

  late final TextEditingController _text;
  late final FocusNode _focus;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.controller.thinking);
    _focus = FocusNode()..addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _ThinkingField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus) _syncFromController();
  }

  void _syncFromController() {
    final current = widget.controller.thinking;
    if (_text.text != current) _text.text = current;
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) _commit();
  }

  void _commit() {
    if (!mounted) return;
    final raw = _text.text.trim();
    final value = raw.isEmpty ? TranslationSettings.defaultThinking : raw;
    if (!_allowed.hasMatch(value)) {
      setState(() => _error = '仅支持字母、数字与 - _ .，例如 none / low / high');
      return;
    }
    final changed = value != widget.controller.thinking;
    if (changed) widget.controller.setThinking(value);
    if (_text.text != value) _text.text = value;
    if (_error != null) setState(() => _error = null);
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      key: const Key('translation-thinking-field'),
      controller: _text,
      focusNode: _focus,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (_) => _commit(),
      style: theme.textTheme.bodyMedium,
      decoration: InputDecoration(
        isDense: true,
        helperText: '可填 none / low / medium / high 或服务商自定义值',
        helperMaxLines: 2,
        errorText: _error,
        errorMaxLines: 2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 10,
        ),
      ),
    );
  }
}

/// Endpoint 编辑弹窗：允许填 Base URL 或完整 `/chat/completions` 地址，
/// 保存前做协议 / 主机名校验并归一化为 Base URL。
class _EndpointDialog extends StatefulWidget {
  const _EndpointDialog({required this.initial});

  final String initial;

  @override
  State<_EndpointDialog> createState() => _EndpointDialogState();
}

class _EndpointDialogState extends State<_EndpointDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );
  String? _error;

  void _submit() {
    final raw = _text.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请输入 Endpoint');
      return;
    }
    final hasScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(raw);
    if (!hasScheme || RegExp(r'\s').hasMatch(raw)) {
      setState(() => _error = '请输入 http(s):// 开头的完整地址，不要带空格');
      return;
    }
    final normalized = TranslationSettings.normalizeBaseUrl(raw);
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty || uri.hasQuery || uri.hasFragment) {
      setState(() => _error = '请输入 http(s):// 开头的完整地址，不要带查询参数');
      return;
    }
    Navigator.of(context).pop(normalized);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('LLM Endpoint'),
      content: TextField(
        controller: _text,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.url,
        onSubmitted: (_) => _submit(),
        style: Theme.of(context).textTheme.bodyMedium,
        decoration: InputDecoration(
          hintText: TranslationSettings.defaultBaseUrl,
          helperText:
              '任意 OpenAI Chat Completions 兼容地址；可带 /v1，'
              '无需填写 /chat/completions（默认 DeepSeek，自动拼接）',
          helperMaxLines: 3,
          errorText: _error,
          errorMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
