import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/work.dart';
import '../../state/search_state.dart';
import '../../state/user_reviews_state.dart';
import '../common/states.dart';

/// 打开「我的评价 / 标记进度」面板（asmr.one 的 WriteReview 对话框对应物）。
///
/// 返回 true 表示已保存或删除，调用方应刷新作品详情里的个人字段。
Future<bool> showWorkReviewSheet(BuildContext context, Work work) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _WorkReviewSheet(work: work),
  );
  return changed ?? false;
}

class _WorkReviewSheet extends StatefulWidget {
  const _WorkReviewSheet({required this.work});

  final Work work;

  @override
  State<_WorkReviewSheet> createState() => _WorkReviewSheetState();
}

class _WorkReviewSheetState extends State<_WorkReviewSheet> {
  static const int _maxReviewLength = 500;

  late final UserReviewsState _reviews = context.read<UserReviewsState>();
  late final CollectionState _collection = context.read<CollectionState>();
  late final TextEditingController _text = TextEditingController(
    text: _reviews.snapshotForWork(widget.work).reviewText ?? '',
  );
  late int? _rating = _reviews.snapshotForWork(widget.work).rating;
  late String? _progress = _reviews.snapshotForWork(widget.work).progress;
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _hasExisting =>
      _rating != null ||
      _text.text.trim().isNotEmpty ||
      (_progress != null && _progress!.isNotEmpty);

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final error = await _reviews.saveReview(
      widget.work,
      rating: _rating,
      reviewText: _text.text,
      progress: _progress,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      showSnack(context, error, error: true);
      return;
    }
    Navigator.of(context).pop(true);
    showSnack(context, '已保存评价');
  }

  Future<void> _delete() async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除评价'),
        content: const Text('删除后评分、评价文字与进度标记都会被移除，确定删除吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('review-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    final error = await _reviews.deleteReview(widget.work.id);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      showSnack(context, error, error: true);
      return;
    }
    // asmr.one 的删除会同时移除收藏标记：本地收藏也要一起移除，
    // 避免下一次云端同步把 progress=marked 又推回服务器。
    if (_collection.isFavorite(widget.work.id)) {
      await _collection.removeFavorite(widget.work.id);
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
    showSnack(context, '已删除评价');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.rate_review_rounded,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('我的评价', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        widget.work.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('评分', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Row(
              children: [
                for (var star = 1; star <= 5; star++)
                  IconButton(
                    key: ValueKey<String>('review-rating-$star'),
                    tooltip: '$star 星',
                    visualDensity: VisualDensity.compact,
                    onPressed: _saving
                        ? null
                        : () => setState(
                            () => _rating = _rating == star ? null : star,
                          ),
                    icon: Icon(
                      (_rating ?? 0) >= star
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: 28,
                      color: (_rating ?? 0) >= star
                          ? Colors.amber.shade600
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(width: 6),
                Text(
                  _rating == null ? '未评分' : '$_rating 星',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Text(
              '再次点击当前星级可取消评分',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Text('进度', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final progress in ReviewProgress.values)
                  ChoiceChip(
                    key: ValueKey<String>('review-progress-${progress.value}'),
                    label: Text(progress.label),
                    selected: _progress == progress.value,
                    onSelected: _saving
                        ? null
                        : (selected) => setState(
                            () => _progress = selected ? progress.value : null,
                          ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text('评价', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey<String>('review-text'),
              controller: _text,
              enabled: !_saving,
              maxLines: 4,
              maxLength: _maxReviewLength,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                hintText: '写下你的评价（可选）',
                border: OutlineInputBorder(borderRadius: AppRadius.radiusMd),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                if (_hasExisting)
                  TextButton.icon(
                    key: const ValueKey<String>('review-delete'),
                    onPressed: _saving ? null : _delete,
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('删除'),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).maybePop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey<String>('review-save'),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('保存'),
                ),
              ],
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom + 4),
          ],
        ),
      ),
    );
  }
}
