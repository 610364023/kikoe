import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/playback_track.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/playback_source_state.dart';
import '../common/marquee_text.dart';
import '../navigation/app_routes.dart';
import 'player_common.dart';
import 'player_page.dart';

/// 全局迷你播放器：左侧贴边封面 + 曲名/作品行 + 播放键 + 播放列表键。
///
/// 交互：点击打开播放页；上滑打开播放页；左右滑动切换上一首/下一首。
/// - 使用 `Selector` 拆分订阅（曲目 / 播放状态），进度条单独订阅
///   [PlaybackController.positionListenable]，避免每 220ms 重建整条控件；
/// - 行高直接固定为封面高（62dp），移除 `IntrinsicHeight` 二次布局；
/// - 跑马灯自带 `RepaintBoundary` 隔离重绘。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  static const double _coverHeight = 62;

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlaybackController, PlaybackTrack?>(
      (c) => c.current,
    );
    if (track == null) return const SizedBox.shrink();

    final controller = context.read<PlaybackController>();
    final theme = Theme.of(context);
    final playlistName = context.select<PlaybackSourceState, String?>(
      (s) => s.fromPlaylist ? s.playlistName : null,
    );
    // 灰字：播放列表名优先；非播放列表来源时显示作品标题。
    final grayTitle = playlistName ?? cleanPlayerWorkTitle(track.workTitle);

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
            _MiniProgressBar(controller: controller),
            SizedBox(
              height: _coverHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  PlayerCoverStrip(
                    url: trackCoverUrl(context, track),
                    height: _coverHeight,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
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
                  ),
                  Selector<
                    PlaybackController,
                    ({bool isPlaying, bool isLoading, bool isBuffering})
                  >(
                    selector: (_, c) => (
                      isPlaying: c.isPlaying,
                      isLoading: c.isLoading,
                      isBuffering: c.isBuffering,
                    ),
                    builder: (context, status, _) => IconButton(
                      key: const Key('mini-play-pause'),
                      tooltip: status.isPlaying ? '暂停' : '播放',
                      onPressed: () => unawaited(controller.togglePlay()),
                      icon: _MiniPlayIcon(
                        isPlaying: status.isPlaying,
                        busy: status.isLoading || status.isBuffering,
                      ),
                    ),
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
          ],
        ),
      ),
    );
  }
}

class _MiniProgressBar extends StatelessWidget {
  const _MiniProgressBar({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = context.select<PlaybackController, Duration>(
      (c) => c.duration,
    );
    return RepaintBoundary(
      child: ValueListenableBuilder<Duration>(
        valueListenable: controller.positionListenable,
        builder: (context, position, _) {
          final ratio = total.inMilliseconds <= 0
              ? 0.0
              : (position.inMilliseconds / total.inMilliseconds).clamp(
                  0.0,
                  1.0,
                );
          return LinearProgressIndicator(
            value: ratio,
            minHeight: 2,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          );
        },
      ),
    );
  }
}

class _MiniPlayIcon extends StatelessWidget {
  const _MiniPlayIcon({required this.isPlaying, required this.busy});

  final bool isPlaying;
  final bool busy;

  @override
  Widget build(BuildContext context) {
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
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: 26,
          ),
        ],
      ),
    );
  }
}
