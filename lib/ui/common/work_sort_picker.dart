import 'package:flutter/material.dart';

import '../../core/constants.dart';

/// 打开排序预设选择面板（asmr.one 作品页的排序下拉对应物）。
///
/// 返回选中的预设；取消返回 null。预设把「字段 + 方向」合并成一项，
/// 避免用户先选字段再猜方向。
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
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
              child: Row(
                children: [
                  Icon(Icons.sort_rounded, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(sheetContext).maybePop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: workSortOptions.length,
                itemBuilder: (context, index) {
                  final option = workSortOptions[index];
                  final selected = option.key == current.key;
                  return ListTile(
                    key: ValueKey<String>('work-sort-option-${option.key}'),
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    title: Text(option.label),
                    trailing: selected
                        ? Icon(
                            Icons.check_rounded,
                            color: theme.colorScheme.primary,
                          )
                        : null,
                    selected: selected,
                    onTap: () => Navigator.of(sheetContext).pop(option),
                  );
                },
              ),
            ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom),
          ],
        ),
      );
    },
  );
}
