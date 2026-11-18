import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/asr/asr_filetrans_models.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';
import '../settings/settings_page.dart';
import 'asr_import_sheet.dart';

/// 打开 ASR 歌词生成面板（底部弹窗）。
///
/// 签名保持与旧版一致：详情页 / 播放器通过该函数触发歌词生成。
Future<void> showAsrSheet(
  BuildContext context, {
  required Work work,
  required PlayableTrack track,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => AsrSheet(work: work, track: track),
  );
}

/// 播放页轻量入口：用当前播放曲目（[PlaybackTrack]）打开 ASR 生成面板。
Future<void> showAsrSheetForPlayback(
  BuildContext context, {
  required Work work,
  required PlaybackTrack track,
}) {
  return showAsrSheet(
    context,
    work: work,
    track: _playableTrackFromPlayback(work, track),
  );
}

/// 将播放队列条目转换为 ASR 面板使用的 [PlayableTrack]（只用于生成请求）。
PlayableTrack _playableTrackFromPlayback(Work work, PlaybackTrack track) {
  final subtitleUrl = track.subtitleUrl;
  return PlayableTrack(
    work: work,
    audio: TrackNode(
      type: 'audio',
      hash: track.trackKey,
      title: track.trackTitle,
      workId: track.workId,
      workNo: track.workNo,
      workTitle: track.workTitle,
      mediaStreamUrl: track.url,
      streamLowQualityUrl: track.lowQualityUrl,
      durationSeconds: track.duration > Duration.zero
          ? track.duration.inMilliseconds / 1000
          : null,
    ),
    subtitle: (subtitleUrl == null || subtitleUrl.isEmpty)
        ? null
        : TrackNode(
            type: 'text',
            hash: '${track.trackKey}/subtitle',
            title: '${track.trackTitle}.vtt',
            workId: track.workId,
            workNo: track.workNo,
            workTitle: track.workTitle,
            mediaStreamUrl: subtitleUrl,
          ),
    groupPath: track.groupPath.isEmpty
        ? const <String>[]
        : track.groupPath.split(' / '),
    index: track.index,
  );
}

/// ASR 歌词生成底部弹窗（百炼非实时文件转写）。
///
/// - 头部作品/曲目/时长（完整多行，不截断），配置摘要 + 未配置「去设置」；
/// - 未开始：开始生成；已有缓存：句子数 + 前 8 行预览 + 重新生成；
/// - 进行中：四阶段 + 线性进度 + 百分比 + 阶段文案 + 后台提示 + 取消；
/// - 完成：句数、已保存 LRC/SRT、前 8 行预览、复制 SRT、重新生成；
/// - 失败：错误 + 重试 + 去设置。
///
/// 关闭弹窗不会中断生成任务（任务由全局 [AsrState] 持有）。
class AsrSheet extends StatefulWidget {
  const AsrSheet({super.key, required this.work, required this.track});

  final Work work;
  final PlayableTrack track;

  @override
  State<AsrSheet> createState() => _AsrSheetState();
}

class _AsrSheetState extends State<AsrSheet> {
  SubtitleDocument? _cached;
  bool _loadingCached = true;
  bool _submitting = false;
  bool _translating = false;

