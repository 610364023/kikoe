import 'package:flutter/material.dart';

import '../../core/constants.dart';

/// 首页信息流选择结果：数据源 + 排序字段/方向。
class HomeFeedSelection {
  const HomeFeedSelection({required this.source, required this.option});

  final HomeFeedSource source;
  final WorkSortOption option;
}

/// 打开排序面板（字段 + 方向）；点「完成」返回选择，取消返回 null。
///
/// 排序字段按 [WorkSortField] 逐行展示（每种字段只出现一行），选中行的
/// 右侧提供升序/降序切换；选择后点「完成」应用。
Future<WorkSortOption?> showWorkSortPicker(
  BuildContext context, {
  required WorkSortOption current,
  String title = '排序方式',
}) {
  return showModalBottomSheet<WorkSortOption>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => _WorkSortSheet(
      initialOption: current,
      title: title,
      onDone: (option) => Navigator.of(sheetContext).pop(option),
    ),
  );
}

/// 打开首页信息流面板：顶部切换数据源（最新 / 热门 / 推荐），下方是按字段
/// 逐行展示的排序选择；每次选择都立即通过 [onChanged] 应用。
Future<void> showHomeFeedPicker(
  BuildContext context, {
  required HomeFeedSource source,
  required WorkSortOption option,
  required ValueChanged<HomeFeedSelection> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => _WorkSortSheet(
      initialOption: option,
      initialSource: source,
      title: '首页信息流',
      onChanged: onChanged,
      onDone: (_) => Navigator.of(sheetContext).maybePop(),
    ),
  );
}

class _WorkSortSheet extends StatefulWidget {
  const _WorkSortSheet({
    required this.initialOption,
    required this.title,
    required this.onDone,
    this.initialSource,
    this.onChanged,
  });

  final WorkSortOption initialOption;
  final String title;
  final ValueChanged<WorkSortOption> onDone;

  /// 非空表示这是首页信息流面板，顶部展示数据源选择。
  final HomeFeedSource? initialSource;

  /// 首页信息流面板的即时应用回调；为空时只在点「完成」后返回结果。
  final ValueChanged<HomeFeedSelection>? onChanged;

  @override
  State<_WorkSortSheet> createState() => _WorkSortSheetState();
}

class _WorkSortSheetState extends State<_WorkSortSheet> {
  late WorkSortField _field = widget.initialOption.field;
  late SortDirection _sort = widget.initialOption.sort;
  late HomeFeedSource _source = widget.initialSource ?? HomeFeedSource.latest;

  bool get _hasSourcePicker => widget.initialSource != null;

  WorkSortOption get _option => WorkSortOption(_field, _sort);

  void _apply() {
    final onChanged = widget.onChanged;
    if (onChanged == null) return;
    onChanged(HomeFeedSelection(source: _source, option: _option));
  }

  void _selectSource(HomeFeedSource source) {
    if (source == _source) return;
    setState(() => _source = source);
    _apply();
  }

  void _selectField(WorkSortField field) {
    // 热门 / 推荐数据源下选择排序字段时自动切回普通作品流。
    final switchToLatest = _hasSourcePicker && _source != HomeFeedSource.latest;
    if (field == _field && !switchToLatest) return;
    setState(() {
      _field = field;
      _sort = field.defaultSort;
      if (_hasSourcePicker) _source = HomeFeedSource.latest;
    });
    _apply();
  }

  void _selectDirection(SortDirection direction) {
    final switchToLatest = _hasSourcePicker && _source != HomeFeedSource.latest;
    if (direction == _sort && !switchToLatest) return;
    setState(() {
      _sort = _field.supportsDirection ? direction : _field.defaultSort;
      if (_hasSourcePicker) _source = HomeFeedSource.latest;
    });
    _apply();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
            child: Row(
              children: [
                Icon(Icons.sort_rounded, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(widget.title, style: theme.textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              key: const ValueKey<String>('work-sort-list'),
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 6),
              children: [
                if (_hasSourcePicker) ..._buildSourceSection(theme),
                _buildSortHeader(theme),
                for (final field in WorkSortField.values)
                  _buildFieldTile(theme, field),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
              child: FilledButton(
                key: const ValueKey('work-sort-done'),
                onPressed: () => widget.onDone(_option),
                child: const Text('完成'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSourceSection(ThemeData theme) {
    final scheme = theme.colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: Text(
          '数据源',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final source in HomeFeedSource.values)
              ChoiceChip(
                key: ValueKey<String>('feed-source-${source.value}'),
                label: Text(source.label),
                selected: _source == source,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                avatar: Icon(_sourceIcon(source), size: 17),
                onSelected: (_) => _selectSource(source),
              ),
          ],
        ),
      ),
      if (_source != HomeFeedSource.latest)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(
            '热门 / 推荐数据来自推荐接口；选择下方排序字段会切回「最新作品」。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.35,
            ),
          ),
        ),
      const Divider(height: 22),
    ];
  }

  Widget _buildSortHeader(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
      child: Text(
        '排序字段',
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildFieldTile(ThemeData theme, WorkSortField field) {
    final scheme = theme.colorScheme;
    final selected = field == _field;
    return ListTile(
      key: ValueKey<String>('work-sort-field-${field.order.value}'),
      dense: true,
      selected: selected,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      title: Text(field.label),
      trailing: selected
          ? (field.supportsDirection
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildDirectionButton(
                        theme,
                        SortDirection.desc,
                        Icons.arrow_downward_rounded,
                      ),
                      const SizedBox(width: 4),
                      _buildDirectionButton(
                        theme,
                        SortDirection.asc,
                        Icons.arrow_upward_rounded,
                      ),
                    ],
                  )
                : Icon(Icons.check_rounded, color: scheme.primary))
          : null,
      onTap: () => _selectField(field),
    );
  }

  Widget _buildDirectionButton(
    ThemeData theme,
    SortDirection direction,
    IconData icon,
  ) {
    final scheme = theme.colorScheme;
    final active = _sort == direction;
    return IconButton(
      key: ValueKey<String>('work-sort-direction-${direction.value}'),
      tooltip: direction.label,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        minimumSize: const Size(36, 36),
        padding: EdgeInsets.zero,
        backgroundColor: active
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        foregroundColor: active
            ? scheme.onPrimaryContainer
            : scheme.onSurfaceVariant,
      ),
      onPressed: () => _selectDirection(direction),
      icon: Icon(icon, size: 18),
    );
  }
}

IconData _sourceIcon(HomeFeedSource source) => switch (source) {
  HomeFeedSource.latest => Icons.new_releases_rounded,
  HomeFeedSource.popular => Icons.local_fire_department_rounded,
  HomeFeedSource.recommend => Icons.recommend_rounded,
};
