import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../core/utils/rj_utils.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_language_detector.dart';
import '../../services/translation/translation_models.dart';
import '../../state/app_settings.dart';
import '../../state/downloads_state.dart';
import '../../state/playback_source_state.dart';
import '../../state/search_state.dart';
import '../common/states.dart';
import '../common/work_card.dart';
import '../common/work_cover.dart';
import '../library/playlist_picker_sheet.dart';
import '../translation/translation_scope.dart';
import 'work_actions.dart';

/// 固定常驻头部：返回/更多 + 封面与完整标题 + 可折叠信息/操作区。
///
/// - 位于滚动区之外（页面 Column 顶部），上下滑动文件列表时常驻显示；
/// - 除「返回行 + 封面标题」外，评分销量 / 标签 / 播放操作行随滚动偏移
///   连续平滑折叠（高度→0 + 淡出），回滚到顶部再平滑展开；
/// - 内容极高时（极长标题 + 小屏）头部内部可滚动，避免 overflow。
class WorkDetailFixedHeader extends StatelessWidget {
  const WorkDetailFixedHeader({
    super.key,
    required this.work,
    required this.tracks,
    required this.scrollController,
    required this.onEditionTap,
    this.showLanguageEditions = true,
    this.onReload,
  });

  final Work work;

  /// 播放全部 / 下载全部使用的曲目（偏好版本主列表）。
  final List<PlayableTrack> tracks;

  /// 文件列表滚动控制器：用于计算折叠进度。
  final ScrollController scrollController;

  /// 点击语言版本 pill：参数为作品编号（RJxxxx）与展示名称。
  final void Function(String workno, String label) onEditionTap;

  /// 是否展示可跳转的语言版本（限制嵌套层数时关闭）。
  final bool showLanguageEditions;

  final VoidCallback? onReload;

  /// 折叠完成所需滚动距离（px）。
  static const double collapseDistance = 72;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editions = showLanguageEditions
        ? _collectEditions(work)
        : const <_EditionEntry>[];
    final maxHeight = (MediaQuery.sizeOf(context).height * 0.52).clamp(
      200.0,
      440.0,
    );
    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: '返回',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      const Spacer(),
                      _HeaderMenuButton(work: work, onReload: onReload),
                      const SizedBox(width: 4),
                    ],
                  ),
                  WorkDetailHeader(work: work),
                  // 评分销量 / 标签 / 操作行：随文件列表滚动连续折叠。
                  AnimatedBuilder(
                    key: const ValueKey<String>('detail-header-collapsible'),
                    animation: scrollController,
                    builder: (context, child) {
                      final offset = scrollController.hasClients
                          ? scrollController.offset
                          : 0.0;
                      final progress = (offset / collapseDistance).clamp(
                        0.0,
                        1.0,
                      );
                      final t = Curves.easeOut.transform(progress);
                      return ClipRect(
                        child: Align(
                          alignment: Alignment.topCenter,
                          heightFactor: (1 - t).clamp(0.0, 1.0),
                          child: Opacity(
                            opacity: (1 - t).clamp(0.0, 1.0),
                            child: IgnorePointer(
                              ignoring: t > 0.95,
                              child: child,
                            ),
                          ),
                        ),
                      );
                    },
                    child: _DetailCollapsibleContent(
                      work: work,
                      tracks: tracks,
                      editions: editions,
                      onEditionTap: onEditionTap,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(
            height: 0.6,
            thickness: 0.6,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ],
      ),
    );
  }
}

/// 可折叠内容：评分销量行 → 标签列表 → 播放全部/下载/收藏操作行。
class _DetailCollapsibleContent extends StatelessWidget {
  const _DetailCollapsibleContent({
    required this.work,
    required this.tracks,
    required this.editions,
    required this.onEditionTap,
  });

  final Work work;
  final List<PlayableTrack> tracks;
  final List<_EditionEntry> editions;
  final void Function(String workno, String label) onEditionTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
          WorkDetailActions(work: work, tracks: tracks),
        ],
      ),
    );
  }
}

enum _WorkMenuAction { favoritePlaylist, reload, copyNo }

class _HeaderMenuButton extends StatelessWidget {
  const _HeaderMenuButton({required this.work, this.onReload});

