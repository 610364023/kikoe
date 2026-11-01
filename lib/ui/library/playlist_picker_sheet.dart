import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/work.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import 'playlist_cover.dart';

/// 新建 / 重命名收藏夹的输入对话框。
///
/// 返回用户确认后的名称；取消或输入为空时返回 null。
Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  String title = '新建收藏夹',
  String confirmLabel = '创建',
  String hint = '给收藏夹起个名字',
  String? initialName,
}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (_) => _PlaylistNameDialog(
      title: title,
      confirmLabel: confirmLabel,
      hint: hint,
      initialName: initialName,
    ),
  );
  final text = result?.trim() ?? '';
  return text.isEmpty ? null : text;
}

/// 输入框控制器由对话框自身持有，随路由一起释放（避免弹窗退场动画期间被提前 dispose）。
class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.confirmLabel,
    required this.hint,
    this.initialName,
  });

  final String title;
  final String confirmLabel;
  final String hint;
  final String? initialName;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

/// 打开「添加到收藏夹」底部面板，供作品详情页与收藏页复用。
Future<void> showAddToPlaylistSheet(BuildContext context, Work work) {
  final collection = context.read<CollectionState>();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => ChangeNotifierProvider<CollectionState>.value(
      value: collection,
      child: _AddToPlaylistSheet(work: work),
    ),
  );
}

class _AddToPlaylistSheet extends StatelessWidget {
  const _AddToPlaylistSheet({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final collection = context.watch<CollectionState>();
    final playlists = collection.playlists;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.7;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.playlist_add_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('添加到收藏夹', style: theme.textTheme.titleMedium),
                        Text(
                          work.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: playlists.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: EmptyState(
                        title: '还没有收藏夹',
                        subtitle: '先新建一个收藏夹，再把作品放进去',
                        icon: Icons.queue_music_rounded,
                        compact: true,
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: playlists.length,
                      itemBuilder: (context, index) {
                        final playlist = playlists[index];
                        final contains = collection.isInPlaylist(
                          playlist.id,
                          work.id,
                        );
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          leading: PlaylistCover(
                            playlist: playlist,
                            size: 44,
                            borderRadius: 10,
                          ),
                          title: Text(
                            playlist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${playlist.length} 个作品 · ${FormatUtils.relative(playlist.updatedAt.toIso8601String())}',
                          ),
                          trailing: contains
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: theme.colorScheme.primary,
                                )
                              : Icon(
                                  Icons.add_circle_outline_rounded,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                          onTap: contains
                              ? () => showSnack(
                                  context,
                                  '已在收藏夹「${playlist.name}」中',
                                )
                              : () async {
                                  await collection.addToPlaylist(
                                    playlist.id,
                                    work,
                                  );
                                  if (!context.mounted) return;
                                  showSnack(context, '已添加到「${playlist.name}」');
                                },
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: Icon(
                Icons.add_rounded,
                color: theme.colorScheme.primary,
              ),
              title: Text(
                '新建收藏夹并添加',
                style: TextStyle(color: theme.colorScheme.primary),
              ),
              onTap: () async {
                final name = await showPlaylistNameDialog(context);
                if (name == null || !context.mounted) return;
                final playlist = await collection.createPlaylist(name);
                await collection.addToPlaylist(playlist.id, work);
                if (!context.mounted) return;
                showSnack(context, '已添加到「${playlist.name}」');
              },
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}
