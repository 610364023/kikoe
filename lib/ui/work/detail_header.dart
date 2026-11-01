import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../core/utils/rj_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_language_detector.dart';
import '../../services/translation/translation_models.dart';
import '../../state/app_settings.dart';
import '../../state/search_state.dart';
import '../../state/downloads_state.dart';
import '../common/states.dart';
import '../common/work_card.dart';
import '../common/work_cover.dart';
import '../library/playlist_picker_sheet.dart';
import '../translation/translation_scope.dart';
import 'work_actions.dart';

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

// ---------------------------------------------------------------------------
// 头部：封面与标题并列
// ---------------------------------------------------------------------------

/// 详情页顶部：封面与标题**并列**（封面不再占用整行），标题只显示一版，
/// 单击标题切换翻译/原文；默认显示哪一版由设置项决定。
///
/// 其余元信息见 [WorkDetailInfoSection]。
class WorkDetailHeader extends StatelessWidget {
  const WorkDetailHeader({super.key, required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Hero(
            tag: 'work-cover-${work.id}',
            child: _HeroCover(work: work, width: 124),
          ),
          const SizedBox(width: 14),
          Expanded(child: _DetailTitle(work: work)),
        ],
      ),
    );
  }
}

/// 标题：单版本显示（原文或译文），点击切换；默认版本取自设置。
class _DetailTitle extends StatefulWidget {
  const _DetailTitle({required this.work});

  final Work work;

  @override
  State<_DetailTitle> createState() => _DetailTitleState();
}

class _DetailTitleState extends State<_DetailTitle> {
  bool _initialized = false;
  bool _showOriginal = false;
  String? _translated;
  bool _requested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _showOriginal = context.read<AppSettings>().detailTitleShowOriginal;
    }
  }

  void _scheduleTranslate(TranslationController controller) {
    if (_requested) return;
    _requested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final value = await controller.translate(
          widget.work.title,
          TranslationScene.title,
        );
        if (!mounted) return;
        final trimmed = value?.trim();
        if (trimmed != null && trimmed.isNotEmpty) {
          setState(() => _translated = trimmed);
        }
      } catch (_) {
        // 翻译失败时保持原文。
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = maybeTranslationController(context);
    final original = widget.work.title;
    var display = original;
    var canToggle = false;
    if (controller != null &&
        controller.isSceneAvailable(TranslationScene.title)) {
      final alreadyTarget = TranslationLanguageDetector.isTargetLanguage(
        original,
        controller.targetLanguage,
      );
      if (!alreadyTarget) {
        canToggle = true;
        _translated ??= controller
            .cached(original, TranslationScene.title)
            ?.trim();
        if ((_translated == null || _translated!.isEmpty) && !_requested) {
          _scheduleTranslate(controller);
        }
        if (!_showOriginal && _translated != null && _translated!.isNotEmpty) {
          display = _translated!;
        }
      }
    }
    final style = (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w700,
      fontSize: 17,
      height: 1.35,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          key: const ValueKey('detail-title-toggle'),
          behavior: HitTestBehavior.opaque,
          onTap: canToggle
              ? () => setState(() => _showOriginal = !_showOriginal)
              : null,
          child: Text(display, softWrap: true, style: style),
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
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: WorkCover(
          work: work,
          size: CoverSize.main,
          borderRadius: 10,
          showRjBadge: false,
          showDateBadge: false,
          showSubtitleBadge: false,
          width: width,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 信息区：评级/销量、徽章/标签、社团+声优、语言版本、操作按钮
// ---------------------------------------------------------------------------

/// 封面标题下方的全部信息与操作按钮。
///
/// - 评级 / 销量 / 时长 / 评价数；
/// - 徽章（R18 / 全年龄 / 中文字幕）与全部标签（无 # 前缀，与作品卡片一致）；
/// - 社团 + 声优合并一行（社团在前、声优 names 在后，无前缀）；
/// - 语言版本 pill（可跳转）；
/// - 播放 / 随机 / 歌单 / 下载 / 收藏操作区与继续播放卡片。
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

  /// 点击语言版本 pill：参数为作品编号（RJxxxx）与展示名称。
  final void Function(String workno, String label) onEditionTap;

  /// 是否展示可跳转的语言版本（限制嵌套层数时关闭）。
  final bool showLanguageEditions;

  @override
  Widget build(BuildContext context) {
    final editions = showLanguageEditions
        ? _collectEditions(work)
        : const <_EditionEntry>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RatingSalesRow(work: work),
          const SizedBox(height: 10),
          WorkMetaPills(
            work: work,
            multilingualLabel: editions.isEmpty ? null : '多语言',
            onMultilingualTap: editions.isEmpty
                ? null
                : () => _showMultilingualSheet(context, editions, onEditionTap),
          ),
          const SizedBox(height: 14),
          _ActionArea(work: work, tracks: tracks),
          _ContinueCard(work: work, tracks: tracks),
        ],
      ),
    );
  }
}

