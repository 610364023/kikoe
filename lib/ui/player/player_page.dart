import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/work.dart';
import '../../state/app_settings.dart';
import '../../state/playback/playback_controller.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import 'ab_loop_sheet.dart';
import 'lyrics_fullscreen.dart';
import 'player_common.dart';
import 'queue_sheet.dart';
import 'sleep_timer_sheet.dart';

/// 全屏播放页：**固定单屏布局，不滚动**。
///
/// 结构（参考用户另一客户端）：
/// 顶栏[返回 | 作品名 | 分享 / 更多] → 封面（完整比例，左右 -10s/+10s，
/// 左下 CV）→ 曲目标题 → 次级控件行[定时 / A-B / 收藏 / 词] →
/// 进度条（缓冲 + A-B 标记 + 拖动预览）→ 主控件行[队列 / 上一首 /
/// 播放暂停 / 下一首 / 循环]。
///
/// 点「词」进入覆盖式全屏歌词；系统返回会先收回歌词再退出播放页。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

/// 更多菜单项。
enum _MoreAction { sleep, ab, speed, volume, shuffle, quality }

class _PlayerPageState extends State<PlayerPage> {
  PlaybackController? _controller;
  String? _lastErrorShown;
  bool _lyricsMode = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = context.read<PlaybackController>();
    if (!identical(_controller, controller)) {
      _controller?.removeListener(_handleControllerEvent);
      _controller = controller;
      controller.addListener(_handleControllerEvent);
      // 进入页面时控制器可能已处于错误状态，补一次检查以弹出 SnackBar。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _handleControllerEvent();
      });
    }
  }

  void _handleControllerEvent() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    if (controller.current == null && _lyricsMode) {
      setState(() => _lyricsMode = false);
    }
    final message = controller.errorMessage;
    if (controller.hasError && message != null && message != _lastErrorShown) {
      _lastErrorShown = message;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(message),
              duration: const Duration(seconds: 5),
              action: SnackBarAction(
                label: '重试',
                onPressed: () => unawaited(controller.play()),
              ),
            ),
          );
      });
    }
    if (!controller.hasError) _lastErrorShown = null;
  }

  @override
  void dispose() {
    _controller?.removeListener(_handleControllerEvent);
    super.dispose();
  }

  void _openLyrics() {
    if (_lyricsMode) return;
    setState(() => _lyricsMode = true);
  }

  void _closeLyrics() {
    if (!_lyricsMode) return;
    setState(() => _lyricsMode = false);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackController>();
    final track = controller.current;
    if (track == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('正在播放')),
        body: const EmptyState(
          icon: Icons.music_note_rounded,
          title: '暂无播放内容',
          subtitle: '去作品详情页选择曲目开始播放',
        ),
      );
    }

    return PopScope(
      canPop: !_lyricsMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _lyricsMode) _closeLyrics();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _PlayerBackground(track: track),
            SafeArea(
              child: Column(
                children: [
                  _lyricsMode
                      ? _buildLyricsTopBar(context, controller)
                      : _buildTopBar(context, controller),
                  Expanded(
                    child: _lyricsMode
                        ? _buildLyricsBody(context, controller)
                        : _buildCoverBody(context, controller),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 顶栏
  // ---------------------------------------------------------------------------

  Widget _buildTopBar(BuildContext context, PlaybackController controller) {
    final theme = Theme.of(context);
    final title =
        controller.currentWork?.title ?? controller.current?.workTitle ?? '';
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          IconButton(
            key: const Key('player-back'),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            key: const Key('player-share'),
            tooltip: '分享',
            onPressed: () => unawaited(_showShareSheet(context, controller)),
            icon: const Icon(
              Icons.share_outlined,
              color: Colors.white70,
              size: 21,
            ),
          ),
          PopupMenuButton<_MoreAction>(
            key: const Key('player-more'),
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
            onSelected: (action) =>
                _handleMoreAction(context, controller, action),
            itemBuilder: (context) => _buildMoreMenuItems(controller),
          ),
        ],
      ),
    );
  }

  /// 歌词模式顶栏：收起按钮 + 封面缩略图 + 曲目/作品名 + 更多。
  Widget _buildLyricsTopBar(
    BuildContext context,
    PlaybackController controller,
  ) {
    final theme = Theme.of(context);
    final track = controller.current;
    final workTitle = controller.currentWork?.title ?? track?.workTitle ?? '';
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          IconButton(
            key: const Key('lyrics-close'),
            tooltip: '收起歌词',
            onPressed: _closeLyrics,
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(width: 2),
          PlayerCoverImage(
            url: track == null ? null : trackCoverUrl(context, track),
            width: 34,
            height: 34,
            borderRadius: 6,
            iconSize: 16,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track?.trackTitle ?? '歌词',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (workTitle.isNotEmpty)
                  Text(
                    workTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white54,
                    ),
                  ),
              ],
            ),
          ),
          PopupMenuButton<_MoreAction>(
            key: const Key('player-more'),
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
            onSelected: (action) =>
                _handleMoreAction(context, controller, action),
            itemBuilder: (context) => _buildMoreMenuItems(controller),
          ),
        ],
      ),
    );
  }

  List<PopupMenuEntry<_MoreAction>> _buildMoreMenuItems(
    PlaybackController controller,
  ) {
    return [
      const PopupMenuItem(
        value: _MoreAction.sleep,
        child: _MenuRow(icon: Icons.bedtime_rounded, label: '定时关闭'),
      ),
      const PopupMenuItem(
        value: _MoreAction.ab,
        child: _MenuRow(icon: Icons.linear_scale_rounded, label: 'A-B 循环'),
      ),
      const PopupMenuItem(
        value: _MoreAction.speed,
        child: _MenuRow(icon: Icons.speed_rounded, label: '播放速度'),
      ),
      const PopupMenuItem(
        value: _MoreAction.volume,
        child: _MenuRow(icon: Icons.volume_up_rounded, label: '音量'),
      ),
      PopupMenuItem(
        value: _MoreAction.shuffle,
        child: _MenuRow(
          icon: controller.shuffleEnabled
              ? Icons.shuffle_on_rounded
              : Icons.shuffle_rounded,
          label: controller.shuffleEnabled ? '随机播放（已开启）' : '随机播放',
        ),
      ),
      const PopupMenuItem(
        value: _MoreAction.quality,
        child: _MenuRow(icon: Icons.high_quality_rounded, label: '音质与缓存'),
      ),
    ];
  }

  void _handleMoreAction(
    BuildContext context,
    PlaybackController controller,
    _MoreAction action,
  ) {
    switch (action) {
      case _MoreAction.sleep:
        unawaited(showSleepTimerSheet(context));
      case _MoreAction.ab:
        unawaited(showAbLoopSheet(context));
      case _MoreAction.speed:
        unawaited(_showSpeedSheet(context, controller));
      case _MoreAction.volume:
        unawaited(_showVolumeDialog(context, controller));
      case _MoreAction.shuffle:
        unawaited(controller.toggleShuffle());
      case _MoreAction.quality:
        unawaited(_showQualityInfoDialog(context, controller));
    }
  }

  // ---------------------------------------------------------------------------
  // 主体（固定单屏，无滚动）
  // ---------------------------------------------------------------------------

  /// 默认封面模式：顶栏 → 封面 → 曲目大字 → 歌词预览（占剩余空白）→
  /// 次级行（定时 / A-B / 收藏）→ 进度条 → 主控件行。整页固定不滚动。
  Widget _buildCoverBody(BuildContext context, PlaybackController controller) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 600;
        final lyric = controller.lyric;
        final hasLyric = lyric != null && lyric.cues.isNotEmpty;
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 6 : 10),
          child: Column(
            children: [
              Expanded(
                flex: hasLyric ? 5 : 6,
                child: _CoverArea(controller: controller),
              ),
              SizedBox(height: compact ? 6 : 10),
              _TrackHeading(controller: controller, compact: compact),
              SizedBox(height: compact ? 4 : 8),
              if (hasLyric)
                Expanded(
                  flex: 4,
                  child: _LyricsPreview(
                    controller: controller,
                    onTap: _openLyrics,
                  ),
                )
              else
                _NoLyricsHint(compact: compact, onTap: _openLyrics),
              SizedBox(height: compact ? 2 : 6),
              _SecondaryActionsRow(controller: controller),
              SizedBox(height: compact ? 2 : 6),
              _ProgressRow(controller: controller),
              SizedBox(height: compact ? 2 : 4),
              _MainControlsRow(controller: controller, compact: compact),
            ],
          ),
        );
      },
    );
  }

  /// 歌词模式：顶栏（缩略封面+标题）→ 歌词占满主要区域（左对齐）→
  /// 完整控制栏（次级行 / 进度 / 主控件）。点击歌词区/收起/返回退出。
  Widget _buildLyricsBody(BuildContext context, PlaybackController controller) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 600;
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 6 : 10),
          child: Column(
            children: [
              Expanded(
                child: FullLyricsView(
                  controller: controller,
                  onExit: _closeLyrics,
                ),
              ),
              SizedBox(height: compact ? 2 : 6),
              _SecondaryActionsRow(controller: controller),
              SizedBox(height: compact ? 2 : 6),
              _ProgressRow(controller: controller),
              SizedBox(height: compact ? 2 : 4),
              _MainControlsRow(controller: controller, compact: compact),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 分享 / 更多面板
  // ---------------------------------------------------------------------------

  Future<void> _showShareSheet(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final track = controller.current;
    if (track == null) return;
    final work = workForTrack(track, controller.currentWork);
    final shareText = [
      track.trackTitle,
      '${work.title}${track.groupPath.isEmpty ? '' : ' · ${track.groupPath}'}',
      if (track.workNo.isNotEmpty) track.workNo,
    ].join('\n');
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Text('分享', style: Theme.of(context).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.copy_all_rounded),
              title: const Text('复制曲目信息'),
              subtitle: Text(
                shareText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () {
                unawaited(Clipboard.setData(ClipboardData(text: shareText)));
                Navigator.of(sheetContext).pop();
                showSnack(context, '已复制曲目信息');
              },
            ),
            if (track.workNo.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.tag_rounded),
                title: const Text('复制作品编号'),
                subtitle: Text(track.workNo),
                onTap: () {
                  unawaited(
                    Clipboard.setData(ClipboardData(text: track.workNo)),
                  );
                  Navigator.of(sheetContext).pop();
                  showSnack(context, '已复制作品编号');
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showSpeedSheet(
    BuildContext context,
    PlaybackController controller,
  ) {
    const speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Text(
                '播放速度',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            for (final speed in speeds)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(speed == 1.0 ? '1.0x（正常）' : '${speed}x'),
                trailing: (controller.speed - speed).abs() < 0.01
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  unawaited(controller.setSpeed(speed));
                  Navigator.of(sheetContext).pop();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showVolumeDialog(
    BuildContext context,
    PlaybackController controller,
  ) {
    var value = controller.volume;
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('音量'),
          content: Row(
            children: [
              const Icon(Icons.volume_mute_rounded),
              Expanded(
                child: Slider(
                  value: value,
                  onChanged: (next) {
                    setState(() => value = next);
                    unawaited(controller.setVolume(next));
                  },
                ),
              ),
              Text('${(value * 100).round()}%'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQualityInfoDialog(
    BuildContext context,
    PlaybackController controller,
  ) {
    final track = controller.current;
    if (track == null) return Future<void>.value();
    final settings = context.read<AppSettings>();
    final isLocal = track.localPath != null && track.localPath!.isNotEmpty;
    final rows = <String>[
      '音质偏好：${settings.preferLowQuality ? '压缩（省流）' : '原声'}',
      '边听边缓存：${settings.enableStreamCache ? '已开启' : '已关闭'}',
      '曲目音质标记：${track.quality == 'low' ? '压缩' : '原声'}',
      '当前来源：${isLocal ? '本地文件' : '网络流'}',
      '作品：${track.workTitle}',
      if (track.groupPath.isNotEmpty) '分组：${track.groupPath}',
      if (isLocal) '本地路径：${track.localPath}',
    ];
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('音质与缓存'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(row),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 背景 / 菜单行
// -----------------------------------------------------------------------------

class _PlayerBackground extends StatelessWidget {
  const _PlayerBackground({required this.track});

  final PlaybackTrack track;

  @override
  Widget build(BuildContext context) {
    final cover = trackCoverUrl(context, track);
    const placeholder = ColoredBox(color: Color(0xFF15151A));
    return Stack(
      fit: StackFit.expand,
      children: [
        if (cover != null && cover.isNotEmpty)
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 42, sigmaY: 42),
            child: CachedNetworkImage(
              imageUrl: cover,
              fit: BoxFit.cover,
              placeholder: (_, __) => placeholder,
              errorWidget: (_, __, ___) => placeholder,
            ),
          )
        else
          placeholder,
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.42),
                Colors.black.withValues(alpha: 0.74),
                Colors.black.withValues(alpha: 0.94),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 20), const SizedBox(width: 10), Text(label)],
    );
  }
}

// -----------------------------------------------------------------------------
// 封面区（完整比例 + 左右 ±10s + 左下 CV + 状态角标）
// -----------------------------------------------------------------------------

class _CoverArea extends StatelessWidget {
  const _CoverArea({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final track = controller.current;
    final work = track == null
        ? controller.currentWork
        : workForTrack(track, controller.currentWork);
    final coverNames =
        work?.vas
            .map((va) => va.name.trim())
            .where((name) => name.isNotEmpty)
            .toList() ??
        const <String>[];
    final cvLabel = coverNames.isEmpty
        ? ''
        : 'CV：${coverNames.take(3).join(' / ')}';
    final status = _statusLabel(controller);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = math
            .min(constraints.maxWidth, constraints.maxHeight)
            .clamp(80.0, 460.0)
            .toDouble();
        final sideSize = (size * 0.19).clamp(38.0, 60.0).toDouble();
        return Center(
          child: SizedBox(
            key: const Key('player-cover'),
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 30,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: PlayerCoverImage(
                      url: track == null ? null : trackCoverUrl(context, track),
                      borderRadius: 8,
                      fit: BoxFit.contain,
                      iconSize: size * 0.22,
                    ),
                  ),
                ),
                if (cvLabel.isNotEmpty)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 10,
                    child: Text(
                      cvLabel,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        shadows: [
                          Shadow(color: Colors.black87, blurRadius: 6),
                          Shadow(color: Colors.black54, blurRadius: 2),
                        ],
                      ),
                    ),
                  ),
                if (status != null)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        status,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _SeekStepButton(
                    seconds: -10,
                    size: sideSize,
                    icon: Icons.replay_10_rounded,
                    onTap: () => _seekRelative(-10),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: _SeekStepButton(
                    seconds: 10,
                    size: sideSize,
                    icon: Icons.forward_10_rounded,
                    onTap: () => _seekRelative(10),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _seekRelative(int seconds) {
    final target = controller.position + Duration(seconds: seconds);
    unawaited(controller.seek(target));
  }

  String? _statusLabel(PlaybackController controller) {
    if (controller.hasError) return '播放失败';
    if (controller.isLoading) return '加载中';
    if (controller.isBuffering) return '缓冲中';
    if (!controller.isPlaying && controller.position > Duration.zero) {
      return '已暂停 ${FormatUtils.duration(controller.position)}';
    }
    return null;
  }
}

class _SeekStepButton extends StatelessWidget {
  const _SeekStepButton({
    required this.seconds,
    required this.size,
    required this.icon,
    required this.onTap,
  });

  final int seconds;
  final double size;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: seconds < 0 ? '后退 10 秒' : '前进 10 秒',
      child: Material(
        color: Colors.black.withValues(alpha: 0.35),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: Colors.white, size: size * 0.46),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 曲目信息
// -----------------------------------------------------------------------------

class _TrackHeading extends StatelessWidget {
  const _TrackHeading({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    if (track == null) return const SizedBox.shrink();
    final subtitle = track.groupPath.isEmpty
        ? track.workTitle
        : '${track.workTitle} · ${track.groupPath}';
    return Column(
      children: [
        Text(
          track.trackTitle,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: compact ? 19 : 22,
            height: 1.22,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: compact ? 11.5 : 12.5,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 歌词预览（默认封面模式）与无歌词提示
// -----------------------------------------------------------------------------

/// 封面模式下的歌词预览：显示当前行附近 3~5 行，当前行高亮，点击进入歌词模式。
class _LyricsPreview extends StatelessWidget {
  const _LyricsPreview({required this.controller, required this.onTap});

  final PlaybackController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lyric = controller.lyric;
    if (lyric == null || lyric.cues.isEmpty) return const SizedBox.shrink();
    final cues = lyric.cues;
    final synced = lyric.isSynced;
    final currentIndex = synced ? lyric.indexAt(controller.position) : -1;

    return LayoutBuilder(
      builder: (context, constraints) {
        const lineExtent = 30.0;
        final maxLines = (constraints.maxHeight / lineExtent).floor().clamp(
          3,
          5,
        );
        final total = math.min(maxLines, cues.length);
        var start = 0;
        if (synced && currentIndex >= 0) {
          start = (currentIndex - total ~/ 2).clamp(
            0,
            math.max(cues.length - total, 0),
          );
        }
        final lines = <Widget>[];
        for (var offset = 0; offset < total; offset++) {
          final index = start + offset;
          final cue = cues[index];
          final active = synced && index == currentIndex;
          lines.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(
                cue.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: active
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.42),
                  fontSize: active ? 16 : 14,
                  height: 1.3,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          );
        }
        return InkWell(
          key: const Key('player-lyrics-preview'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ...lines,
              const SizedBox(height: 4),
              Text(
                '轻触查看完整歌词',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.3),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 无歌词时的紧凑提示（不占用大面积空白）。
class _NoLyricsHint extends StatelessWidget {
  const _NoLyricsHint({required this.compact, required this.onTap});

  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: compact ? 46 : 54,
      child: InkWell(
        key: const Key('player-lyrics-empty'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lyrics_outlined,
                  size: 16,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
                const SizedBox(width: 6),
                Text(
                  '暂无歌词',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.62),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '· 轻触生成/查看',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
              ],
            ),
            if (!compact) ...[
              const SizedBox(height: 4),
              Text(
                '可基于音频生成 ASR 歌词',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.3),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SecondaryActionsRow extends StatelessWidget {
  const _SecondaryActionsRow({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final track = controller.current;
    final collection = context.watch<CollectionState>();
    final work = track == null
        ? null
        : workForTrack(track, controller.currentWork);
    final isFavorite = work != null && collection.isFavorite(work.id);
    final sleep = controller.sleepTimer;
    final loop = controller.abLoop;

    return SizedBox(
      height: 44,
      child: Row(
        children: [
          _RoundAction(
            key: const Key('player-sleep'),
            icon: Icons.bedtime_rounded,
            tooltip: '定时关闭',
            active: sleep.isActive,
            badge: _sleepBadge(sleep),
            onTap: () => unawaited(showSleepTimerSheet(context)),
          ),
          const SizedBox(width: 2),
          _RoundAction(
            key: const Key('player-ab-loop'),
            icon: Icons.linear_scale_rounded,
            tooltip: 'A-B 循环',
            active: loop.enabled,
            badge: loop.isComplete ? 'AB' : null,
            onTap: () => unawaited(showAbLoopSheet(context)),
          ),
          const SizedBox(width: 2),
          _RoundAction(
            key: const Key('player-favorite'),
            icon: isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
            tooltip: isFavorite ? '取消收藏' : '收藏',
            active: isFavorite,
            activeColor: Colors.amber,
            onTap: () => unawaited(_toggleFavorite(context, collection, work)),
          ),
        ],
      ),
    );
  }

  static Future<void> _toggleFavorite(
    BuildContext context,
    CollectionState collection,
    Work? work,
  ) async {
    if (work == null) return;
    final added = await collection.toggleFavorite(work);
    if (!context.mounted) return;
    showSnack(context, added ? '已收藏' : '已取消收藏');
  }

  static String? _sleepBadge(SleepTimerState sleep) {
    if (!sleep.isActive) return null;
    if (sleep.mode == SleepTimerMode.endOfTrack) return '曲末';
    final remaining = sleep.remaining;
    if (remaining == null) return '定时';
    if (remaining.inHours > 0) return '${remaining.inHours}h';
    if (remaining.inMinutes > 0) return '${remaining.inMinutes}m';
    return '${remaining.inSeconds}s';
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.activeColor,
    this.badge,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active ? (activeColor ?? Colors.white) : Colors.white70;
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: active ? 0.16 : 0.07),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              if (badge != null)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge!,
                      style: TextStyle(
                        color: theme.colorScheme.onPrimary,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 进度条（缓冲 + A-B 标记 + 拖动预览）
// -----------------------------------------------------------------------------

class _ProgressRow extends StatefulWidget {
  const _ProgressRow({required this.controller});

  final PlaybackController controller;

  @override
  State<_ProgressRow> createState() => _ProgressRowState();
}

class _ProgressRowState extends State<_ProgressRow> {
  bool _dragging = false;
  Duration _dragValue = Duration.zero;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final totalMs = math.max(controller.duration.inMilliseconds, 1);
    final displayed = _dragging ? _dragValue : controller.position;
    final valueMs = displayed.inMilliseconds.clamp(0, totalMs).toDouble();
    final bufferedMs = controller.bufferedPosition.inMilliseconds
        .clamp(0, totalMs)
        .toDouble();
    final loop = controller.abLoop;

    double ratio(Duration value) =>
        (value.inMilliseconds / totalMs).clamp(0.0, 1.0);

    final timeStyle = theme.textTheme.bodySmall?.copyWith(
      color: Colors.white.withValues(alpha: 0.66),
      fontSize: 11,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return SizedBox(
      height: 40,
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              FormatUtils.duration(displayed),
              textAlign: TextAlign.left,
              style: timeStyle,
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                const trackInset = 18.0;
                final usable = math.max(width - trackInset * 2, 1.0);
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    if (loop.isComplete)
                      Positioned(
                        left: trackInset + ratio(loop.a!) * usable,
                        width: math.max(
                          (ratio(loop.b!) - ratio(loop.a!)) * usable,
                          1.0,
                        ),
                        child: IgnorePointer(
                          child: Container(
                            height: 5,
                            decoration: BoxDecoration(
                              color: Colors.orangeAccent.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white.withValues(
                          alpha: 0.22,
                        ),
                        secondaryActiveTrackColor: Colors.white.withValues(
                          alpha: 0.45,
                        ),
                        thumbColor: Colors.white,
                        overlayColor: Colors.white24,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                      ),
                      child: Slider(
                        key: const Key('player-seek'),
                        min: 0,
                        max: totalMs.toDouble(),
                        value: valueMs,
                        secondaryTrackValue: bufferedMs,
                        onChangeStart: (value) {
                          setState(() {
                            _dragging = true;
                            _dragValue = Duration(milliseconds: value.round());
                          });
                        },
                        onChanged: (value) {
                          setState(() {
                            _dragging = true;
                            _dragValue = Duration(milliseconds: value.round());
                          });
                        },
                        onChangeEnd: (value) {
                          final target = Duration(milliseconds: value.round());
                          setState(() {
                            _dragging = false;
                            _dragValue = Duration.zero;
                          });
                          unawaited(controller.seek(target));
                        },
                      ),
                    ),
                    if (loop.a != null)
                      Positioned(
                        left: trackInset + ratio(loop.a!) * usable - 1.5,
                        child: _AbMarker(enabled: loop.enabled),
                      ),
                    if (loop.b != null)
                      Positioned(
                        left: trackInset + ratio(loop.b!) * usable - 1.5,
                        child: _AbMarker(enabled: loop.enabled),
                      ),
                  ],
                );
              },
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              FormatUtils.duration(Duration(milliseconds: totalMs)),
              textAlign: TextAlign.right,
              style: timeStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class _AbMarker extends StatelessWidget {
  const _AbMarker({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 3,
        height: 13,
        decoration: BoxDecoration(
          color: enabled
              ? Colors.orangeAccent
              : Colors.orangeAccent.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 主控件行：队列 / 上一首 / 播放暂停 / 下一首 / 循环
// -----------------------------------------------------------------------------

class _MainControlsRow extends StatelessWidget {
  const _MainControlsRow({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skipSize = compact ? 30.0 : 34.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _MainIconButton(
          key: const Key('player-queue'),
          icon: Icons.queue_music_rounded,
          tooltip: '播放队列',
          onTap: () => unawaited(showQueueSheet(context)),
        ),
        _MainIconButton(
          key: const Key('player-previous'),
          icon: Icons.skip_previous_rounded,
          tooltip: '上一首',
          iconSize: skipSize,
          onTap: () => unawaited(controller.previous()),
        ),
        _PlayPauseButton(controller: controller, compact: compact),
        _MainIconButton(
          key: const Key('player-next'),
          icon: Icons.skip_next_rounded,
          tooltip: '下一首',
          iconSize: skipSize,
          onTap: () => unawaited(controller.next()),
        ),
        _MainIconButton(
          key: const Key('player-repeat'),
          icon: controller.repeatMode == RepeatMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          tooltip: '循环：${controller.repeatMode.label}',
          active: controller.repeatMode != RepeatMode.off,
          activeColor: theme.colorScheme.primary,
          onTap: () => unawaited(_cycleRepeat(controller)),
        ),
      ],
    );
  }

  Future<void> _cycleRepeat(PlaybackController controller) async {
    final next = switch (controller.repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    await controller.setRepeatMode(next);
  }
}

class _MainIconButton extends StatelessWidget {
  const _MainIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconSize = 24,
    this.active = false,
    this.activeColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double iconSize;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: iconSize,
      visualDensity: VisualDensity.compact,
      color: active ? (activeColor ?? Colors.white) : Colors.white,
      icon: Icon(icon),
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({required this.controller, required this.compact});

  final PlaybackController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 62.0 : 74.0;
    final busy = controller.isLoading || controller.isBuffering;
    return Tooltip(
      message: controller.isPlaying ? '暂停' : '播放',
      child: GestureDetector(
        key: const Key('player-play-pause'),
        onTap: () => unawaited(controller.togglePlay()),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Center(
            child: busy
                ? SizedBox(
                    width: size * 0.34,
                    height: size * 0.34,
                    child: const CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Colors.black54,
                    ),
                  )
                : Icon(
                    controller.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: size * 0.56,
                    color: Colors.black87,
                  ),
          ),
        ),
      ),
    );
  }
}
