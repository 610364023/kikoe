import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../data/models/work.dart';
import '../../services/subtitle/lyric_cache.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';
import '../navigation/app_routes.dart';
import 'asr_export_sheet.dart';
import 'asr_import_sheet.dart';
import 'asr_subtitle_editor_page.dart';

/// 已生成字幕文件管理页（资料库右上角入口）。
///
/// - 顶部展示进行中任务的完成进度（可取消）；
/// - 下方按更新时间倒序列出已生成字幕：来源、语言、句数、原始数据、编辑状态；
/// - 支持导出（LRC/SRT/原始 JSON）、编辑、生效音频范围、导入替换、删除。
class AsrSubtitleLibraryPage extends StatefulWidget {
  const AsrSubtitleLibraryPage({super.key});

  @override
  State<AsrSubtitleLibraryPage> createState() => _AsrSubtitleLibraryPageState();
}

class _AsrSubtitleLibraryPageState extends State<AsrSubtitleLibraryPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AsrState>().refreshSubtitleEntries();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final asr = context.watch<AsrState>();
    final entries = asr.subtitleEntries;
    final active = asr.activeJobs;
    final loading = asr.loadingSubtitleEntries;
    final hasContent = entries.isNotEmpty || active.isNotEmpty;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(
        context,
        title: const Text('字幕文件'),
        actions: [
          IconButton(
            key: const ValueKey<String>('asr-library-refresh'),
            tooltip: '刷新',
            onPressed: () => asr.refreshSubtitleEntries(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
        child: !hasContent && loading
            ? const Center(child: CircularProgressIndicator())
            : !hasContent
            ? EmptyState(
                title: '还没有生成字幕',
                subtitle: '在作品详情或播放页生成 ASR 歌词后，可在这里导出、编辑、导入与调整生效音频范围。',
                icon: Icons.subtitles_off_rounded,
                actionLabel: '刷新',
                onAction: () => asr.refreshSubtitleEntries(),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  AppRadius.pagePadding,
                  glassAppBarInset(context) + 8,
                  AppRadius.pagePadding,
                  40,
                ),
                children: [
                  if (active.isNotEmpty) ...[
                    const _SectionHeader(
                      icon: Icons.graphic_eq_rounded,
                      title: '正在生成',
                      subtitle: '离开页面不影响后台任务',
                    ),
                    for (final job in active)
                      _ActiveJobTile(job: job, asr: asr),
                    const SizedBox(height: 8),
                  ],
                  if (entries.isNotEmpty) ...[
                    _SectionHeader(
                      icon: Icons.closed_caption_rounded,
                      title: '已完成',
                      subtitle: '${entries.length} 份字幕 · 同主文件名不同后缀的音频共用一份',
                    ),
                    for (final entry in entries)
                      _SubtitleEntryTile(
                        key: ValueKey<String>(
                          'asr-subtitle-${entry.workId}-${entry.lyricKey}',
                        ),
                        entry: entry,
                        asr: asr,
                      ),
                  ],
                  if (loading) ...[
                    const SizedBox(height: 16),
                    const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 区块标题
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
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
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
// 进行中任务
// ---------------------------------------------------------------------------

class _ActiveJobTile extends StatelessWidget {
  const _ActiveJobTile({required this.job, required this.asr});

  final AsrJob job;
  final AsrState asr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    job.trackTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '${job.percent}%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                IconButton(
                  key: ValueKey<String>('asr-library-cancel-${job.trackKey}'),
                  tooltip: '取消',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => asr.cancel(job.trackKey),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Text(
              job.workTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: AppRadius.radiusXs,
              child: LinearProgressIndicator(
                value: job.progress.clamp(0.0, 1.0),
                minHeight: 5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              job.stageMessage,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 已生成字幕
// ---------------------------------------------------------------------------

class _SubtitleEntryTile extends StatelessWidget {
  const _SubtitleEntryTile({super.key, required this.entry, required this.asr});

  final AsrSubtitleEntry entry;
  final AsrState asr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<AppColors>();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: AppRadius.radiusMd,
        onTap: () => _openEditor(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.12),
                      borderRadius: AppRadius.radiusSm,
                    ),
                    child: Icon(
                      Icons.subtitles_rounded,
                      size: 18,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.trackTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          entry.workTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    key: ValueKey<String>(
                      'asr-subtitle-menu-${entry.lyricKey}',
                    ),
                    tooltip: '字幕操作',
                    onSelected: (value) => _handleMenu(context, value),
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'export',
                        child: Text('导出歌词'),
                      ),
                      const PopupMenuItem(value: 'edit', child: Text('编辑字幕')),
                      const PopupMenuItem(
                        value: 'scope',
                        child: Text('生效音频范围'),
                      ),
                      const PopupMenuItem(
                        value: 'import',
                        child: Text('导入替换'),
                      ),
                      const PopupMenuItem(
                        value: 'openWork',
                        child: Text('打开作品'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('删除字幕'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _MetaChip(
                    label: entry.originLabel,
                    color: entry.origin == AsrLyricOrigin.imported
                        ? scheme.tertiary
                        : scheme.primary,
                  ),
                  if (entry.sourceLanguageLabel.isNotEmpty)
                    _MetaChip(
                      label: entry.sourceLanguageLabel,
                      color: scheme.secondary,
                    ),
                  _MetaChip(
                    label: '${entry.sentenceCount} 句',
                    color: scheme.onSurfaceVariant,
                  ),
                  if (entry.hasRaw)
                    _MetaChip(
                      label: '原始数据',
                      color: colors?.success ?? scheme.primary,
                    ),
                  if (entry.edited)
                    _MetaChip(
                      label: '已编辑',
                      color: scheme.tertiary,
                    ),
                  if (entry.scopeLimited)
                    _MetaChip(
                      label: '范围 ${entry.scopeTrackKeys.length} 个音频',
                      color: scheme.error,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.audiotrack_rounded,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      entry.scopeLimited
                          ? '生效范围：仅指定的同名音频'
                          : '生效范围：全部同名音频（不同后缀共用）',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (entry.updatedAt != null)
                    Text(
                      _relative(entry.updatedAt!),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(width: 8),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AsrSubtitleEditorPage(
          workId: entry.workId,
          lyricKey: entry.lyricKey,
          trackTitle: entry.trackTitle,
          workTitle: entry.workTitle,
        ),
      ),
    );
    if (context.mounted) {
      await asr.refreshSubtitleEntries();
    }
  }

  Future<void> _handleMenu(BuildContext context, String value) async {
    switch (value) {
      case 'export':
        await exportAsrLyrics(
          context,
          workId: entry.workId,
          lyricKey: entry.lyricKey,
          trackTitle: entry.trackTitle,
          hasRaw: entry.hasRaw,
        );
      case 'edit':
        await _openEditor(context);
      case 'scope':
        await showAsrScopeSheet(
          context,
          asr: asr,
          workId: entry.workId,
          lyricKey: entry.lyricKey,
          trackTitle: entry.trackTitle,
        );
        if (context.mounted) await asr.refreshSubtitleEntries();
      case 'import':
        final imported = await showAsrImportSheet(
          context,
          asr: asr,
          workId: entry.workId,
          workTitle: entry.workTitle,
          trackTitle: entry.trackTitle,
          lyricKey: entry.lyricKey,
          hasExisting: true,
        );
        if (imported && context.mounted) {
          await asr.refreshSubtitleEntries();
        }
      case 'openWork':
        await _openWork(context);
      case 'delete':
        await _delete(context);
    }
  }

  Future<void> _openWork(BuildContext context) async {
    // 任务记录里保存了 workJson 时可直接打开；否则给出提示。
    final job = asr.jobFor(entry.lyricKey);
    final raw = job?.workJson;
    if (raw == null) {
      if (context.mounted) showSnack(context, '缺少作品信息，请从作品详情进入');
      return;
    }
    try {
      final work = Work.fromJson(Map<String, dynamic>.from(raw));
      if (!context.mounted) return;
      await AppRoutes.openWork(context, work);
    } catch (_) {
      if (context.mounted) showSnack(context, '打开作品失败：作品信息不完整', error: true);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除字幕'),
        content: Text(
          '将删除「${entry.trackTitle}」的 LRC/SRT、元数据和原始识别数据，'
          '同主文件名的音频都会失去这份字幕。确定删除吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('asr-subtitle-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await asr.deleteAsr(entry.workId, entry.lyricKey);
    if (!context.mounted) return;
    showSnack(context, '已删除字幕');
  }

  static String _relative(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
    if (diff.inDays < 1) return '${diff.inHours} 小时前';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    final local = time.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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

// ---------------------------------------------------------------------------
// 生效音频范围
// ---------------------------------------------------------------------------

/// 打开「生效音频范围」面板：勾选同主文件名的音频文件。
///
/// 全部勾选 = 应用所有同名音频（scope 清空）；部分勾选 = 只对勾选的音频生效。
Future<void> showAsrScopeSheet(
  BuildContext context, {
  required AsrState asr,
  required int workId,
  required String lyricKey,
  required String trackTitle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AsrScopeSheet(
      asr: asr,
      workId: workId,
      lyricKey: lyricKey,
      trackTitle: trackTitle,
    ),
  );
}

class _AsrScopeSheet extends StatefulWidget {
  const _AsrScopeSheet({
    required this.asr,
    required this.workId,
    required this.lyricKey,
    required this.trackTitle,
  });

  final AsrState asr;
  final int workId;
  final String lyricKey;
  final String trackTitle;

  @override
  State<_AsrScopeSheet> createState() => _AsrScopeSheetState();
}

class _AsrScopeSheetState extends State<_AsrScopeSheet> {
  List<AsrScopeAudio> _items = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.asr.resolveScope(
        widget.workId,
        widget.lyricKey,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _error = items.isEmpty ? '没有找到同主文件名的音频文件' : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '获取文件列表失败：$error';
      });
    }
  }

  bool get _allSelected => _items.every((item) => item.included);

  Future<void> _save() async {
    if (_saving) return;
    final included = _items
        .where((item) => item.included)
        .map((item) => item.trackKey)
        .toList();
    if (included.isEmpty) {
      showSnack(context, '至少保留一个音频文件', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      // 全部勾选等价于「不限制」，存空列表以兼容之后新增的变种文件。
      final ok = await widget.asr.updateScope(
        workId: widget.workId,
        lyricKey: widget.lyricKey,
        includedTrackKeys: included.length == _items.length
            ? const <String>[]
            : included,
      );
      if (!mounted) return;
      if (!ok) {
        showSnack(context, '保存失败，请重试', error: true);
        return;
      }
      showSnack(context, '已更新生效音频范围');
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '生效音频范围',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${widget.trackTitle} · 同主文件名不同后缀的音频默认共享字幕，'
                '这里可以只让部分音频生效。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _load(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('重新获取文件列表'),
                      ),
                    ],
                  ),
                )
              else ...[
                Row(
                  children: [
                    Text(
                      '共 ${_items.length} 个音频',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      key: const ValueKey<String>('asr-scope-toggle-all'),
                      onPressed: () {
                        final target = !_allSelected;
                        setState(() {
                          _items = <AsrScopeAudio>[
                            for (final item in _items)
                              item.copyWith(included: target),
                          ];
                        });
                      },
                      child: Text(_allSelected ? '全不选' : '全选'),
                    ),
                  ],
                ),
                for (final item in _items)
                  CheckboxListTile(
                    key: ValueKey<String>('asr-scope-audio-${item.trackKey}'),
                    value: item.included,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (value) {
                      setState(() {
                        _items = <AsrScopeAudio>[
                          for (final current in _items)
                            current.trackKey == item.trackKey
                                ? current.copyWith(included: value ?? true)
                                : current,
                        ];
                      });
                    },
                    title: Text(
                      item.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      item.displayPath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                Text(
                  '全部勾选 = 对之后新增的同名音频也生效。',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const ValueKey<String>('asr-scope-save'),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('保存范围'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
