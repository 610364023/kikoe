import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../data/models/dedicated_playlist.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/work/work_file_plan.dart';
import '../../state/playback_source_state.dart';
import '../common/pill_widgets.dart';
import 'detail_album_list.dart';
import 'detail_original_list.dart';
import 'work_actions.dart';

/// 详情页文件列表：模式切换（原始 / 专辑）+ 译文切名 + 内容。
///
/// - 模式切换为纯 Material Icons 图标胶囊分段（原始=account_tree，专辑=queue_music），无文字；
/// - 专辑段始终可点击（无专门播放列表时显示默认列表）；
/// - 译文/原文切换同样为纯图标胶囊分段（translate），无文字。
class TrackListSection extends StatelessWidget {
  const TrackListSection({
    super.key,
    required this.work,
    required this.plan,
    required this.playlists,
    required this.albumMode,
    required this.hasPlaylists,
    required this.showOriginalNames,
    required this.onModeChanged,
    required this.onNamesChanged,
    required this.selectionMode,
    required this.selectedKeys,
    required this.onToggleSelection,
    required this.onPlayTrack,
    required this.onOpenDocument,
    required this.onOpenImage,
  });

  final Work work;
  final WorkFilePlan plan;

  /// 当前作品的专门播放列表（专辑模式内容）。
  final List<DedicatedPlaylist> playlists;

  final bool albumMode;

  /// 当前作品是否存在专门播放列表（决定专辑段是否可用）。
  final bool hasPlaylists;

  final bool showOriginalNames;

  final ValueChanged<bool> onModeChanged;
  final ValueChanged<bool> onNamesChanged;

  final bool selectionMode;
  final Set<String> selectedKeys;
  final ValueChanged<String> onToggleSelection;
  final ValueChanged<PlayableTrack> onPlayTrack;
  final ValueChanged<TrackNode> onOpenDocument;
  final ValueChanged<TrackNode> onOpenImage;

  @override
  Widget build(BuildContext context) {
    final blurImagePreviews =
        work.nsfw && context.read<AppServices>().settings.blurNsfwCovers;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                PillSegmented<String>(
                  keyPrefix: 'detail-mode',
                  dense: true,
                  segments: [
                    PillSegment<String>(
                      value: 'original',
                      icon: Icons.account_tree_rounded,
                      tooltip: '原始文件',
                    ),
                    PillSegment<String>(
                      value: 'album',
                      icon: Icons.queue_music_rounded,
                      tooltip: hasPlaylists ? '播放列表' : '默认列表',
                    ),
                  ],
                  selected: albumMode ? 'album' : 'original',
                  onChanged: (value) => onModeChanged(value == 'album'),
                ),
                const Spacer(),
                // 译文/原文切换：单个图标按钮（不显示文字）。
                _NameToggleButton(
                  key: const ValueKey<String>('detail-name-toggle'),
                  showOriginalNames: showOriginalNames,
                  onToggle: () => onNamesChanged(!showOriginalNames),
                ),
              ],
            ),
          ),
        ),
        if (albumMode)
          SliverToBoxAdapter(
            child: AlbumPlaylistList(
              work: work,
              defaultTracks: plan.mainTracks,
              playlists: playlists,
              showOriginalNames: showOriginalNames,
            ),
          )
        else
          OriginalFileList(
            plan: plan,
            showOriginalNames: showOriginalNames,
            selectionMode: selectionMode,
            selectedKeys: selectedKeys,
            onToggleSelection: onToggleSelection,
            onPlayTrack: onPlayTrack,
            blurImagePreviews: blurImagePreviews,
            onPlayFolder: (tracks) {
              if (tracks.isEmpty) return;
              context.read<PlaybackSourceState>().setPlaylistName(null);
              playTrackAt(context, work, tracks, 0);
            },
            onOpenDocument: onOpenDocument,
            onOpenImage: onOpenImage,
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    );
  }
}

/// 译文/原文切换按钮：只有一个翻译图标；显示译文时为实心高亮，原文时为灰底。
class _NameToggleButton extends StatelessWidget {
  const _NameToggleButton({
    super.key,
    required this.showOriginalNames,
    required this.onToggle,
  });

  final bool showOriginalNames;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = !showOriginalNames;
    return Tooltip(
      message: active ? '当前显示译文名（点击显示原文）' : '当前显示原文名（点击显示译文）',
      child: Material(
        color: active ? scheme.primary : scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Icon(
              Icons.translate_rounded,
              size: 18,
              color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// 文件列表加载骨架（无缓存时的列表区域占位）。
class TrackListSkeleton extends StatelessWidget {
  const TrackListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.surfaceContainerHighest;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          children: [
            for (var i = 0; i < 8; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 12,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Container(
                            height: 9,
                            width: 90,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
