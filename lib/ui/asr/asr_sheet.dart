import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/format_utils.dart';
import '../../core/utils/subtitle_parser.dart';
import '../../data/models/playback_track.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../services/asr/asr_provider.dart';
import '../../state/asr_state.dart';
import '../common/states.dart';

/// 打开 ASR 歌词生成面板（底部弹窗）。
///
/// 其他页面（作品详情、播放器）通过该函数触发歌词生成。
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
///
/// 复用 [showAsrSheet] / [AsrSheet] 的完整逻辑，只做数据结构适配。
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

/// ASR 歌词生成底部弹窗。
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
  late final TextEditingController _baseUrlController;
  late final TextEditingController _keyController;
  late final TextEditingController _modelController;

  SubtitleDocument? _cached;
  bool _loadingCached = true;
  bool _submitting = false;
  bool _showConfig = false;

  @override
  void initState() {
    super.initState();
    final asr = context.read<AsrState>();
    _baseUrlController = TextEditingController(text: asr.baseUrl);
    _keyController = TextEditingController();
    _modelController = TextEditingController(text: asr.model);
    _showConfig = !asr.configured;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCached());
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _keyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _loadCached() async {
    final asr = context.read<AsrState>();
    final document = await asr.loadCachedAsr(widget.work.id, widget.track.key);
    if (!mounted) return;
    setState(() {
      _cached = document;
      _loadingCached = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final asr = context.watch<AsrState>();
    final job = asr.jobFor(widget.track.key);
    final document = job?.document ?? _cached;
    final running = job?.isRunning ?? false;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context),
              const SizedBox(height: 14),
              _buildConfigStatus(theme, asr),
              if (_showConfig || !asr.configured) ...[
                const SizedBox(height: 12),
                _buildConfigForm(theme, asr),
              ],
              const SizedBox(height: 14),
              if (running && job != null)
                _buildProgress(theme, job)
              else if (job != null && job.status == AsrJobStatus.failed)
                _buildError(theme, asr, job.error ?? '生成失败')
              else if (document != null)
                _buildPreview(theme, job, document)
              else if (!_loadingCached)
                _buildStartButton(theme, asr),
              if (job != null && job.status == AsrJobStatus.canceled) ...[
                const SizedBox(height: 10),
                Text(
                  '任务已取消，可重新开始生成。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                asr.isDashscope
                    ? '音频会整段发送到阿里云百炼进行识别（单次 ≤10MB）；'
                          '长音频可能需要几分钟，生成期间可以关闭弹窗。'
                    : '音频会按「分段时长」切片后发送到所配置的语音识别服务；'
                          '长音频可能需要几分钟，生成期间可以关闭弹窗。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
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
            borderRadius: BorderRadius.circular(14),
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
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.track.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                durationLabel.isEmpty
                    ? 'ASR 歌词生成'
                    : '时长 $durationLabel · ASR 歌词生成',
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

  Widget _buildConfigStatus(ThemeData theme, AsrState asr) {
    final configured = asr.configured;
    final color = configured
        ? theme.colorScheme.primary
        : theme.colorScheme.error;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: configured
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.4)
            : theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            configured
                ? Icons.check_circle_rounded
                : Icons.warning_amber_rounded,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  configured
                      ? '${asr.provider.label}已配置'
                      : '${asr.provider.label}未配置',
                  style: theme.textTheme.labelLarge?.copyWith(color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  configured
                      ? '${asr.model} · ${asr.baseUrl}'
                      : asr.isDashscope
                      ? '需要阿里云百炼 API Key（控制台获取）'
                      : '需要自备 OpenAI 兼容语音识别服务与 API Key',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _showConfig = !_showConfig),
            child: Text(configured ? '修改配置' : '去填写'),
          ),
        ],
      ),
    );
  }

  Widget _buildConfigForm(ThemeData theme, AsrState asr) {
    final isDashscope = asr.isDashscope;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<AsrProvider>(
          value: asr.provider,
          decoration: const InputDecoration(
            labelText: '服务提供方',
            prefixIcon: Icon(Icons.cloud_outlined),
          ),
          items: [
            for (final provider in AsrProvider.values)
              DropdownMenuItem(value: provider, child: Text(provider.label)),
          ],
          onChanged: (value) {
            if (value == null || value == asr.provider) return;
            asr.setProvider(value);
            _baseUrlController.text = asr.baseUrl;
            _modelController.text = asr.model;
            _keyController.clear();
            setState(() {});
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _baseUrlController,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: isDashscope ? '百炼服务地址' : '服务地址（OpenAI 兼容 /v1 基址）',
            hintText: isDashscope
                ? AsrProviderDefaults.dashscopeBaseUrl
                : 'https://api.openai.com/v1',
            prefixIcon: const Icon(Icons.link_rounded),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _keyController,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: isDashscope ? '百炼 API Key' : 'API Key',
            hintText: asr.apiKey == null || asr.apiKey!.isEmpty
                ? (isDashscope ? 'sk-...（阿里云百炼控制台 API-KEY）' : 'sk-...')
                : '已设置 ${asr.maskedApiKey}，留空则不修改',
            prefixIcon: const Icon(Icons.key_rounded),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _modelController,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: '模型',
            hintText: isDashscope
                ? AsrProviderDefaults.dashscopeModel
                : AsrProviderDefaults.openaiModel,
            prefixIcon: const Icon(Icons.memory_rounded),
          ),
        ),
        if (isDashscope) ...[
          const SizedBox(height: 6),
          Text(
            '百炼会整段上传音频并以 qwen-audio 识别（无需分段）；'
            '调试构建可用 --dart-define=DASHSCOPE_API_KEY 兜底。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonalIcon(
            onPressed: () => _saveConfig(asr),
            icon: const Icon(Icons.save_rounded, size: 18),
            label: const Text('保存配置'),
          ),
        ),
      ],
    );
  }

  void _saveConfig(AsrState asr) {
    final baseUrl = _baseUrlController.text.trim();
    final key = _keyController.text.trim();
    final model = _modelController.text.trim();
    if (baseUrl.isEmpty) {
      showSnack(context, '请填写 ASR 服务地址', error: true);
      return;
    }
    if (key.isEmpty && (asr.apiKey == null || asr.apiKey!.isEmpty)) {
      showSnack(context, '请填写 ${asr.provider.label} API Key', error: true);
      return;
    }
    asr.setBaseUrl(baseUrl);
    if (model.isNotEmpty) asr.setModel(model);
    if (key.isNotEmpty) unawaited(asr.setAsrApiKey(key));
    setState(() => _showConfig = false);
    showSnack(context, 'ASR 配置已保存');
  }

  Widget _buildProgress(ThemeData theme, AsrJob job) {
    final percent = (job.progress * 100).round();
    final chunkLabel = job.chunkCount > 0
        ? '分段 ${job.chunkIndex.clamp(0, job.chunkCount)}/${job.chunkCount}'
        : '';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('生成中', style: theme.textTheme.titleSmall),
              const Spacer(),
              Text('$percent%', style: theme.textTheme.labelLarge),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: job.progress),
          ),
          const SizedBox(height: 8),
          Text(
            [job.message, if (chunkLabel.isNotEmpty) chunkLabel].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () {
                context.read<AsrState>().cancel(widget.track.key);
              },
              icon: const Icon(Icons.stop_circle_outlined, size: 18),
              label: const Text('取消'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(ThemeData theme, AsrState asr, String message) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(message, style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _start(asr),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setState(() => _showConfig = true),
                child: const Text('检查配置'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(
    ThemeData theme,
    AsrJob? job,
    SubtitleDocument document,
  ) {
    final cues = document.cues.take(6).toList();
    final saved = job?.saved ?? (_cached != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Text(
              job == null ? '已存在 ASR 歌词缓存' : 'ASR 歌词已生成',
              style: theme.textTheme.titleSmall,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '共 ${document.cues.length} 行 · '
          '${saved ? '已保存，可在播放器中显示' : '未保存（可在设置中开启自动保存）'}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.4,
            ),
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
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              if (document.cues.length > cues.length)
                Text(
                  '……还有 ${document.cues.length - cues.length} 行',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => _start(context.read<AsrState>()),
            icon: const Icon(Icons.autorenew_rounded, size: 18),
            label: const Text('重新生成'),
          ),
        ),
      ],
    );
  }

  Widget _buildStartButton(ThemeData theme, AsrState asr) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: _submitting ? null : () => _start(asr),
        icon: _submitting
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            : const Icon(Icons.auto_awesome_rounded),
        label: Text(_submitting ? '正在准备…' : '开始生成歌词'),
      ),
    );
  }

  Future<void> _start(AsrState asr) async {
    if (_submitting) return;
    if (!asr.configured) {
      setState(() => _showConfig = true);
      showSnack(context, '请先填写 ASR 服务地址与 API Key', error: true);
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
      } else if (job.status == AsrJobStatus.done && job.document != null) {
        setState(() => _cached = job.document);
        showSnack(context, job.saved ? 'ASR 歌词已保存，可在播放器中显示' : 'ASR 歌词已生成');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}
