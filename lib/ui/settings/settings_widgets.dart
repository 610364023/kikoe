import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/translation/translation_settings.dart';

/// 设置 / 欢迎页共用的行内左右内边距。
const double settingsRowInset = 14;

/// 设置 / 欢迎页共用的分组卡片圆角（18dp）。
const BorderRadius settingsSectionRadius = BorderRadius.all(
  Radius.circular(18),
);

/// 设置页与欢迎页共用的主题色预设列表（首项为品牌淡粉）。
const List<Color> settingsThemeColors = <Color>[
  AppTheme.seed,
  Color(0xFFB8438C),
  Color(0xFF7C5CD6),
  Color(0xFF3D7EDB),
  Color(0xFF2E9E8F),
  Color(0xFF5D9C59),
  Color(0xFFE08A3C),
];

/// 设置页 / 欢迎页初步设置共用的紧凑密度主题。
ThemeData compactSettingsTheme(ThemeData base) {
  final text = base.textTheme;
  final scheme = base.colorScheme;
  final compactText = text.copyWith(
    bodyMedium: text.bodyMedium?.copyWith(fontSize: 13, height: 1.3),
    bodySmall: text.bodySmall?.copyWith(fontSize: 11.5, height: 1.25),
    labelLarge: text.labelLarge?.copyWith(fontSize: 12.5),
    labelMedium: text.labelMedium?.copyWith(fontSize: 11.5),
    labelSmall: text.labelSmall?.copyWith(fontSize: 10.5, height: 1.2),
  );
  return base.copyWith(
    textTheme: compactText,
    iconTheme: base.iconTheme.copyWith(size: 20),
    listTileTheme: base.listTileTheme.copyWith(
      dense: true,
      visualDensity: VisualDensity.compact,
      minTileHeight: 50,
      minVerticalPadding: 2,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: settingsRowInset,
        vertical: 2,
      ),
      titleAlignment: ListTileTitleAlignment.center,
      horizontalTitleGap: 12,
      minLeadingWidth: 20,
      titleTextStyle: compactText.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
      subtitleTextStyle: compactText.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.35),
      space: 0.6,
      thickness: 0.6,
    ),
  );
}

/// 分组卡片容器：小圆角图标标题 + 可选副标题 + 18dp 圆角卡片（可选细分割线）。
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
    this.topGap = 16,
    this.showDividers = true,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final String? subtitle;
  final double topGap;
  final bool showDividers;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Icon(icon, size: 16, color: scheme.primary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Material(
            color: AppSurfaces.card(scheme),
            surfaceTintColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: settingsSectionRadius,
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.35),
                width: 0.8,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: showDividers ? _withRowDividers(children) : children,
            ),
          ),
        ],
      ),
    );
  }

  static List<Widget> _withRowDividers(List<Widget> children) {
    final rows = <Widget>[];
    for (var index = 0; index < children.length; index++) {
      if (index > 0) rows.add(const Divider());
      rows.add(children[index]);
    }
    return rows;
  }
}

/// 堆叠式设置行：标题单独一行，选项放在下一行并在窄屏自动换行。
class StackedSettingRow extends StatelessWidget {
  const StackedSettingRow({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(settingsRowInset, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15),
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 30),
              child: Text(
                subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

/// 主题模式选项（跟随系统 / 浅色 / 深色）。
class ThemeModeWrap extends StatelessWidget {
  const ThemeModeWrap({
    super.key,
    required this.selected,
    required this.onChanged,
    this.keyPrefix = 'settings-theme-mode',
  });

  final ThemeMode selected;
  final ValueChanged<ThemeMode> onChanged;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final mode in const <(ThemeMode, String)>[
          (ThemeMode.system, '跟随系统'),
          (ThemeMode.light, '浅色'),
          (ThemeMode.dark, '深色'),
        ])
          ChoiceChip(
            key: ValueKey<String>('$keyPrefix-${mode.$1.name}'),
            label: Text(mode.$2),
            selected: selected == mode.$1,
            showCheckmark: false,
            onSelected: (_) => onChanged(mode.$1),
          ),
      ],
    );
  }
}

