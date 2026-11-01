import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/utils/subtitle_parser.dart';
import '../../state/playback/playback_controller.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import 'player_common.dart';

/// 歌词模式的主区域：**左对齐**、行距紧凑、自动滚动高亮当前行。
///
/// - 顶部小条展示歌词来源（内嵌字幕 / ASR），并提供重新生成 ASR 歌词入口；
/// - 点击歌词区域任意位置会退出歌词模式（回到封面模式）；
/// - 无歌词时优雅显示空态与「生成 ASR 歌词」按钮。
class FullLyricsView extends StatefulWidget {
  const FullLyricsView({
    super.key,
    required this.controller,
    required this.onExit,
  });

  final PlaybackController controller;
  final VoidCallback onExit;

  @override
  State<FullLyricsView> createState() => _FullLyricsViewState();
}

class _FullLyricsViewState extends State<FullLyricsView> {
  static const double _lineExtent = 50;

  final ScrollController _scrollController = ScrollController();
  int _lastIndex = -2;
  Object? _lastLyric;
  DateTime _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _generating = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // ASR
  // ---------------------------------------------------------------------------

  Future<void> _generateAsr() async {
    final controller = widget.controller;
    final track = controller.current;
    if (track == null || _generating) return;
    final work = workForTrack(track, controller.currentWork);
    final playable = playableTrackFor(work, track);
    setState(() => _generating = true);
    try {
      await showAsrSheet(context, work: work, track: playable);
      if (!mounted) return;
      await controller.reloadLyric();
      if (!mounted) return;
      if (controller.lyric == null) {
        showSnack(context, '暂未获取到歌词，可稍后重试');
      } else {
        showSnack(context, '歌词已更新');
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  // ---------------------------------------------------------------------------
  // 自动滚动
  // ---------------------------------------------------------------------------

  void _scheduleAutoScroll(int index) {
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (DateTime.now().isBefore(_userScrollUntil)) return;
      final position = _scrollController.position;
      final target =
          (index * _lineExtent -
                  position.viewportDimension / 2 +
                  _lineExtent / 2)
              .clamp(0.0, position.maxScrollExtent);
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final lyric = controller.lyric;
    final hasLyric = lyric != null && lyric.cues.isNotEmpty;
    final theme = Theme.of(context);

    return GestureDetector(
      key: const Key('lyrics-fullscreen'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onExit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSourceRow(context, controller, hasLyric),
          Expanded(
            child: !hasLyric
                ? _buildEmpty(context)
                : (lyric.isSynced
                      ? _buildSynced(context, controller)
                      : _buildPlain(context, lyric)),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 2),
            child: Text(
              '轻触歌词区返回封面模式',
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.24),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceRow(
    BuildContext context,
    PlaybackController controller,
    bool hasLyric,
  ) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 0, 4),
      child: Row(
        children: [
          if (hasLyric)
            Container(
              key: const Key('lyrics-source'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                lyricSourceLabel(controller.lyricSource),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white70,
                ),
              ),
            ),
          const Spacer(),
          if (_generating)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              ),
            )
          else
            IconButton(
              key: const Key('lyrics-generate-asr'),
              tooltip: '生成 ASR 歌词',
              visualDensity: VisualDensity.compact,
              onPressed: () => unawaited(_generateAsr()),
              icon: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white70,
                size: 20,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSynced(BuildContext context, PlaybackController controller) {
    final theme = Theme.of(context);
    final lyric = controller.lyric;
    if (lyric == null) return const SizedBox.shrink();

    if (!identical(_lastLyric, lyric)) {
      _lastLyric = lyric;
      _lastIndex = -2;
    }
    final currentIndex = lyric.indexAt(controller.position);
    if (currentIndex != _lastIndex) {
      _lastIndex = currentIndex;
      _scheduleAutoScroll(currentIndex);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          _userScrollUntil = DateTime.now().add(const Duration(seconds: 3));
        }
        return false;
      },
      child: ListView.builder(
        controller: _scrollController,
        itemExtent: _lineExtent,
        padding: const EdgeInsets.symmetric(vertical: 12),
        itemCount: lyric.cues.length,
        itemBuilder: (context, index) {
          final cue = lyric.cues[index];
          final active = index == currentIndex;
          return Align(
            alignment: Alignment.centerLeft,
            child: Text(
              cue.text,
              textAlign: TextAlign.left,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: active
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.42),
                fontSize: active ? 19 : 17.5,
                height: 1.28,
                fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                shadows: active
                    ? [
                        Shadow(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.45,
                          ),
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPlain(BuildContext context, SubtitleDocument lyric) {
    final theme = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.only(left: 4, right: 16, top: 8, bottom: 16),
      itemCount: lyric.cues.length,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          lyric.cues[index].text,
          textAlign: TextAlign.left,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: Colors.white.withValues(alpha: 0.78),
            fontSize: 17.5,
            height: 1.32,
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 48,
              color: Colors.white.withValues(alpha: 0.24),
            ),
            const SizedBox(height: 12),
            Text(
              '本曲暂无歌词',
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '可以基于音频生成 ASR 歌词，\n生成完成后会自动在这里显示。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white38,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              key: const Key('lyrics-empty-asr'),
              onPressed: _generating ? null : () => unawaited(_generateAsr()),
              icon: _generating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(_generating ? '正在打开…' : '生成 ASR 歌词'),
            ),
          ],
        ),
      ),
    );
  }
}
