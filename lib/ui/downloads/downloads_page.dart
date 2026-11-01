import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/download.dart';
import '../../data/models/work.dart';
import '../../services/download/download_utils.dart';
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../common/work_cover.dart';
import '../common/states.dart';

/// 下载页：进行中任务 + 已完成作品 + 存储统计。
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<DownloadsState>().refresh();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final downloads = context.watch<DownloadsState>();
    final ongoing = downloads.ongoingTasks;
    final completed = downloads.downloadedWorks;

    return Scaffold(
      appBar: AppBar(
        title: const Text('下载'),
        actions: [
          if (downloads.hasRunningTasks)
            IconButton(
              tooltip: '全部暂停',
              onPressed: () => downloads.pauseAll(),
              icon: const Icon(Icons.pause_circle_outline_rounded),
            ),
          if (downloads.hasPausedTasks)
            IconButton(
              tooltip: '全部继续',
              onPressed: () => downloads.resumeAll(),
              icon: const Icon(Icons.play_circle_outline_rounded),
            ),
          if (downloads.completedTaskCount > 0)
            IconButton(
              tooltip: '清除已完成',
              onPressed: _clearCompleted,
              icon: const Icon(Icons.cleaning_services_outlined),
            ),
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: _onMenuSelected,
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'retryFailed',
                enabled: downloads.hasFailedTasks,
                child: Text(
                  downloads.hasFailedTasks
                      ? '重试失败任务（${downloads.failedCount}）'
                      : '重试失败任务',
                ),
              ),
              const PopupMenuItem(value: 'clearAll', child: Text('清空全部下载')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: ongoing.isEmpty ? '进行中' : '进行中 (${ongoing.length})'),
            Tab(text: completed.isEmpty ? '已完成' : '已完成 (${completed.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          _StorageBar(
            stats: downloads.storageStats,
            busy: _busy,
            onRefresh: _refresh,
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildOngoing(downloads, ongoing),
                _buildCompleted(downloads, completed),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOngoing(DownloadsState downloads, List<DownloadTask> tasks) {
    if (tasks.isEmpty) {
      return const EmptyState(
        icon: Icons.download_done_rounded,
        title: '暂无下载任务',
        subtitle: '在作品详情页选择曲目即可开始下载，支持断点续传与离线播放。',
      );
    }
    final failedCount = downloads.failedCount;
    final showBanner = failedCount > 0;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: tasks.length + (showBanner ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (showBanner && index == 0) {
          return _FailedBanner(
            count: failedCount,
            onRetryAll: () => downloads.retryFailed(),
          );
        }
        final task = tasks[index - (showBanner ? 1 : 0)];
        return _DownloadTaskCard(
          task: task,
          work: downloads.workSnapshot(task.workId),
          onPause: () => downloads.pauseTask(task.id),
          onResume: () => downloads.resumeTask(task.id),
          onCancel: () => downloads.cancelTask(task.id),
          onRetry: () => downloads.retryTask(task.id),
        );
      },
    );
  }

  Future<void> _clearCompleted() async {
    final downloads = context.read<DownloadsState>();
    final count = downloads.completedTaskCount;
    if (count == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除已完成任务'),
        content: Text('将清除 $count 条已完成任务记录（不会删除已下载的文件）。确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await downloads.clearCompleted();
    if (!mounted) return;
    showSnack(context, '已清除 $count 条已完成任务记录');
  }

  Widget _buildCompleted(DownloadsState downloads, List<DownloadedWork> works) {
    if (works.isEmpty) {
      return const EmptyState(
        icon: Icons.folder_open_rounded,
        title: '还没有已下载的作品',
        subtitle: '下载完成后可在这里离线播放，无需网络。',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: works.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final downloaded = works[index];
        return _DownloadedWorkCard(
          downloaded: downloaded,
          onPlay: () => _playWork(downloaded),
          onDelete: () => _deleteWork(downloaded.work),
        );
      },
    );
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await context.read<DownloadsState>().refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _playWork(DownloadedWork downloaded) async {
    final downloads = context.read<DownloadsState>();
    final playback = context.read<PlaybackController>();
    final tracks = downloads.buildOfflineTracks(downloaded);
    if (tracks.isEmpty) {
      showSnack(context, '该作品没有可播放的曲目', error: true);
      return;
    }
    await playback.playWork(downloaded.work, tracks);
    if (!mounted) return;
    showSnack(context, '开始播放：${downloaded.work.title}');
  }

  Future<void> _deleteWork(Work work) async {
    final downloads = context.read<DownloadsState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除下载'),
        content: Text('确定删除《${work.title}》的全部下载文件吗？删除后需要重新下载才能离线播放。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await downloads.deleteWork(work.id);
    if (!mounted) return;
    showSnack(context, '已删除《${work.title}》的下载');
  }

  Future<void> _onMenuSelected(String value) async {
    final downloads = context.read<DownloadsState>();
    switch (value) {
      case 'retryFailed':
        await downloads.retryFailed();
        if (!mounted) return;
        showSnack(context, '已重新排队失败任务');
        return;
      case 'clearAll':
        final playingPath = context
            .read<PlaybackController>()
            .current
            ?.localPath;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('清空全部下载'),
            content: const Text('将删除所有已下载文件与下载记录，此操作不可恢复。确定继续吗？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('清空'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        await downloads.clearAllDownloads(
          keepPaths: {
            if (playingPath != null && playingPath.isNotEmpty) playingPath,
          },
        );
        if (!mounted) return;
        showSnack(context, '已清空全部下载');
        return;
    }
  }
}

/// 顶部存储统计条。
class _StorageBar extends StatelessWidget {
  const _StorageBar({
    required this.stats,
    required this.busy,
    required this.onRefresh,
  });

  final StorageStats stats;
  final bool busy;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              Expanded(
                child: _StatItem(
                  icon: Icons.download_rounded,
                  label: '下载',
                  value: FormatUtils.bytes(stats.downloadsBytes),
                ),
              ),
              Container(
                width: 1,
                height: 28,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
              Expanded(
                child: _StatItem(
                  icon: Icons.cached_rounded,
                  label: '缓存',
                  value: FormatUtils.bytes(stats.audioCacheBytes),
                ),
              ),
              Container(
                width: 1,
                height: 28,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
              Expanded(
                child: _StatItem(
                  icon: Icons.lyrics_outlined,
                  label: '歌词',
                  value: FormatUtils.bytes(stats.lyricsBytes),
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                )
              else
                IconButton(
                  tooltip: '刷新存储统计',
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 进行中的单个下载任务卡片。
class _DownloadTaskCard extends StatelessWidget {
  const _DownloadTaskCard({
    required this.task,
    required this.work,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onRetry,
  });

  final DownloadTask task;
  final Work? work;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = task.totalBytes;
    final received = task.receivedBytes;
    final hasTotal = total > 0;
    final downloading = task.status == DownloadStatus.downloading;
    final failed = task.status == DownloadStatus.failed;
    final errorText = task.error?.trim() ?? '';
    final eta = hasTotal
        ? estimateRemaining(
            receivedBytes: received,
            totalBytes: total,
            bytesPerSecond: task.speedBytesPerSecond,
          )
        : Duration.zero;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Cover(work: work, size: 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.trackTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    task.workTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: hasTotal ? task.progress : null,
                      minHeight: 5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      // 独立的状态标签（便于阅读与测试定位），例如「下载中」。
                      Text(
                        task.status.label,
                        maxLines: 1,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: failed
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _statusLine(task, hasTotal),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (downloading)
                        Text(
                          eta > Duration.zero
                              ? '剩余 ${FormatUtils.remaining(eta)}'
                              : '剩余计算中',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  // 每个任务的错误信息都展示出来（失败 / 自动重试提示）。
                  if (errorText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            failed
                                ? Icons.error_outline_rounded
                                : Icons.sync_rounded,
                            size: 14,
                            color: failed
                                ? theme.colorScheme.error
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              errorText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: failed
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            // 操作按钮分组：暂停/继续（或重试）+ 取消。
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.45,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (failed)
                    IconButton(
                      tooltip: '重试',
                      visualDensity: VisualDensity.compact,
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    )
                  else if (task.status == DownloadStatus.paused ||
                      task.status == DownloadStatus.queued)
                    IconButton(
                      tooltip: '继续',
                      visualDensity: VisualDensity.compact,
                      onPressed: onResume,
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    )
                  else
                    IconButton(
                      tooltip: '暂停',
                      visualDensity: VisualDensity.compact,
                      onPressed: onPause,
                      icon: const Icon(Icons.pause_rounded, size: 20),
                    ),
                  IconButton(
                    tooltip: '取消',
                    visualDensity: VisualDensity.compact,
                    onPressed: onCancel,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 进度详情（字节 / 百分比 / 速度），状态标签与剩余时间由外层单独渲染。
  String _statusLine(DownloadTask task, bool hasTotal) {
    final parts = <String>[];
    if (hasTotal) {
      parts.add(
        '${FormatUtils.bytes(task.receivedBytes)} / ${FormatUtils.bytes(task.totalBytes)}',
      );
      parts.add('${(task.progress * 100).round()}%');
    } else if (task.receivedBytes > 0) {
      parts.add(FormatUtils.bytes(task.receivedBytes));
    }
    if (task.status == DownloadStatus.downloading &&
        task.speedBytesPerSecond > 0) {
      parts.add(FormatUtils.speed(task.speedBytesPerSecond));
    }
    return parts.join(' · ');
  }
}

/// 失败任务提示条：一键重试全部失败任务。
class _FailedBanner extends StatelessWidget {
  const _FailedBanner({required this.count, required this.onRetryAll});

  final int count;
  final VoidCallback onRetryAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$count 个任务下载失败',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
            TextButton(onPressed: onRetryAll, child: const Text('全部重试')),
          ],
        ),
      ),
    );
  }
}

/// 已完成作品卡片。
class _DownloadedWorkCard extends StatelessWidget {
  const _DownloadedWorkCard({
    required this.downloaded,
    required this.onPlay,
    required this.onDelete,
  });

  final DownloadedWork downloaded;
  final VoidCallback onPlay;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final work = downloaded.work;
    final subtitle = <String>[
      '${downloaded.tracks.length} 首',
      FormatUtils.bytes(downloaded.totalBytes),
      FormatUtils.date(
        downloaded.downloadedAt.toIso8601String(),
        pattern: 'yyyy-MM-dd HH:mm',
      ),
    ].join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPlay,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              _Cover(work: work, size: 72),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      work.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: onPlay,
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('播放'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '删除下载',
                          visualDensity: VisualDensity.compact,
                          onPressed: onDelete,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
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
      ),
    );
  }
}

/// 任务/作品封面：有作品快照时用 [WorkCover]（保持封面完整比例，不裁切），
/// 快照缺失时显示同尺寸占位图标。
class _Cover extends StatelessWidget {
  const _Cover({required this.work, required this.size});

  final Work? work;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = work;
    if (snapshot == null) {
      return SizedBox(
        width: size,
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.headphones_rounded,
              size: size * 0.34,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
      );
    }
    return WorkCover(
      work: snapshot,
      size: CoverSize.thumbnail,
      width: size,
      borderRadius: 8,
      showRjBadge: false,
      showDateBadge: false,
      showSubtitleBadge: false,
    );
  }
}