/// 打开「多语言版本」二级菜单，点击跳转对应语言版本。
Future<void> _showMultilingualSheet(
  BuildContext context,
  List<_EditionEntry> editions,
  void Function(String workno, String label) onEditionTap,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              '多语言版本',
              style: Theme.of(sheetContext).textTheme.titleSmall,
            ),
          ),
          const Divider(height: 1),
          for (final edition in editions)
            ListTile(
              leading: const Icon(Icons.translate_rounded),
              title: Text(edition.label),
              subtitle: Text(edition.workno),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onEditionTap(edition.workno, edition.label);
              },
            ),
          SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
        ],
      ),
    ),
  );
}

/// 评级 / 销量 / 时长 / 评价数（一行小字，必要时换行）。
class _RatingSalesRow extends StatelessWidget {
  const _RatingSalesRow({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final items = <Widget>[
      if (work.rating > 0)
        _MetaStat(
          icon: Icons.star_rounded,
          color: Colors.amber.shade600,
          text: work.rateCount > 0
              ? '${FormatUtils.rating(work.rating)}（${FormatUtils.count(work.rateCount)} 评分）'
              : FormatUtils.rating(work.rating),
          style: style,
        ),
      if (work.dlCount > 0)
        _MetaStat(
          icon: Icons.download_rounded,
          text: '${FormatUtils.count(work.dlCount)} 销量',
          style: style,
        ),
      if (work.durationLabel.isNotEmpty)
        _MetaStat(
          icon: Icons.schedule_rounded,
          text: work.durationLabel,
          style: style,
        ),
      if (work.reviewCount > 0)
        _MetaStat(
          icon: Icons.forum_outlined,
          text: '${FormatUtils.count(work.reviewCount)} 评价',
          style: style,
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 14, runSpacing: 6, children: items);
  }
}

class _MetaStat extends StatelessWidget {
  const _MetaStat({
    required this.icon,
    required this.text,
    required this.style,
    this.color,
  });

  final IconData icon;
  final String text;
  final TextStyle? style;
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
        Text(text, style: style),
      ],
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
          child: _MenuItem(icon: Icons.playlist_play_rounded, label: '添加到收藏夹'),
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
// 语言版本
// ---------------------------------------------------------------------------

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
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: empty ? null : () => playWork(context, work, tracks),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('播放全部'),
          ),
        ),
        const SizedBox(width: 8),
        _WorkDownloadButton(work: work, tracks: tracks),
        const SizedBox(width: 8),
        _FavoriteButton(work: work),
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
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => cancelWorkDownloads(context, workId),
            icon: const Icon(Icons.stop_circle_outlined, size: 18),
            label: Text(percent > 0 ? '取消 $percent%' : '取消'),
          );
        }
        if (status.downloaded) {
          return OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => showSnack(context, '该作品已下载'),
            icon: const Icon(Icons.download_done_rounded, size: 18),
            label: const Text('已下载'),
          );
        }
        return OutlinedButton.icon(
          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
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
        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () async {
            final added = await context.read<CollectionState>().toggleFavorite(
              work,
            );
            if (!context.mounted) return;
            showSnack(context, added ? '已加入收藏' : '已取消收藏');
          },
          // 长按：收藏到指定收藏夹。
          onLongPress: () => showFavoritePlaylistSheet(context, work),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.colorScheme.outline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  transitionBuilder: (child, animation) =>
                      ScaleTransition(scale: animation, child: child),
                  child: Icon(
                    favorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    key: ValueKey<bool>(favorite),
                    size: 18,
                    color: favorite ? theme.colorScheme.primary : null,
                  ),
                ),
                const SizedBox(width: 6),
                Text(favorite ? '已收藏' : '收藏'),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 长按收藏：把作品加入指定收藏夹，可新建。
Future<void> showFavoritePlaylistSheet(BuildContext context, Work work) async {
  final pageContext = context;
  final collection = pageContext.read<CollectionState>();
  await showModalBottomSheet<void>(
    context: pageContext,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '收藏到收藏夹',
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    work.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color: Theme.of(
                        sheetContext,
                      ).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('新建收藏夹'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final name = await showPlaylistNameDialog(
                  pageContext,
                  title: '新建收藏夹',
                  hint: '给收藏夹起个名字',
                );
                if (name == null || !pageContext.mounted) return;
                final playlist = await collection.createPlaylist(name);
                await collection.addToPlaylist(playlist.id, work);
                if (!pageContext.mounted) return;
                showSnack(pageContext, '已添加到「${playlist.name}」');
              },
            ),
            for (final playlist in collection.playlists)
              ListTile(
                leading: const Icon(Icons.playlist_play_rounded),
                title: Text(
                  playlist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('${playlist.works.length} 个作品'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await collection.addToPlaylist(playlist.id, work);
                  if (!pageContext.mounted) return;
                  showSnack(pageContext, '已添加到「${playlist.name}」');
                },
              ),
            if (collection.playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Text(
                  '还没有收藏夹，先新建一个吧',
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            SizedBox(height: MediaQuery.paddingOf(sheetContext).bottom + 8),
          ],
        ),
      ),
    ),
  );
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

