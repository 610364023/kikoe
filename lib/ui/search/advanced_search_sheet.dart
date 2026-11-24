import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../services/tags/tag_catalog.dart';
import '../common/work_sort_picker.dart';

/// 高级搜索条件（标签/声优/社团 + 排序 + 数值 / 年龄 / 语言过滤）。
@immutable
class AdvancedSearchResult {
  const AdvancedSearchResult({
    this.tokens = const [],
    this.order = WorkOrder.createDate,
    this.sort = SortDirection.desc,
    this.subtitleOnly = false,
    this.hideNsfw = false,
    this.minRate,
    this.minSell,
    this.minPrice,
    this.minDuration,
    this.age,
    this.language,
  });

  final List<TagSuggestion> tokens;
  final WorkOrder order;
  final SortDirection sort;
  final bool subtitleOnly;
  final bool hideNsfw;

  /// 评分下限（对应 `$rate:4.7$`，服务端语义为「大于」）。
  final double? minRate;

  /// 销量下限（`$sell:N$`）。
  final int? minSell;

  /// 价格下限（`$price:N$`，日元）。
  final int? minPrice;

  /// 时长下限（`$duration:30m$`，服务端语义为「大于」；支持 m / h 单位）。
  final String? minDuration;

  /// 年龄分级：general / r15 / adult（`$age:X$`）。
  final String? age;

  /// 语言：JPN / CHI_HANS / CHI_HANT / ENG / KO_KR（`$lang:X$`）。
  final String? language;

  /// 数值 / 年龄 / 语言过滤对应的 DSL 片段（标签等 token 由调用方拼接）。
  List<String> get dslTerms => [
    if (minRate != null) '\$rate:${_formatRate(minRate!)}\$',
    if (minSell != null) '\$sell:$minSell\$',
    if (minPrice != null) '\$price:$minPrice\$',
    if (minDuration != null) '\$duration:$minDuration\$',
    if (age != null && age!.isNotEmpty) '\$age:$age\$',
    if (language != null && language!.isNotEmpty) '\$lang:$language\$',
  ];

  static String _formatRate(double value) {
    final text = value.toStringAsFixed(2);
    return text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
}

/// 打开高级搜索面板；返回 null 表示取消。
Future<AdvancedSearchResult?> showAdvancedSearchSheet(
  BuildContext context, {
  required AdvancedSearchResult initial,
}) {
  return showModalBottomSheet<AdvancedSearchResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.9,
      child: _AdvancedSearchSheet(initial: initial),
    ),
  );
}

class _AdvancedSearchSheet extends StatefulWidget {
  const _AdvancedSearchSheet({required this.initial});

  final AdvancedSearchResult initial;

  @override
  State<_AdvancedSearchSheet> createState() => _AdvancedSearchSheetState();
}

class _AdvancedSearchSheetState extends State<_AdvancedSearchSheet> {
  static const List<double> _rateOptions = [4.7, 4.75, 4.8, 4.85, 4.9, 4.95];
  static const List<int> _sellOptions = [100, 300, 500, 700, 1000, 2000];
  static const List<int> _priceOptions = [100, 300, 500, 700, 1000, 2000];
  static const List<String> _durationOptions = [
    '20m',
    '30m',
    '40m',
    '50m',
    '1h',
    '1.2h',
  ];
  static const List<({String code, String label})> _languageOptions = [
    (code: 'JPN', label: '日语'),
    (code: 'CHI_HANS', label: '简体中文'),
    (code: 'CHI_HANT', label: '繁體中文'),
    (code: 'CHI', label: '中文'),
    (code: 'ENG', label: '英语'),
    (code: 'KO_KR', label: '韩语'),
  ];
  static const List<({String code, String label})> _ageOptions = [
    (code: 'general', label: '全年龄'),
    (code: 'r15', label: 'R-15'),
    (code: 'adult', label: 'R18'),
  ];

  late final List<TagSuggestion> _tokens = List.of(widget.initial.tokens);
  late WorkOrder _order = widget.initial.order;
  late SortDirection _sort = widget.initial.sort;
  late bool _subtitleOnly = widget.initial.subtitleOnly;
  late bool _hideNsfw = widget.initial.hideNsfw;
  late double? _minRate = widget.initial.minRate;
  late int? _minSell = widget.initial.minSell;
  late int? _minPrice = widget.initial.minPrice;
  late String? _minDuration = widget.initial.minDuration;
  late String? _age = widget.initial.age;
  late String? _language = widget.initial.language;

  void _reset() {
    setState(() {
      _tokens.clear();
      _order = WorkOrder.createDate;
      _sort = SortDirection.desc;
      _subtitleOnly = false;
      _hideNsfw = false;
      _minRate = null;
      _minSell = null;
      _minPrice = null;
      _minDuration = null;
      _age = null;
      _language = null;
    });
  }

