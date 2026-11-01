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
import '../../state/downloads_state.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../common/work_cover.dart';
import '../library/playlist_picker_sheet.dart';
import '../search/search_page.dart';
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

/// 详情页 SliverAppBar 展开高度。
const double kWorkDetailHeaderHeight = 240;

/// 详情页顶栏（固定紧凑）：折叠时只显示返回/标题/操作。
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
      leading: _HeaderIconButton(
        collapse: collapse,
        icon: Icons.arrow_back_rounded,
        tooltip: '返回',
        onPressed: () => Navigator.of(context).maybePop(),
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
        _HeaderFavoriteButton(work: work, collapse: collapse),
        _HeaderMenuButton(
          work: work,
          tracks: tracks,
          collapse: collapse,
          onReload: onReload,
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}
/// 作品详情信息区（统计、徽章、声优、语言版本、标签、操作区、继续播放）。
class WorkDetailInfoSection extends StatelessWidget {
  const WorkDetailInfoSection({
    super.key,
    required this.work,
    required this.tracks,
    required this.onEditionTap,
    this.showLanguageEditions = true,
  });

  final Work work;
  final List<PlayableTrack> tracks;

  /// 点击语言版本 chip：参数为作品编号（RJxxxx）与展示名称。
  final void Function(String workno, String label) onEditionTap;

  /// 是否展示可跳转的语言版本 chips（限制嵌套层数时关闭）。
  final bool showLanguageEditions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editions = showLanguageEditions
        ? _collectEditions(work)
        : const <_EditionEntry>[];
    final tags = work.tags;
    final badges = _badges(theme);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatsRow(work: work),
          if (badges.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: badges),
          ],
          if (work.displayCircle.isNotEmpty || work.vas.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (work.displayCircle.isNotEmpty)
                  ActionChip(
                    avatar: Icon(
                      Icons.groups_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    label: Text('社团：${work.displayCircle}'),
                    onPressed: () => _openSearch(
                      context,
                      '\$circle:${work.displayCircle}\$',
                    ),
                  ),
                if (work.vas.isNotEmpty)
                  ActionChip(
                    avatar: Icon(
                      Icons.mic_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    label: Text('声优：${work.vaNames}'),
                    onPressed: () =>
                        _openSearch(context, '\$va:${work.vas.first.name}\$'),
                  ),
              ],
            ),
          ],
          if (editions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final edition in editions)
                  ActionChip(
                    avatar: Icon(
                      Icons.translate_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    label: Text(edition.label),
                    onPressed: () =>
                        onEditionTap(edition.workno, edition.label),
                  ),
              ],
            ),
          ],
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final tag in tags)
                  ActionChip(
                    label: Text('#${tag.localizedName('zh-cn')}'),
                    onPressed: () => _openSearch(
                      context,
                      '\$tag:${tag.localizedName('zh-cn')}\$',
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          _ActionArea(work: work, tracks: tracks),
          _ContinueCard(work: work, tracks: tracks),
        ],
      ),
    );
  }

  List<Widget> _badges(ThemeData theme) {
    final result = <Widget>[];
    if (work.nsfw) {
      result.add(
        _InfoBadge(
          label: 'R18',
          background: theme.colorScheme.errorContainer,
          foreground: theme.colorScheme.onErrorContainer,
        ),
      );
    }
    if (work.hasSubtitle) {
      result.add(
        _InfoBadge(
          label: '中文字幕',
          background: theme.colorScheme.primaryContainer,
          foreground: theme.colorScheme.onPrimaryContainer,
        ),
      );
    }
    if (work.hasChineseEdition) {
      result.add(
        _InfoBadge(
          label: '中文版本',
          background: theme.colorScheme.secondaryContainer,
          foreground: theme.colorScheme.onSecondaryContainer,
        ),
      );
    }
    if (work.languageEditions.length > 1 ||
        work.otherLanguageEditions.isNotEmpty ||
        (work.originalWorkno != null && work.originalWorkno!.isNotEmpty)) {
      result.add(
        _InfoBadge(
          label: '多语言版本',
          background: theme.colorScheme.surfaceContainerHighest,
          foreground: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return result;
  }
}

// ---------------------------------------------------------------------------
// AppBar 按钮
// ---------------------------------------------------------------------------

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.collapse,
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  final ValueListenable<double> collapse;
  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: collapse,
      builder: (context, progress, _) {
        final p = progress.clamp(0.0, 1.0);
        final color = Color.lerp(Colors.white, theme.colorScheme.onSurface, p)!;
        return IconButton(
          tooltip: tooltip,
          color: color,
          style: IconButton.styleFrom(
            backgroundColor: Colors.black.withValues(alpha: 0.18 * (1 - p)),
          ),
          onPressed: onPressed,
          icon: Icon(icon),
        );
      },
    );
  }
}

class _HeaderFavoriteButton extends StatelessWidget {
  const _HeaderFavoriteButton({required this.work, required this.collapse});

