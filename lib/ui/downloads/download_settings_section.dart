import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format_utils.dart';
import '../../state/app_settings.dart';
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../common/states.dart';

/// 下载 / 缓存设置区块（紧凑版）。
///
/// 由设置页以“裸 tile 片段”的形式嵌入卡片容器中，因此本组件不套 Card /
/// Scaffold，也不设置页面级 padding；行间分割线沿用设置页主题。
///
/// 布局：并发滑杆 → 配额 / 缓存上限下拉 → 3 个无说明开关 →
/// 本地占用（行尾总量 + 刷新）→ 音频 / 歌词缓存清理（行尾当前值 + 清理）。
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
    final scheme = theme.colorScheme;
    final occupiedBytes =
        stats.downloadsBytes + stats.audioCacheBytes + stats.lyricsBytes;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SliderSetting(
          icon: Icons.downloading_rounded,
          title: '同时下载数',
          valueLabel: '${settings.maxConcurrentDownloads} 个',
          value: settings.maxConcurrentDownloads.toDouble(),
          min: 1,
          max: 6,
          divisions: 5,
          onChanged: (value) => settings.maxConcurrentDownloads = value.round(),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.data_usage_rounded),
          title: const Text('下载配额'),
          trailing: _compactDropdown<int>(
            context,
            value: _downloadLimitOptions.contains(settings.downloadLimitMb)
                ? settings.downloadLimitMb
                : 0,
            items: [
              for (final value in _downloadLimitOptions)
                DropdownMenuItem(
                  value: value,
                  child: Text(value == 0 ? '不限制' : _limitLabel(value)),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              settings.downloadLimitMb = value;
            },
          ),
        ),
        const Divider(),
        SwitchListTile(
          secondary: const Icon(Icons.wifi_rounded),
          title: const Text('仅 Wi-Fi 下载'),
          value: settings.wifiOnlyDownloads,
          onChanged: (value) => settings.wifiOnlyDownloads = value,
        ),
        const Divider(),
        SwitchListTile(
          secondary: const Icon(Icons.subtitles_outlined),
          title: const Text('下载字幕'),
          value: settings.downloadSubtitles,
          onChanged: (value) => settings.downloadSubtitles = value,
        ),
        const Divider(),
        SwitchListTile(
          secondary: const Icon(Icons.play_circle_outline_rounded),
          title: const Text('边听边缓存'),
          value: settings.enableStreamCache,
          onChanged: (value) => settings.enableStreamCache = value,
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.storage_rounded),
          title: const Text('音频缓存上限'),
          trailing: _compactDropdown<int>(
            context,
            value: _cacheLimitOptions.contains(settings.audioCacheLimitMb)
                ? settings.audioCacheLimitMb
                : 2048,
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
        const Divider(),
        ListTile(
          leading: const Icon(Icons.folder_rounded),
          title: const Text('本地占用'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                FormatUtils.bytes(occupiedBytes),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              IconButton(
                tooltip: '刷新',
                visualDensity: VisualDensity.compact,
                onPressed: downloads.refresh,
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.cached_rounded),
          title: const Text('清理音频缓存'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _cacheValue(context, stats.audioCacheBytes),
              TextButton(
                onPressed: () => _clearAudioCache(context, downloads),
                style: _compactTextButtonStyle,
                child: const Text('清理'),
              ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.lyrics_outlined),
          title: const Text('清理歌词缓存'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _cacheValue(context, stats.lyricsBytes),
              TextButton(
                onPressed: () => _clearLyrics(context, downloads),
                style: _compactTextButtonStyle,
                child: const Text('清理'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
      ],
    );
  }

  static Widget _cacheValue(BuildContext context, int bytes) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 96),
      child: Text(
        FormatUtils.bytes(bytes),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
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

/// 紧凑文字按钮（行尾「清理」）。
final ButtonStyle _compactTextButtonStyle = TextButton.styleFrom(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  minimumSize: const Size(0, 32),
  padding: const EdgeInsets.symmetric(horizontal: 8),
);

/// 行尾紧凑下拉框。
Widget _compactDropdown<T>(
  BuildContext context, {
  required T value,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?> onChanged,
}) {
  final scheme = Theme.of(context).colorScheme;
  return DropdownButtonHideUnderline(
    child: DropdownButton<T>(
      value: value,
      isDense: true,
      borderRadius: AppRadius.radiusMd,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      items: items,
      onChanged: onChanged,
    ),
  );
}

/// 滑杆设置行：标题 + 行尾当前值 + 紧凑滑块（无灰色说明）。
class _SliderSetting extends StatelessWidget {
  const _SliderSetting({
    required this.icon,
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final IconData icon;
  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          trailing: Text(
            valueLabel,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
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
