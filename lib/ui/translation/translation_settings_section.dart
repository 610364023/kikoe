import 'package:flutter/material.dart';

import '../../core/utils/format_utils.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_models.dart';
import '../../services/translation/translation_settings.dart';
import '../common/states.dart';
import 'translation_scope.dart';

/// 「翻译」设置区块（紧凑版）。
///
/// 由设置页以「裸 tile 片段」的形式嵌入卡片容器中，因此不套 Card / Scaffold。
/// 结构：总开关 → 各场景（渠道下拉 + 开关）→ 目标语言 → 思考等级 →
/// LLM Endpoint / 模型 / API Key → Bing / B站免费通道（含模型尺寸）→
/// 测试连接 → 翻译缓存。
///
/// 视觉约定：不再使用灰色说明段落；当前值（Endpoint 主机、Key 掩码、
/// 缓存条数 / 大小、测试结果）统一收进行尾，渠道名统一显示「LLM」
/// （内部持久化值仍是 `deepseek`，旧配置不受影响）。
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
      );
    }

    final modelOptions = <String>{
      ...TranslationSettings.presetModels,
      controller.model,
    }.toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          secondary: Icon(
            controller.hasAvailableChannel
                ? Icons.verified_rounded
                : Icons.error_outline_rounded,
            color: controller.hasAvailableChannel
                ? scheme.primary
                : scheme.error,
          ),
          title: const Text('启用 AI 翻译'),
          value: controller.enabled,
          onChanged: controller.setEnabled,
        ),
        const Divider(),
        // 各场景：一行「场景名 + 渠道下拉 + 开关」，不再逐行放灰色说明。
        for (final scene in TranslationScene.values) ...[
          _SceneProviderTile(scene: scene, controller: controller),
          const Divider(),
        ],
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: const Text('目标语言'),
          trailing: _valueText(
            context,
            controller.targetLanguage.label,
            color: scheme.onSurface,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final language in TranslationLanguage.values)
                ChoiceChip(
                  label: Text(language.label),
                  selected: controller.targetLanguage == language,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => controller.setTargetLanguage(language),
                ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.psychology_alt_outlined),
          title: const Text('思考等级'),
          trailing: SizedBox(
            width: 150,
            child: _ThinkingField(controller: controller),
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.link_rounded),
          title: const Text('LLM Endpoint'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _valueText(context, _endpointHost(controller.baseUrl)),
              TextButton(
                onPressed: () => _editEndpoint(context, controller),
                style: _compactTextButtonStyle,
                child: const Text('编辑'),
              ),
            ],
          ),
        ),
        const Divider(),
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
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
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
        const Divider(),
        ListTile(
          leading: const Icon(Icons.key_rounded),
          title: const Text('LLM API Key'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 92),
                child: _valueText(
                  context,
                  controller.configured ? controller.maskedApiKey : '未设置',
                  color: controller.configured
                      ? scheme.onSurfaceVariant
                      : scheme.error,
                ),
              ),
              TextButton(
                onPressed: () => _editApiKey(context, controller),
                style: _compactTextButtonStyle,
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
        const Divider(),
        const ListTile(
          leading: Icon(Icons.cloud_outlined),
          title: Text('Bing 免费通道'),
        ),
        const Divider(),
        const ListTile(
          leading: Icon(Icons.live_tv_rounded),
          title: Text('哔哩哔哩免费通道'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '模型尺寸',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final size in BilibiliModelSize.values)
                ChoiceChip(
                  key: Key('translation-bilibili-model-${size.name}'),
                  label: Text('${size.label} · ${size.tag}'),
                  selected: controller.bilibiliModel == size,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => controller.setBilibiliModel(size),
                ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.wifi_tethering_rounded),
          title: const Text('测试连接'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (controller.testMessage != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: _valueText(context, controller.testMessage!),
                ),
              if (controller.testMessage != null) const SizedBox(width: 2),
              controller.testing
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    )
                  : TextButton(
                      onPressed: () => _testConnection(context, controller),
                      style: _compactTextButtonStyle,
                      child: const Text('测试'),
                    ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.cached_rounded),
          title: const Text('翻译缓存'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _valueText(
                context,
                '${controller.cacheCount} 条 · '
                '${FormatUtils.bytes(controller.cacheBytes)}',
              ),
              const SizedBox(width: 2),
              TextButton(
                onPressed: controller.cacheCount == 0
                    ? null
                    : () => _clearCache(context, controller),
                style: _compactTextButtonStyle,
                child: const Text('清空'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 文案 / 小组件
  // ---------------------------------------------------------------------------

  /// Endpoint 只展示主机名，完整地址在编辑弹窗里查看 / 修改。
  static String _endpointHost(String baseUrl) {
    final uri = Uri.tryParse(baseUrl);
    final host = uri?.host ?? '';
    return host.isEmpty ? baseUrl : host;
  }

  static Widget _valueText(
    BuildContext context,
    String value, {
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: color ?? scheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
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

/// 紧凑文字按钮（行尾「编辑 / 设置 / 测试 / 清空」）。
final ButtonStyle _compactTextButtonStyle = TextButton.styleFrom(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  minimumSize: const Size(0, 32),
  padding: const EdgeInsets.symmetric(horizontal: 8),
);

/// 单个场景的一行设置：场景名 + 渠道下拉 + 开关。
class _SceneProviderTile extends StatelessWidget {
  const _SceneProviderTile({required this.scene, required this.controller});

  final TranslationScene scene;
  final TranslationController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonHideUnderline(
            child: DropdownButton<TranslationProvider>(
              value: provider,
              isDense: true,
              borderRadius: BorderRadius.circular(12),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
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
          const SizedBox(width: 2),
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

/// 思考等级自由文本框（行尾紧凑输入框）：失焦 / 回车时保存，非法字符内联报错。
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
      setState(() => _error = '仅支持字母、数字与 - _ .');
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
      textAlign: TextAlign.end,
      onSubmitted: (_) => _commit(),
      style: theme.textTheme.bodyMedium,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'none / low / high',
        errorText: _error,
        errorMaxLines: 2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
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