  /// 歌词归属 key：主文件名（同主文件名不同后缀共享）。
  String get _lyricKey => AsrState.keyForTrack(widget.track);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCached());
  }

  Future<void> _loadCached() async {
    final asr = context.read<AsrState>();
    final document = await asr.loadCachedAsr(
      widget.work.id,
      _lyricKey,
      legacyKey: widget.track.key,
      trackKey: widget.track.key,
    );
    if (!mounted) return;
    setState(() {
      _cached = document;
      _loadingCached = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final asr = context.watch<AsrState>();
    final job = asr.jobFor(_lyricKey);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(theme),
              const SizedBox(height: 12),
              _buildConfigSummary(theme, asr, job),
              const SizedBox(height: 14),
              _buildContent(theme, asr, job),
              const SizedBox(height: 14),
              Text(
                '音频会上传到阿里云百炼做文件转写（单任务 ≤12 小时 / ≤2GB）。'
                '关闭弹窗不会中断任务：应用在后台时继续；若被系统结束进程，'
                '回到应用会自动恢复已提交的识别任务。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 头部 / 配置摘要
  // ---------------------------------------------------------------------------

  Widget _buildHeader(ThemeData theme) {
    final durationLabel = FormatUtils.durationSeconds(
      widget.track.durationSeconds,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.graphic_eq_rounded,
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.work.title,
                softWrap: true,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.track.title,
                softWrap: true,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                durationLabel.isEmpty
                    ? 'ASR 歌词生成'
                    : '时长 $durationLabel · ASR 歌词生成',
                softWrap: true,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConfigSummary(ThemeData theme, AsrState asr, AsrJob? job) {
    final configured = asr.configured;
    final isDashscope = asr.isDashscope;
    final modelId = (job != null && job.model.isNotEmpty)
        ? job.model
        : (isDashscope ? asr.filetransModel : asr.model);
    final modelName = isDashscope
        ? AsrFiletransModel.byId(modelId).name
        : modelId;
    final languageLabel = isDashscope
        ? AsrLanguageOptions.labelFor(asr.languageHint)
        : '—';
    final autoSaveLabel = asr.autoSave ? '开' : '关';
    final color = configured
        ? theme.colorScheme.primary
        : theme.colorScheme.error;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: configured
            ? theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.6)
            : theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              configured
                  ? Icons.check_circle_rounded
                  : Icons.warning_amber_rounded,
              size: 20,
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  configured ? '百炼文件转写已配置' : '尚未配置百炼 API Key',
                  softWrap: true,
                  style: theme.textTheme.labelLarge?.copyWith(color: color),
                ),
                const SizedBox(height: 3),
                Text(
                  configured
                      ? '$modelName · 语言：$languageLabel · 自动保存：$autoSaveLabel'
                      : '请在设置页填写 API Key 后返回生成（无需在此处填写）',
                  softWrap: true,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (!configured)
            TextButton(
              key: const ValueKey<String>('asr-sheet-settings'),
              onPressed: _openSettings,
              child: const Text('去设置'),
            ),
        ],
      ),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  // ---------------------------------------------------------------------------
  // 内容区
  // ---------------------------------------------------------------------------

  Widget _buildContent(ThemeData theme, AsrState asr, AsrJob? job) {
    if (job != null && job.isRunning) {
      return _buildProgress(theme, asr, job);
    }
    if (job != null && job.status == AsrJobStatus.failed) {
      return _buildError(theme, asr, job.error ?? '生成失败，请稍后重试');
    }
    if (job != null && job.isDone) {
      return _buildDone(theme, asr, job);
    }
    if (job != null && job.status == AsrJobStatus.canceled) {
      return _buildCanceled(theme, asr);
    }
    final cached = _cached;
    if (cached != null) {
      return _buildCachedPreview(theme, asr, cached);
    }
    if (_loadingCached) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }
    return _buildStart(theme, asr);
  }

  /// 未开始：开始生成（按钮显示模型名）。
  Widget _buildStart(ThemeData theme, AsrState asr) {
    final configured = asr.configured;
    final modelName = AsrFiletransModel.byId(asr.filetransModel).name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const ValueKey<String>('asr-sheet-start'),
          onPressed: (!configured || _submitting) ? null : () => _start(asr),
          icon: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : const Icon(Icons.auto_awesome_rounded),
          label: Text(_submitting ? '正在提交…' : '开始生成 · $modelName'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey<String>('asr-sheet-import'),
          onPressed: _submitting ? null : () => _importLyrics(asr),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('导入已有歌词'),
        ),
        const SizedBox(height: 6),
        Text(
          '字级时间戳 · 长句自动拆分 · 自动生成 LRC/SRT',
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// 已有缓存：句子数 + 前 8 行预览 + 重新生成。
  Widget _buildCachedPreview(
    ThemeData theme,
    AsrState asr,
    SubtitleDocument document,
  ) {
    final cues = document.cues.take(8).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '已有 ASR 歌词缓存 · 共 ${document.cues.length} 句',
                softWrap: true,
                style: theme.textTheme.titleSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _PreviewList(cues: cues),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('asr-sheet-regenerate'),
                onPressed: _submitting || !asr.configured
                    ? null
                    : () => _start(asr),
                icon: const Icon(Icons.autorenew_rounded, size: 18),
                label: const Text('重新生成'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey<String>('asr-sheet-import'),
                onPressed: _submitting ? null : () => _importLyrics(asr),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('导入替换'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 进行中：四阶段 + 进度条 + 百分比 + 文案 + 后台提示 + 取消。
  Widget _buildProgress(ThemeData theme, AsrState asr, AsrJob job) {
    final percent = job.percent;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.45,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StageIndicator(progress: job.progress),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  job.statusLabel,
                  softWrap: true,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$percent%',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              key: const ValueKey<String>('asr-sheet-progress'),
              value: job.progress.clamp(0.0, 1.0),
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            job.stageMessage,
            softWrap: true,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '可在 档案 → ASR 任务 查看进度；关闭弹窗不会中断任务',
                    softWrap: true,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('asr-sheet-cancel'),
              onPressed: () => asr.cancel(_lyricKey),
              icon: const Icon(Icons.stop_circle_outlined, size: 18),
              label: const Text('取消任务'),
            ),
          ),
        ],
      ),
    );
  }

  /// 完成：句数 / 已保存 LRC/SRT / 歌词语言 / 前 8 行 / 复制 SRT / 翻译 / 重新生成。
  Widget _buildDone(ThemeData theme, AsrState asr, AsrJob job) {
    final document = job.document ?? _cached;
    final cues = document?.cues.take(8).toList() ?? const <SubtitleCue>[];
    final sentenceCount = job.sentenceCount > 0
        ? job.sentenceCount
        : (document?.cues.length ?? 0);
    final savedParts = <String>[
      if (job.lrcPath != null && job.lrcPath!.isNotEmpty) 'LRC',
      if (job.srtPath != null && job.srtPath!.isNotEmpty) 'SRT',
    ];
    final sourceLanguage = job.sourceLanguageLabel.trim().isEmpty
        ? '未知'
        : job.sourceLanguageLabel.trim();
    final translatedLanguage = job.translatedLanguageLabel;
    final translateAvailable = asr.lyricsTranslator != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'ASR 歌词已生成 · 共 $sentenceCount 句',
                softWrap: true,
                style: theme.textTheme.titleSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          savedParts.isEmpty
              ? '未保存字幕文件'
              : '已保存 ${savedParts.join(' / ')} 文件，可在播放器中显示',
          softWrap: true,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 8),
        _buildLanguageRow(theme, sourceLanguage, translatedLanguage),
        const SizedBox(height: 10),
        if (cues.isNotEmpty) _PreviewList(cues: cues),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _buildTranslateButton(theme, asr, job),
            FilledButton.tonalIcon(
              key: const ValueKey<String>('asr-sheet-regenerate'),
              onPressed: _submitting ? null : () => _start(asr),
              icon: const Icon(Icons.autorenew_rounded, size: 18),
              label: const Text('重新生成'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '导出 LRC/SRT/原始数据、编辑字幕与调整生效音频范围：资料库右上角「字幕文件」。',
          softWrap: true,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.35,
          ),
        ),
        if (!translateAvailable)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '翻译不可用：请在设置 → 翻译 中启用歌词字幕并配置渠道',
              softWrap: true,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }

  /// 歌词语言标注（含已生成译文歌词提示）。
  Widget _buildLanguageRow(
    ThemeData theme,
    String sourceLanguage,
    String? translatedLanguage,
  ) {
    return Row(
      key: const ValueKey<String>('asr-sheet-language'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.language_rounded,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '歌词语言：$sourceLanguage',
                softWrap: true,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              if (translatedLanguage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    '已生成$translatedLanguage译文歌词（可在播放页 选择字幕 切换）',
                    softWrap: true,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      height: 1.35,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// 手动翻译按钮：翻译为「目标语言」/ 重新翻译；不可用或进行中禁用。
  Widget _buildTranslateButton(ThemeData theme, AsrState asr, AsrJob job) {
    final available = asr.lyricsTranslator != null;
    final target = asr.translationTargetLabel?.call();
    final targetLabel = (target == null || target.trim().isEmpty)
        ? null
        : target.trim();
    final hasTranslation = job.translatedLanguageLabel != null;
    final label = _translating
        ? '翻译中…'
        : hasTranslation
        ? '重新翻译'
        : (targetLabel == null ? '翻译' : '翻译为 $targetLabel');
    return FilledButton.tonalIcon(
      key: const ValueKey<String>('asr-sheet-translate'),
      onPressed: (!available || _translating)
          ? null
          : () => _translateLyrics(asr, job),
      icon: _translating
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.translate_rounded, size: 18),
      label: Text(label),
    );
  }

  Widget _buildError(ThemeData theme, AsrState asr, String message) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 20,
                color: theme.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '生成失败',
                  softWrap: true,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message,
            softWrap: true,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey<String>('asr-sheet-retry'),
                onPressed: (asr.configured && !_submitting)
                    ? () => _start(asr)
                    : null,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
              TextButton(
                key: const ValueKey<String>('asr-sheet-settings'),
                onPressed: _openSettings,
                child: const Text('去设置'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCanceled(ThemeData theme, AsrState asr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '任务已取消，可重新开始生成。',
          softWrap: true,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey<String>('asr-sheet-start'),
          onPressed: (asr.configured && !_submitting)
              ? () => _start(asr)
              : null,
          icon: const Icon(Icons.auto_awesome_rounded),
          label: const Text('重新生成'),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 动作
  // ---------------------------------------------------------------------------

  Future<void> _start(AsrState asr) async {
    if (_submitting) return;
    if (!asr.configured) {
      showSnack(context, '请先在设置中填写百炼 API Key', error: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      final job = await asr.generate(
        work: widget.work,
        track: widget.track,
        force: true,
      );
      if (!mounted) return;
      if (job.status == AsrJobStatus.failed) {
        showSnack(context, job.error ?? '生成失败', error: true);
      } else if (job.isDone) {
        setState(() => _cached = job.document ?? _cached);
        showSnack(context, 'ASR 歌词已生成并保存');
      }
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '生成失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 打开导入面板（同作品已有字幕 / 本地文件 / 剪贴板），导入后刷新预览。
  Future<void> _importLyrics(AsrState asr) async {
    final imported = await showAsrImportSheet(
      context,
      asr: asr,
      workId: widget.work.id,
      workTitle: widget.work.title,
      trackTitle: widget.track.title,
      lyricKey: _lyricKey,
      workJson: _workJson(),
      sourceTrackKey: widget.track.key,
      hasExisting: _cached != null || asr.jobFor(_lyricKey) != null,
    );
    if (!imported || !mounted) return;
    await _loadCached();
  }

  Map<String, dynamic>? _workJson() {
    try {
      return widget.work.toJson();
    } catch (_) {
      return null;
    }
  }

  /// 手动把 ASR 原始歌词翻译到用户语言（按需触发，不再自动生成双语字幕）。
  Future<void> _translateLyrics(AsrState asr, AsrJob job) async {
    if (_translating) return;
    setState(() => _translating = true);
    try {
      await asr.translateLyrics(job.trackKey);
      if (!mounted) return;
      final updated = asr.jobFor(job.trackKey);
      final translatedLanguage = updated?.translatedLanguageLabel;
      if (translatedLanguage != null && translatedLanguage.trim().isNotEmpty) {
        showSnack(context, '已生成${translatedLanguage.trim()}译文歌词，可在播放页选择字幕');
      } else {
        showSnack(context, updated?.translationError ?? '翻译失败', error: true);
      }
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '翻译失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }
}

// ---------------------------------------------------------------------------
// 子组件
// ---------------------------------------------------------------------------

/// 四阶段提示：准备音频 → 上传 → 识别 → 生成字幕。
class _StageIndicator extends StatelessWidget {
  const _StageIndicator({required this.progress});

  final double progress;

  static const List<String> _labels = ['准备', '上传', '识别', '字幕'];
  static const List<double> _starts = [0.0, 0.04, 0.45, 0.92];

  int get _activeStage {
    var index = 0;
    for (var i = 0; i < _starts.length; i++) {
      if (progress >= _starts[i]) index = i;
    }
    return index;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = _activeStage;
    return Row(
      children: [
        for (var i = 0; i < _labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: i <= active
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant,
              ),
            ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                i < active
                    ? Icons.check_circle_rounded
                    : i == active
                    ? Icons.radio_button_checked_rounded
                    : Icons.circle_outlined,
                size: 16,
                color: i <= active
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 2),
              Text(
                _labels[i],
                style: theme.textTheme.labelSmall?.copyWith(
                  color: i <= active
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 前 8 行带 [mm:ss] 时间戳的预览列表（单语言：ASR 原文）。
class _PreviewList extends StatelessWidget {
  const _PreviewList({required this.cues});

  final List<SubtitleCue> cues;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final cue in cues)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      FormatUtils.duration(cue.start),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      cue.text,
                      softWrap: true,
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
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
