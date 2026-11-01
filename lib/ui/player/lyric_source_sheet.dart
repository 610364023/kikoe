import 'package:flutter/material.dart';

import '../../state/playback/playback_controller.dart';

/// 「选择字幕」底部菜单：内嵌字幕 / ASR 歌词 / 关闭歌词。
///
/// 只切换已有资源，不提供生成入口（生成 ASR 的提示统一从播放页移除）。
Future<void> showLyricSourceSheet(
  BuildContext context,
  PlaybackController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (_) => _LyricSourceSheet(controller: controller),
  );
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
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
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
                  const SizedBox(height: 10),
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
