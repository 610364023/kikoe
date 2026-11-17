import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../services/tags/tag_catalog.dart';
import '../common/pill_widgets.dart';

/// 高级搜索条件（标签/声优/社团 + 排序 + 筛选）。
@immutable
class AdvancedSearchResult {
  const AdvancedSearchResult({
    this.tokens = const [],
    this.order = WorkOrder.release,
    this.sort = SortDirection.desc,
    this.subtitleOnly = false,
    this.hideNsfw = false,
  });

  final List<TagSuggestion> tokens;
  final WorkOrder order;
  final SortDirection sort;
  final bool subtitleOnly;
  final bool hideNsfw;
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
  late final List<TagSuggestion> _tokens = List.of(widget.initial.tokens);
  late WorkOrder _order = widget.initial.order;
  late SortDirection _sort = widget.initial.sort;
  late bool _subtitleOnly = widget.initial.subtitleOnly;
  late bool _hideNsfw = widget.initial.hideNsfw;

  void _reset() {
    setState(() {
      _tokens.clear();
      _order = WorkOrder.release;
      _sort = SortDirection.desc;
      _subtitleOnly = false;
      _hideNsfw = false;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
              const SizedBox(height: 10),
              Text('排序', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              DropdownButtonFormField<WorkOrder>(
                value: _order,
                decoration: InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: AppRadius.radiusPill,
                  ),
                ),
                items: [
                  for (final order in WorkOrder.values)
                    DropdownMenuItem(
                      value: order,
                      child: Text(_orderLabel(order)),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _order = value);
                },
              ),
              const SizedBox(height: 10),
              // 随机排序与升/降序无关，隐藏方向选择避免误导。
              if (_order.supportsDirection)
                Center(
                  child: PillSegmented<SortDirection>(
                    dense: true,
                    segments: const [
                      PillSegment<SortDirection>(
                        value: SortDirection.desc,
                        label: '降序',
                        icon: Icons.south_rounded,
                      ),
                      PillSegment<SortDirection>(
                        value: SortDirection.asc,
                        label: '升序',
                        icon: Icons.north_rounded,
                      ),
                    ],
                    selected: _sort,
                    onChanged: (value) => setState(() => _sort = value),
                  ),
                )
              else
                Center(
                  child: Text(
                    '随机排序不使用升序 / 降序',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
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
                r'$tag:耳かき$ $va:声优名$ $circle:社团名$，'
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
                    onPressed: () => Navigator.of(context).pop(
                      AdvancedSearchResult(
                        tokens: List.of(_tokens),
                        order: _order,
                        sort: _sort,
                        subtitleOnly: _subtitleOnly,
                        hideNsfw: _hideNsfw,
                      ),
                    ),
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

  static String _orderLabel(WorkOrder order) => switch (order) {
    WorkOrder.release => '发布日期',
    WorkOrder.createDate => '收录时间',
    WorkOrder.dlCount => '销量',
    WorkOrder.rate => '评分',
    WorkOrder.reviewCount => '评价数',
    WorkOrder.price => '价格',
    WorkOrder.random => '随机',
    WorkOrder.betterRandom => '更好随机',
  };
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