  final Work work;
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
          value: _WorkMenuAction.favoritePlaylist,
          child: _MenuItem(icon: Icons.playlist_add_rounded, label: '收藏到歌单'),
        ),
        PopupMenuItem(
          value: _WorkMenuAction.copyNo,
          child: _MenuItem(icon: Icons.copy_rounded, label: '复制作品编号'),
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
      case _WorkMenuAction.favoritePlaylist:
        showFavoritePlaylistSheet(context, work);
      case _WorkMenuAction.copyNo:
        Clipboard.setData(ClipboardData(text: work.workNo));
        showSnack(context, '已复制作品编号');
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
// 头部：封面与标题并列
// ---------------------------------------------------------------------------

/// 详情页顶部：封面与完整标题并列（标题多行完整显示，不截断）。
///
/// 单击标题切换翻译/原文；默认版本取自设置。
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
      fontWeight: FontWeight.w600,
      fontSize: 15.5,
      height: 1.35,
    );
    return GestureDetector(
      key: const ValueKey('detail-title-toggle'),
      behavior: HitTestBehavior.opaque,
      onTap: canToggle
          ? () => setState(() => _showOriginal = !_showOriginal)
          : null,
      child: Text(display, softWrap: true, style: style),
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
// 操作按钮
// ---------------------------------------------------------------------------

/// 操作区：播放全部（胶囊主按钮）+ 下载 / 收藏（同尺寸圆图标按钮）。
class WorkDetailActions extends StatelessWidget {
  const WorkDetailActions({
    super.key,
    required this.work,
    required this.tracks,
  });

  final Work work;
  final List<PlayableTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final empty = tracks.isEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: empty
                ? null
                : () {
                    // 非播放列表来源：清空来源列表名，UI 回退显示作品标题。
                    context.read<PlaybackSourceState>().setPlaylistName(null);
                    playWork(context, work, tracks);
                  },
            icon: const Icon(Icons.play_arrow_rounded, size: 22),
            label: const Text('播放全部'),
          ),
        ),
        const SizedBox(width: 10),
        _WorkDownloadCircle(work: work, tracks: tracks),
        const SizedBox(width: 10),
        _FavoriteCircle(work: work),
      ],
    );
  }
}

/// 圆形图标按钮：40x40、同一底色、图标 20、无文字。
class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.tooltip,
    required this.onPressed,
    required this.child,
    this.onLongPress,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = theme.colorScheme.surfaceContainerHigh;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Material(
          color: bg,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            onLongPress: onLongPress,
            child: Center(child: child),
          ),
        ),
      ),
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

class _WorkDownloadCircle extends StatelessWidget {
  const _WorkDownloadCircle({required this.work, required this.tracks});

  final Work work;
  final List<PlayableTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
          return _CircleButton(
            tooltip: '取消下载',
            onPressed: () => cancelWorkDownloads(context, workId),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                value: status.progress > 0
                    ? status.progress.clamp(0.0, 1.0)
                    : null,
                strokeWidth: 2.4,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          );
        }
        if (status.downloaded) {
          return _CircleButton(
            tooltip: '已下载',
            onPressed: () => showSnack(context, '该作品已下载'),
            child: Icon(
              Icons.download_done_rounded,
              size: 20,
              color: theme.colorScheme.primary,
            ),
          );
        }
        return _CircleButton(
          tooltip: '下载全部',
          onPressed: tracks.isEmpty
              ? null
              : () => downloadWork(context, work, tracks),
          child: Icon(
            Icons.download_rounded,
            size: 20,
            color: theme.colorScheme.onSurface,
          ),
        );
      },
    );
  }
}

class _FavoriteCircle extends StatelessWidget {
  const _FavoriteCircle({required this.work});

  final Work work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Selector<CollectionState, bool>(
      selector: (_, state) => state.isFavorite(work.id),
      builder: (context, favorite, _) {
        return _CircleButton(
          tooltip: favorite ? '取消收藏（长按收藏到歌单）' : '收藏（长按收藏到歌单）',
          onPressed: () async {
            final added = await context.read<CollectionState>().toggleFavorite(
              work,
            );
            if (!context.mounted) return;
            showSnack(context, added ? '已加入收藏' : '已取消收藏');
          },
          onLongPress: () => showFavoritePlaylistSheet(context, work),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              key: ValueKey<bool>(favorite),
              size: 20,
              color: favorite
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface,
            ),
          ),
        );
      },
    );
  }
}

/// 长按收藏：把作品加入指定歌单（收藏夹），可新建。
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
                    '收藏到歌单',
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    work.title,
                    softWrap: true,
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
                title: Text(playlist.name, softWrap: true),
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
                  '还没有歌单，先新建一个吧',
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

// ---------------------------------------------------------------------------
// 评级 / 销量
// ---------------------------------------------------------------------------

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