/// 主题色色点选择器（默认淡粉品牌色 + 预设色调）。
class ThemeColorWrap extends StatelessWidget {
  const ThemeColorWrap({
    super.key,
    required this.seedColorValue,
    required this.onChanged,
    this.keyPrefix,
  });

  final int? seedColorValue;
  final ValueChanged<int?> onChanged;
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 0,
      runSpacing: 4,
      children: [
        for (var i = 0; i < settingsThemeColors.length; i++)
          _ThemeColorChoice(
            key: keyPrefix == null ? null : ValueKey<String>('$keyPrefix-$i'),
            color: settingsThemeColors[i],
            label: settingsThemeColors[i].toARGB32() == AppTheme.seed.toARGB32()
                ? '品牌色'
                : '色调 $i',
            selected:
                seedColorValue == settingsThemeColors[i].toARGB32() ||
                (seedColorValue == null &&
                    settingsThemeColors[i].toARGB32() ==
                        AppTheme.seed.toARGB32()),
            onTap: () {
              final value = settingsThemeColors[i].toARGB32();
              onChanged(value == AppTheme.seed.toARGB32() ? null : value);
            },
          ),
      ],
    );
  }
}

class _ThemeColorChoice extends StatelessWidget {
  const _ThemeColorChoice({
    super.key,
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: InkResponse(
        onTap: onTap,
        radius: 18,
        child: Container(
          width: 26,
          height: 26,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2,
            ),
          ),
          child: selected
              ? Icon(
                  Icons.check_rounded,
                  size: 14,
                  color:
                      ThemeData.estimateBrightnessForColor(color) ==
                          Brightness.light
                      ? Colors.black87
                      : Colors.white,
                )
              : null,
        ),
      ),
    );
  }
}

/// 紧凑分段按钮样式。
const ButtonStyle settingsSegmentedButtonStyle = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  textStyle: WidgetStatePropertyAll(
    TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
  ),
);

/// 紧凑行尾文字按钮样式。
final ButtonStyle settingsCompactTextButtonStyle = TextButton.styleFrom(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  minimumSize: const Size(0, 32),
  padding: const EdgeInsets.symmetric(horizontal: 8),
);

/// 从 URL 中提取用于行尾展示的主机名；为空返回「未设置」。
String settingsHostLabel(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return '未设置';
  final uri = Uri.tryParse(value);
  return (uri?.host.isNotEmpty ?? false) ? uri!.host : value;
}

/// 普通单行文本编辑弹窗（不隐藏输入，便于粘贴 API Key 或地址）。
Future<String?> showPlainTextInputDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  String? helper,
  TextInputType keyboardType = TextInputType.text,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PlainTextInputDialog(
      title: title,
      initial: initial,
      hint: hint,
      helper: helper,
      keyboardType: keyboardType,
    ),
  );
}

class _PlainTextInputDialog extends StatefulWidget {
  const _PlainTextInputDialog({
    required this.title,
    required this.initial,
    this.hint,
    this.helper,
    required this.keyboardType,
  });

  final String title;
  final String initial;
  final String? hint;
  final String? helper;
  final TextInputType keyboardType;

  @override
  State<_PlainTextInputDialog> createState() => _PlainTextInputDialogState();
}

class _PlainTextInputDialogState extends State<_PlainTextInputDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );

  void _submit() {
    Navigator.of(context).pop(_text.text.trim());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: widget.keyboardType,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: widget.hint,
          helperText: widget.helper,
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

/// LLM Endpoint 编辑弹窗（带协议与 URL 校验，自动归一化 Base URL）。
Future<String?> showLlmEndpointDialog(
  BuildContext context, {
  required String initial,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _LlmEndpointDialog(initial: initial),
  );
}

class _LlmEndpointDialog extends StatefulWidget {
  const _LlmEndpointDialog({required this.initial});

  final String initial;

  @override
  State<_LlmEndpointDialog> createState() => _LlmEndpointDialogState();
}

class _LlmEndpointDialogState extends State<_LlmEndpointDialog> {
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
