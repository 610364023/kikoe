import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../state/app_settings.dart';
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../common/states.dart';

/// 下载 / 缓存设置区块。
///
/// 由设置页以“裸 tile 片段”的形式嵌入卡片容器中，因此本组件不套 Card /
/// Scaffold，也不设置页面级 padding。
class DownloadSettingsSection extends StatelessWidget {
  const DownloadSettingsSection({super.key});

  static const List<int> _downloadLimitOptions = [
    0,
    512,
    1024,
    2048,
    4096,
    8192,
    16384,
    32768,
  ];

  static const List<int> _cacheLimitOptions = [
    256,
    512,
    1024,
    2048,
    4096,
    8192,
  ];

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final downloads = context.watch<DownloadsState>();
    final stats = downloads.storageStats;
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SliderTile(
          icon: Icons.downloading_rounded,
          title: '同时下载数',
          subtitle: '同时进行的下载任务数量，过大可能被服务器限流',
          valueLabel: '${settings.maxConcurrentDownloads} 个',
          value: settings.maxConcurrentDownloads.toDouble(),
          min: 1,
          max: 6,
          divisions: 5,
          onChanged: (value) => settings.maxConcurrentDownloads = value.round(),
        ),
        ListTile(
          leading: const Icon(Icons.data_usage_rounded),
          title: const Text('下载配额'),
          subtitle: Text(
            settings.downloadLimitMb == 0
                ? '不限制；当前已用 ${FormatUtils.bytes(stats.downloadsBytes)}'
                : '达到 ${settings.downloadLimitMb} MB 后停止新任务；'
                      '当前已用 ${FormatUtils.bytes(stats.downloadsBytes)}',
          ),
          trailing: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: _downloadLimitOptions.contains(settings.downloadLimitMb)
                  ? settings.downloadLimitMb
                  : 0,
              borderRadius: AppRadius.radiusMd,
              items: [
                for (final value in _downloadLimitOptions)
                  DropdownMenuItem(
                    value: value,
                    child: Text(
                      value == 0 ? '不限制' : _limitLabel(value),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                settings.downloadLimitMb = value;
              },
            ),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.wifi_rounded),
          title: const Text('仅 Wi-Fi 下载'),
          subtitle: const Text('移动网络下不开始新下载；连接 Wi-Fi 后重试即可继续'),
          value: settings.wifiOnlyDownloads,
          onChanged: (value) => settings.wifiOnlyDownloads = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.subtitles_outlined),
          title: const Text('下载字幕'),
          subtitle: const Text('下载音频时一并保存 .vtt / .lrc 字幕'),
          value: settings.downloadSubtitles,
          onChanged: (value) => settings.downloadSubtitles = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.play_circle_outline_rounded),
          title: const Text('边听边缓存'),
          subtitle: const Text('播放时把音频缓存到本地，减少重复流量（实验性）'),
          value: settings.enableStreamCache,
          onChanged: (value) => settings.enableStreamCache = value,
        ),
        ListTile(
          leading: const Icon(Icons.storage_rounded),
          title: const Text('音频缓存上限'),
          subtitle: Text(
            '已用 ${FormatUtils.bytes(stats.audioCacheBytes)}，'
            '超出上限后自动清理最旧的缓存',
          ),
          trailing: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: _cacheLimitOptions.contains(settings.audioCacheLimitMb)
                  ? settings.audioCacheLimitMb
                  : 2048,
              borderRadius: AppRadius.radiusMd,
              items: [
                for (final value in _cacheLimitOptions)
                  DropdownMenuItem(
                    value: value,
                    child: Text(_limitLabel(value)),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                settings.audioCacheLimitMb = value;
              },
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.folder_rounded),
          title: const Text('本地占用'),
          subtitle: Text(
            '下载 ${FormatUtils.bytes(stats.downloadsBytes)} · '
            '缓存 ${FormatUtils.bytes(stats.audioCacheBytes)} · '
            '歌词 ${FormatUtils.bytes(stats.lyricsBytes)}',
          ),
          trailing: IconButton(
            tooltip: '刷新',
            onPressed: downloads.refresh,
            icon: const Icon(Icons.refresh_rounded, size: 20),
          ),
        ),
        const Divider(height: 8),
        ListTile(
          leading: const Icon(Icons.cached_rounded),
          title: const Text('清理音频缓存'),
          subtitle: Text('当前 ${FormatUtils.bytes(stats.audioCacheBytes)}'),
          trailing: TextButton(
            onPressed: () => _clearAudioCache(context, downloads),
            child: const Text('清理'),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.lyrics_outlined),
          title: const Text('清理歌词缓存'),
          subtitle: Text(
            '当前 ${FormatUtils.bytes(stats.lyricsBytes)}（含 ASR 生成的歌词）',
          ),
          trailing: TextButton(
            onPressed: () => _clearLyrics(context, downloads),
            child: const Text('清理'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Text(
            '下载文件保存在应用私有目录，卸载应用会被清除。'
            '建议连接 Wi-Fi 下载；已下载的作品可以在「下载」页离线播放。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  static String _limitLabel(int mb) {
    if (mb >= 1024) {
      final gb = mb / 1024;
      return gb % 1 == 0 ? '${gb.toInt()} GB' : '${gb.toStringAsFixed(1)} GB';
    }
    return '$mb MB';
  }

  Future<void> _clearAudioCache(
    BuildContext context,
    DownloadsState downloads,
  ) async {
    final confirmed = await _confirm(
      context,
      title: '清理音频缓存',
      message: '将删除“边听边缓存”产生的临时音频文件，不影响已下载的作品。确定继续吗？',
    );
    if (confirmed != true || !context.mounted) return;
    final playingPath = context.read<PlaybackController>().current?.localPath;
    await downloads.clearAudioCache(
      protectedPaths: {
        if (playingPath != null && playingPath.isNotEmpty) playingPath,
      },
    );
    if (!context.mounted) return;
    showSnack(context, '已清理音频缓存');
  }

  Future<void> _clearLyrics(
    BuildContext context,
    DownloadsState downloads,
  ) async {
    final confirmed = await _confirm(
      context,
      title: '清理歌词缓存',
      message: '将删除全部本地歌词 / 字幕缓存（含 ASR 生成的歌词），确定继续吗？',
    );
    if (confirmed != true || !context.mounted) return;
    await downloads.clearLyricsCache();
    if (!context.mounted) return;
    showSnack(context, '已清理歌词缓存');
  }

  Future<bool?> _confirm(
    BuildContext context, {
    required String title,
    required String message,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}

class _SliderTile extends StatelessWidget {
  const _SliderTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: Text(valueLabel),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
