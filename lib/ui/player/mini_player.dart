import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/playback/playback_controller.dart';
import '../navigation/app_routes.dart';
import 'player_common.dart';

/// 全局迷你播放器：有当前曲目时显示封面 / 曲名 / 歌词行 / 播放控制。
///
/// 点击进入全屏播放页；无播放内容时不占空间（由 AppShell 底部固定）。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final track = controller.current;
    if (track == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final lyricLine = controller.lyric?.cueAt(controller.position)?.text;
    final total = controller.duration;
    final ratio = total.inMilliseconds <= 0
        ? 0.0
        : (controller.position.inMilliseconds / total.inMilliseconds).clamp(
            0.0,
            1.0,
          );
    final subtitle = (lyricLine != null && lyricLine.trim().isNotEmpty)
        ? lyricLine.trim()
        : track.subtitle;
    final busy = controller.isLoading || controller.isBuffering;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -150) {
          unawaited(AppRoutes.openPlayer(context));
        }
      },
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        child: InkWell(
          onTap: () => unawaited(AppRoutes.openPlayer(context)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(
                value: ratio,
                minHeight: 2,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                child: Row(
                  children: [
                    PlayerCoverImage(
                      url: trackCoverUrl(context, track),
                      width: 44,
                      height: 44,
                      borderRadius: 10,
                      iconSize: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.trackTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: controller.isPlaying ? '暂停' : '播放',
                      onPressed: () => unawaited(controller.togglePlay()),
                      icon: busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              controller.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                    ),
                    IconButton(
                      tooltip: '下一首',
                      onPressed: () => unawaited(controller.next()),
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
