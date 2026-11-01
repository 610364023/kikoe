import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/models/playback_marker.dart';
import '../../state/playback/playback_controller.dart';
import '../common/states.dart';

/// 长按 A-B 按钮：按当前标记状态决定动作。
///
/// - 已标记 A、未标记 B：命名并保存「标记点」；
/// - 已标记 A + B：命名并保存「标记时间段」；
/// - 初始状态：由播放页打开沉浸式标记列表（[onOpenManager]）。
Future<void> handleAbButtonLongPress(
  BuildContext context,
  PlaybackController controller, {
  VoidCallback? onOpenManager,
}) async {
  final loop = controller.abLoop;
  if (loop.a != null && loop.b == null) {
    await _promptAndSaveMarker(context, controller, segment: false);
    return;
  }
  if (loop.isComplete) {
    await _promptAndSaveMarker(context, controller, segment: true);
    return;
  }
  onOpenManager?.call();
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
    final theme = Theme.of(context);
    return AlertDialog(
      backgroundColor: Colors.black.withValues(alpha: 0.9),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        widget.title,
        style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: '标记名称',
          counterText: '',
          hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
        ),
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

/// 沉浸式标记列表（替换播放页主体界面，不使用原生弹窗）。
class MarkerManagerPanel extends StatelessWidget {
  const MarkerManagerPanel({super.key, required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = controller.current;
    return Container(
      key: const Key('marker-panel'),
      child: ListenableBuilder(
        listenable: controller.markerStore,
        builder: (context, _) {
          final trackMarkers = controller.markers;
          final workMarkers = controller.workMarkers
              .where((marker) => marker.trackKey != track?.trackKey)
              .toList();
          final total = trackMarkers.length + workMarkers.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 0, 4),
                child: Row(
                  children: [
                    Text(
                      '$total 个标记',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white38,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      key: const Key('marker-panel-export'),
                      tooltip: '导出本作品标记',
                      onPressed: total == 0
                          ? null
                          : () =>
                                unawaited(_exportMarkers(context, controller)),
                      icon: Icon(
                        Icons.ios_share_rounded,
                        size: 20,
                        color: total == 0 ? Colors.white24 : Colors.white70,
                      ),
                    ),
                    if (trackMarkers.isNotEmpty)
                      IconButton(
                        key: const Key('marker-panel-clear'),
                        tooltip: '清除本曲标记',
                        onPressed: () =>
                            unawaited(_clearTrackMarkers(context, controller)),
                        icon: const Icon(
                          Icons.delete_sweep_outlined,
                          size: 20,
                          color: Colors.white70,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: total == 0
                    ? Center(
                        child: Text(
                          '暂无播放标记\n播放中长按 A-B 按钮可命名保存标记',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white38,
                            height: 1.6,
                          ),
                        ),
                      )
                    : ListView(
                        key: const Key('marker-panel-list'),
                        padding: EdgeInsets.zero,
                        children: [
                          if (trackMarkers.isNotEmpty)
                            _SectionLabel(
                              label: '当前曲目 · ${track?.trackTitle ?? ''}',
                            ),
                          for (final marker in trackMarkers)
                            _MarkerTile(
                              controller: controller,
                              marker: marker,
                              showTrackTitle: false,
                            ),
                          if (workMarkers.isNotEmpty)
                            const _SectionLabel(label: '本作品其他曲目'),
                          for (final marker in workMarkers)
                            _MarkerTile(
                              controller: controller,
                              marker: marker,
                              showTrackTitle: true,
                            ),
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
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 2),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: Colors.white38,
          letterSpacing: 0.3,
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
    return InkWell(
      key: Key('marker-item-${marker.id}'),
      onTap: () => unawaited(controller.applyMarkerLoop(marker)),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Icon(
              marker.isSegment
                  ? Icons.linear_scale_rounded
                  : Icons.flag_rounded,
              size: 20,
              color: marker.isSegment
                  ? Colors.orangeAccent
                  : theme.colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    marker.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                      fontSize: 14.5,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white38,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: Key('marker-item-loop-${marker.id}'),
              tooltip: marker.isSegment ? '开始 A-B 循环' : '跳转到标记点',
              onPressed: () => unawaited(controller.applyMarkerLoop(marker)),
              icon: Icon(
                marker.isSegment
                    ? Icons.repeat_rounded
                    : Icons.play_arrow_rounded,
                size: 20,
                color: Colors.white70,
              ),
            ),
            IconButton(
              key: Key('marker-item-rename-${marker.id}'),
              tooltip: '重命名',
              onPressed: () => unawaited(_rename(context)),
              icon: const Icon(
                Icons.edit_outlined,
                size: 18,
                color: Colors.white70,
              ),
            ),
            IconButton(
              key: Key('marker-item-delete-${marker.id}'),
              tooltip: '删除',
              onPressed: () => unawaited(_delete(context)),
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context) async {
    final name = await promptMarkerName(
      context,
      title: '重命名标记',
      initialName: marker.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await controller.renameMarker(marker.id, name.trim());
    if (!context.mounted) return;
    showSnack(context, '已重命名');
  }

  Future<void> _delete(BuildContext context) async {
    await controller.deleteMarker(marker.id);
    if (!context.mounted) return;
    showSnack(context, '已删除「${marker.name}」');
  }
}
