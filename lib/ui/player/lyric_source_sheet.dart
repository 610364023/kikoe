import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../state/playback/playback_controller.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import 'player_common.dart';

/// 「选择字幕」底部菜单：内嵌字幕 / ASR 歌词 / 关闭歌词，以及生成 ASR 歌词。
///
/// 浅色 App 下也使用暗色模糊层，避免亮白弹窗突兀。
Future<void> showLyricSourceSheet(
  BuildContext context,
  PlaybackController controller,
) async {
  final baseTheme = Theme.of(context);
  final darkTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: baseTheme.colorScheme.primary,
      brightness: Brightness.dark,
    ),
    textTheme: baseTheme.textTheme,
  );
  final action = await showModalBottomSheet<_LyricSourceAction>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => Theme(
      data: darkTheme,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: ColoredBox(
            color: Colors.black.withValues(alpha: 0.78),
            child: _LyricSourceSheet(controller: controller),
          ),
        ),
      ),
    ),
  );
  if (action == _LyricSourceAction.generateAsr && context.mounted) {
    await _generateAsr(context, controller);
  }
}

enum _LyricSourceAction { generateAsr }

Future<void> _generateAsr(
  BuildContext context,
  PlaybackController controller,
) async {
  final track = controller.current;
  if (track == null) return;
  final work = workForTrack(track, controller.currentWork);
  await showAsrSheetForPlayback(context, work: work, track: track);
  await controller.reloadLyric();
  if (!context.mounted) return;
  if (!controller.hasLyric) {
    showSnack(context, '暂未生成 ASR 歌词，可稍后重试', error: true);
    return;
  }
  await controller.selectLyricSource(LyricSource.asr);
  if (!context.mounted) return;
  showSnack(context, '已生成并切换到 ASR 歌词');
}

class _LyricSourceSheet extends StatefulWidget {
  const _LyricSourceSheet({required this.controller});

  final PlaybackController controller;

  @override
  State<_LyricSourceSheet> createState() => _LyricSourceSheetState();
}

class _LyricSourceSheetState extends State<_LyricSourceSheet> {
  late final Future<List<LyricSource>> _sourcesFuture = widget.controller
      .availableLyricSources();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 顶部 drag handle 由全局 BottomSheetThemeData.showDragHandle 提供，这里不再自绘。
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 8, 0),
            child: Row(
              children: [
                Text('选择字幕', style: theme.textTheme.titleMedium),
                const Spacer(),
                IconButton(
                  key: const Key('lyric-source-close'),
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          FutureBuilder<List<LyricSource>>(
            future: _sourcesFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              final available =
                  snapshot.data ?? const <LyricSource>[LyricSource.none];
              final visible = <LyricSource>[
                if (available.contains(LyricSource.subtitle))
                  LyricSource.subtitle,
                if (available.contains(LyricSource.asr)) LyricSource.asr,
                if (available.contains(LyricSource.none)) LyricSource.none,
              ];
              final current = widget.controller.lyricSource;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final source in visible)
                    _SourceTile(
                      source: source,
                      selected: current == source,
                      onTap: () => _select(source),
                    ),
                  if (visible.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      child: Text('当前曲目暂无可用字幕'),
                    ),
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('lyric-source-generate-asr'),
                    enabled: widget.controller.current != null,
                    onTap: widget.controller.current == null
                        ? null
                        : () => Navigator.of(
                            context,
                          ).pop(_LyricSourceAction.generateAsr),
                    leading: const Icon(Icons.auto_awesome_rounded, size: 22),
                    title: const Text('生成 ASR 歌词'),
                    subtitle: const Text('为当前曲目基于音频生成字幕'),
                  ),
                  const SizedBox(height: 8),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _select(LyricSource source) async {
    await widget.controller.selectLyricSource(source);
    if (!mounted) return;
    Navigator.of(context).pop();
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.source,
    required this.selected,
    required this.onTap,
  });

  final LyricSource source;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      key: Key('lyric-source-${source.name}'),
      onTap: onTap,
      selected: selected,
      leading: Icon(_icon(source), size: 22),
      title: Text(_label(source)),
      trailing: selected
          ? Icon(Icons.check_rounded, color: theme.colorScheme.primary)
          : null,
    );
  }

  static String _label(LyricSource source) => switch (source) {
    LyricSource.subtitle => '内嵌字幕',
    LyricSource.asr => 'ASR 歌词',
    LyricSource.none => '关闭歌词',
    LyricSource.local => '自动选择',
  };

  static IconData _icon(LyricSource source) => switch (source) {
    LyricSource.subtitle => Icons.subtitles_rounded,
    LyricSource.asr => Icons.auto_awesome_rounded,
    LyricSource.none => Icons.hide_source_rounded,
    LyricSource.local => Icons.sync_rounded,
  };
}
