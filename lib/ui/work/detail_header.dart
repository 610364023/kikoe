import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../core/utils/rj_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_models.dart';
import '../../state/downloads_state.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../common/work_cover.dart';
import '../library/playlist_picker_sheet.dart';
import '../search/search_page.dart';
import '../translation/translated_text.dart';
import 'work_actions.dart';

/// 按 ASMR One 搜索 DSL 打开搜索页（标签 / 声优 / 社团）。
///
/// 使用简单的重入保护，避免连点 push 多个搜索页。
bool _openingSearch = false;

Future<void> _openSearch(BuildContext context, String keyword) async {
  if (_openingSearch) return;
  _openingSearch = true;
  try {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SearchPage(initialKeyword: keyword),
      ),
    );
  } finally {
    _openingSearch = false;
  }
}

/// 详情页顶栏（固定紧凑）：折叠时显示返回/标题/操作。
class WorkDetailAppBar extends StatelessWidget {
  const WorkDetailAppBar({
    super.key,
    required this.work,
    required this.tracks,
    required this.collapse,
    this.onReload,
  });

  final Work work;
  final List<PlayableTrack> tracks;

  /// 0 = 头部标题完全可见，1 = 顶栏标题完全显示（由滚动偏移驱动）。
  final ValueListenable<double> collapse;
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SliverAppBar(
      pinned: true,
      backgroundColor: theme.colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      leading: IconButton(
        tooltip: '返回',
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      title: ValueListenableBuilder<double>(
        valueListenable: collapse,
        builder: (context, progress, _) {
          final value = (progress * 1.6).clamp(0.0, 1.0);
          return Opacity(
            opacity: value,
            child: Text(
              work.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        },
      ),
      actions: [
        _HeaderFavoriteButton(work: work),
        _HeaderMenuButton(work: work, tracks: tracks, onReload: onReload),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// 作品详情操作区（仅保留播放/下载/收藏等按钮与继续播放卡片）。
///
/// 评分/销量/时长/评价数、社团、声优、语言版本、徽章与标签等元信息
/// 已全部移入头部模糊背景内（[WorkDetailHeader]），此处保持紧凑。
class WorkDetailInfoSection extends StatelessWidget {
  const WorkDetailInfoSection({
    super.key,
    required this.work,
    required this.tracks,
  });

  final Work work;
  final List<PlayableTrack> tracks;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ActionArea(work: work, tracks: tracks),
          _ContinueCard(work: work, tracks: tracks),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// AppBar 按钮
// ---------------------------------------------------------------------------

class _HeaderFavoriteButton extends StatelessWidget {
  const _HeaderFavoriteButton({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<CollectionState, bool>(
      selector: (_, state) => state.isFavorite(work.id),
      builder: (context, favorite, _) {
        return IconButton(
          tooltip: favorite ? '取消收藏' : '收藏',
          color: favorite ? theme.colorScheme.primary : null,
          onPressed: () async {
            final added = await context.read<CollectionState>().toggleFavorite(
              work,
            );
            if (!context.mounted) return;
            showSnack(context, added ? '已加入收藏' : '已取消收藏');
          },
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              key: ValueKey<bool>(favorite),
            ),
          ),
        );
      },
    );
  }
}

enum _WorkMenuAction { playNext, enqueue, playlist, reload }

class _HeaderMenuButton extends StatelessWidget {
  const _HeaderMenuButton({
    required this.work,
    required this.tracks,
    this.onReload,
  });

  final Work work;
  final List<PlayableTrack> tracks;
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_WorkMenuAction>(
      tooltip: '更多操作',
      icon: const Icon(Icons.more_horiz_rounded),
      offset: const Offset(0, 52),
      onSelected: (action) => _onSelected(context, action),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: _WorkMenuAction.playNext,
          child: _MenuItem(icon: Icons.skip_next_rounded, label: '下一首播放'),
        ),
        PopupMenuItem(
          value: _WorkMenuAction.enqueue,
          child: _MenuItem(icon: Icons.playlist_add_rounded, label: '加入播放队列'),
        ),
        PopupMenuItem(
          value: _WorkMenuAction.playlist,
          child: _MenuItem(icon: Icons.playlist_play_rounded, label: '添加到歌单'),
        ),
        PopupMenuDivider(),
        PopupMenuItem(
          value: _WorkMenuAction.reload,
          child: _MenuItem(icon: Icons.refresh_rounded, label: '重新加载'),
        ),
      ],
    );
  }

  void _onSelected(BuildContext context, _WorkMenuAction action) {
    switch (action) {
      case _WorkMenuAction.playNext:
        enqueueWorkTracks(context, work, tracks, next: true);
      case _WorkMenuAction.enqueue:
        enqueueWorkTracks(context, work, tracks, next: false);
      case _WorkMenuAction.playlist:
        showAddToPlaylistSheet(context, work);
      case _WorkMenuAction.reload:
        onReload?.call();
    }
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
    );
  }
}

// ---------------------------------------------------------------------------
// 紧凑头部（封面 + 完整标题 + 元信息 + 徽章/标签）
// ---------------------------------------------------------------------------

/// 详情页可滚动头部：左侧小封面 + 右侧完整标题与全部元信息，高度紧凑。
///
/// 头部模糊背景内 = 封面 + 完整标题（可带译文）+ 社团/日期/评分/销量/时长/
/// 评价数 + 全部徽章/标签 + 声优 + 语言版本；操作按钮紧跟其后（info section）。
class WorkDetailHeader extends StatelessWidget {
  const WorkDetailHeader({
    super.key,
    required this.work,
    required this.onEditionTap,
    this.showLanguageEditions = true,
  });

  final Work work;

  /// 点击语言版本 pill：参数为作品编号（RJxxxx）与展示名称。
  final void Function(String workno, String label) onEditionTap;

  /// 是否展示语言版本（限制嵌套层数时关闭）。
  final bool showLanguageEditions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final services = context.read<AppServices>();
    final coverUrl = services.api.coverUrl(work, size: CoverSize.main);
    final editions = showLanguageEditions
        ? _collectEditions(work)
        : const <_EditionEntry>[];
    // 详情页标题完整换行展示；开启翻译时由 AutoTranslatedText 在下方追加译文。
    final titleStyle = (theme.textTheme.titleMedium ?? const TextStyle())
        .copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          height: 1.28,
          shadows: const [Shadow(color: Colors.black54, blurRadius: 10)],
        );
    final metaStyle = (theme.textTheme.labelSmall ?? const TextStyle())
        .copyWith(color: Colors.white70, height: 1.2);
    final smallStyle = (theme.textTheme.bodySmall ?? const TextStyle())
        .copyWith(color: Colors.white70, height: 1.3);
    return Stack(
      children: [
        Positioned.fill(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: CachedNetworkImage(
              imageUrl: coverUrl,
              fit: BoxFit.cover,
              placeholder: (_, __) =>
                  ColoredBox(color: theme.colorScheme.surfaceContainerHighest),
              errorWidget: (_, __, ___) =>
                  ColoredBox(color: theme.colorScheme.surfaceContainerHighest),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.32),
                  Colors.black.withValues(alpha: 0.58),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Hero(
                    tag: 'work-cover-${work.id}',
                    child: _HeroCover(work: work, width: 100),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AutoTranslatedText(
                          text: work.title,
                          scene: TranslationScene.title,
                          style: titleStyle,
                          originalStyle: titleStyle,
                          showOriginal: true,
                        ),
                        if (work.displayCircle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => _openSearch(
                              context,
                              '\$circle:${work.displayCircle}\$',
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 2),
                                  child: Icon(
                                    Icons.groups_rounded,
                                    size: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    work.displayCircle,
                                    softWrap: true,
                                    style: smallStyle,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 8,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(work.workNo, style: metaStyle),
                            if (work.release != null &&
                                work.release!.isNotEmpty)
                              Text(
                                FormatUtils.date(work.release),
                                style: metaStyle,
                              ),
                            if (work.rating > 0)
                              Text(
                                '★ ${FormatUtils.rating(work.rating)}',
                                style: metaStyle.copyWith(
                                  color: Colors.amber.shade200,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            if (work.dlCount > 0)
                              Text(
                                '${FormatUtils.count(work.dlCount)} 销量',
                                style: metaStyle,
                              ),
                            if (work.durationLabel.isNotEmpty)
                              Text(work.durationLabel, style: metaStyle),
                            if (work.reviewCount > 0)
                              Text(
                                '${FormatUtils.count(work.reviewCount)} 评价',
                                style: metaStyle,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _HeaderPills(work: work),
              if (work.vas.isNotEmpty) ...[
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () =>
                      _openSearch(context, '\$va:${work.vas.first.name}\$'),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.mic_rounded,
                          size: 12,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '声优：${work.vaNames}',
                          softWrap: true,
                          style: smallStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (editions.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    for (final edition in editions)
                      _HeaderPill(
                        label: edition.label,
                        icon: Icons.translate_rounded,
                        background: Colors.white.withValues(alpha: 0.12),
                        foreground: Colors.white.withValues(alpha: 0.9),
                        borderColor: Colors.white.withValues(alpha: 0.22),
                        onTap: () =>
                            onEditionTap(edition.workno, edition.label),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 头部模糊背景内的徽章 + 全部标签。
///
/// 参考作品卡片 `WorkMetaPills` 的 pill 风格，在深色模糊背景上改为半透明白色/彩色
/// pill；标签可点按按 DSL 打开搜索结果。徽章与标签全部展示、不截断。
class _HeaderPills extends StatelessWidget {
  const _HeaderPills({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final source = work.sourceType?.toUpperCase();
    final badges = <Widget>[
      if (source != null && source.isNotEmpty)
        _HeaderPill(
          label: source == 'DLSITE' ? 'DLsite' : source,
          background: const Color(0xFFF08A24).withValues(alpha: 0.34),
          foreground: const Color(0xFFFFDCB8),
        ),
      if (work.nsfw)
        _HeaderPill(
          label: 'R18',
          background: const Color(0xFFE05353).withValues(alpha: 0.4),
          foreground: const Color(0xFFFFD6D6),
        )
      else
        _HeaderPill(
          label: '全年龄',
          background: const Color(0xFF2E9E6B).withValues(alpha: 0.34),
          foreground: const Color(0xFFC7F4DB),
        ),
      if (work.hasSubtitle)
        _HeaderPill(
          label: '中文字幕',
          background: theme.colorScheme.primary.withValues(alpha: 0.78),
          foreground: theme.colorScheme.onPrimary,
        ),
      if (work.hasChineseEdition)
        _HeaderPill(
          label: '中文版本',
          background: theme.colorScheme.secondary.withValues(alpha: 0.72),
          foreground: theme.colorScheme.onSecondary,
        ),
      if (work.languageEditions.length > 1 ||
          work.otherLanguageEditions.isNotEmpty ||
          (work.originalWorkno != null && work.originalWorkno!.isNotEmpty))
        _HeaderPill(
          label: '多语言版本',
          background: Colors.white.withValues(alpha: 0.16),
          foreground: Colors.white,
        ),
    ];
    final tags = work.tags;
    if (badges.isEmpty && tags.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        ...badges,
        for (final tag in tags)
          _HeaderPill(
            label: '#${tag.localizedName('zh-cn')}',
            background: Colors.white.withValues(alpha: 0.12),
            foreground: Colors.white.withValues(alpha: 0.9),
            borderColor: Colors.white.withValues(alpha: 0.22),
            onTap: () =>
                _openSearch(context, '\$tag:${tag.localizedName('zh-cn')}\$'),
          ),
      ],
    );
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({
    required this.label,
    required this.background,
    required this.foreground,
    this.borderColor,
    this.icon,
    this.onTap,
  });

  final String label;
  final Color background;
  final Color foreground;
  final Color? borderColor;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: TextStyle(
        fontSize: 10.5,
        height: 1.25,
        color: foreground,
        fontWeight: FontWeight.w500,
      ),
    );
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 11, color: foreground),
                const SizedBox(width: 3),
                text,
              ],
            ),
    );
    if (onTap == null) return pill;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: pill,
    );
  }
}

class _HeroCover extends StatelessWidget {
  const _HeroCover({required this.work, required this.width});

  final Work work;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: WorkCover(
        work: work,
        size: CoverSize.main,
        borderRadius: 8,
        showRjBadge: false,
        showDateBadge: false,
        showSubtitleBadge: false,
        width: width,
      ),
    );
  }
}

class _EditionEntry {
  const _EditionEntry({required this.workno, required this.label});

  final String workno;
  final String label;
}

List<_EditionEntry> _collectEditions(Work work) {
  final entries = <_EditionEntry>[];
  bool seen(String workno) => entries.any((e) => e.workno == workno);

  for (final edition in work.languageEditions) {
    final id = RjUtils.codeToId(edition.workno);
    if (id == null || id == work.id) continue;
    if (seen(edition.workno)) continue;
    final label = edition.label.isNotEmpty ? edition.label : edition.lang;
    entries.add(_EditionEntry(workno: edition.workno, label: label));
  }
  if (entries.isEmpty) {
    for (final raw in work.otherLanguageEditions) {
      final workno =
          raw['workno']?.toString() ?? raw['source_id']?.toString() ?? '';
      final id = RjUtils.codeToId(workno);
      if (id == null || id == work.id) continue;
      if (seen(workno)) continue;
      final label = raw['label']?.toString() ?? raw['lang']?.toString() ?? '';
      entries.add(
        _EditionEntry(workno: workno, label: label.isEmpty ? workno : label),
      );
    }
  }
  final original = work.originalWorkno;
  if (original != null && original.isNotEmpty) {
    final id = RjUtils.codeToId(original);
    if (id != null && id != work.id && !seen(original)) {
      entries.add(_EditionEntry(workno: original, label: '原作版本'));
    }
  }
  return entries;
}

// ---------------------------------------------------------------------------
// 操作区
// ---------------------------------------------------------------------------

class _ActionArea extends StatelessWidget {
  const _ActionArea({required this.work, required this.tracks});

  final Work work;
  final List<PlayableTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final empty = tracks.isEmpty;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: empty ? null : () => playWork(context, work, tracks),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('播放全部'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: '随机播放',
              onPressed: empty
                  ? null
                  : () => playWork(context, work, tracks, shuffle: true),
              icon: const Icon(Icons.shuffle_rounded),
            ),
            const SizedBox(width: 4),
            IconButton.filledTonal(
              tooltip: '添加到歌单',
              onPressed: () => showAddToPlaylistSheet(context, work),
              icon: const Icon(Icons.playlist_add_rounded),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _WorkDownloadButton(work: work, tracks: tracks),
            ),
            const SizedBox(width: 8),
            Expanded(child: _FavoriteButton(work: work)),
          ],
        ),
      ],
    );
  }
}

class _WorkDownloadStatus {
  const _WorkDownloadStatus({
    required this.downloading,
    required this.downloaded,
    required this.progress,
    required this.activeCount,
  });

