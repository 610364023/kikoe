import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../data/models/work.dart';
import '../../state/playlist_state.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import 'playlist_cover.dart';

/// 新建 / 重命名（收藏夹或专门播放列表）的输入对话框。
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

// ---------------------------------------------------------------------------
// 收藏夹（云端收藏的作品分组）底部面板
// ---------------------------------------------------------------------------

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
                          softWrap: true,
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
                          title: Text(playlist.name),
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

// ---------------------------------------------------------------------------
// 专门播放列表（命名文件顺序表）选择 / 新建面板
// ---------------------------------------------------------------------------

/// 打开「选择 / 新建专门播放列表」底部面板，供作品详情页多选后调用。
///
/// - [entries] 为待加入列表的文件条目（可跨作品）；
/// - [workId] / [workTitle] 非空时，新建的列表为「单作品专门播放列表」
///   （详情页专辑模式使用）；否则新建跨作品列表；
/// - [allowCreate] 为 false 时只允许选择已有列表。
///
/// 返回值：用户选择或新建的列表（已把 [entries] 加入其中）；取消返回 null。
Future<DedicatedPlaylist?> showChoosePlaylistSheet(
  BuildContext context, {
  required List<PlaylistEntry> entries,
  int? workId,
  String workTitle = '',
  bool allowCreate = true,
}) {
  return showModalBottomSheet<DedicatedPlaylist>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _ChoosePlaylistSheet(
      entries: entries,
      workId: workId,
      workTitle: workTitle,
      allowCreate: allowCreate,
    ),
  );
}

class _ChoosePlaylistSheet extends StatelessWidget {
  const _ChoosePlaylistSheet({
    required this.entries,
    required this.workId,
    required this.workTitle,
    required this.allowCreate,
  });

  final List<PlaylistEntry> entries;
  final int? workId;
  final String workTitle;
  final bool allowCreate;

  Future<void> _addToPlaylist(
    BuildContext context,
    DedicatedPlaylist playlist,
  ) async {
    final state = context.read<PlaylistState>();
    final added = entries.isEmpty
        ? 0
        : await state.addEntries(playlist.id, entries);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = entries.isEmpty
        ? null
        : (added == 0 ? '所选文件都已在该列表中' : '已加入「${playlist.name}」');
    Navigator.of(context).pop(playlist);
    if (message != null) {
      messenger?.showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
    }
  }

  Future<void> _createAndAdd(BuildContext context) async {
    final name = await showPlaylistNameDialog(
      context,
      title: '新建播放列表',
      confirmLabel: '创建',
      hint: workId == null ? '给播放列表起个名字' : '给本作品的播放列表起个名字',
    );
    if (name == null || !context.mounted) return;
    final state = context.read<PlaylistState>();
    final playlist = await state.createPlaylist(
      name: name,
      workId: workId,
      workTitle: workTitle,
      entries: entries,
    );
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop(playlist);
    messenger?.showSnackBar(
      SnackBar(
        content: Text('已创建「${playlist.name}」'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<PlaylistState>();
    final playlists = state.playlists;
    final selectedKeys = {for (final entry in entries) entry.trackKey};
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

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
                crossAxisAlignment: CrossAxisAlignment.start,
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
                        Text('选择播放列表', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (entries.isEmpty)
                              '未选择文件'
                            else
                              '已选择 ${entries.length} 个文件',
                            if (workTitle.trim().isNotEmpty) workTitle.trim(),
                          ].join(' · '),
                          softWrap: true,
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
                        title: '还没有播放列表',
                        subtitle: '新建一个播放列表，把选中的文件放进去',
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
                        var contained = 0;
                        for (final entry in playlist.entries) {
                          if (selectedKeys.contains(entry.trackKey)) {
                            contained++;
                          }
                        }
                        final allContained =
                            selectedKeys.isNotEmpty &&
                            contained == selectedKeys.length;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          leading: DedicatedPlaylistCover(
                            playlist: playlist,
                            size: 44,
                            borderRadius: 10,
                          ),
                          title: Text(playlist.name),
                          subtitle: Text(
                            [
                              playlist.isWorkScoped
                                  ? (playlist.workTitle.isEmpty
                                        ? '单作品'
                                        : playlist.workTitle)
                                  : '跨作品',
                              '${playlist.length} 条',
                              FormatUtils.duration(playlist.totalDuration),
                              if (contained > 0) '已含 $contained 条',
                            ].join(' · '),
                          ),
                          trailing: allContained
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: theme.colorScheme.primary,
                                )
                              : Icon(
                                  Icons.add_circle_outline_rounded,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                          onTap: () => _addToPlaylist(context, playlist),
                        );
                      },
                    ),
            ),
            if (allowCreate) ...[
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('playlist-create-in-sheet'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: Icon(
                  Icons.add_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: Text(
                  '新建播放列表',
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
                onTap: () => _createAndAdd(context),
              ),
            ],
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}
