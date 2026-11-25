import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../services/asr/asr_filetrans_models.dart' show AsrLanguageOptions;
import '../../services/subtitle/lyric_cache.dart';
import '../../state/asr_state.dart';
import '../../state/playback/playback_controller.dart';
import '../asr/asr_sheet.dart';
import '../common/states.dart';
import 'player_common.dart';

/// 「选择字幕」底部菜单：
/// - 内嵌字幕 / ASR 歌词 / ASR 译文 / 关闭歌词（带语言标注）；
/// - 生成 ASR 歌词；
/// - 手动把 ASR 原文歌词翻译成用户语言，生成可切换的译文歌词。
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
            child: Material(
              type: MaterialType.transparency,
              child: _LyricSourceSheet(controller: controller),
            ),
          ),
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case _LyricSourceAction.generateAsr:
      await _generateAsr(context, controller);
      break;
    case _LyricSourceAction.translateAsr:
      await _translateAsr(context, controller);
      break;
    case null:
      break;
  }
}

enum _LyricSourceAction { generateAsr, translateAsr }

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

Future<void> _translateAsr(
  BuildContext context,
  PlaybackController controller,
) async {
  final track = controller.current;
  if (track == null) return;
  final asr = context.read<AsrState>();
  final lyricKey = AsrState.keyForTitle(track.trackTitle);
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('正在翻译 ASR 歌词…')));
  final ok = await asr.translateLyrics(lyricKey);
  if (!context.mounted) return;
  final job = asr.jobFor(lyricKey);
  final targetLabel = _translationTargetLabel(asr);
  if (ok) {
    showSnack(context, '已生成$targetLabel译文歌词，可在「选择字幕」中切换');
  } else {
    showSnack(context, job?.translationError ?? '翻译失败，请检查翻译设置', error: true);
  }
}

String _translationTargetLabel(AsrState asr) {
  final label = asr.translationTargetLabel?.call().trim() ?? '';
  if (label.isNotEmpty) return label;
  final code = asr.translationTargetCode?.call().trim() ?? '';
  return code.isEmpty ? '用户语言' : AsrLanguageOptions.labelFor(code);
}

class _LyricSourceSheet extends StatefulWidget {
  const _LyricSourceSheet({required this.controller});

  final PlaybackController controller;

  @override
  State<_LyricSourceSheet> createState() => _LyricSourceSheetState();
}

class _LyricSourceSheetState extends State<_LyricSourceSheet> {
  Future<List<LyricSource>>? _sourcesFuture;
  AsrLyricMeta? _meta;
  bool _metaRequested = false;

  Future<void> _loadMeta() async {
    final track = widget.controller.current;
    if (track == null) return;
    final cache = context.read<AppServices>().lyricCache;
    try {
      final meta = await cache
          .readAsrMeta(track.workId, AsrState.keyForTitle(track.trackTitle))
          .timeout(const Duration(milliseconds: 250), onTimeout: () => null);
      if (!mounted) return;
      setState(() => _meta = meta);
    } catch (_) {}
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_metaRequested) return;
    _metaRequested = true;
    unawaited(_loadMeta());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final asr = context.watch<AsrState>();
    final track = widget.controller.current;
    final job = track == null
        ? null
        : asr.jobFor(AsrState.keyForTitle(track.trackTitle));
    _sourcesFuture ??= widget.controller.availableLyricSources();
    final meta = _meta;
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
              final hasTranslation =
                  (meta?.hasTranslations ?? false) ||
                  available.contains(LyricSource.asrTranslated);
              final hasOriginal =
                  available.contains(LyricSource.asr) || meta != null;
              final translationAvailable = asr.lyricsTranslator != null;
              final translating =
                  job?.translationStatus == AsrTranslationStatus.running;
              final visible = <LyricSource>[
                if (available.contains(LyricSource.subtitle))
                  LyricSource.subtitle,
                if (available.contains(LyricSource.asr)) LyricSource.asr,
                if (available.contains(LyricSource.asrTranslated))
                  LyricSource.asrTranslated,
                if (available.contains(LyricSource.none)) LyricSource.none,
              ];
              final current = widget.controller.lyricSource;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final source in visible)
                    _SourceTile(
                      source: source,
                      label: _sourceLabel(source, meta),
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
                        : () =>
                              Navigator.of(context)
                                  .pop(_LyricSourceAction.generateAsr),
                    leading: const Icon(Icons.auto_awesome_rounded, size: 22),
                    title: const Text('生成 ASR 歌词'),
                    subtitle: const Text('为当前曲目基于音频生成字幕'),
                  ),
                  if (hasOriginal && translationAvailable)
                    ListTile(
                      key: const Key('lyric-source-translate'),
                      enabled: !translating && track != null,
                      onTap: translating || track == null
                          ? null
                          : () =>
                                Navigator.of(context)
                                    .pop(_LyricSourceAction.translateAsr),
                      leading: Icon(
                        hasTranslation
                            ? Icons.refresh_rounded
                            : Icons.translate_rounded,
                        size: 22,
                      ),
                      title: Text(
                        translating
                            ? '翻译中…'
                            : hasTranslation
                            ? '重新翻译 ASR 歌词'
                            : '翻译 ASR 歌词到 ${_translationTargetLabel(asr)}',
                      ),
                      subtitle: Text(
                        hasTranslation
                            ? '已生成译文歌词，可重新翻译'
                            : '生成语言标注的译文歌词，可在上方来源中切换',
                      ),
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

  String _sourceLabel(LyricSource source, AsrLyricMeta? meta) =>
      lyricSourceSheetLabel(source, meta);

  Future<void> _select(LyricSource source) async {
    await widget.controller.selectLyricSource(source);
    if (!mounted) return;
    Navigator.of(context).pop();
  }
}

/// 「选择字幕」来源文案（带语言标注）。
///
/// 语言标注来自 ASR 歌词 sidecar meta：原文语言标签 [AsrLyricMeta.sourceLabel]，
/// 译文语言标签取最近一次译文 [AsrLyricTranslation.label]。
String lyricSourceSheetLabel(LyricSource source, AsrLyricMeta? meta) {
  final sourceLabel = meta?.sourceLabel.trim() ?? '';
  return switch (source) {
    LyricSource.subtitle => '内嵌字幕',
    LyricSource.asr => sourceLabel.isEmpty ? 'ASR 歌词' : 'ASR 歌词（$sourceLabel）',
    LyricSource.asrTranslated => _translatedLabel(meta),
    LyricSource.none => '关闭歌词',
    LyricSource.local => '自动选择',
  };
}

String _translatedLabel(AsrLyricMeta? meta) {
  final translations = meta?.translations ?? const <AsrLyricTranslation>[];
  final label = translations.isEmpty ? '' : translations.last.label.trim();
  return label.isEmpty ? 'ASR 译文' : 'ASR 译文（$label）';
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.source,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final LyricSource source;
  final String label;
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
      title: Text(label),
      trailing: selected
          ? Icon(Icons.check_rounded, color: theme.colorScheme.primary)
          : null,
    );
  }

  static IconData _icon(LyricSource source) => switch (source) {
    LyricSource.subtitle => Icons.subtitles_rounded,
    LyricSource.asr => Icons.auto_awesome_rounded,
    LyricSource.asrTranslated => Icons.translate_rounded,
    LyricSource.none => Icons.hide_source_rounded,
    LyricSource.local => Icons.sync_rounded,
  };
}