  final Work work;
  final ValueListenable<double> collapse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<CollectionState, bool>(
      selector: (_, state) => state.isFavorite(work.id),
      builder: (context, favorite, _) {
        return ValueListenableBuilder<double>(
          valueListenable: collapse,
          builder: (context, progress, _) {
            final p = progress.clamp(0.0, 1.0);
            final base = Color.lerp(
              Colors.white,
              theme.colorScheme.onSurface,
              p,
            )!;
            return IconButton(
              tooltip: favorite ? '取消收藏' : '收藏',
              color: favorite ? theme.colorScheme.primary : base,
              style: IconButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.18 * (1 - p)),
              ),
              onPressed: () async {
                final added = await context
                    .read<CollectionState>()
                    .toggleFavorite(work);
                if (!context.mounted) return;
                showSnack(context, added ? '已加入收藏' : '已取消收藏');
              },
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: Icon(
                  favorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  key: ValueKey<bool>(favorite),
                ),
              ),
            );
          },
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
    required this.collapse,
    this.onReload,
  });

  final Work work;
  final List<PlayableTrack> tracks;
  final ValueListenable<double> collapse;
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: collapse,
      builder: (context, progress, _) {
        final p = progress.clamp(0.0, 1.0);
        final color = Color.lerp(Colors.white, theme.colorScheme.onSurface, p)!;
        return PopupMenuButton<_WorkMenuAction>(
          tooltip: '更多操作',
          icon: Icon(Icons.more_horiz_rounded, color: color),
          offset: const Offset(0, 52),
          onSelected: (action) => _onSelected(context, action),
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: _WorkMenuAction.playNext,
              child: _MenuItem(icon: Icons.skip_next_rounded, label: '下一首播放'),
            ),
            PopupMenuItem(
              value: _WorkMenuAction.enqueue,
              child: _MenuItem(
                icon: Icons.playlist_add_rounded,
                label: '加入播放队列',
              ),
            ),
            PopupMenuItem(
              value: _WorkMenuAction.playlist,
              child: _MenuItem(
                icon: Icons.playlist_play_rounded,
                label: '添加到歌单',
              ),
            ),
            PopupMenuDivider(),
            PopupMenuItem(
              value: _WorkMenuAction.reload,
              child: _MenuItem(icon: Icons.refresh_rounded, label: '重新加载'),
            ),
          ],
        );
      },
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
// ---------------------------------------------------------------------------
// 紧凑头部（封面 + 完整标题 + 元信息）
// ---------------------------------------------------------------------------

/// 详情页可滚动头部：左侧小封面 + 右侧完整标题与元信息，整体高度紧凑
/// （不再用大块模糊背景占半屏）。
class WorkDetailHeader extends StatelessWidget {
  const WorkDetailHeader({super.key, required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final services = context.read<AppServices>();
    final coverUrl = services.api.coverUrl(work, size: CoverSize.main);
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
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Hero(
                tag: 'work-cover-${work.id}',
                child: _HeroCover(work: work, width: 118),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      work.title,
                      softWrap: true,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        height: 1.28,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 10),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (work.displayCircle.isNotEmpty)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.groups_rounded,
                              size: 13,
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              work.displayCircle,
                              softWrap: true,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.white70,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          work.workNo,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white70,
                          ),
                        ),
                        if (work.release != null && work.release!.isNotEmpty)
                          Text(
                            FormatUtils.date(work.release),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        if (work.rating > 0)
                          Text(
                            '★ ${FormatUtils.rating(work.rating)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.amber.shade200,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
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
// 信息区子组件
// ---------------------------------------------------------------------------

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    if (work.rating > 0) {
      items.add(
        _StatItem(
          icon: Icons.star_rounded,
          color: Colors.amber.shade600,
          text: work.rateCount > 0
              ? '${FormatUtils.rating(work.rating)}（${FormatUtils.count(work.rateCount)} 评分）'
              : FormatUtils.rating(work.rating),
        ),
      );
    }
    if (work.dlCount > 0) {
      items.add(
        _StatItem(
          icon: Icons.download_rounded,
          text: '${FormatUtils.count(work.dlCount)} 销量',
        ),
      );
    }
    if (work.durationLabel.isNotEmpty) {
      items.add(
        _StatItem(icon: Icons.schedule_rounded, text: work.durationLabel),
      );
    }
    if (work.release != null && work.release!.isNotEmpty) {
      items.add(
        _StatItem(
          icon: Icons.event_rounded,
          text: FormatUtils.date(work.release),
        ),
      );
    }
    if (work.reviewCount > 0) {
      items.add(
        _StatItem(
          icon: Icons.forum_outlined,
          text: '${FormatUtils.count(work.reviewCount)} 评价',
        ),
      );
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 16, runSpacing: 8, children: items);
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 15,
          color: color ?? theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _InfoBadge extends StatelessWidget {
  const _InfoBadge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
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



