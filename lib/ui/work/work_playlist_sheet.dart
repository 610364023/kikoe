import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/dedicated_playlist.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/server_playlist.dart';
import '../../data/models/work.dart';
import '../../app_services.dart';
import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../../state/playlist_state.dart';
import '../../state/server_playlists_state.dart';
import '../common/states.dart';
import '../library/playlist_picker_sheet.dart';

/// 详情页长按收藏：把作品加入账号播放列表，也可以加入本地歌单。
Future<void> showWorkPlaylistSheet(BuildContext context, Work work) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _WorkPlaylistSheet(work: work),
  );
}

class _WorkPlaylistSheet extends StatefulWidget {
  const _WorkPlaylistSheet({required this.work});

  final Work work;

  @override
  State<_WorkPlaylistSheet> createState() => _WorkPlaylistSheetState();
}

class _WorkPlaylistSheetState extends State<_WorkPlaylistSheet> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Set<String> _memberIds = <String>{};

  Work get _work => widget.work;

  @override
  void initState() {
    super.initState();
    // 列表状态加载会 notifyListeners；放在首帧之后再触发，避免在 build 期间通知。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
    });
  }

  Future<void> _load() async {
    final loggedIn = context.read<AuthState>().isLoggedIn;
    if (!loggedIn) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final state = context.read<ServerPlaylistsState>();
    if (!state.initialized) {
      await state.load();
    }
    final memberships = await state.playlistsForWork(_work.id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = memberships == null ? '无法读取该作品的播放列表状态' : null;
      _memberIds = {
        for (final playlist in memberships ?? const <ServerPlaylist>[])
          playlist.id,
      };
    });
  }

  Future<void> _toggleServer(ServerPlaylist playlist, bool member) async {
    setState(() => _busy = true);
    final error = await context.read<ServerPlaylistsState>().setWorkInPlaylist(
      playlist.id,
      _work.id,
      member: member,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error == null) {
        if (member) {
          _memberIds.add(playlist.id);
        } else {
          _memberIds.remove(playlist.id);
        }
      }
    });
    if (error != null) {
      showSnack(context, error, error: true);
    } else {
      showSnack(context, member ? '已加入「${playlist.name}」' : '已移出「${playlist.name}」');
    }
  }

  Future<void> _createServerPlaylist() async {
    final name = await showPlaylistNameDialog(
      context,
      title: '新建播放列表',
      hint: '给账号播放列表起个名字',
    );
    if (name == null || !mounted) return;
    final state = context.read<ServerPlaylistsState>();
    final error = await state.createPlaylist(name);
    if (!mounted) return;
    if (error != null) {
      showSnack(context, error, error: true);
      return;
    }
    ServerPlaylist? created;
    for (final playlist in state.playlists) {
      if (playlist.name == name) {
        created = playlist;
        break;
      }
    }
    if (created == null) return;
    await _toggleServer(created, true);
  }

  Future<void> _addToLocal(DedicatedPlaylist playlist) async {
    setState(() => _busy = true);
    try {
      final services = context.read<AppServices>();
      final preferLossless = !context.read<AppSettings>().preferLowQuality;
      final tracks = await services.api.fetchPlayableTracks(
        _work,
        preferLossless: preferLossless,
      );
      if (!mounted) return;
      if (tracks.isEmpty) {
        showSnack(context, '该作品没有可加入歌单的音频', error: true);
        return;
      }
      final entries = [
        for (final track in tracks)
          PlaylistEntry.fromPlaybackTrack(
            buildPlaybackTrack(
              work: _work,
              playableTrack: track,
              trackCount: tracks.length,
              coverUrl: _work.coverUrl,
            ),
          ),
      ];
      final added = await context.read<PlaylistState>().addEntries(
        playlist.id,
        entries,
      );
      if (!mounted) return;
      showSnack(context, '已加入「${playlist.name}」$added 条');
    } on Exception catch (error) {
      if (!mounted) return;
      showSnack(context, '加入歌单失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loggedIn = context.watch<AuthState>().isLoggedIn;
    final server = context.watch<ServerPlaylistsState>();
    final localPlaylists = context.watch<PlaylistState>().playlists;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('加入播放列表', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 3),
                  Text(
                    _work.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (!loggedIn)
              ListTile(
                key: const ValueKey<String>('work-playlist-login'),
                leading: Icon(Icons.lock_outline_rounded, color: scheme.outline),
                title: const Text('登录后可加入账号播放列表'),
                subtitle: const Text('本地歌单仍可使用'),
              )
            else if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                ),
              )
            else ...[
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              for (final playlist in server.playlists.where(
                (item) => !item.isSystem,
              ))
                CheckboxListTile(
                  key: ValueKey<String>(
                    'work-playlist-server-${playlist.id}',
                  ),
                  value: _memberIds.contains(playlist.id),
                  onChanged: _busy
                      ? null
                      : (value) => _toggleServer(playlist, value ?? false),
                  secondary: Icon(
                    Icons.queue_music_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                  title: Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${playlist.worksCount} 个作品 · ${playlist.privacyLabel}',
                  ),
                  controlAffinity: ListTileControlAffinity.trailing,
                ),
              ListTile(
                key: const ValueKey<String>('work-playlist-create'),
                leading: Icon(Icons.add_rounded, color: scheme.primary),
                title: const Text('新建播放列表'),
                onTap: _busy ? null : _createServerPlaylist,
              ),
            ],
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
              child: Text(
                '本地歌单',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (localPlaylists.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Text(
                  '还没有本地歌单，可在作品多选中创建',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final playlist in localPlaylists)
                ListTile(
                  key: ValueKey<String>(
                    'work-playlist-local-${playlist.id}',
                  ),
                  leading: const Icon(Icons.playlist_add_rounded),
                  title: Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text('${playlist.length} 条'),
                  onTap: _busy ? null : () => _addToLocal(playlist),
                ),
          ],
        ),
      ),
    );
  }
}
