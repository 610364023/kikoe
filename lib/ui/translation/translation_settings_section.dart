import 'package:flutter/material.dart';

import '../../core/utils/format_utils.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_models.dart';
import '../../services/translation/translation_settings.dart';
import '../common/states.dart';
import 'translation_scope.dart';

/// 「翻译」设置区块。
///
/// 由设置页以「裸 tile 片段」的形式嵌入卡片容器中，因此不套 Card / Scaffold。
/// 包含：总开关、四场景开关、目标语言、思考等级、服务地址、模型、API Key、
/// 测试连接、缓存统计与清空。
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
            controller.configured
                ? Icons.verified_rounded
                : Icons.error_outline_rounded,
            color: controller.configured ? scheme.primary : scheme.error,
          ),
          title: Text(_statusTitle(controller)),
          subtitle: Text(_statusSubtitle(controller)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.translate_rounded),
          title: const Text('启用 AI 翻译'),
          subtitle: const Text('在标题 / 文件名 / 台本 / 歌词位置自动翻译，失败时显示原文'),
          value: controller.enabled,
          onChanged: controller.setEnabled,
        ),
        for (final scene in TranslationScene.values)
          SwitchListTile(
            secondary: Icon(_sceneIcon(scene)),
            title: Text(scene.label),
            subtitle: Text(scene.description),
            value: controller.isSceneEnabled(scene),
            onChanged: (value) => controller.setSceneEnabled(scene, value),
          ),
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: const Text('目标语言'),
          subtitle: Text('译文输出语言：${controller.targetLanguage.label}'),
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
                  onSelected: (_) => controller.setTargetLanguage(language),
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.psychology_alt_outlined),
          title: const Text('思考等级'),
          subtitle: Text(
            '${controller.thinking.label} · ${controller.thinking.description}',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final thinking in TranslationThinking.values)
                ChoiceChip(
                  label: Text(thinking.label),
                  selected: controller.thinking == thinking,
                  onSelected: (_) => controller.setThinking(thinking),
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.link_rounded),
          title: const Text('服务地址'),
          subtitle: Text(
            controller.baseUrl,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: TextButton(
            onPressed: () => _editBaseUrl(context, controller),
            child: const Text('编辑'),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.memory_rounded),
          title: const Text('模型'),
          subtitle: const Text('需与服务端支持的模型名一致'),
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
          title: const Text('API Key'),
          subtitle: Text(
            controller.maskedApiKey,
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
                  onPressed: () => _clearApiKey(context, controller),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.wifi_tethering_rounded),
          title: const Text('测试连接'),
          subtitle: Text(
            controller.testMessage ?? '调用 GET /models 验证服务地址、模型与 API Key',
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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Text(
            '翻译文本会发送到所配置的 DeepSeek 兼容服务（默认 api.deepseek.com）；'
            'API Key 仅保存在本机安全存储，不会写入日志。思考等级越高译文越稳定，'
            '但耗时与费用也越高（思考过程的 reasoning tokens 会计入用量）。'
            '调试时可用 --dart-define=DEEPSEEK_API_KEY=sk-... 作为默认 Key。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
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
    return controller.configured ? 'AI 翻译已就绪' : 'AI 翻译未配置';
  }

  String _statusSubtitle(TranslationController controller) {
    if (!controller.ready) return '正在读取翻译设置与缓存';
    if (!controller.enabled) {
      return '所有位置均显示原文；打开上方开关即可启用';
    }
    if (!controller.configured) {
      return '填写 API Key 后即可翻译标题 / 文件名 / 台本 / 歌词';
    }
    return '目标语言 ${controller.targetLanguage.label} · 模型 ${controller.model}';
  }

  IconData _sceneIcon(TranslationScene scene) => switch (scene) {
    TranslationScene.title => Icons.title_rounded,
    TranslationScene.fileName => Icons.audio_file_outlined,
    TranslationScene.document => Icons.article_outlined,
    TranslationScene.lyrics => Icons.music_note_rounded,
  };

  // ---------------------------------------------------------------------------
  // 操作
  // ---------------------------------------------------------------------------

  Future<void> _testConnection(
    BuildContext context,
    TranslationController controller,
  ) async {
    final ok = await controller.testConnection();
    if (!context.mounted) return;
    showSnack(
      context,
      ok
          ? (controller.testMessage ?? '连接成功')
          : (controller.testMessage ?? '连接失败'),
      error: !ok,
    );
  }

  Future<void> _editBaseUrl(
    BuildContext context,
    TranslationController controller,
  ) async {
    final value = await _promptText(
      context,
      title: '服务地址',
      initial: controller.baseUrl,
      hint: TranslationSettings.defaultBaseUrl,
      helper:
          'OpenAI 兼容 Base URL，例如 https://api.deepseek.com 或 https://host/v1',
    );
    if (value == null || !context.mounted) return;
    if (value.trim().isEmpty) {
      showSnack(context, '服务地址不能为空', error: true);
      return;
    }
    controller.setBaseUrl(value);
    showSnack(context, '已保存服务地址');
  }

  Future<void> _editApiKey(
    BuildContext context,
    TranslationController controller,
  ) async {
    final value = await _promptText(
      context,
      title: 'DeepSeek API Key',
      initial: '',
      hint: 'sk-...',
      obscure: true,
      helper: '仅保存在本机系统安全存储；不会上传到 Kikoeru 服务器',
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
        content: const Text('清除后所有翻译将回退为原文，需要重新填写才能继续使用。确定继续吗？'),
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
        content: Text('将删除本机保存的 $count 条译文缓存，之后再次打开会重新请求翻译。确定继续吗？'),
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

  Future<String?> _promptText(
    BuildContext context, {
    required String title,
    required String initial,
    String? hint,
    String? helper,
    bool obscure = false,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              obscureText: obscure,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: obscure ? TextInputType.text : TextInputType.url,
              decoration: InputDecoration(hintText: hint, helperText: helper),
            ),
          ],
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
