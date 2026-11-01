import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/models/playback_marker.dart';
import '../../state/playback/playback_controller.dart';
import '../common/states.dart';

/// 长按 A-B 按钮：按当前标记状态决定动作。
///
/// - 已标记 A、未标记 B：命名并保存「标记点」；
/// - 已标记 A + B：命名并保存「标记时间段」；
/// - 初始状态：打开标记管理菜单。
Future<void> handleAbButtonLongPress(
  BuildContext context,
  PlaybackController controller,
) async {
  final loop = controller.abLoop;
  if (loop.a != null && loop.b == null) {
    await _promptAndSaveMarker(context, controller, segment: false);
    return;
  }
  if (loop.isComplete) {
    await _promptAndSaveMarker(context, controller, segment: true);
    return;
  }
  await showMarkerManager(context, controller);
}

Future<void> _promptAndSaveMarker(
  BuildContext context,
  PlaybackController controller, {
  required bool segment,
}) async {
  final loop = controller.abLoop;
  final defaultName = segment
      ? '片段 ${PlaybackMarker.formatTime(loop.a ?? Duration.zero)}-'
            '${PlaybackMarker.formatTime(loop.b ?? Duration.zero)}'
      : '标记点 ${PlaybackMarker.formatTime(loop.a ?? controller.position)}';
  final name = await promptMarkerName(
    context,
    title: segment ? '保存标记时间段' : '保存标记点',
    initialName: defaultName,
  );
  if (name == null) return;
  final savedName = name.trim().isEmpty ? defaultName : name.trim();
  final marker = segment
      ? await controller.saveSegmentMarker(savedName)
      : await controller.savePointMarker(savedName);
  if (!context.mounted) return;
  if (marker == null) {
    showSnack(
      context,
      segment ? '保存失败：请先标记完整的 A/B 时间段' : '保存失败：请先标记 A 点',
      error: true,
    );
    return;
  }
  showSnack(context, '已保存「${marker.name}」');
}

/// 命名弹窗：返回 null 表示取消；空字符串表示使用默认名。
Future<String?> promptMarkerName(
  BuildContext context, {
  required String title,
  String initialName = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _MarkerNameDialog(title: title, initialName: initialName),
  );
}

class _MarkerNameDialog extends StatefulWidget {
  const _MarkerNameDialog({required this.title, required this.initialName});

  final String title;
  final String initialName;

  @override
  State<_MarkerNameDialog> createState() => _MarkerNameDialogState();
}

class _MarkerNameDialogState extends State<_MarkerNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        decoration: const InputDecoration(hintText: '标记名称', counterText: ''),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 标记管理菜单：列出当前曲目 / 当前作品的标记。
Future<void> showMarkerManager(
  BuildContext context,
  PlaybackController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => MarkerManagerSheet(controller: controller),
  );
}

class MarkerManagerSheet extends StatelessWidget {
  const MarkerManagerSheet({super.key, required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: ListenableBuilder(
        listenable: controller.markerStore,
        builder: (context, _) {
          final trackMarkers = controller.markers;
          final workMarkers = controller.workMarkers
              .where((marker) => marker.trackKey != track?.trackKey)
              .toList();
          final total = trackMarkers.length + workMarkers.length;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 8, 4),
                child: Row(
                  children: [
                    Text('播放标记', style: theme.textTheme.titleMedium),
                    const SizedBox(width: 8),
                    Text(
                      '$total 个',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: total == 0
                          ? null
                          : () =>
                                unawaited(_exportMarkers(context, controller)),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('导出'),
                    ),
                    if (trackMarkers.isNotEmpty)
                      IconButton(
                        tooltip: '清除本曲标记',
                        onPressed: () =>
                            unawaited(_clearTrackMarkers(context, controller)),
                        icon: const Icon(Icons.delete_sweep_outlined),
                      ),
                    IconButton(
                      key: const Key('marker-manager-close'),
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: total == 0
                    ? const EmptyState(
                        icon: Icons.flag_outlined,
                        title: '暂无播放标记',
                        subtitle: '单击 A-B 按钮标记时间点/时间段，长按可命名保存',
                      )
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          if (trackMarkers.isNotEmpty) ...[
                            _SectionLabel(
                              label: '当前曲目 · ${track?.trackTitle ?? ''}',
                            ),
                            for (final marker in trackMarkers)
                              _MarkerTile(
                                controller: controller,
                                marker: marker,
                                showTrackTitle: false,
                              ),
                          ],
                          if (workMarkers.isNotEmpty) ...[
                            const _SectionLabel(label: '本作品其他曲目'),
                            for (final marker in workMarkers)
                              _MarkerTile(
                                controller: controller,
                                marker: marker,
                                showTrackTitle: true,
                              ),
                          ],
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportMarkers(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final path = await controller.exportMarkers();
    if (!context.mounted) return;
    showSnack(
      context,
      path == null ? '导出失败，请稍后重试' : '已导出到 $path',
      error: path == null,
    );
  }

  Future<void> _clearTrackMarkers(
    BuildContext context,
    PlaybackController controller,
  ) async {
    final markers = controller.markers;
    if (markers.isEmpty) return;
    for (final marker in markers) {
      await controller.deleteMarker(marker.id);
    }
    if (!context.mounted) return;
    showSnack(context, '已清除本曲标记');
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _MarkerTile extends StatelessWidget {
  const _MarkerTile({
    required this.controller,
    required this.marker,
    required this.showTrackTitle,
  });

  final PlaybackController controller;
  final PlaybackMarker marker;
  final bool showTrackTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = showTrackTitle
        ? '${marker.kind.label} · ${marker.timeLabel} · ${marker.trackTitle}'
        : '${marker.kind.label} · ${marker.timeLabel}';
    return ListTile(
      onTap: () {
        Navigator.of(context).pop();
        unawaited(controller.applyMarkerLoop(marker));
        showSnack(
          context,
          marker.isSegment ? '已开始循环「${marker.name}」' : '已跳转到「${marker.name}」',
        );
      },
      leading: Icon(
        marker.isSegment ? Icons.linear_scale_rounded : Icons.flag_rounded,
        color: marker.isSegment
            ? theme.colorScheme.tertiary
            : theme.colorScheme.primary,
      ),
      title: Text(marker.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: '更多',
        onSelected: (value) => unawaited(_handleMenu(context, value)),
        itemBuilder: (context) => [
          if (marker.isSegment)
            const PopupMenuItem(value: 'loop', child: Text('开始 A-B 循环')),
          if (marker.trackKey == controller.current?.trackKey)
            const PopupMenuItem(value: 'queue', child: Text('加入队列')),
          const PopupMenuItem(value: 'rename', child: Text('重命名')),
          const PopupMenuItem(value: 'delete', child: Text('删除')),
        ],
      ),
    );
  }

  Future<void> _handleMenu(BuildContext context, String value) async {
    switch (value) {
      case 'loop':
        Navigator.of(context).pop();
        await controller.applyMarkerLoop(marker);
      case 'rename':
        final name = await promptMarkerName(
          context,
          title: '重命名标记',
          initialName: marker.name,
        );
        if (name == null || name.trim().isEmpty) return;
        await controller.renameMarker(marker.id, name.trim());
        if (!context.mounted) return;
        showSnack(context, '已重命名');
      case 'queue':
        final track = controller.current;
        if (track == null) return;
        await controller.addToQueue(track);
        if (!context.mounted) return;
        showSnack(context, '已把当前曲目加入队列');
      case 'delete':
        await controller.deleteMarker(marker.id);
        if (!context.mounted) return;
        showSnack(context, '已删除「${marker.name}」');
    }
  }
}
