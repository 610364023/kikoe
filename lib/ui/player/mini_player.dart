import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/playback/playback_controller.dart';
import '../../state/playback_source_state.dart';
import '../common/marquee_text.dart';
import '../navigation/app_routes.dart';
import 'player_common.dart';
import 'player_page.dart';

/// 全局迷你播放器：左侧贴边封面 + 曲名/歌词行 + 播放键 + 播放列表键。
///
/// 交互：点击打开播放页；上滑打开播放页；左右滑动切换上一首/下一首。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  static const double _coverHeight = 62;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final track = controller.current;
    if (track == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final source = context.watch<PlaybackSourceState>();
    final total = controller.duration;
    final ratio = total.inMilliseconds <= 0
        ? 0.0
        : (controller.position.inMilliseconds / total.inMilliseconds).clamp(
            0.0,
            1.0,
          );
    // 灰字：播放列表名优先；非播放列表来源时显示作品标题。
    final grayTitle = source.fromPlaylist
        ? source.playlistName!
        : cleanPlayerWorkTitle(track.workTitle);

    return GestureDetector(
      key: const Key('mini-player'),
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(AppRoutes.openPlayer(context)),
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -260) {
          unawaited(controller.next());
        } else if (velocity > 260) {
          unawaited(controller.previous());
        }
      },
      onVerticalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -220) unawaited(AppRoutes.openPlayer(context));
      },
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: ratio,
              minHeight: 2,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _coverHeight),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PlayerCoverStrip(
                      url: trackCoverUrl(context, track),
                      height: _coverHeight,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 曲目名：强制单行横向滚动，长文件名不换行、不撑高。
                            SizedBox(
                              width: double.infinity,
                              child: MarqueeText(
                                key: const Key('mini-track-title'),
                                text: track.trackTitle,
                                velocity: 24,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  height: 1.3,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            SizedBox(
                              width: double.infinity,
                              child: MarqueeText(
                                key: const Key('mini-work-title'),
                                text: grayTitle,
                                velocity: 22,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('mini-play-pause'),
                      tooltip: controller.isPlaying ? '暂停' : '播放',
                      onPressed: () => unawaited(controller.togglePlay()),
                      icon: _MiniPlayIcon(controller: controller),
                    ),
                    IconButton(
                      key: const Key('mini-queue'),
                      tooltip: '播放列表',
                      onPressed: () {
                        PlayerPage.openQueueOnStart = true;
                        unawaited(AppRoutes.openPlayer(context));
                      },
                      icon: const Icon(Icons.queue_music_rounded),
                    ),
                    const SizedBox(width: 2),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniPlayIcon extends StatelessWidget {
  const _MiniPlayIcon({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final busy = controller.isLoading || controller.isBuffering;
    return SizedBox(
      width: 28,
      height: 28,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (busy)
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          Icon(
            controller.isPlaying
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            size: 26,
          ),
        ],
      ),
    );
  }
}