  final bool downloading;
  final bool downloaded;
  final double progress;
  final int activeCount;

  @override
  bool operator ==(Object other) =>
      other is _WorkDownloadStatus &&
      other.downloading == downloading &&
      other.downloaded == downloaded &&
      other.progress == progress &&
      other.activeCount == activeCount;

  @override
  int get hashCode =>
      Object.hash(downloading, downloaded, progress, activeCount);
}

class _WorkDownloadButton extends StatelessWidget {
  const _WorkDownloadButton({required this.work, required this.tracks});

  final Work work;
  final List<PlayableTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final workId = work.id;
    return Selector<DownloadsState, _WorkDownloadStatus>(
      selector: (_, state) => _WorkDownloadStatus(
        downloading: state.isWorkDownloading(workId),
        downloaded: state.isWorkDownloaded(workId),
        progress: state.workProgress(workId),
        activeCount: state.activeTasks
            .where((task) => task.workId == workId)
            .length,
      ),
      builder: (context, status, _) {
        if (status.downloading) {
          final percent = (status.progress * 100).round();
          return OutlinedButton.icon(
            onPressed: () => cancelWorkDownloads(context, workId),
            icon: const Icon(Icons.stop_circle_outlined, size: 18),
            label: Text(percent > 0 ? '取消下载 $percent%' : '取消下载'),
          );
        }
        if (status.downloaded) {
          return OutlinedButton.icon(
            onPressed: () => showSnack(context, '该作品已下载'),
            icon: const Icon(Icons.download_done_rounded, size: 18),
            label: const Text('已下载'),
          );
        }
        return OutlinedButton.icon(
          onPressed: tracks.isEmpty
              ? null
              : () => downloadWork(context, work, tracks),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('下载全部'),
        );
      },
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<CollectionState, bool>(
      selector: (_, state) => state.isFavorite(work.id),
      builder: (context, favorite, _) {
        return OutlinedButton.icon(
          onPressed: () async {
            final added = await context.read<CollectionState>().toggleFavorite(
              work,
            );
            if (!context.mounted) return;
            showSnack(context, added ? '已加入收藏' : '已取消收藏');
          },
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              key: ValueKey<bool>(favorite),
              size: 18,
              color: favorite ? theme.colorScheme.primary : null,
            ),
          ),
          label: Text(favorite ? '已收藏' : '收藏'),
        );
      },
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.work, required this.tracks});

  final Work work;
  final List<PlayableTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<CollectionState, HistoryEntry?>(
      selector: (_, state) => state.historyFor(work.id),
      builder: (context, entry, _) {
        if (entry == null || entry.progressRatio <= 0.01) {
          return const SizedBox.shrink();
        }
        final position = Duration(milliseconds: entry.positionMs);
        final duration = Duration(milliseconds: entry.durationMs);
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => continueFromHistory(context, work, tracks, entry),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.play_circle_fill_rounded,
                      size: 34,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text('继续播放', style: theme.textTheme.titleSmall),
                              const Spacer(),
                              Text(
                                duration.inMilliseconds > 0
                                    ? '${FormatUtils.duration(position)} / ${FormatUtils.duration(duration)}'
                                    : FormatUtils.duration(position),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            entry.trackTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: entry.progressRatio,
                              minHeight: 3,
                              backgroundColor:
                                  theme.colorScheme.surfaceContainerHighest,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
