import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/work.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';
import '../navigation/app_routes.dart';

/// ASR 任务页（档案 → ASR 任务）。
///
/// 展示百炼非实时文件转写的全部任务：
/// - 进行中：曲目/作品、状态胶囊、进度条、百分比、阶段文案（含已用时/预计剩余）、取消；
/// - 历史：状态、句数 / 错误、相对时间，可打开作品或删除记录。
///
/// 任务由全局 [AsrState] 持有，离开页面不影响后台生成。
class AsrTasksPage extends StatelessWidget {
  const AsrTasksPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final asr = context.watch<AsrState>();
    final jobs = asr.jobs;
    final activeJobs = asr.activeJobs;
    final finishedJobs = jobs.where((job) => !job.isRunning).toList();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(
        context,
        title: const Text('ASR 任务'),
        actions: [
          if (finishedJobs.isNotEmpty)
            IconButton(
              tooltip: '清除历史记录',
              onPressed: () => _clearFinished(context, asr),
              icon: const Icon(Icons.cleaning_services_outlined),
            ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
        child: jobs.isEmpty
            ? const _EmptyState()
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  AppRadius.pagePadding,
                  glassAppBarInset(context) + 8,
                  AppRadius.pagePadding,
                  32,
                ),
                children: [
                  if (activeJobs.isNotEmpty) ...[
                    const _SectionHeader(
                      icon: Icons.graphic_eq_rounded,
                      title: '进行中',
                      subtitle: '离开页面不影响后台生成',
                    ),
                    for (final job in activeJobs)
                      _ActiveJobCard(job: job, asr: asr),
                    const SizedBox(height: 6),
                  ],
                  if (finishedJobs.isNotEmpty) ...[
                    const _SectionHeader(
                      icon: Icons.history_rounded,
                      title: '历史记录',
                      subtitle: '最近的识别任务',
                    ),
                    for (final job in finishedJobs)
                      _FinishedJobCard(job: job, asr: asr),
                  ],
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'ASR 任务在应用后台会继续；若系统结束进程，'
                      '回到应用会自动恢复已提交的识别任务。'
                      '识别完成后可在播放页选择对应字幕。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _clearFinished(BuildContext context, AsrState asr) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除历史记录'),
        content: const Text('仅清除已完成/失败/取消的任务记录，不会删除已生成的歌词文件。'),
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
    if (confirmed != true || !context.mounted) return;
    await asr.clearFinished();
    if (!context.mounted) return;
    showSnack(context, '已清除历史记录');
  }
}

// ---------------------------------------------------------------------------
// 空态
// ---------------------------------------------------------------------------

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppRadius.pagePadding,
        glassAppBarInset(context) + 8,
        AppRadius.pagePadding,
        32,
      ),
      children: [
        const SizedBox(height: 80),
        Icon(
          Icons.graphic_eq_rounded,
          size: 56,
          color: scheme.primary.withValues(alpha: 0.55),
        ),
        const SizedBox(height: 14),
        Text(
          '暂无 ASR 任务',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '在作品详情或播放页触发 ASR 歌词生成后，'
          '可在这里查看进度与历史任务。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 分组标题
// ---------------------------------------------------------------------------

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius: AppRadius.radiusSm,
            ),
            child: Icon(icon, size: 15, color: scheme.primary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 进行中任务卡
// ---------------------------------------------------------------------------

class _ActiveJobCard extends StatelessWidget {
  const _ActiveJobCard({required this.job, required this.asr});

  final AsrJob job;
  final AsrState asr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = job.progress.clamp(0.0, 1.0).toDouble();
    final elapsed = job.elapsed ?? DateTime.now().difference(job.createdAt);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.trackTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        job.workTitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _StatusChip(label: job.statusLabel, color: scheme.primary),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: AppRadius.radiusXs,
              child: LinearProgressIndicator(value: progress, minHeight: 6),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${job.percent}%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    job.stageMessage,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    // stageMessage 已含已用时/预计剩余时，这里展示模型名避免重复。
                    job.stageMessage.contains('已用时')
                        ? job.model
                        : '已用时 ${FormatUtils.duration(elapsed)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton.icon(
                  key: ValueKey('asr-task-cancel-${job.trackKey}'),
                  onPressed: () => asr.cancel(job.trackKey),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('取消'),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.error,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 终态任务卡
// ---------------------------------------------------------------------------

class _FinishedJobCard extends StatelessWidget {
  const _FinishedJobCard({required this.job, required this.asr});

  final AsrJob job;
  final AsrState asr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = Theme.of(context).extension<AppColors>();
    final color = switch (job.status) {
      AsrJobStatus.done => colors?.success ?? scheme.primary,
      AsrJobStatus.failed => scheme.error,
      AsrJobStatus.canceled => scheme.onSurfaceVariant,
      _ => scheme.primary,
    };
    final hasWork = job.workJson != null;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.trackTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        job.workTitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _StatusChip(label: job.statusLabel, color: color),
              ],
            ),
            const SizedBox(height: 8),
            if (job.status == AsrJobStatus.done)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    job.sentenceCount > 0
                        ? '共 ${job.sentenceCount} 句'
                              '${job.saved ? ' · 已保存 LRC / SRT' : ''}'
                        : (job.saved ? '已保存 LRC / SRT' : '识别完成'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _LanguageLine(job: job),
                  if (job.translationStatus != AsrTranslationStatus.none) ...[
                    const SizedBox(height: 4),
                    _TranslationStatusLine(job: job),
                  ],
                ],
              )
            else if (job.status == AsrJobStatus.failed)
              Text(
                job.error == null || job.error!.isEmpty
                    ? '识别失败，可回到作品页重试'
                    : job.error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                  height: 1.4,
                ),
              )
            else
              Text(
                '任务已取消',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${job.model} · ${FormatUtils.relative(job.updatedAt.toIso8601String())}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (hasWork)
                  TextButton(
                    onPressed: () => _openWork(context),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('打开作品'),
                  ),
                TextButton(
                  onPressed: () => _remove(context),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.error,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('删除记录'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openWork(BuildContext context) async {
    final raw = job.workJson;
    if (raw == null) return;
    try {
      final work = Work.fromJson(Map<String, dynamic>.from(raw));
      if (!context.mounted) return;
      await AppRoutes.openWork(context, work);
    } catch (_) {
      if (!context.mounted) return;
      showSnack(context, '打开作品失败：作品信息不完整', error: true);
    }
  }

  Future<void> _remove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除任务记录'),
        content: const Text('仅删除该 ASR 任务记录，不会删除已生成的歌词文件。'),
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
    if (confirmed != true || !context.mounted) return;
    await asr.removeJob(job.trackKey);
    if (!context.mounted) return;
    showSnack(context, '已删除任务记录');
  }
}

// ---------------------------------------------------------------------------
// 歌词语言行（done 卡始终展示）
// ---------------------------------------------------------------------------

class _LanguageLine extends StatelessWidget {
  const _LanguageLine({required this.job});

  final AsrJob job;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = job.sourceLanguageLabel.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.language_rounded, size: 14, color: scheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            '歌词语言：${label.isEmpty ? '未知' : label}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 歌词翻译状态行（done 卡展示，none 时不渲染）
// ---------------------------------------------------------------------------

class _TranslationStatusLine extends StatelessWidget {
  const _TranslationStatusLine({required this.job});

  final AsrJob job;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = Theme.of(context).extension<AppColors>();
    final error = job.translationError?.trim() ?? '';
    final (label, color) = switch (job.translationStatus) {
      AsrTranslationStatus.running => ('翻译歌词中…', scheme.primary),
      AsrTranslationStatus.done => (
        '已生成中文译文歌词',
        colors?.success ?? scheme.primary,
      ),
      AsrTranslationStatus.failed => (
        error.isNotEmpty ? error : '翻译失败',
        scheme.error,
      ),
      AsrTranslationStatus.none => ('', scheme.onSurfaceVariant),
    };
    if (label.isEmpty) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.translate_rounded, size: 14, color: color),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: color,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
// ---------------------------------------------------------------------------
// 状态胶囊
// ---------------------------------------------------------------------------

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.radiusPill,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