  Future<void> _pickSort() async {
    final picked = await showWorkSortPicker(
      context,
      current: workSortOptionFor(_order, _sort),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _order = picked.order;
      _sort = picked.sort;
    });
  }

  Future<void> _addToken(TagSuggestionType type) async {
    final picked = await showModalBottomSheet<TagSuggestion>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _SuggestionPicker(type: type),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (!_tokens.any((e) => e.dslQuery == picked.dslQuery)) {
        _tokens.add(picked);
      }
    });
  }

  List<TagSuggestion> _tokensOf(TagSuggestionType type) =>
      _tokens.where((e) => e.type == type).toList();

  AdvancedSearchResult _result() => AdvancedSearchResult(
    tokens: List.of(_tokens),
    order: _order,
    sort: _sort,
    subtitleOnly: _subtitleOnly,
    hideNsfw: _hideNsfw,
    minRate: _minRate,
    minSell: _minSell,
    minPrice: _minPrice,
    minDuration: _minDuration,
    age: _age,
    language: _language,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sortOption = workSortOptionFor(_order, _sort);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
          child: Row(
            children: [
              Icon(
                Icons.manage_search_rounded,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text('高级搜索', style: theme.textTheme.titleMedium),
              const Spacer(),
              TextButton(onPressed: _reset, child: const Text('重置')),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            key: const ValueKey<String>('advanced-search-list'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              for (final type in TagSuggestionType.values) ...[
                _buildSectionHeader(context, type),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final token in _tokensOf(type))
                      InputChip(
                        label: Text(token.title),
                        onDeleted: () => setState(() => _tokens.remove(token)),
                        visualDensity: VisualDensity.compact,
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add_rounded, size: 16),
                      label: Text('添加${type.label}'),
                      onPressed: () => _addToken(type),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('advanced-sort'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.sort_rounded),
                title: const Text('排序方式'),
                subtitle: Text(sortOption.label),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _pickSort,
              ),
              const SizedBox(height: 4),
              _buildChoiceSection<double>(
                context,
                title: '评分下限',
                options: _rateOptions,
                selected: _minRate,
                label: (value) =>
                    '${AdvancedSearchResult._formatRate(value)}+',
                onChanged: (value) => setState(() => _minRate = value),
              ),
              _buildChoiceSection<int>(
                context,
                title: '销量下限',
                options: _sellOptions,
                selected: _minSell,
                label: (value) => '$value+',
                onChanged: (value) => setState(() => _minSell = value),
              ),
              _buildChoiceSection<int>(
                context,
                title: '价格下限（日元）',
                options: _priceOptions,
                selected: _minPrice,
                label: (value) => '¥$value+',
                onChanged: (value) => setState(() => _minPrice = value),
              ),
              _buildChoiceSection<String>(
                context,
                title: '时长下限',
                options: _durationOptions,
                selected: _minDuration,
                label: (value) => '$value+',
                onChanged: (value) => setState(() => _minDuration = value),
              ),
              _buildStringSection(
                context,
                title: '年龄分级',
                options: _ageOptions,
                selected: _age,
                onChanged: (value) => setState(() => _age = value),
              ),
              _buildStringSection(
                context,
                title: '语言',
                options: _languageOptions,
                selected: _language,
                onChanged: (value) => setState(() => _language = value),
              ),
              const Divider(height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('仅中文字幕'),
                value: _subtitleOnly,
                onChanged: (value) => setState(() => _subtitleOnly = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('隐藏 NSFW（R18）内容'),
                value: _hideNsfw,
                onChanged: (value) => setState(() => _hideNsfw = value),
              ),
              const SizedBox(height: 6),
              Text(
                '提示：搜索框也支持原始高级语法，例如 '
                r'$tag:耳かき$ $va:声优名$ $rate:4.7$ $-tag:睡眠$，'
                '与上面选择的条件会用空格组合。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_result()),
                    child: const Text('应用并搜索'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(BuildContext context, TagSuggestionType type) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(switch (type) {
        TagSuggestionType.tag => '标签',
        TagSuggestionType.circle => '社团',
        TagSuggestionType.va => '声优',
      }, style: theme.textTheme.titleSmall),
    );
  }

  Widget _buildChoiceSection<T>(
    BuildContext context, {
    required String title,
    required List<T> options,
    required T? selected,
    required String Function(T value) label,
    required ValueChanged<T?> onChanged,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('不限'),
                selected: selected == null,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onChanged(null),
              ),
              for (final option in options)
                ChoiceChip(
                  key: ValueKey<String>('advanced-filter-$title-$option'),
                  label: Text(label(option)),
                  selected: selected == option,
                  visualDensity: VisualDensity.compact,
                  onSelected: (chosen) => onChanged(chosen ? option : null),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStringSection(
    BuildContext context, {
    required String title,
    required List<({String code, String label})> options,
    required String? selected,
    required ValueChanged<String?> onChanged,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('不限'),
                selected: selected == null,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onChanged(null),
              ),
              for (final option in options)
                ChoiceChip(
                  key: ValueKey<String>(
                    'advanced-filter-$title-${option.code}',
                  ),
                  label: Text(option.label),
                  selected: selected == option.code,
                  visualDensity: VisualDensity.compact,
                  onSelected: (chosen) =>
                      onChanged(chosen ? option.code : null),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 标签 / 社团 / 声优选择器（带搜索）。
class _SuggestionPicker extends StatefulWidget {
  const _SuggestionPicker({required this.type});

  final TagSuggestionType type;

  @override
  State<_SuggestionPicker> createState() => _SuggestionPickerState();
}

class _SuggestionPickerState extends State<_SuggestionPicker> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final catalog = context.watch<TagCatalog>();
    final query = _controller.text.trim();
    final items = catalog.byType(widget.type, query: query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
          child: Row(
            children: [
              Text(
                '选择${widget.type.label}',
                style: theme.textTheme.titleMedium,
              ),
              const Spacer(),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索${widget.type.label}',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              border: OutlineInputBorder(borderRadius: AppRadius.radiusPill),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: catalog.loading || items.isEmpty
              ? Center(
                  child: catalog.loading
                      ? const CircularProgressIndicator()
                      : Text(
                          catalog.loadingMore
                              ? '${widget.type.label}仍在加载…'
                              : '没有匹配的${widget.type.label}',
                        ),
                )
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return ListTile(
                      dense: true,
                      title: Text(item.title),
                      trailing: item.count > 0 ? Text('${item.count}') : null,
                      onTap: () => Navigator.of(context).pop(item),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
